-- ============================================================================
-- Migration: Prune supabase_realtime publication (91 -> ~29 live tables),
--            clean duplicate profiles RLS policies, and add InitPlan caching
--            to restaurant_tables select/insert/delete policies.
-- Date: 2026-12-25
-- ============================================================================

-- 1. Keep only actively subscribed operational/live tables in supabase_realtime
DO $$
DECLARE
  r RECORD;
  keep_tables TEXT[] := ARRAY[
    'orders',
    'kitchen_orders',
    'pos_transactions',
    'restaurant_tables',
    'room_food_orders',
    'table_reservations',
    'reservations',
    'waitlist',
    'menu_items',
    'menu_item_variants',
    'categories',
    'owner_notifications',
    'staff_notifications',
    'customer_order_sessions',
    'staff_device_sessions',
    'aggregator_orders',
    'aggregator_stores',
    'payment_transactions',
    'approval_requests',
    'restaurant_subscriptions',
    'rooms',
    'room_cleaning_schedules',
    'room_maintenance_requests',
    'staff',
    'staff_time_clock',
    'suppliers',
    'supplier_orders',
    'wallet_transactions',
    'restaurant_wallets'
  ];
BEGIN
  FOR r IN
    SELECT schemaname, tablename
    FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND NOT (tablename = ANY(keep_tables))
  LOOP
    EXECUTE format('ALTER PUBLICATION supabase_realtime DROP TABLE %I.%I;', r.schemaname, r.tablename);
  END LOOP;

  ALTER TABLE IF EXISTS public.kitchen_orders REPLICA IDENTITY FULL;
END $$;

-- 2. Remove redundant legacy policies on profiles & keep InitPlan profiles_* policies
--    (including platform admin access on profiles_update so admin edits stay intact)
DO $$
BEGIN
  IF to_regclass('public.profiles') IS NOT NULL THEN
    DROP POLICY IF EXISTS "Admin can manage all profiles" ON public.profiles;
    DROP POLICY IF EXISTS "Admins can delete profiles" ON public.profiles;
    DROP POLICY IF EXISTS "Admins can insert profiles" ON public.profiles;
    DROP POLICY IF EXISTS "Admins can update profiles" ON public.profiles;
    DROP POLICY IF EXISTS "Admins can view all profiles" ON public.profiles;
    DROP POLICY IF EXISTS "Enable read access for authenticated users" ON public.profiles;
    DROP POLICY IF EXISTS "Enable write access for admins" ON public.profiles;
    DROP POLICY IF EXISTS "Users can update their own profile only" ON public.profiles;
    DROP POLICY IF EXISTS "Users can view own profile" ON public.profiles;

    DROP POLICY IF EXISTS "profiles_update" ON public.profiles;
    CREATE POLICY "profiles_update" ON public.profiles FOR UPDATE TO authenticated
    USING (
      id = (SELECT auth.uid())
      OR (SELECT public.is_platform_admin())
    )
    WITH CHECK (
      id = (SELECT auth.uid())
      OR (SELECT public.is_platform_admin())
    );
  END IF;
END $$;

-- 3. Wrap restaurant_tables select/insert/delete policies in InitPlan subqueries
DO $$
BEGIN
  IF to_regclass('public.restaurant_tables') IS NOT NULL THEN
    DROP POLICY IF EXISTS "Franchise-aware restaurant_tables select" ON public.restaurant_tables;
    CREATE POLICY "Franchise-aware restaurant_tables select"
      ON public.restaurant_tables
      FOR SELECT
      TO authenticated
      USING (
        restaurant_id = ANY(COALESCE((SELECT public.get_user_accessible_restaurants((SELECT auth.uid()))), ARRAY[]::uuid[]))
        OR (SELECT public.is_platform_admin())
      );

    DROP POLICY IF EXISTS "Franchise-aware restaurant_tables insert" ON public.restaurant_tables;
    CREATE POLICY "Franchise-aware restaurant_tables insert"
      ON public.restaurant_tables
      FOR INSERT
      TO authenticated
      WITH CHECK (
        restaurant_id = ANY(COALESCE((SELECT public.get_user_accessible_restaurants((SELECT auth.uid()))), ARRAY[]::uuid[]))
        AND (SELECT public.user_is_admin_or_owner((SELECT auth.uid())))
      );

    DROP POLICY IF EXISTS "Franchise-aware restaurant_tables delete" ON public.restaurant_tables;
    CREATE POLICY "Franchise-aware restaurant_tables delete"
      ON public.restaurant_tables
      FOR DELETE
      TO authenticated
      USING (
        restaurant_id = ANY(COALESCE((SELECT public.get_user_accessible_restaurants((SELECT auth.uid()))), ARRAY[]::uuid[]))
        AND (SELECT public.user_is_admin_or_owner((SELECT auth.uid())))
      );
  END IF;
END $$;
