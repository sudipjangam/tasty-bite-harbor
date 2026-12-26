-- ============================================================================
-- Migration: Fix stale table occupancy ('occupied' without active orders),
--            close orphaned historical paid/completed order/KOT rows,
--            keep restaurant_tables.status in sync via trigger, and harden
--            shift_table destination occupancy validation.
-- ============================================================================

-- 1. One-time cleanup of historical stale data across all restaurants
DO $$
DECLARE
  v_cutoff TIMESTAMPTZ := NOW() - INTERVAL '12 hours';
BEGIN
  -- Suppress non-critical notification/webhook triggers during historical backfill if allowed
  IF current_setting('is_superuser', true) = 'on' THEN
    SET LOCAL session_replication_role = 'replica';
  END IF;

  -- 1a. Close historical unbumped kitchen_orders whose parent order is already completed/cancelled/nc
  --     or was already marked paid while stuck in 'pending'.
  UPDATE public.kitchen_orders ko
  SET status = CASE WHEN lower(o.status) = 'cancelled' THEN 'cancelled' ELSE 'completed' END,
      bumped_at = COALESCE(ko.bumped_at, o.updated_at, NOW()),
      updated_at = NOW()
  FROM public.orders o
  WHERE ko.order_id = o.id
    AND ko.created_at < v_cutoff
    AND ko.status IN ('new', 'pending', 'preparing', 'cooking', 'ready', 'held')
    AND (
      lower(COALESCE(o.status, '')) IN ('completed', 'cancelled', 'nc')
      OR (
        lower(COALESCE(o.status, '')) = 'pending'
        AND lower(COALESCE(o.payment_status, '')) IN ('paid', 'completed', 'refunded')
      )
    );

  -- 1b. Close historical orders stuck in status='pending' despite payment_status='paid'/'completed'
  UPDATE public.orders
  SET status = 'completed',
      updated_at = NOW()
  WHERE created_at < v_cutoff
    AND lower(COALESCE(status, '')) = 'pending'
    AND lower(COALESCE(payment_status, '')) IN ('paid', 'completed');

  -- 1c. Reset stale restaurant_tables stuck in 'occupied'/'seated'/'served'/'billed'
  --     when no genuinely active unpaid order or active uncompleted kitchen order exists.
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
            AND lower(COALESCE(o.payment_status, 'pending')) NOT IN ('paid', 'completed', 'refunded')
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
            lower('QSR-' || rt.name),
            lower('QSR-' || public._format_table_label(rt.name)),
            lower('pos-' || rt.name),
            lower('pos-' || public._format_table_label(rt.name)),
            lower(rt.name),
            lower(public._format_table_label(rt.name))
          )
        )
    );

  IF current_setting('is_superuser', true) = 'on' THEN
    SET LOCAL session_replication_role = 'origin';
  END IF;
END $$;

-- 2. Trigger helper to automatically release occupied table status when orders/KOTs close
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
BEGIN
  IF TG_TABLE_NAME = 'orders' THEN
    IF NEW.status NOT IN ('completed', 'cancelled', 'nc') OR OLD.status IS NOT DISTINCT FROM NEW.status THEN
      RETURN NEW;
    END IF;
    v_table_hint := COALESCE(NULLIF(trim(NEW.entity_name), ''), NULLIF(trim(NEW.customer_name), ''));
  ELSIF TG_TABLE_NAME = 'kitchen_orders' THEN
    IF NEW.status NOT IN ('completed', 'cancelled') OR OLD.status IS NOT DISTINCT FROM NEW.status THEN
      RETURN NEW;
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
        (TG_TABLE_NAME = 'orders' AND NEW.table_id IS NOT NULL AND rt.id = NEW.table_id)
        OR (
          (TG_TABLE_NAME <> 'orders' OR NEW.table_id IS NULL)
          AND v_table_hint IS NOT NULL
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
            AND lower(COALESCE(o.payment_status, 'pending')) NOT IN ('paid', 'completed', 'refunded')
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
            lower('QSR-' || v_table.name),
            lower('QSR-' || public._format_table_label(v_table.name)),
            lower('pos-' || v_table.name),
            lower('pos-' || public._format_table_label(v_table.name)),
            lower(v_table.name),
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
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW
  WHEN (NEW.status IN ('completed', 'cancelled', 'nc') AND OLD.status IS DISTINCT FROM NEW.status)
  EXECUTE FUNCTION public.sync_table_status_on_order_close();

DROP TRIGGER IF EXISTS trg_sync_table_status_on_ko_close ON public.kitchen_orders;
CREATE TRIGGER trg_sync_table_status_on_ko_close
  AFTER UPDATE OF status ON public.kitchen_orders
  FOR EACH ROW
  WHEN (NEW.status IN ('completed', 'cancelled') AND OLD.status IS DISTINCT FROM NEW.status)
  EXECUTE FUNCTION public.sync_table_status_on_order_close();

-- 3. Harden shift_table() so stale restaurant_tables.status='occupied' or already-paid/completed
--    historical records never block shifting onto a genuinely free destination table.
CREATE OR REPLACE FUNCTION public.shift_table(
  p_restaurant_id UUID,
  p_from_table_id UUID,
  p_to_table_id UUID,
  p_mode TEXT DEFAULT 'shift',
  p_vacated_status TEXT DEFAULT 'available',
  p_kitchen_order_id UUID DEFAULT NULL,
  p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user_id UUID := auth.uid();
  v_staff_name TEXT;
  v_mode TEXT := lower(trim(COALESCE(p_mode, 'shift')));
  v_vacated TEXT := CASE
    WHEN lower(trim(COALESCE(p_vacated_status, 'available'))) = 'dirty' THEN 'dirty'
    ELSE 'available'
  END;
  v_reason TEXT := NULLIF(trim(COALESCE(p_reason, '')), '');
  v_from RECORD;
  v_to RECORD;
  v_from_label TEXT;
  v_to_label TEXT;
  v_from_ko_ids UUID[] := '{}'::UUID[];
  v_from_order_ids UUID[] := '{}'::UUID[];
  v_to_ko_ids UUID[] := '{}'::UUID[];
  v_to_order_ids UUID[] := '{}'::UUID[];
  v_from_status_after TEXT;
  v_to_status_after TEXT;
  v_shift_note TEXT;
  v_sessions_count INTEGER := 0;
  v_reservations_count INTEGER := 0;
  v_primary_dest_order RECORD;
  v_primary_dest_ko RECORD;
  v_src_order RECORD;
  v_src_ko RECORD;
  v_merged_items TEXT[];
  v_merged_kitchen_items JSONB;
  v_merged_ko_items JSONB;
  v_merged_completion JSONB;
  v_merged_total NUMERIC := 0;
  v_merged_orig_subtotal NUMERIC := 0;
  v_merged_discount NUMERIC := 0;
  v_now TIMESTAMPTZ := NOW();
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  IF p_restaurant_id IS NULL OR NOT (
    public.is_platform_admin()
    OR p_restaurant_id = ANY(public.get_user_accessible_restaurants(v_user_id))
  ) THEN
    RAISE EXCEPTION 'Forbidden: no access to restaurant';
  END IF;

  IF p_from_table_id IS NULL OR p_to_table_id IS NULL OR p_from_table_id = p_to_table_id THEN
    RAISE EXCEPTION 'INVALID_TABLES: source and destination tables must be distinct';
  END IF;

  IF v_mode NOT IN ('shift', 'merge', 'swap') THEN
    RAISE EXCEPTION 'INVALID_MODE: %', v_mode;
  END IF;

  -- Deterministic lock ordering prevents deadlocks under concurrent opposite shifts
  PERFORM id
  FROM public.restaurant_tables
  WHERE restaurant_id = p_restaurant_id
    AND id IN (p_from_table_id, p_to_table_id)
  ORDER BY id
  FOR UPDATE;

  SELECT id, name, status, capacity
  INTO v_from
  FROM public.restaurant_tables
  WHERE id = p_from_table_id AND restaurant_id = p_restaurant_id;

  SELECT id, name, status, capacity
  INTO v_to
  FROM public.restaurant_tables
  WHERE id = p_to_table_id AND restaurant_id = p_restaurant_id;

  IF v_from.id IS NULL OR v_to.id IS NULL THEN
    RAISE EXCEPTION 'TABLE_NOT_FOUND';
  END IF;

  SELECT NULLIF(trim(concat_ws(' ', first_name, last_name)), '')
  INTO v_staff_name
  FROM public.profiles
  WHERE id = v_user_id;

  v_from_label := public._format_table_label(v_from.name);
  v_to_label := public._format_table_label(v_to.name);
  v_shift_note := '[' || CASE v_mode
    WHEN 'merge' THEN 'Merged from '
    WHEN 'swap' THEN 'Swapped with '
    ELSE 'Shifted from '
  END || v_from_label || COALESCE(' (' || v_reason || ')', '') || ']';

  -- Gather genuinely active unpaid orders and kitchen orders on source table
  SELECT COALESCE(array_agg(DISTINCT o.id), '{}'::UUID[])
  INTO v_from_order_ids
  FROM public.orders o
  WHERE o.restaurant_id = p_restaurant_id
    AND (
      o.status IN ('confirmed', 'preparing', 'ready', 'held', 'pending_approval')
      OR (
        o.status = 'pending'
        AND lower(COALESCE(o.payment_status, 'pending')) NOT IN ('paid', 'completed', 'refunded')
      )
    )
    AND (
      o.table_id = p_from_table_id
      OR (
        p_kitchen_order_id IS NOT NULL
        AND o.id IN (SELECT ko.order_id FROM public.kitchen_orders ko WHERE ko.id = p_kitchen_order_id AND ko.order_id IS NOT NULL)
      )
      OR (
        o.table_id IS NULL
        AND (
          lower(trim(COALESCE(o.entity_name, ''))) IN (lower(trim(v_from.name)), lower(trim(v_from_label)))
          OR lower(trim(COALESCE(o.customer_name, ''))) IN (lower(trim(v_from.name)), lower(trim(v_from_label)))
        )
      )
    );

  SELECT COALESCE(array_agg(DISTINCT ko.id), '{}'::UUID[])
  INTO v_from_ko_ids
  FROM public.kitchen_orders ko
  LEFT JOIN public.orders lo ON lo.id = ko.order_id
  WHERE ko.restaurant_id = p_restaurant_id
    AND ko.status IN ('new', 'pending', 'preparing', 'cooking', 'ready', 'held')
    AND (
      ko.id = p_kitchen_order_id
      OR (
        (
          ko.order_id IS NULL
          OR (
            lower(COALESCE(lo.status, '')) NOT IN ('completed', 'cancelled', 'nc')
            AND NOT (
              lower(COALESCE(lo.status, '')) = 'pending'
              AND lower(COALESCE(lo.payment_status, 'pending')) IN ('paid', 'completed', 'refunded')
            )
          )
        )
        AND (
          (ko.order_id IS NOT NULL AND ko.order_id = ANY(v_from_order_ids))
          OR lower(trim(COALESCE(ko.table_number, ''))) IN (
            lower(trim(v_from.name)),
            lower(trim(v_from_label)),
            lower(regexp_replace(trim(v_from.name), '^table\s+', '', 'i'))
          )
          OR lower(trim(COALESCE(ko.source, ''))) IN (
            lower('QSR-' || v_from.name),
            lower('QSR-' || v_from_label),
            lower('pos-' || v_from.name),
            lower('pos-' || v_from_label),
            lower(v_from.name),
            lower(v_from_label)
          )
        )
      )
    );

  SELECT COALESCE(array_agg(DISTINCT oid), '{}'::UUID[])
  INTO v_from_order_ids
  FROM (
    SELECT unnest(v_from_order_ids) AS oid
    UNION
    SELECT ko.order_id
    FROM public.kitchen_orders ko
    WHERE ko.id = ANY(v_from_ko_ids)
      AND ko.order_id IS NOT NULL
  ) s;

  -- Gather genuinely active unpaid orders and kitchen orders on destination table
  SELECT COALESCE(array_agg(DISTINCT o.id), '{}'::UUID[])
  INTO v_to_order_ids
  FROM public.orders o
  WHERE o.restaurant_id = p_restaurant_id
    AND (
      o.status IN ('confirmed', 'preparing', 'ready', 'held', 'pending_approval')
      OR (
        o.status = 'pending'
        AND lower(COALESCE(o.payment_status, 'pending')) NOT IN ('paid', 'completed', 'refunded')
      )
    )
    AND (
      o.table_id = p_to_table_id
      OR (
        o.table_id IS NULL
        AND (
          lower(trim(COALESCE(o.entity_name, ''))) IN (lower(trim(v_to.name)), lower(trim(v_to_label)))
          OR lower(trim(COALESCE(o.customer_name, ''))) IN (lower(trim(v_to.name)), lower(trim(v_to_label)))
        )
      )
    );

  SELECT COALESCE(array_agg(DISTINCT ko.id), '{}'::UUID[])
  INTO v_to_ko_ids
  FROM public.kitchen_orders ko
  LEFT JOIN public.orders lo ON lo.id = ko.order_id
  WHERE ko.restaurant_id = p_restaurant_id
    AND ko.status IN ('new', 'pending', 'preparing', 'cooking', 'ready', 'held')
    AND (
      ko.order_id IS NULL
      OR (
        lower(COALESCE(lo.status, '')) NOT IN ('completed', 'cancelled', 'nc')
        AND NOT (
          lower(COALESCE(lo.status, '')) = 'pending'
          AND lower(COALESCE(lo.payment_status, 'pending')) IN ('paid', 'completed', 'refunded')
        )
      )
    )
    AND (
      (ko.order_id IS NOT NULL AND ko.order_id = ANY(v_to_order_ids))
      OR lower(trim(COALESCE(ko.table_number, ''))) IN (
        lower(trim(v_to.name)),
        lower(trim(v_to_label)),
        lower(regexp_replace(trim(v_to.name), '^table\s+', '', 'i'))
      )
      OR lower(trim(COALESCE(ko.source, ''))) IN (
        lower('QSR-' || v_to.name),
        lower('QSR-' || v_to_label),
        lower('pos-' || v_to.name),
        lower('pos-' || v_to_label),
        lower(v_to.name),
        lower(v_to_label)
      )
    );

  SELECT COALESCE(array_agg(DISTINCT oid), '{}'::UUID[])
  INTO v_to_order_ids
  FROM (
    SELECT unnest(v_to_order_ids) AS oid
    UNION
    SELECT ko.order_id
    FROM public.kitchen_orders ko
    WHERE ko.id = ANY(v_to_ko_ids)
      AND ko.order_id IS NOT NULL
  ) s;

  IF v_mode = 'shift' THEN
    -- Block shift only if destination actually holds active orders or active kitchen tickets
    -- (ignores stale 'occupied' flag on restaurant_tables when no active orders exist).
    IF COALESCE(array_length(v_to_ko_ids, 1), 0) > 0
       OR COALESCE(array_length(v_to_order_ids, 1), 0) > 0 THEN
      RAISE EXCEPTION 'DESTINATION_TABLE_OCCUPIED';
    END IF;

    UPDATE public.orders
    SET table_id = p_to_table_id,
        entity_name = v_to.name,
        customer_name = CASE
          WHEN lower(trim(COALESCE(customer_name, ''))) IN (lower(trim(v_from.name)), lower(trim(v_from_label)))
            THEN v_to_label
          ELSE customer_name
        END,
        delivery_notes = CASE
          WHEN COALESCE(trim(delivery_notes), '') = '' THEN v_shift_note
          ELSE delivery_notes || E'\n' || v_shift_note
        END,
        updated_at = v_now
    WHERE id = ANY(v_from_order_ids);

    UPDATE public.kitchen_orders
    SET table_number = v_to.name,
        source = CASE
          WHEN lower(trim(COALESCE(source, ''))) = 'qr' THEN 'qr'
          ELSE 'QSR-' || v_to_label
        END,
        customer_name = CASE
          WHEN lower(trim(COALESCE(customer_name, ''))) IN (lower(trim(v_from.name)), lower(trim(v_from_label)))
            THEN v_to_label
          ELSE customer_name
        END,
        updated_at = v_now
    WHERE id = ANY(v_from_ko_ids);

    UPDATE public.customer_order_sessions
    SET entity_id = p_to_table_id, updated_at = v_now
    WHERE restaurant_id = p_restaurant_id
      AND entity_type = 'table'
      AND entity_id = p_from_table_id
      AND (expires_at IS NULL OR expires_at > v_now)
      AND COALESCE(payment_status, 'pending') <> 'completed';
    GET DIAGNOSTICS v_sessions_count = ROW_COUNT;

    UPDATE public.table_reservations
    SET table_id = p_to_table_id, updated_at = v_now
    WHERE restaurant_id = p_restaurant_id
      AND (
        table_id = p_from_table_id
        OR id IN (SELECT o.reservation_id FROM public.orders o WHERE o.id = ANY(v_from_order_ids) AND o.reservation_id IS NOT NULL)
      )
      AND lower(COALESCE(status, '')) = 'seated';
    GET DIAGNOSTICS v_reservations_count = ROW_COUNT;

    v_from_status_after := v_vacated;
    v_to_status_after := CASE
      WHEN lower(COALESCE(v_from.status, 'occupied')) IN ('occupied', 'seated', 'served', 'billed') THEN v_from.status
      ELSE 'occupied'
    END;

    UPDATE public.restaurant_tables
    SET status = v_from_status_after, updated_at = v_now
    WHERE id = p_from_table_id;

    UPDATE public.restaurant_tables
    SET status = v_to_status_after, updated_at = v_now
    WHERE id = p_to_table_id;

  ELSIF v_mode = 'merge' THEN
    IF COALESCE(array_length(v_to_ko_ids, 1), 0) = 0 AND COALESCE(array_length(v_to_order_ids, 1), 0) = 0 THEN
      UPDATE public.orders
      SET table_id = p_to_table_id,
          entity_name = v_to.name,
          customer_name = CASE
            WHEN lower(trim(COALESCE(customer_name, ''))) IN (lower(trim(v_from.name)), lower(trim(v_from_label)))
              THEN v_to_label
            ELSE customer_name
          END,
          delivery_notes = CASE
            WHEN COALESCE(trim(delivery_notes), '') = '' THEN v_shift_note
            ELSE delivery_notes || E'\n' || v_shift_note
          END,
          updated_at = v_now
      WHERE id = ANY(v_from_order_ids);

      UPDATE public.kitchen_orders
      SET table_number = v_to.name,
          source = CASE
            WHEN lower(trim(COALESCE(source, ''))) = 'qr' THEN 'qr'
            ELSE 'QSR-' || v_to_label
          END,
          customer_name = CASE
            WHEN lower(trim(COALESCE(customer_name, ''))) IN (lower(trim(v_from.name)), lower(trim(v_from_label)))
              THEN v_to_label
            ELSE customer_name
          END,
          updated_at = v_now
      WHERE id = ANY(v_from_ko_ids);
    ELSE
      IF COALESCE(array_length(v_to_order_ids, 1), 0) > 0 AND COALESCE(array_length(v_from_order_ids, 1), 0) > 0 THEN
        SELECT *
        INTO v_primary_dest_order
        FROM public.orders
        WHERE id = ANY(v_to_order_ids)
        ORDER BY created_at ASC
        LIMIT 1;

        v_merged_items := COALESCE(v_primary_dest_order.items, ARRAY[]::TEXT[]);
        v_merged_kitchen_items := COALESCE(v_primary_dest_order.kitchen_items, '[]'::JSONB);
        v_merged_total := COALESCE(v_primary_dest_order.total, 0);
        v_merged_orig_subtotal := COALESCE(v_primary_dest_order.original_subtotal, v_merged_total);
        v_merged_discount := COALESCE(v_primary_dest_order.discount_amount, 0);

        FOR v_src_order IN
          SELECT * FROM public.orders WHERE id = ANY(v_from_order_ids) ORDER BY created_at ASC
        LOOP
          v_merged_items := v_merged_items || COALESCE(v_src_order.items, ARRAY[]::TEXT[]);
          IF jsonb_typeof(v_src_order.kitchen_items) = 'array' THEN
            v_merged_kitchen_items := v_merged_kitchen_items || v_src_order.kitchen_items;
          END IF;
          v_merged_total := v_merged_total + COALESCE(v_src_order.total, 0);
          v_merged_orig_subtotal := v_merged_orig_subtotal + COALESCE(v_src_order.original_subtotal, COALESCE(v_src_order.total, 0));
          v_merged_discount := v_merged_discount + COALESCE(v_src_order.discount_amount, 0);
        END LOOP;

        UPDATE public.orders
        SET items = v_merged_items,
            kitchen_items = CASE WHEN jsonb_array_length(v_merged_kitchen_items) > 0 THEN v_merged_kitchen_items ELSE v_primary_dest_order.kitchen_items END,
            total = v_merged_total,
            original_subtotal = CASE WHEN v_primary_dest_order.original_subtotal IS NOT NULL THEN v_merged_orig_subtotal ELSE NULL END,
            discount_amount = CASE WHEN v_primary_dest_order.discount_amount IS NOT NULL THEN v_merged_discount ELSE NULL END,
            delivery_notes = CASE
              WHEN COALESCE(trim(delivery_notes), '') = '' THEN v_shift_note
              ELSE delivery_notes || E'\n' || v_shift_note
            END,
            updated_at = v_now
        WHERE id = v_primary_dest_order.id;

        UPDATE public.pos_transactions
        SET order_id = v_primary_dest_order.id
        WHERE order_id = ANY(v_from_order_ids)
          AND status = 'pending';

        UPDATE public.orders
        SET status = 'cancelled',
            cancellation_reason = 'Merged into ' || v_to_label,
            cancelled_at = v_now,
            cancelled_by = v_user_id,
            cancelled_by_name = COALESCE(v_staff_name, 'Staff'),
            updated_at = v_now
        WHERE id = ANY(v_from_order_ids);
      ELSIF COALESCE(array_length(v_from_order_ids, 1), 0) > 0 THEN
        UPDATE public.orders
        SET table_id = p_to_table_id,
            entity_name = v_to.name,
            customer_name = CASE
              WHEN lower(trim(COALESCE(customer_name, ''))) IN (lower(trim(v_from.name)), lower(trim(v_from_label)))
                THEN v_to_label
              ELSE customer_name
            END,
            delivery_notes = CASE
              WHEN COALESCE(trim(delivery_notes), '') = '' THEN v_shift_note
              ELSE delivery_notes || E'\n' || v_shift_note
            END,
            updated_at = v_now
        WHERE id = ANY(v_from_order_ids);
      END IF;

      IF COALESCE(array_length(v_to_ko_ids, 1), 0) > 0 AND COALESCE(array_length(v_from_ko_ids, 1), 0) > 0 THEN
        SELECT *
        INTO v_primary_dest_ko
        FROM public.kitchen_orders
        WHERE id = ANY(v_to_ko_ids)
        ORDER BY created_at ASC
        LIMIT 1;

        v_merged_ko_items := CASE WHEN jsonb_typeof(v_primary_dest_ko.items) = 'array' THEN v_primary_dest_ko.items ELSE '[]'::JSONB END;
        v_merged_completion := CASE WHEN jsonb_typeof(v_primary_dest_ko.item_completion_status) = 'array' THEN v_primary_dest_ko.item_completion_status ELSE '[]'::JSONB END;
        WHILE jsonb_array_length(v_merged_completion) < jsonb_array_length(v_merged_ko_items) LOOP
          v_merged_completion := v_merged_completion || 'false'::JSONB;
        END LOOP;

        FOR v_src_ko IN
          SELECT * FROM public.kitchen_orders WHERE id = ANY(v_from_ko_ids) ORDER BY created_at ASC
        LOOP
          IF jsonb_typeof(v_src_ko.items) = 'array' THEN
            v_merged_ko_items := v_merged_ko_items || v_src_ko.items;
            IF jsonb_typeof(v_src_ko.item_completion_status) = 'array' THEN
              v_merged_completion := v_merged_completion || v_src_ko.item_completion_status;
            END IF;
            WHILE jsonb_array_length(v_merged_completion) < jsonb_array_length(v_merged_ko_items) LOOP
              v_merged_completion := v_merged_completion || 'false'::JSONB;
            END LOOP;
          END IF;
        END LOOP;

        UPDATE public.kitchen_orders
        SET items = v_merged_ko_items,
            item_completion_status = v_merged_completion,
            updated_at = v_now
        WHERE id = v_primary_dest_ko.id;

        UPDATE public.kitchen_orders
        SET status = 'cancelled',
            bumped_at = v_now,
            updated_at = v_now
        WHERE id = ANY(v_from_ko_ids);
      ELSIF COALESCE(array_length(v_from_ko_ids, 1), 0) > 0 THEN
        UPDATE public.kitchen_orders
        SET table_number = v_to.name,
            source = CASE
              WHEN lower(trim(COALESCE(source, ''))) = 'qr' THEN 'qr'
              ELSE 'QSR-' || v_to_label
            END,
            customer_name = CASE
              WHEN lower(trim(COALESCE(customer_name, ''))) IN (lower(trim(v_from.name)), lower(trim(v_from_label)))
                THEN v_to_label
              ELSE customer_name
            END,
            updated_at = v_now
        WHERE id = ANY(v_from_ko_ids);
      END IF;
    END IF;

    UPDATE public.customer_order_sessions
    SET entity_id = p_to_table_id, updated_at = v_now
    WHERE restaurant_id = p_restaurant_id
      AND entity_type = 'table'
      AND entity_id = p_from_table_id
      AND (expires_at IS NULL OR expires_at > v_now)
      AND COALESCE(payment_status, 'pending') <> 'completed';
    GET DIAGNOSTICS v_sessions_count = ROW_COUNT;

    UPDATE public.table_reservations
    SET table_id = p_to_table_id, updated_at = v_now
    WHERE restaurant_id = p_restaurant_id
      AND (
        table_id = p_from_table_id
        OR id IN (SELECT o.reservation_id FROM public.orders o WHERE o.id = ANY(v_from_order_ids) AND o.reservation_id IS NOT NULL)
      )
      AND lower(COALESCE(status, '')) = 'seated';
    GET DIAGNOSTICS v_reservations_count = ROW_COUNT;

    v_from_status_after := v_vacated;
    v_to_status_after := CASE
      WHEN lower(COALESCE(v_to.status, 'occupied')) IN ('occupied', 'seated', 'served', 'billed') THEN v_to.status
      ELSE 'occupied'
    END;

    UPDATE public.restaurant_tables
    SET status = v_from_status_after, updated_at = v_now
    WHERE id = p_from_table_id;

    UPDATE public.restaurant_tables
    SET status = v_to_status_after, updated_at = v_now
    WHERE id = p_to_table_id;

  ELSIF v_mode = 'swap' THEN
    UPDATE public.orders
    SET table_id = p_to_table_id,
        entity_name = v_to.name,
        customer_name = CASE
          WHEN lower(trim(COALESCE(customer_name, ''))) IN (lower(trim(v_from.name)), lower(trim(v_from_label)))
            THEN v_to_label
          ELSE customer_name
        END,
        delivery_notes = CASE
          WHEN COALESCE(trim(delivery_notes), '') = '' THEN v_shift_note
          ELSE delivery_notes || E'\n' || v_shift_note
        END,
        updated_at = v_now
    WHERE id = ANY(v_from_order_ids);

    UPDATE public.orders
    SET table_id = p_from_table_id,
        entity_name = v_from.name,
        customer_name = CASE
          WHEN lower(trim(COALESCE(customer_name, ''))) IN (lower(trim(v_to.name)), lower(trim(v_to_label)))
            THEN v_from_label
          ELSE customer_name
        END,
        delivery_notes = CASE
          WHEN COALESCE(trim(delivery_notes), '') = '' THEN '[Swapped with ' || v_to_label || ']'
          ELSE delivery_notes || E'\n[Swapped with ' || v_to_label || ']'
        END,
        updated_at = v_now
    WHERE id = ANY(v_to_order_ids);

    UPDATE public.kitchen_orders
    SET table_number = v_to.name,
        source = CASE
          WHEN lower(trim(COALESCE(source, ''))) = 'qr' THEN 'qr'
          ELSE 'QSR-' || v_to_label
        END,
        customer_name = CASE
          WHEN lower(trim(COALESCE(customer_name, ''))) IN (lower(trim(v_from.name)), lower(trim(v_from_label)))
            THEN v_to_label
          ELSE customer_name
        END,
        updated_at = v_now
    WHERE id = ANY(v_from_ko_ids);

    UPDATE public.kitchen_orders
    SET table_number = v_from.name,
        source = CASE
          WHEN lower(trim(COALESCE(source, ''))) = 'qr' THEN 'qr'
          ELSE 'QSR-' || v_from_label
        END,
        customer_name = CASE
          WHEN lower(trim(COALESCE(customer_name, ''))) IN (lower(trim(v_to.name)), lower(trim(v_to_label)))
            THEN v_from_label
          ELSE customer_name
        END,
        updated_at = v_now
    WHERE id = ANY(v_to_ko_ids);

    UPDATE public.customer_order_sessions
    SET entity_id = CASE WHEN entity_id = p_from_table_id THEN p_to_table_id ELSE p_from_table_id END,
        updated_at = v_now
    WHERE restaurant_id = p_restaurant_id
      AND entity_type = 'table'
      AND entity_id IN (p_from_table_id, p_to_table_id)
      AND (expires_at IS NULL OR expires_at > v_now)
      AND COALESCE(payment_status, 'pending') <> 'completed';
    GET DIAGNOSTICS v_sessions_count = ROW_COUNT;

    UPDATE public.table_reservations
    SET table_id = CASE WHEN table_id = p_from_table_id THEN p_to_table_id ELSE p_from_table_id END,
        updated_at = v_now
    WHERE restaurant_id = p_restaurant_id
      AND table_id IN (p_from_table_id, p_to_table_id)
      AND lower(COALESCE(status, '')) = 'seated';
    GET DIAGNOSTICS v_reservations_count = ROW_COUNT;

    v_from_status_after := COALESCE(v_to.status, 'occupied');
    v_to_status_after := COALESCE(v_from.status, 'occupied');

    UPDATE public.restaurant_tables
    SET status = v_from_status_after, updated_at = v_now
    WHERE id = p_from_table_id;

    UPDATE public.restaurant_tables
    SET status = v_to_status_after, updated_at = v_now
    WHERE id = p_to_table_id;
  END IF;

  INSERT INTO public.table_shift_logs (
    restaurant_id,
    mode,
    from_table_id,
    from_table_name,
    to_table_id,
    to_table_name,
    vacated_status,
    order_ids,
    kitchen_order_ids,
    shifted_by,
    shifted_by_name,
    reason
  )
  VALUES (
    p_restaurant_id,
    v_mode,
    p_from_table_id,
    v_from.name,
    p_to_table_id,
    v_to.name,
    v_vacated,
    v_from_order_ids,
    v_from_ko_ids,
    v_user_id,
    COALESCE(v_staff_name, 'Staff'),
    v_reason
  );

  BEGIN
    INSERT INTO public.audit_logs (
      restaurant_id,
      user_id,
      action,
      table_name,
      record_id,
      old_values,
      new_values
    )
    VALUES (
      p_restaurant_id,
      v_user_id,
      upper('table_' || v_mode),
      'restaurant_tables',
      p_to_table_id,
      jsonb_build_object('table_id', p_from_table_id, 'table_name', v_from.name, 'status', v_from.status),
      jsonb_build_object('table_id', p_to_table_id, 'table_name', v_to.name, 'status', v_to_status_after, 'mode', v_mode, 'reason', v_reason)
    );
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  RETURN jsonb_build_object(
    'success', true,
    'mode', v_mode,
    'from_table_id', p_from_table_id,
    'from_table_name', v_from.name,
    'from_table_status', v_from_status_after,
    'to_table_id', p_to_table_id,
    'to_table_name', v_to.name,
    'to_table_status', v_to_status_after,
    'shifted_orders_count', COALESCE(array_length(v_from_order_ids, 1), 0),
    'shifted_kitchen_orders_count', COALESCE(array_length(v_from_ko_ids, 1), 0),
    'shifted_sessions_count', v_sessions_count,
    'shifted_reservations_count', v_reservations_count
  );
END;
$$;
