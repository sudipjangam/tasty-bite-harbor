-- ============================================================================
-- Migration: Optimize RLS InitPlan caching + Complete Hot-Path & Report Indexes
-- Date: 2026-12-22 (expanded 2026-12-25 for peak holiday load)
-- Purpose:
--   1. Wrap auth.uid(), auth.jwt(), get_user_accessible_restaurants(), and
--      is_platform_admin() in scalar subqueries (SELECT ...) so Postgres evaluates
--      them once per statement (InitPlan) instead of per row during REST queries
--      and Supabase Realtime WAL authorization checks.
--   2. Add safe, column-guarded composite and partial indexes across all hot
--      operational tables (orders, kitchen_orders, pos_transactions,
--      restaurant_tables, room_food_orders, customer_order_sessions,
--      owner_notifications) and report/back-office tables (daily_revenue_stats,
--      room_billings, reservations, table_reservations, waitlist, rooms,
--      menu_items, categories, expenses, inventory_items, staff,
--      staff_time_clock, payments, promotion_campaigns, loyalty_*), plus RLS
--      helper lookup tables (organization_members, restaurants, profiles).
--   3. Preserves exact franchise-aware access semantics and REPLICA IDENTITY FULL
--      on kitchen_orders.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Optimize is_platform_admin() with scalar InitPlan-friendly auth calls
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.is_platform_admin()
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF ((SELECT auth.jwt()) ->> 'role') = 'service_role' THEN
    RETURN TRUE;
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM public.profiles
    WHERE id = (SELECT auth.uid())
      AND role = 'admin'::user_role
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.is_platform_admin() TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. Covering Indexes for RLS lookups, hot-path POS/KDS, and report queries
--    Column-existence guards ensure zero failures across schema drift.
-- ----------------------------------------------------------------------------
DO $$
DECLARE
  has_col BOOLEAN;
BEGIN
  -- === RLS helper lookup indexes ===
  IF to_regclass('public.organization_members') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_org_members_user_org ON public.organization_members(user_id, organization_id)';
  END IF;

  IF to_regclass('public.restaurants') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_restaurants_org_id ON public.restaurants(organization_id)';
  END IF;

  IF to_regclass('public.profiles') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_profiles_restaurant_id ON public.profiles(restaurant_id)';
  END IF;

  -- === orders hot-path & analytics indexes ===
  IF to_regclass('public.orders') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_orders_restaurant_created_desc ON public.orders(restaurant_id, created_at DESC)';
    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'orders' AND column_name = 'source'
    ) INTO has_col;
    IF has_col THEN
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_orders_restaurant_source_created_desc ON public.orders(restaurant_id, source, created_at DESC)';
    END IF;

    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_orders_restaurant_status_created_desc ON public.orders(restaurant_id, status, created_at DESC)';

    EXECUTE $idx$
      CREATE INDEX IF NOT EXISTS idx_orders_restaurant_active_status
      ON public.orders(restaurant_id, status, created_at DESC)
      WHERE status IN ('pending', 'confirmed', 'preparing', 'ready', 'held', 'pending_approval')
    $idx$;

    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'orders' AND column_name = 'order_type'
    ) INTO has_col;
    IF has_col THEN
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_orders_restaurant_order_type_created_desc ON public.orders(restaurant_id, order_type, created_at DESC)';
    END IF;

    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'orders' AND column_name = 'table_id'
    ) INTO has_col;
    IF has_col THEN
      EXECUTE $idx$
        CREATE INDEX IF NOT EXISTS idx_orders_restaurant_table_id
        ON public.orders(restaurant_id, table_id)
        WHERE table_id IS NOT NULL
      $idx$;
    END IF;
  END IF;

  -- === kitchen_orders hot-path indexes ===
  IF to_regclass('public.kitchen_orders') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_kitchen_orders_restaurant_created_desc ON public.kitchen_orders(restaurant_id, created_at DESC)';
    EXECUTE $idx$
      CREATE INDEX IF NOT EXISTS idx_kitchen_orders_restaurant_active_status
      ON public.kitchen_orders(restaurant_id, status, created_at DESC)
      WHERE status IN ('new', 'pending', 'preparing', 'cooking', 'ready', 'held')
    $idx$;

    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'kitchen_orders' AND column_name = 'bumped_at'
    ) INTO has_col;
    IF has_col THEN
      EXECUTE $idx$
        CREATE INDEX IF NOT EXISTS idx_kitchen_orders_restaurant_unbumped
        ON public.kitchen_orders(restaurant_id, status, created_at DESC)
        WHERE bumped_at IS NULL
      $idx$;
    END IF;
    EXECUTE $idx$
      CREATE INDEX IF NOT EXISTS idx_kitchen_orders_order_id_not_null
      ON public.kitchen_orders(order_id)
      WHERE order_id IS NOT NULL
    $idx$;

    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'kitchen_orders' AND column_name = 'table_number'
    ) INTO has_col;
    IF has_col THEN
      EXECUTE $idx$
        CREATE INDEX IF NOT EXISTS idx_kitchen_orders_restaurant_table_number
        ON public.kitchen_orders(restaurant_id, table_number)
        WHERE table_number IS NOT NULL
      $idx$;
    END IF;
  END IF;

  -- === pos_transactions, restaurant_tables, room_food_orders ===
  IF to_regclass('public.pos_transactions') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_pos_tx_restaurant_created_desc ON public.pos_transactions(restaurant_id, created_at DESC)';
  END IF;

  IF to_regclass('public.restaurant_tables') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_restaurant_tables_restaurant_status ON public.restaurant_tables(restaurant_id, status)';
  END IF;

  IF to_regclass('public.room_food_orders') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_room_food_orders_restaurant_created_desc ON public.room_food_orders(restaurant_id, created_at DESC)';
    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'room_food_orders' AND column_name = 'status'
    ) INTO has_col;
    IF has_col THEN
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_room_food_orders_restaurant_status_created_desc ON public.room_food_orders(restaurant_id, status, created_at DESC)';
    END IF;
  END IF;

  -- === QR sessions & owner notifications ===
  IF to_regclass('public.customer_order_sessions') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_customer_order_sessions_restaurant_created_desc ON public.customer_order_sessions(restaurant_id, created_at DESC)';
  END IF;

  IF to_regclass('public.owner_notifications') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_owner_notifications_restaurant_created_desc ON public.owner_notifications(restaurant_id, created_at DESC)';
  END IF;

  -- === Dashboard / Reports / Finance ===
  IF to_regclass('public.daily_revenue_stats') IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'daily_revenue_stats' AND column_name = 'date'
    ) INTO has_col;
    IF has_col THEN
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_daily_revenue_stats_restaurant_date_desc ON public.daily_revenue_stats(restaurant_id, date DESC)';
    END IF;
  END IF;

  IF to_regclass('public.room_billings') IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'room_billings' AND column_name = 'checkout_date'
    ) INTO has_col;
    IF has_col THEN
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_room_billings_restaurant_status_checkout ON public.room_billings(restaurant_id, payment_status, checkout_date DESC)';
    END IF;
  END IF;

  IF to_regclass('public.payments') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_payments_restaurant_created_desc ON public.payments(restaurant_id, created_at DESC)';
  END IF;

  IF to_regclass('public.expenses') IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'expenses' AND column_name = 'expense_date'
    ) INTO has_col;
    IF has_col THEN
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_expenses_restaurant_expense_date_desc ON public.expenses(restaurant_id, expense_date DESC)';
    END IF;

    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'expenses' AND column_name = 'date'
    ) INTO has_col;
    IF has_col THEN
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_expenses_restaurant_date_desc ON public.expenses(restaurant_id, date DESC)';
    END IF;

    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_expenses_restaurant_created_desc ON public.expenses(restaurant_id, created_at DESC)';
  END IF;

  -- === Menu, Inventory, Rooms, Reservations, Waitlist ===
  IF to_regclass('public.menu_items') IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'menu_items' AND column_name = 'is_available'
    ) INTO has_col;
    IF has_col THEN
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_menu_items_restaurant_available ON public.menu_items(restaurant_id, is_available)';
    ELSE
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_menu_items_restaurant_id ON public.menu_items(restaurant_id)';
    END IF;
  END IF;

  IF to_regclass('public.categories') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_categories_restaurant_id ON public.categories(restaurant_id)';
  END IF;

  IF to_regclass('public.inventory_items') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_inventory_items_restaurant_id ON public.inventory_items(restaurant_id)';
  END IF;

  IF to_regclass('public.rooms') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_rooms_restaurant_status ON public.rooms(restaurant_id, status)';
  END IF;

  IF to_regclass('public.reservations') IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'reservations' AND column_name = 'start_time'
    ) INTO has_col;
    IF has_col THEN
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_reservations_restaurant_start_time_desc ON public.reservations(restaurant_id, start_time DESC)';
    END IF;
  END IF;

  IF to_regclass('public.table_reservations') IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'table_reservations' AND column_name = 'reservation_date'
    ) INTO has_col;
    IF has_col THEN
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_table_reservations_restaurant_date_desc ON public.table_reservations(restaurant_id, reservation_date DESC)';
    ELSE
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_table_reservations_restaurant_created_desc ON public.table_reservations(restaurant_id, created_at DESC)';
    END IF;
  END IF;

  IF to_regclass('public.waitlist') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_waitlist_restaurant_created_desc ON public.waitlist(restaurant_id, created_at DESC)';
  END IF;

  -- === Staff, Promotions, Loyalty ===
  IF to_regclass('public.staff') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_staff_restaurant_id ON public.staff(restaurant_id)';
  END IF;

  IF to_regclass('public.staff_time_clock') IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'staff_time_clock' AND column_name = 'clock_in'
    ) INTO has_col;
    IF has_col THEN
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_staff_time_clock_restaurant_clock_in_desc ON public.staff_time_clock(restaurant_id, clock_in DESC)';
    ELSE
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_staff_time_clock_restaurant_created_desc ON public.staff_time_clock(restaurant_id, created_at DESC)';
    END IF;
  END IF;

  IF to_regclass('public.promotion_campaigns') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_promotion_campaigns_restaurant_id ON public.promotion_campaigns(restaurant_id)';
  END IF;

  IF to_regclass('public.loyalty_transactions') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_loyalty_transactions_restaurant_created_desc ON public.loyalty_transactions(restaurant_id, created_at DESC)';
  END IF;

  IF to_regclass('public.loyalty_enrollments') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_loyalty_enrollments_restaurant_id ON public.loyalty_enrollments(restaurant_id)';
  END IF;

  IF to_regclass('public.bill_cancellation_logs') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_bill_cancellation_logs_restaurant_created_desc ON public.bill_cancellation_logs(restaurant_id, created_at DESC)';
  END IF;

  IF to_regclass('public.cash_drawer_reconciliations') IS NOT NULL THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_cash_drawer_reconciliations_restaurant_created_desc ON public.cash_drawer_reconciliations(restaurant_id, created_at DESC)';
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 3. Drop strictly redundant duplicate permissive policies on orders and
--    kitchen_orders, then rewrite verified franchise-aware RLS policies using
--    InitPlan caching (evaluated ONCE per query/realtime batch, not per row).
--    Preserves both anon QR order SELECT policies.
-- ----------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regclass('public.kitchen_orders') IS NOT NULL THEN
    DROP POLICY IF EXISTS "pos_delete_kitchen_orders" ON public.kitchen_orders;
    DROP POLICY IF EXISTS "pos_insert_kitchen_orders" ON public.kitchen_orders;
    DROP POLICY IF EXISTS "pos_select_kitchen_orders" ON public.kitchen_orders;
    DROP POLICY IF EXISTS "pos_update_kitchen_orders" ON public.kitchen_orders;
    DROP POLICY IF EXISTS "kitchen_orders_insert" ON public.kitchen_orders;
    DROP POLICY IF EXISTS "kitchen_orders_select" ON public.kitchen_orders;
    DROP POLICY IF EXISTS "kitchen_orders_update" ON public.kitchen_orders;
  END IF;

  IF to_regclass('public.orders') IS NOT NULL THEN
    DROP POLICY IF EXISTS "orders_delete" ON public.orders;
    DROP POLICY IF EXISTS "orders_insert" ON public.orders;
    DROP POLICY IF EXISTS "orders_select" ON public.orders;
    DROP POLICY IF EXISTS "orders_update" ON public.orders;
    DROP POLICY IF EXISTS "pos_delete_orders" ON public.orders;
    DROP POLICY IF EXISTS "pos_insert_orders" ON public.orders;
    DROP POLICY IF EXISTS "pos_select_orders" ON public.orders;
    DROP POLICY IF EXISTS "pos_update_orders" ON public.orders;
  END IF;
END $$;

DO $$
BEGIN
  IF to_regclass('public.profiles') IS NOT NULL THEN
    DROP POLICY IF EXISTS "profiles_select" ON public.profiles;
    DROP POLICY IF EXISTS "profiles_update" ON public.profiles;
    DROP POLICY IF EXISTS "profiles_insert" ON public.profiles;
    DROP POLICY IF EXISTS "profiles_delete" ON public.profiles;

    CREATE POLICY "profiles_select" ON public.profiles FOR SELECT TO authenticated
    USING (
      id = (SELECT auth.uid())
      OR restaurant_id = ANY(COALESCE((SELECT public.get_user_accessible_restaurants((SELECT auth.uid()))), ARRAY[]::uuid[]))
      OR (SELECT public.is_platform_admin())
    );

    CREATE POLICY "profiles_update" ON public.profiles FOR UPDATE TO authenticated
    USING (id = (SELECT auth.uid()))
    WITH CHECK (id = (SELECT auth.uid()));

    CREATE POLICY "profiles_insert" ON public.profiles FOR INSERT TO authenticated
    WITH CHECK (
      id = (SELECT auth.uid())
      OR (
        restaurant_id = ANY(COALESCE((SELECT public.get_user_accessible_restaurants((SELECT auth.uid()))), ARRAY[]::uuid[]))
        AND (SELECT public.user_is_admin_or_owner((SELECT auth.uid())))
      )
      OR (SELECT public.is_platform_admin())
    );

    CREATE POLICY "profiles_delete" ON public.profiles FOR DELETE TO authenticated
    USING (
      (
        restaurant_id = ANY(COALESCE((SELECT public.get_user_accessible_restaurants((SELECT auth.uid()))), ARRAY[]::uuid[]))
        AND (SELECT public.user_is_admin_or_owner((SELECT auth.uid())))
      )
      OR (SELECT public.is_platform_admin())
    );
  END IF;
END $$;

DO $$
DECLARE
  t TEXT;
  p_tables TEXT[] := ARRAY[
    'orders',
    'kitchen_orders',
    'menu_items',
    'expenses',
    'daily_revenue_stats',
    'revenue_metrics',
    'inventory_alerts',
    'room_billings',
    'room_food_orders',
    'check_ins',
    'table_reservations',
    'waitlist',
    'staff_shifts',
    'payments',
    'owner_notifications',
    'customer_order_sessions'
  ];
BEGIN
  FOREACH t IN ARRAY p_tables LOOP
    IF to_regclass(format('public.%I', t)) IS NULL THEN
      CONTINUE;
    END IF;

    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', 'Franchise-aware ' || t || ' access', t);
    EXECUTE format(
      $pol$
        CREATE POLICY %I ON public.%I FOR ALL TO authenticated
        USING (
          restaurant_id = ANY(COALESCE((SELECT public.get_user_accessible_restaurants((SELECT auth.uid()))), ARRAY[]::uuid[]))
          OR (SELECT public.is_platform_admin())
        )
        WITH CHECK (
          restaurant_id = ANY(COALESCE((SELECT public.get_user_accessible_restaurants((SELECT auth.uid()))), ARRAY[]::uuid[]))
          OR (SELECT public.is_platform_admin())
        )
      $pol$,
      'Franchise-aware ' || t || ' access',
      t
    );
  END LOOP;

  IF to_regclass('public.restaurant_tables') IS NOT NULL THEN
    DROP POLICY IF EXISTS "Franchise-aware restaurant_tables update" ON public.restaurant_tables;
    CREATE POLICY "Franchise-aware restaurant_tables update"
      ON public.restaurant_tables
      FOR UPDATE
      TO authenticated
      USING (
        restaurant_id = ANY(COALESCE((SELECT public.get_user_accessible_restaurants((SELECT auth.uid()))), ARRAY[]::uuid[]))
        OR (SELECT public.is_platform_admin())
      )
      WITH CHECK (
        restaurant_id = ANY(COALESCE((SELECT public.get_user_accessible_restaurants((SELECT auth.uid()))), ARRAY[]::uuid[]))
        OR (SELECT public.is_platform_admin())
      );
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 4. Refresh planner statistics on all indexed tables
-- ----------------------------------------------------------------------------
DO $$
DECLARE
  t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'orders',
    'kitchen_orders',
    'pos_transactions',
    'restaurant_tables',
    'room_food_orders',
    'customer_order_sessions',
    'owner_notifications',
    'daily_revenue_stats',
    'room_billings',
    'payments',
    'expenses',
    'menu_items',
    'categories',
    'inventory_items',
    'rooms',
    'reservations',
    'table_reservations',
    'waitlist',
    'staff',
    'staff_time_clock',
    'promotion_campaigns',
    'loyalty_transactions',
    'loyalty_enrollments',
    'organization_members',
    'restaurants',
    'profiles'
  ] LOOP
    IF to_regclass(format('public.%I', t)) IS NOT NULL THEN
      EXECUTE format('ANALYZE public.%I', t);
    END IF;
  END LOOP;
END $$;
