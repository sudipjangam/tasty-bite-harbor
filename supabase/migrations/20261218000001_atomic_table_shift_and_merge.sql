-- ============================================================================
-- Migration: Atomic Table Shift, Merge, and Swap + Shift Audit Logs
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.table_shift_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  restaurant_id UUID NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  mode TEXT NOT NULL DEFAULT 'shift' CHECK (mode IN ('shift', 'merge', 'swap')),
  from_table_id UUID REFERENCES public.restaurant_tables(id) ON DELETE SET NULL,
  from_table_name TEXT NOT NULL,
  to_table_id UUID REFERENCES public.restaurant_tables(id) ON DELETE SET NULL,
  to_table_name TEXT NOT NULL,
  vacated_status TEXT NOT NULL DEFAULT 'available' CHECK (vacated_status IN ('available', 'dirty')),
  order_ids UUID[] NOT NULL DEFAULT '{}'::UUID[],
  kitchen_order_ids UUID[] NOT NULL DEFAULT '{}'::UUID[],
  shifted_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  shifted_by_name TEXT,
  reason TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_table_shift_logs_restaurant_created
  ON public.table_shift_logs (restaurant_id, created_at DESC);

ALTER TABLE public.table_shift_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "table_shift_logs_select" ON public.table_shift_logs;
CREATE POLICY "table_shift_logs_select"
  ON public.table_shift_logs
  FOR SELECT
  TO authenticated
  USING (
    restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
    OR public.is_platform_admin()
  );

DROP POLICY IF EXISTS "table_shift_logs_insert" ON public.table_shift_logs;
CREATE POLICY "table_shift_logs_insert"
  ON public.table_shift_logs
  FOR INSERT
  TO authenticated
  WITH CHECK (
    restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
    OR public.is_platform_admin()
  );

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

  -- Gather active kitchen orders and orders on source table
  SELECT COALESCE(array_agg(DISTINCT o.id), '{}'::UUID[])
  INTO v_from_order_ids
  FROM public.orders o
  WHERE o.restaurant_id = p_restaurant_id
    AND o.status IN ('pending', 'confirmed', 'preparing', 'ready', 'held', 'pending_approval')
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
  WHERE ko.restaurant_id = p_restaurant_id
    AND ko.status IN ('new', 'pending', 'preparing', 'cooking', 'ready', 'held')
    AND (
      ko.id = p_kitchen_order_id
      OR (ko.order_id IS NOT NULL AND ko.order_id = ANY(v_from_order_ids))
      OR lower(trim(COALESCE(ko.table_number, ''))) IN (
        lower(trim(v_from.name)),
        lower(trim(v_from_label)),
        lower(regexp_replace(trim(v_from.name), '^table\s+', '', 'i'))
      )
      OR lower(trim(COALESCE(ko.source, ''))) IN (
        lower('QSR-' || v_from.name),
        lower('QSR-' || v_from_label),
        lower('pos-' || v_from.name),
        lower('pos-' || v_from_label)
      )
    );

  -- Also include any parent orders linked via matched source kitchen_orders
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

  -- Gather active orders and kitchen orders on destination table
  SELECT COALESCE(array_agg(DISTINCT o.id), '{}'::UUID[])
  INTO v_to_order_ids
  FROM public.orders o
  WHERE o.restaurant_id = p_restaurant_id
    AND o.status IN ('pending', 'confirmed', 'preparing', 'ready', 'held', 'pending_approval')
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
  WHERE ko.restaurant_id = p_restaurant_id
    AND ko.status IN ('new', 'pending', 'preparing', 'cooking', 'ready', 'held')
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
        lower('pos-' || v_to_label)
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
    IF COALESCE(array_length(v_to_ko_ids, 1), 0) > 0
       OR COALESCE(array_length(v_to_order_ids, 1), 0) > 0
       OR lower(COALESCE(v_to.status, 'available')) IN ('occupied', 'seated', 'served', 'billed') THEN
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
    SET entity_id = p_to_table_id,
        updated_at = v_now
    WHERE restaurant_id = p_restaurant_id
      AND entity_type = 'table'
      AND entity_id = p_from_table_id
      AND (expires_at IS NULL OR expires_at > v_now)
      AND COALESCE(payment_status, 'pending') <> 'completed';
    GET DIAGNOSTICS v_sessions_count = ROW_COUNT;

    UPDATE public.table_reservations
    SET table_id = p_to_table_id,
        updated_at = v_now
    WHERE restaurant_id = p_restaurant_id
      AND (
        id IN (SELECT reservation_id FROM public.orders WHERE id = ANY(v_from_order_ids) AND reservation_id IS NOT NULL)
        OR (table_id = p_from_table_id AND lower(COALESCE(status, '')) = 'seated')
      );
    GET DIAGNOSTICS v_reservations_count = ROW_COUNT;

    v_to_status_after := CASE
      WHEN lower(COALESCE(v_from.status, '')) IN ('occupied', 'seated', 'served', 'billed') THEN v_from.status
      ELSE 'occupied'
    END;
    v_from_status_after := v_vacated;

    UPDATE public.restaurant_tables
    SET status = v_from_status_after, updated_at = v_now
    WHERE id = p_from_table_id;

    UPDATE public.restaurant_tables
    SET status = v_to_status_after, updated_at = v_now
    WHERE id = p_to_table_id;

  ELSIF v_mode = 'merge' THEN
    -- If destination has no active order/KOT, perform direct shift
    IF COALESCE(array_length(v_to_order_ids, 1), 0) = 0
       AND COALESCE(array_length(v_to_ko_ids, 1), 0) = 0 THEN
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
      -- Destination already has an active order/KOT: combine items & totals into primary destination order/KOT
      IF COALESCE(array_length(v_to_order_ids, 1), 0) > 0 AND COALESCE(array_length(v_from_order_ids, 1), 0) > 0 THEN
        SELECT * INTO v_primary_dest_order
        FROM public.orders
        WHERE id = ANY(v_to_order_ids)
        ORDER BY created_at ASC
        LIMIT 1;

        v_merged_items := COALESCE(v_primary_dest_order.items, '{}'::TEXT[]);
        v_merged_kitchen_items := CASE
          WHEN jsonb_typeof(v_primary_dest_order.kitchen_items) = 'array' THEN v_primary_dest_order.kitchen_items
          ELSE '[]'::JSONB
        END;
        v_merged_total := COALESCE(v_primary_dest_order.total, 0);
        v_merged_orig_subtotal := COALESCE(v_primary_dest_order.original_subtotal, 0);
        v_merged_discount := COALESCE(v_primary_dest_order.discount_amount, 0);

        FOR v_src_order IN
          SELECT * FROM public.orders WHERE id = ANY(v_from_order_ids) ORDER BY created_at ASC
        LOOP
          v_merged_items := v_merged_items || COALESCE(v_src_order.items, '{}'::TEXT[]);
          IF jsonb_typeof(v_src_order.kitchen_items) = 'array' THEN
            v_merged_kitchen_items := v_merged_kitchen_items || v_src_order.kitchen_items;
          END IF;
          v_merged_total := v_merged_total + COALESCE(v_src_order.total, 0);
          v_merged_orig_subtotal := v_merged_orig_subtotal + COALESCE(v_src_order.original_subtotal, 0);
          v_merged_discount := v_merged_discount + COALESCE(v_src_order.discount_amount, 0);
        END LOOP;

        UPDATE public.orders
        SET items = v_merged_items,
            kitchen_items = v_merged_kitchen_items,
            total = v_merged_total,
            original_subtotal = CASE WHEN v_merged_orig_subtotal > 0 THEN v_merged_orig_subtotal ELSE original_subtotal END,
            discount_amount = CASE WHEN v_merged_discount > 0 THEN v_merged_discount ELSE discount_amount END,
            delivery_notes = CASE
              WHEN COALESCE(trim(delivery_notes), '') = '' THEN v_shift_note
              ELSE delivery_notes || E'\n' || v_shift_note
            END,
            updated_at = v_now
        WHERE id = v_primary_dest_order.id;

        UPDATE public.pos_transactions
        SET order_id = v_primary_dest_order.id,
            updated_at = v_now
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
            updated_at = v_now
        WHERE id = ANY(v_from_order_ids);
      END IF;

      IF COALESCE(array_length(v_to_ko_ids, 1), 0) > 0 AND COALESCE(array_length(v_from_ko_ids, 1), 0) > 0 THEN
        SELECT * INTO v_primary_dest_ko
        FROM public.kitchen_orders
        WHERE id = ANY(v_to_ko_ids)
        ORDER BY created_at ASC
        LIMIT 1;

        v_merged_ko_items := CASE
          WHEN jsonb_typeof(v_primary_dest_ko.items) = 'array' THEN v_primary_dest_ko.items
          ELSE '[]'::JSONB
        END;
        v_merged_completion := CASE
          WHEN jsonb_typeof(v_primary_dest_ko.item_completion_status) = 'array' THEN v_primary_dest_ko.item_completion_status
          ELSE '[]'::JSONB
        END;

        WHILE jsonb_array_length(v_merged_completion) < jsonb_array_length(v_merged_ko_items) LOOP
          v_merged_completion := v_merged_completion || 'false'::JSONB;
        END LOOP;

        FOR v_src_ko IN
          SELECT * FROM public.kitchen_orders WHERE id = ANY(v_from_ko_ids) ORDER BY created_at ASC
        LOOP
          IF jsonb_typeof(v_src_ko.items) = 'array' THEN
            DECLARE
              v_src_comp JSONB := CASE
                WHEN jsonb_typeof(v_src_ko.item_completion_status) = 'array' THEN v_src_ko.item_completion_status
                ELSE '[]'::JSONB
              END;
            BEGIN
              WHILE jsonb_array_length(v_src_comp) < jsonb_array_length(v_src_ko.items) LOOP
                v_src_comp := v_src_comp || 'false'::JSONB;
              END LOOP;
              v_merged_ko_items := v_merged_ko_items || v_src_ko.items;
              v_merged_completion := v_merged_completion || v_src_comp;
            END;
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
            updated_at = v_now
        WHERE id = ANY(v_from_ko_ids);
      END IF;
    END IF;

    UPDATE public.customer_order_sessions
    SET entity_id = p_to_table_id,
        updated_at = v_now
    WHERE restaurant_id = p_restaurant_id
      AND entity_type = 'table'
      AND entity_id = p_from_table_id
      AND (expires_at IS NULL OR expires_at > v_now)
      AND COALESCE(payment_status, 'pending') <> 'completed';
    GET DIAGNOSTICS v_sessions_count = ROW_COUNT;

    UPDATE public.table_reservations
    SET table_id = p_to_table_id,
        updated_at = v_now
    WHERE restaurant_id = p_restaurant_id
      AND (
        id IN (SELECT reservation_id FROM public.orders WHERE id = ANY(v_from_order_ids) AND reservation_id IS NOT NULL)
        OR (table_id = p_from_table_id AND lower(COALESCE(status, '')) = 'seated')
      );
    GET DIAGNOSTICS v_reservations_count = ROW_COUNT;

    v_from_status_after := v_vacated;
    v_to_status_after := CASE
      WHEN lower(COALESCE(v_to.status, '')) IN ('occupied', 'seated', 'served', 'billed') THEN v_to.status
      ELSE 'occupied'
    END;

    UPDATE public.restaurant_tables
    SET status = v_from_status_after, updated_at = v_now
    WHERE id = p_from_table_id;

    UPDATE public.restaurant_tables
    SET status = v_to_status_after, updated_at = v_now
    WHERE id = p_to_table_id;

  ELSIF v_mode = 'swap' THEN
    -- Move source -> dest and dest -> source cleanly in one transaction
    UPDATE public.orders
    SET table_id = CASE WHEN id = ANY(v_from_order_ids) THEN p_to_table_id ELSE p_from_table_id END,
        entity_name = CASE WHEN id = ANY(v_from_order_ids) THEN v_to.name ELSE v_from.name END,
        customer_name = CASE
          WHEN id = ANY(v_from_order_ids) AND lower(trim(COALESCE(customer_name, ''))) IN (lower(trim(v_from.name)), lower(trim(v_from_label))) THEN v_to_label
          WHEN id = ANY(v_to_order_ids) AND lower(trim(COALESCE(customer_name, ''))) IN (lower(trim(v_to.name)), lower(trim(v_to_label))) THEN v_from_label
          ELSE customer_name
        END,
        updated_at = v_now
    WHERE id = ANY(v_from_order_ids || v_to_order_ids);

    UPDATE public.kitchen_orders
    SET table_number = CASE WHEN id = ANY(v_from_ko_ids) THEN v_to.name ELSE v_from.name END,
        source = CASE
          WHEN lower(trim(COALESCE(source, ''))) = 'qr' THEN 'qr'
          WHEN id = ANY(v_from_ko_ids) THEN 'QSR-' || v_to_label
          ELSE 'QSR-' || v_from_label
        END,
        customer_name = CASE
          WHEN id = ANY(v_from_ko_ids) AND lower(trim(COALESCE(customer_name, ''))) IN (lower(trim(v_from.name)), lower(trim(v_from_label))) THEN v_to_label
          WHEN id = ANY(v_to_ko_ids) AND lower(trim(COALESCE(customer_name, ''))) IN (lower(trim(v_to.name)), lower(trim(v_to_label))) THEN v_from_label
          ELSE customer_name
        END,
        updated_at = v_now
    WHERE id = ANY(v_from_ko_ids || v_to_ko_ids);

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

  -- Best-effort audit_logs entry compatible with partitioned schema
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

REVOKE ALL ON FUNCTION public.shift_table(UUID, UUID, UUID, TEXT, TEXT, UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.shift_table(UUID, UUID, UUID, TEXT, TEXT, UUID, TEXT) TO authenticated, service_role;
GRANT SELECT, INSERT ON public.table_shift_logs TO authenticated, service_role;
