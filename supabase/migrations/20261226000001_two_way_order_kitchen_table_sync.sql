-- ============================================================================
-- Migration: 2-way atomic sync between public.orders, public.kitchen_orders,
--            and public.restaurant_tables.
--
-- Fixes (verified against live DB trigger dump):
--   1. Adds missing reverse trigger trg_sync_kitchen_status_from_order
--      (orders -> kitchen_orders) so completing/cancelling/paying an order
--      immediately closes all linked open kitchen tickets (prevents Kitchen TV
--      and QSR POS showing stale orders like "T-10 15h 36m LATE").
--   2. Recreates trg_sync_orders_status_from_kitchen scoped to INSERT or
--      UPDATE OF status, with pg_trigger_depth() recursion guard, and fixes
--      the non-QR bug where marking a KOT 'ready' prematurely set an unpaid
--      billing order to 'completed'.
--   3. Recreates BOTH missing table auto-release triggers:
--      - trg_sync_table_status_on_order_close (public.orders)
--      - trg_sync_table_status_on_ko_close (public.kitchen_orders)
--      without referencing NEW.table_id on kitchen_orders.
--   4. Runs one-time cleanup for already-orphaned open kitchen_orders and
--      stale occupied restaurant_tables.
--
-- NOTE: Do NOT drop/recreate push-on-owner-notification / push-on-staff-notification
--       here without first confirming the Oracle Edge Function URL and rotating
--       the hardcoded legacy Supabase service_role JWT seen in the trigger dump.
-- ============================================================================

-- 0. Ensure helper exists (idempotent)
CREATE OR REPLACE FUNCTION public._format_table_label(p_name TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN COALESCE(trim(p_name), '') = '' THEN 'Table'
    WHEN trim(p_name) ~* '^table' THEN trim(p_name)
    ELSE 'Table ' || trim(p_name)
  END;
$$;

-- 1. One-time cleanup of stuck historical open KOTs & stale occupied tables
DO $$
BEGIN
  IF current_setting('is_superuser', true) = 'on' THEN
    SET LOCAL session_replication_role = 'replica';
  END IF;

  -- 1a. Close ANY open kitchen_orders whose parent order is already closed or paid
  UPDATE public.kitchen_orders ko
  SET status = CASE WHEN lower(COALESCE(o.status, '')) = 'cancelled' THEN 'cancelled' ELSE 'completed' END,
      bumped_at = COALESCE(ko.bumped_at, o.updated_at, NOW()),
      updated_at = NOW()
  FROM public.orders o
  WHERE ko.order_id = o.id
    AND ko.status IN ('new', 'pending', 'preparing', 'cooking', 'ready', 'held')
    AND (
      lower(COALESCE(o.status, '')) IN ('completed', 'cancelled', 'nc')
      OR (
        lower(COALESCE(o.status, '')) = 'pending'
        AND lower(COALESCE(o.payment_status, '')) IN ('paid', 'completed', 'refunded')
        AND NULLIF(trim(COALESCE(o.payment_method, '')), '') IS NOT NULL
      )
    );

  -- 1b. Close orphan historical kitchen_orders (>12h old, no parent order) that never got bumped
  UPDATE public.kitchen_orders ko
  SET status = 'completed',
      bumped_at = COALESCE(ko.bumped_at, NOW()),
      updated_at = NOW()
  WHERE ko.order_id IS NULL
    AND ko.created_at < NOW() - INTERVAL '12 hours'
    AND ko.status IN ('new', 'pending', 'preparing', 'cooking', 'ready', 'held');

  -- 1c. Release stale restaurant_tables stuck in occupied/seated/served/billed
  --     when zero genuinely active unpaid orders or open KOTs remain
  UPDATE public.restaurant_tables rt
  SET status = 'available',
      updated_at = NOW()
  WHERE lower(COALESCE(rt.status, 'available')) IN ('occupied', 'seated', 'served', 'billed')
    AND NOT EXISTS (
      SELECT 1
      FROM public.orders o
      WHERE o.restaurant_id = rt.restaurant_id
        AND (
          lower(COALESCE(o.status, '')) IN ('confirmed', 'preparing', 'ready', 'held', 'pending_approval')
          OR (
            lower(COALESCE(o.status, '')) = 'pending'
            AND (
              lower(COALESCE(o.payment_status, 'pending')) NOT IN ('paid', 'completed', 'refunded')
              OR NULLIF(trim(COALESCE(o.payment_method, '')), '') IS NULL
            )
          )
        )
        AND (
          o.table_id = rt.id
          OR (
            o.table_id IS NULL
            AND (
              lower(trim(COALESCE(o.entity_name, ''))) IN (
                lower(trim(rt.name)),
                lower(public._format_table_label(rt.name))
              )
              OR lower(trim(COALESCE(o.customer_name, ''))) IN (
                lower(trim(rt.name)),
                lower(public._format_table_label(rt.name))
              )
            )
          )
        )
    )
    AND NOT EXISTS (
      SELECT 1
      FROM public.kitchen_orders ko
      LEFT JOIN public.orders lo ON lo.id = ko.order_id
      WHERE ko.restaurant_id = rt.restaurant_id
        AND ko.status IN ('new', 'pending', 'preparing', 'cooking', 'ready', 'held')
        AND (
          ko.order_id IS NULL
          OR (
            lower(COALESCE(lo.status, '')) NOT IN ('completed', 'cancelled', 'nc')
            AND NOT (
              lower(COALESCE(lo.status, '')) = 'pending'
              AND lower(COALESCE(lo.payment_status, 'pending')) IN ('paid', 'completed', 'refunded')
              AND NULLIF(trim(COALESCE(lo.payment_method, '')), '') IS NOT NULL
            )
          )
        )
        AND (
          lower(trim(COALESCE(ko.table_number, ''))) IN (
            lower(trim(rt.name)),
            lower(public._format_table_label(rt.name)),
            lower(regexp_replace(trim(rt.name), '^table\s+', '', 'i'))
          )
          OR lower(trim(COALESCE(ko.source, ''))) IN (
            lower('QSR-' || trim(rt.name)),
            lower('QSR-' || public._format_table_label(rt.name)),
            lower('pos-' || trim(rt.name)),
            lower('pos-' || public._format_table_label(rt.name)),
            lower(trim(rt.name)),
            lower(public._format_table_label(rt.name))
          )
        )
    );

  IF current_setting('is_superuser', true) = 'on' THEN
    SET LOCAL session_replication_role = 'origin';
  END IF;
END $$;

-- 2. Reverse sync: public.orders -> public.kitchen_orders
CREATE OR REPLACE FUNCTION public.sync_kitchen_status_from_order()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_order_status TEXT := lower(COALESCE(NEW.status, ''));
  v_payment_status TEXT := lower(COALESCE(NEW.payment_status, ''));
  v_has_payment_method BOOLEAN := NULLIF(trim(COALESCE(NEW.payment_method, '')), '') IS NOT NULL;
  v_target_ko_status TEXT;
BEGIN
  IF pg_trigger_depth() > 2 THEN
    RETURN NEW;
  END IF;

  IF v_order_status IN ('completed', 'cancelled', 'nc') THEN
    v_target_ko_status := CASE WHEN v_order_status = 'cancelled' THEN 'cancelled' ELSE 'completed' END;
  ELSIF v_order_status = 'pending' AND v_payment_status IN ('paid', 'completed', 'refunded') AND v_has_payment_method THEN
    v_target_ko_status := 'completed';
  ELSE
    RETURN NEW;
  END IF;

  UPDATE public.kitchen_orders
  SET status = v_target_ko_status,
      bumped_at = COALESCE(bumped_at, NOW()),
      updated_at = NOW()
  WHERE order_id = NEW.id
    AND status IN ('new', 'pending', 'preparing', 'cooking', 'ready', 'held');

  RETURN NEW;
EXCEPTION
  WHEN OTHERS THEN
    RAISE WARNING 'sync_kitchen_status_from_order failed: %', SQLERRM;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_kitchen_status_from_order ON public.orders;
CREATE TRIGGER trg_sync_kitchen_status_from_order
  AFTER UPDATE OF status, payment_status, payment_method ON public.orders
  FOR EACH ROW
  WHEN (
    OLD.status IS DISTINCT FROM NEW.status
    OR OLD.payment_status IS DISTINCT FROM NEW.payment_status
    OR OLD.payment_method IS DISTINCT FROM NEW.payment_method
  )
  EXECUTE FUNCTION public.sync_kitchen_status_from_order();

-- 3. Forward sync: public.kitchen_orders -> public.orders
--    Fixes non-QR bug: marking a KOT 'ready' no longer marks an unpaid bill 'completed'.
CREATE OR REPLACE FUNCTION public.sync_orders_status_from_kitchen()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_order RECORD;
  v_is_qr BOOLEAN := FALSE;
  v_is_paid BOOLEAN := FALSE;
  v_has_other_open BOOLEAN := FALSE;
  v_ko_status TEXT := lower(COALESCE(NEW.status, ''));
BEGIN
  IF pg_trigger_depth() > 2 THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' AND OLD.status IS NOT DISTINCT FROM NEW.status THEN
    RETURN NEW;
  END IF;

  IF NEW.order_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF COALESCE(NEW.source, '') ILIKE 'QuickServe%' THEN
    RETURN NEW;
  END IF;

  SELECT status, payment_status, payment_method, is_qr_order, source
  INTO v_order
  FROM public.orders
  WHERE id = NEW.order_id;

  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  -- Never downgrade an already closed order
  IF lower(COALESCE(v_order.status, '')) IN ('completed', 'cancelled', 'nc') THEN
    RETURN NEW;
  END IF;

  v_is_qr := COALESCE(v_order.is_qr_order, FALSE)
    OR lower(COALESCE(v_order.source, NEW.source, '')) = 'qr';
  v_is_paid := lower(COALESCE(v_order.payment_status, '')) IN ('paid', 'completed', 'refunded')
    AND NULLIF(trim(COALESCE(v_order.payment_method, '')), '') IS NOT NULL;

  IF v_ko_status = 'preparing' OR v_ko_status = 'cooking' THEN
    UPDATE public.orders
    SET status = 'preparing',
        kitchen_status = 'preparing',
        updated_at = NOW()
    WHERE id = NEW.order_id
      AND (status IS DISTINCT FROM 'preparing' OR kitchen_status IS DISTINCT FROM 'preparing');
  ELSIF v_ko_status = 'ready' THEN
    UPDATE public.orders
    SET status = 'ready',
        kitchen_status = 'ready',
        updated_at = NOW()
    WHERE id = NEW.order_id
      AND (status IS DISTINCT FROM 'ready' OR kitchen_status IS DISTINCT FROM 'ready');
  ELSIF v_ko_status = 'completed' THEN
    IF v_is_paid OR v_is_qr THEN
      UPDATE public.orders
      SET status = 'completed',
          kitchen_status = 'served',
          updated_at = NOW()
      WHERE id = NEW.order_id
        AND (status IS DISTINCT FROM 'completed' OR kitchen_status IS DISTINCT FROM 'served');
    ELSE
      -- Keep unpaid dine-in orders open as 'ready' until payment is collected
      UPDATE public.orders
      SET status = 'ready',
          kitchen_status = 'served',
          updated_at = NOW()
      WHERE id = NEW.order_id
        AND (status IS DISTINCT FROM 'ready' OR kitchen_status IS DISTINCT FROM 'served');
    END IF;
  ELSIF v_ko_status = 'held' THEN
    UPDATE public.orders
    SET status = 'held',
        kitchen_status = 'held',
        updated_at = NOW()
    WHERE id = NEW.order_id
      AND (status IS DISTINCT FROM 'held' OR kitchen_status IS DISTINCT FROM 'held');
  ELSIF v_ko_status = 'new' THEN
    UPDATE public.orders
    SET status = CASE WHEN lower(COALESCE(v_order.status, '')) = 'confirmed' THEN 'confirmed' ELSE 'pending' END,
        kitchen_status = 'new',
        updated_at = NOW()
    WHERE id = NEW.order_id
      AND kitchen_status IS DISTINCT FROM 'new';
  ELSIF v_ko_status = 'cancelled' AND NOT v_is_paid THEN
    SELECT EXISTS (
      SELECT 1
      FROM public.kitchen_orders ko
      WHERE ko.order_id = NEW.order_id
        AND ko.id <> NEW.id
        AND ko.status IN ('new', 'pending', 'preparing', 'cooking', 'ready', 'held')
    ) INTO v_has_other_open;

    IF NOT v_has_other_open THEN
      UPDATE public.orders
      SET status = 'cancelled',
          kitchen_status = 'cancelled',
          updated_at = NOW()
      WHERE id = NEW.order_id
        AND lower(COALESCE(status, '')) NOT IN ('completed', 'cancelled', 'nc');
    END IF;
  END IF;

  RETURN NEW;
EXCEPTION
  WHEN OTHERS THEN
    RAISE WARNING 'sync_orders_status_from_kitchen failed: %', SQLERRM;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_orders_status_from_kitchen ON public.kitchen_orders;
CREATE TRIGGER trg_sync_orders_status_from_kitchen
  AFTER INSERT OR UPDATE OF status ON public.kitchen_orders
  FOR EACH ROW
  EXECUTE FUNCTION public.sync_orders_status_from_kitchen();

-- 4. Auto-release restaurant_tables when orders or kitchen_orders close
CREATE OR REPLACE FUNCTION public.sync_table_status_on_order_close()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_table RECORD;
  v_has_active BOOLEAN;
  v_table_hint TEXT;
  v_order_table_id UUID := NULL;
  v_order_closed BOOLEAN := FALSE;
BEGIN
  IF TG_TABLE_NAME = 'orders' THEN
    v_order_closed :=
      lower(COALESCE(NEW.status, '')) IN ('completed', 'cancelled', 'nc')
      OR (
        lower(COALESCE(NEW.status, '')) = 'pending'
        AND lower(COALESCE(NEW.payment_status, '')) IN ('paid', 'completed', 'refunded')
        AND NULLIF(trim(COALESCE(NEW.payment_method, '')), '') IS NOT NULL
      );

    IF NOT v_order_closed THEN
      RETURN NEW;
    END IF;

    v_order_table_id := NEW.table_id;
    v_table_hint := COALESCE(NULLIF(trim(NEW.entity_name), ''), NULLIF(trim(NEW.customer_name), ''));
  ELSIF TG_TABLE_NAME = 'kitchen_orders' THEN
    IF lower(COALESCE(NEW.status, '')) NOT IN ('completed', 'cancelled') OR OLD.status IS NOT DISTINCT FROM NEW.status THEN
      RETURN NEW;
    END IF;
    IF NEW.order_id IS NOT NULL THEN
      SELECT o.table_id
      INTO v_order_table_id
      FROM public.orders o
      WHERE o.id = NEW.order_id;
    END IF;
    v_table_hint := COALESCE(
      NULLIF(trim(NEW.table_number), ''),
      NULLIF(regexp_replace(trim(COALESCE(NEW.source, '')), '^(qsr|pos)-', '', 'i'), ''),
      NULLIF(trim(NEW.customer_name), '')
    );
  ELSE
    RETURN NEW;
  END IF;

  FOR v_table IN
    SELECT rt.id, rt.name, rt.restaurant_id
    FROM public.restaurant_tables rt
    WHERE rt.restaurant_id = NEW.restaurant_id
      AND lower(COALESCE(rt.status, 'available')) IN ('occupied', 'seated', 'served', 'billed')
      AND (
        (v_order_table_id IS NOT NULL AND rt.id = v_order_table_id)
        OR (
          v_table_hint IS NOT NULL
          AND lower(trim(v_table_hint)) IN (
            lower(trim(rt.name)),
            lower(public._format_table_label(rt.name)),
            lower(regexp_replace(trim(rt.name), '^table\s+', '', 'i'))
          )
        )
      )
  LOOP
    SELECT EXISTS (
      SELECT 1
      FROM public.orders o
      WHERE o.restaurant_id = v_table.restaurant_id
        AND (
          lower(COALESCE(o.status, '')) IN ('confirmed', 'preparing', 'ready', 'held', 'pending_approval')
          OR (
            lower(COALESCE(o.status, '')) = 'pending'
            AND (
              lower(COALESCE(o.payment_status, 'pending')) NOT IN ('paid', 'completed', 'refunded')
              OR NULLIF(trim(COALESCE(o.payment_method, '')), '') IS NULL
            )
          )
        )
        AND (
          o.table_id = v_table.id
          OR (
            o.table_id IS NULL
            AND (
              lower(trim(COALESCE(o.entity_name, ''))) IN (
                lower(trim(v_table.name)),
                lower(public._format_table_label(v_table.name))
              )
              OR lower(trim(COALESCE(o.customer_name, ''))) IN (
                lower(trim(v_table.name)),
                lower(public._format_table_label(v_table.name))
              )
            )
          )
        )
    ) OR EXISTS (
      SELECT 1
      FROM public.kitchen_orders ko
      LEFT JOIN public.orders lo ON lo.id = ko.order_id
      WHERE ko.restaurant_id = v_table.restaurant_id
        AND ko.status IN ('new', 'pending', 'preparing', 'cooking', 'ready', 'held')
        AND (
          ko.order_id IS NULL
          OR (
            lower(COALESCE(lo.status, '')) NOT IN ('completed', 'cancelled', 'nc')
            AND NOT (
              lower(COALESCE(lo.status, '')) = 'pending'
              AND lower(COALESCE(lo.payment_status, 'pending')) IN ('paid', 'completed', 'refunded')
              AND NULLIF(trim(COALESCE(lo.payment_method, '')), '') IS NOT NULL
            )
          )
        )
        AND (
          lower(trim(COALESCE(ko.table_number, ''))) IN (
            lower(trim(v_table.name)),
            lower(public._format_table_label(v_table.name)),
            lower(regexp_replace(trim(v_table.name), '^table\s+', '', 'i'))
          )
          OR lower(trim(COALESCE(ko.source, ''))) IN (
            lower('QSR-' || trim(v_table.name)),
            lower('QSR-' || public._format_table_label(v_table.name)),
            lower('pos-' || trim(v_table.name)),
            lower('pos-' || public._format_table_label(v_table.name)),
            lower(trim(v_table.name)),
            lower(public._format_table_label(v_table.name))
          )
        )
    ) INTO v_has_active;

    IF NOT v_has_active THEN
      UPDATE public.restaurant_tables
      SET status = 'available',
          updated_at = NOW()
      WHERE id = v_table.id;
    END IF;
  END LOOP;

  RETURN NEW;
EXCEPTION
  WHEN OTHERS THEN
    RAISE WARNING 'sync_table_status_on_order_close failed: %', SQLERRM;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_table_status_on_order_close ON public.orders;
CREATE TRIGGER trg_sync_table_status_on_order_close
  AFTER UPDATE OF status, payment_status, payment_method ON public.orders
  FOR EACH ROW
  WHEN (
    OLD.status IS DISTINCT FROM NEW.status
    OR OLD.payment_status IS DISTINCT FROM NEW.payment_status
    OR OLD.payment_method IS DISTINCT FROM NEW.payment_method
  )
  EXECUTE FUNCTION public.sync_table_status_on_order_close();

DROP TRIGGER IF EXISTS trg_sync_table_status_on_ko_close ON public.kitchen_orders;
CREATE TRIGGER trg_sync_table_status_on_ko_close
  AFTER UPDATE OF status ON public.kitchen_orders
  FOR EACH ROW
  WHEN (NEW.status IN ('completed', 'cancelled') AND OLD.status IS DISTINCT FROM NEW.status)
  EXECUTE FUNCTION public.sync_table_status_on_order_close();
