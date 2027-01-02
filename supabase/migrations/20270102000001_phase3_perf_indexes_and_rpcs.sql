-- ============================================================================
-- Migration: Phase 3 Performance Indexes, Guarded Unique Constraints & Aggregate RPCs
-- Date: 2027-01-02
-- Safety:
--   - All indexes use IF NOT EXISTS + to_regclass/column guards (idempotent).
--   - Unique indexes skip with NOTICE if duplicate rows exist (zero data deletion).
--   - All RPCs are SECURITY INVOKER so existing restaurant/franchise RLS applies.
--   - Read-only aggregation logic mirrors Dart helpers 1:1 (zero data drift).
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Missing Hot-Path & Cursor-Pagination Composite Indexes
-- ----------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regclass('public.whatsapp_campaign_sends') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_wa_campaign_sends_rest_created_desc ON public.whatsapp_campaign_sends(restaurant_id, created_at DESC)';
  END IF;

  IF to_regclass('public.audit_logs') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_audit_logs_rest_created_desc ON public.audit_logs(restaurant_id, created_at DESC)';
  END IF;

  IF to_regclass('public.inventory_transactions') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_inventory_tx_rest_created_desc ON public.inventory_transactions(restaurant_id, created_at DESC)';
  END IF;

  IF to_regclass('public.invoices') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_invoices_rest_created_desc ON public.invoices(restaurant_id, created_at DESC)';
  END IF;

  IF to_regclass('public.customers') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_customers_rest_created_id ON public.customers(restaurant_id, created_at DESC, id ASC)';
  END IF;

  IF to_regclass('public.orders') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_orders_rest_created_id ON public.orders(restaurant_id, created_at DESC, id ASC)';
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 2. Guarded Unique Indexes (never deletes existing rows; skips with NOTICE)
-- ----------------------------------------------------------------------------
DO $$
DECLARE
  v_dup_count BIGINT;
BEGIN
  IF to_regclass('public.room_amenity_inventory') IS NOT NULL THEN
    SELECT COUNT(*) INTO v_dup_count
    FROM (
      SELECT room_id, amenity_id
      FROM public.room_amenity_inventory
      GROUP BY room_id, amenity_id
      HAVING COUNT(*) > 1
    ) d;
    IF v_dup_count = 0 THEN
      EXECUTE 'CREATE UNIQUE INDEX IF NOT EXISTS uq_room_amenity_inventory_room_amenity ON public.room_amenity_inventory(room_id, amenity_id)';
    ELSE
      RAISE NOTICE 'Skipped uq_room_amenity_inventory_room_amenity: % duplicate pair(s) found', v_dup_count;
    END IF;
  END IF;

  IF to_regclass('public.room_food_orders') IS NOT NULL THEN
    SELECT COUNT(*) INTO v_dup_count
    FROM (
      SELECT order_id
      FROM public.room_food_orders
      WHERE order_id IS NOT NULL
      GROUP BY order_id
      HAVING COUNT(*) > 1
    ) d;
    IF v_dup_count = 0 THEN
      EXECUTE 'CREATE UNIQUE INDEX IF NOT EXISTS uq_room_food_orders_order_id ON public.room_food_orders(order_id) WHERE order_id IS NOT NULL';
    ELSE
      RAISE NOTICE 'Skipped uq_room_food_orders_order_id: % duplicate order_id(s) found', v_dup_count;
    END IF;
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 3. RLS-Enforced Aggregate RPCs (SECURITY INVOKER)
-- ----------------------------------------------------------------------------

-- 3a. Franchise today revenue per outlet (matches FranchiseScreen filter verbatim)
CREATE OR REPLACE FUNCTION public.get_franchise_today_revenue(
  p_restaurant_ids UUID[],
  p_start_utc TIMESTAMPTZ
)
RETURNS TABLE(restaurant_id UUID, today_revenue NUMERIC)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public
AS $$
  SELECT
    o.restaurant_id,
    COALESCE(SUM(o.total), 0)::NUMERIC AS today_revenue
  FROM public.orders o
  WHERE o.restaurant_id = ANY(p_restaurant_ids)
    AND o.created_at >= p_start_utc
    AND LOWER(COALESCE(o.status, '')) NOT IN ('cancelled', 'deleted')
  GROUP BY o.restaurant_id;
$$;

GRANT EXECUTE ON FUNCTION public.get_franchise_today_revenue(UUID[], TIMESTAMPTZ) TO authenticated;

-- 3b. Restaurant-wide QR code totals (replaces full qr_codes row scan in Settings)
CREATE OR REPLACE FUNCTION public.get_qr_code_totals(
  p_restaurant_id UUID
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public
AS $$
  SELECT jsonb_build_object(
    'active_qr_count', COALESCE(COUNT(*) FILTER (WHERE q.is_active IS TRUE), 0),
    'total_qr_scans', COALESCE(SUM(COALESCE(q.qr_scan_count, 0)), 0)
  )
  FROM public.qr_codes q
  WHERE q.restaurant_id = p_restaurant_id;
$$;

GRANT EXECUTE ON FUNCTION public.get_qr_code_totals(UUID) TO authenticated;

-- 3c. Dashboard prior-period settled sales (replaces downloading up to 5k prevOrders rows)
--     Mirrors DashboardAggregators.isCancelled / isNcOrder / isPayLater / isSettledOrder verbatim.
CREATE OR REPLACE FUNCTION public.get_dashboard_prev_sales(
  p_restaurant_id UUID,
  p_start_utc TIMESTAMPTZ,
  p_end_utc TIMESTAMPTZ
)
RETURNS NUMERIC
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public
AS $$
  SELECT COALESCE(SUM(o.total), 0)::NUMERIC
  FROM public.orders o
  WHERE o.restaurant_id = p_restaurant_id
    AND o.created_at >= p_start_utc
    AND o.created_at < p_end_utc
    -- Exclude cancelled
    AND LOWER(TRIM(COALESCE(o.status, ''))) <> 'cancelled'
    -- Exclude NC orders (matches _isNcToken + nc_reason non-empty)
    AND NULLIF(TRIM(COALESCE(o.nc_reason, '')), '') IS NULL
    AND LOWER(REPLACE(REPLACE(TRIM(COALESCE(o.order_type, '')), '_', ' '), '-', ' ')) NOT IN ('nc', 'non chargeable', 'comp')
    AND LOWER(REPLACE(REPLACE(TRIM(COALESCE(o.order_type, '')), '_', ' '), '-', ' ')) NOT LIKE '%non chargeable%'
    AND LOWER(REPLACE(REPLACE(TRIM(COALESCE(o.order_type, '')), '_', ' '), '-', ' ')) NOT LIKE '%complimentary%'
    AND LOWER(REPLACE(REPLACE(TRIM(COALESCE(o.payment_method, '')), '_', ' '), '-', ' ')) NOT IN ('nc', 'non chargeable', 'comp')
    AND LOWER(REPLACE(REPLACE(TRIM(COALESCE(o.payment_method, '')), '_', ' '), '-', ' ')) NOT LIKE '%non chargeable%'
    AND LOWER(REPLACE(REPLACE(TRIM(COALESCE(o.payment_method, '')), '_', ' '), '-', ' ')) NOT LIKE '%complimentary%'
    AND LOWER(REPLACE(REPLACE(TRIM(COALESCE(o.payment_status, '')), '_', ' '), '-', ' ')) NOT IN ('nc', 'non chargeable', 'comp')
    AND LOWER(REPLACE(REPLACE(TRIM(COALESCE(o.payment_status, '')), '_', ' '), '-', ' ')) NOT LIKE '%non chargeable%'
    AND LOWER(REPLACE(REPLACE(TRIM(COALESCE(o.payment_status, '')), '_', ' '), '-', ' ')) NOT LIKE '%complimentary%'
    -- Exclude pay_later / udhar when unpaid
    AND NOT (
      LOWER(TRIM(COALESCE(o.payment_status, ''))) NOT IN ('paid', 'completed')
      AND (
        LOWER(TRIM(COALESCE(o.payment_method, ''))) IN ('pay_later', 'pay later')
        OR LOWER(TRIM(COALESCE(o.payment_status, ''))) IN ('pay_later', 'udhar')
      )
    )
    -- Include only settled orders
    AND (
      LOWER(TRIM(COALESCE(o.payment_status, ''))) IN ('paid', 'completed')
      OR (
        LOWER(TRIM(COALESCE(o.payment_status, ''))) NOT IN ('unpaid', 'pending', 'refunded', 'failed', 'pay_later', 'udhar')
        AND LOWER(TRIM(COALESCE(o.status, ''))) IN ('completed', 'paid')
      )
    );
$$;

GRANT EXECUTE ON FUNCTION public.get_dashboard_prev_sales(UUID, TIMESTAMPTZ, TIMESTAMPTZ) TO authenticated;
