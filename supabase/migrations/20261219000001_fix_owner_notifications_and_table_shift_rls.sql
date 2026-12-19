-- ============================================================================
-- Migration: Fix owner_notifications RLS, generate_owner_notification trigger,
--            and restaurant_tables UPDATE permissions for staff/managers/owners/admins
-- ============================================================================

-- 1. Ensure get_user_accessible_restaurants never returns '{NULL}'
CREATE OR REPLACE FUNCTION public.get_user_accessible_restaurants(p_user_id UUID)
RETURNS UUID[]
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_result UUID[];
  v_profile_rid UUID;
BEGIN
  IF p_user_id IS NULL THEN
    RETURN '{}'::UUID[];
  END IF;

  SELECT ARRAY_AGG(DISTINCT r.id)
  INTO v_result
  FROM public.organization_members om
  JOIN public.restaurants r ON r.organization_id = om.organization_id
  WHERE om.user_id = p_user_id
    AND (
      om.accessible_branches IS NULL
      OR r.id = ANY(om.accessible_branches)
    );

  IF v_result IS NOT NULL AND array_length(v_result, 1) > 0 THEN
    RETURN v_result;
  END IF;

  SELECT p.restaurant_id
  INTO v_profile_rid
  FROM public.profiles p
  WHERE p.id = p_user_id;

  IF v_profile_rid IS NOT NULL THEN
    RETURN ARRAY[v_profile_rid];
  END IF;

  RETURN '{}'::UUID[];
END;
$$;

-- 2. Restore SECURITY DEFINER + search_path + fail-safe exception handling
--    on generate_owner_notification() so staff/managers/multi-branch owners
--    sending orders to kitchen never hit owner_notifications RLS (42501).
CREATE OR REPLACE FUNCTION public.generate_owner_notification()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $_$
DECLARE
  v_restaurant_id UUID;
  v_title TEXT;
  v_message TEXT;
BEGIN
  IF TG_OP = 'DELETE' THEN
    v_restaurant_id := OLD.restaurant_id;
  ELSE
    v_restaurant_id := NEW.restaurant_id;
  END IF;

  IF v_restaurant_id IS NULL THEN
    RETURN COALESCE(NEW, OLD);
  END IF;

  -- 1. ORDERS
  IF TG_TABLE_NAME = 'orders' THEN
    IF TG_OP = 'INSERT' THEN
      v_title := 'New Order Created';
      v_message := 'Order ' || COALESCE('#' || NEW.order_number::text, 'for ' || NEW.customer_name, 'from ' || NEW.source, '#Unknown') || ' has been placed (Total: ₹' || COALESCE(NEW.total::text, '0') || ').';
    ELSIF TG_OP = 'UPDATE' AND NEW.status IS DISTINCT FROM OLD.status THEN
      v_title := 'Order Status Updated';
      v_message := 'Order ' || COALESCE('#' || NEW.order_number::text, 'for ' || NEW.customer_name, 'from ' || NEW.source, '#Unknown') || ' status changed to ' || COALESCE(NEW.status, 'updated') || '.';
    END IF;

  -- 2. KITCHEN ORDERS
  ELSIF TG_TABLE_NAME = 'kitchen_orders' THEN
    IF TG_OP = 'INSERT' THEN
      v_title := 'New Kitchen Order';
      v_message := 'Kitchen received a new order for ' || COALESCE(NEW.table_number, 'Unknown Table') || '.';
    ELSIF TG_OP = 'UPDATE' AND NEW.status IS DISTINCT FROM OLD.status THEN
      v_title := 'Kitchen Order ' || COALESCE(NEW.status, 'Updated');
      v_message := 'Kitchen order for ' || COALESCE(NEW.table_number, 'Unknown Table') || ' is now ' || COALESCE(NEW.status, 'updated') || '.';
    END IF;

  -- 3. PAYMENTS
  ELSIF TG_TABLE_NAME = 'payments' THEN
    IF TG_OP = 'INSERT' THEN
      v_title := 'Payment Received';
      v_message := 'Received ' || COALESCE(NEW.payment_method, 'Unknown') || ' payment of ₹' || COALESCE(NEW.amount::text, '0') || '.';
    END IF;

  -- 4. MENU ITEMS
  ELSIF TG_TABLE_NAME = 'menu_items' THEN
    IF TG_OP = 'INSERT' THEN
      v_title := 'New Menu Item Added';
      v_message := COALESCE(NEW.name, 'Item') || ' was added to the menu.';
    ELSIF TG_OP = 'UPDATE' AND NEW.price IS DISTINCT FROM OLD.price THEN
      v_title := 'Menu Price Changed';
      v_message := 'The price for ' || COALESCE(NEW.name, 'Item') || ' changed from ₹' || COALESCE(OLD.price::text, '0') || ' to ₹' || COALESCE(NEW.price::text, '0') || '.';
    ELSIF TG_OP = 'DELETE' THEN
      v_title := 'Menu Item Deleted';
      v_message := COALESCE(OLD.name, 'Item') || ' was removed from the menu.';
    END IF;

  -- 5. INVENTORY TRANSACTIONS
  ELSIF TG_TABLE_NAME = 'inventory_transactions' THEN
    IF TG_OP = 'INSERT' AND NEW.transaction_type IN ('adjustment', 'loss', 'return') THEN
      v_title := 'Inventory Alert';
      v_message := 'A ' || NEW.transaction_type || ' of ' || COALESCE(NEW.quantity_change::text, '0') || ' was recorded.';
    END IF;

  -- 6. RESERVATIONS
  ELSIF TG_TABLE_NAME = 'reservations' THEN
    IF TG_OP = 'INSERT' THEN
      v_title := 'New Reservation';
      v_message := 'Reservation created for ' || COALESCE(NEW.customer_name, 'Unknown') || ' on ' || COALESCE(NEW.reservation_time::text, 'Unknown') || ' for ' || COALESCE(NEW.guest_count::text, '0') || ' guests.';
    END IF;
  END IF;

  IF v_title IS NOT NULL THEN
    INSERT INTO public.owner_notifications (restaurant_id, title, message, type)
    VALUES (v_restaurant_id, v_title, v_message, 'system_alert');
  END IF;

  RETURN COALESCE(NEW, OLD);
EXCEPTION
  WHEN OTHERS THEN
    RAISE WARNING 'Failed to generate owner notification: %', SQLERRM;
    RETURN COALESCE(NEW, OLD);
END;
$_$;

-- 3. Make owner_notifications franchise-aware (supports staff, managers,
--    multi-branch owners, and platform admins)
DROP POLICY IF EXISTS "owner_notifications_restaurant_access" ON public.owner_notifications;
DROP POLICY IF EXISTS "Franchise-aware owner_notifications access" ON public.owner_notifications;
CREATE POLICY "Franchise-aware owner_notifications access"
  ON public.owner_notifications
  FOR ALL
  TO authenticated
  USING (
    restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
    OR public.is_platform_admin()
  )
  WITH CHECK (
    restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
    OR public.is_platform_admin()
  );

-- 4. Allow staff, managers, owners, and admins in the restaurant to update
--    restaurant_tables status (e.g. Send to Kitchen -> occupied, Shift/Swap -> occupied/available/dirty).
--    Creating/deleting tables remains restricted to admins/owners.
DROP POLICY IF EXISTS "Franchise-aware restaurant_tables update" ON public.restaurant_tables;
CREATE POLICY "Franchise-aware restaurant_tables update"
  ON public.restaurant_tables
  FOR UPDATE
  TO authenticated
  USING (
    restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
    OR public.is_platform_admin()
  )
  WITH CHECK (
    restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
    OR public.is_platform_admin()
  );

-- 5. Allow authenticated restaurant staff/managers/owners/admins to access &
--    reassign customer_order_sessions across accessible branches during table shifts
DROP POLICY IF EXISTS "Franchise-aware customer_order_sessions access" ON public.customer_order_sessions;
CREATE POLICY "Franchise-aware customer_order_sessions access"
  ON public.customer_order_sessions
  FOR ALL
  TO authenticated
  USING (
    restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
    OR public.is_platform_admin()
  )
  WITH CHECK (
    restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
    OR public.is_platform_admin()
  );

-- 6. Ensure table_shift_logs & shift_table grants are present if 20261218000001 ran cleanly
DO $$
BEGIN
  IF to_regclass('public.table_shift_logs') IS NOT NULL THEN
    GRANT SELECT, INSERT ON public.table_shift_logs TO authenticated, service_role;
  END IF;

  IF to_regprocedure('public.shift_table(uuid,uuid,uuid,text,text,uuid,text)') IS NOT NULL THEN
    GRANT EXECUTE ON FUNCTION public.shift_table(UUID, UUID, UUID, TEXT, TEXT, UUID, TEXT) TO authenticated, service_role;
  END IF;
END $$;
