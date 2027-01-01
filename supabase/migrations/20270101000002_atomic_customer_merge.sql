-- Atomic customer merge RPC.
-- Uses SECURITY DEFINER with explicit auth.uid() + customers RLS authorization
-- check so dependent history across all 7 FK tables is fully reassigned even
-- when a table has narrower per-user UPDATE policies, while preserving tenant
-- isolation. Checks ROW_COUNT on both primary UPDATE and duplicate DELETE,
-- and returns the full merged customer row.

CREATE OR REPLACE FUNCTION public.merge_customers_atomic(
  p_primary_id UUID,
  p_duplicate_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_primary public.customers%ROWTYPE;
  v_dup public.customers%ROWTYPE;
  v_merged public.customers%ROWTYPE;
  v_pts INTEGER;
  v_spend NUMERIC(12,2);
  v_visits INTEGER;
  v_last_visit TIMESTAMPTZ;
  v_updated INTEGER;
  v_deleted INTEGER;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  IF p_primary_id IS NULL OR p_duplicate_id IS NULL OR p_primary_id = p_duplicate_id THEN
    RAISE EXCEPTION 'Primary and duplicate customer IDs must be distinct';
  END IF;

  -- Lock in deterministic UUID order to prevent deadlocks.
  IF p_primary_id < p_duplicate_id THEN
    PERFORM 1 FROM public.customers WHERE id = p_primary_id FOR UPDATE;
    PERFORM 1 FROM public.customers WHERE id = p_duplicate_id FOR UPDATE;
  ELSE
    PERFORM 1 FROM public.customers WHERE id = p_duplicate_id FOR UPDATE;
    PERFORM 1 FROM public.customers WHERE id = p_primary_id FOR UPDATE;
  END IF;

  SELECT * INTO v_primary FROM public.customers WHERE id = p_primary_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Primary customer not found';
  END IF;

  SELECT * INTO v_dup FROM public.customers WHERE id = p_duplicate_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Duplicate customer not found or already merged';
  END IF;

  IF v_primary.restaurant_id <> v_dup.restaurant_id THEN
    RAISE EXCEPTION 'Cannot merge customers from different restaurants';
  END IF;

  -- Mirror Franchise-aware customers RLS policy explicitly.
  IF NOT (
    v_primary.restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
    OR public.check_access('customers', v_primary.restaurant_id)
  ) THEN
    RAISE EXCEPTION 'Access denied for customer merge';
  END IF;

  -- Reassign all referencing history belonging to this restaurant before deleting duplicate.
  UPDATE public.loyalty_transactions
     SET customer_id = p_primary_id
   WHERE customer_id = p_duplicate_id;

  UPDATE public.customer_notes
     SET customer_id = p_primary_id
   WHERE customer_id = p_duplicate_id;

  UPDATE public.customer_activities
     SET customer_id = p_primary_id
   WHERE customer_id = p_duplicate_id;

  UPDATE public.loyalty_enrollments
     SET customer_id = p_primary_id
   WHERE customer_id = p_duplicate_id;

  UPDATE public.loyalty_redemptions
     SET customer_id = p_primary_id
   WHERE customer_id = p_duplicate_id;

  UPDATE public.orders_unified
     SET customer_id = p_primary_id
   WHERE customer_id = p_duplicate_id;

  UPDATE public.whatsapp_campaign_sends
     SET customer_id = p_primary_id
   WHERE customer_id = p_duplicate_id;

  v_pts := COALESCE(v_primary.loyalty_points, 0) + COALESCE(v_dup.loyalty_points, 0);
  v_spend := COALESCE(v_primary.total_spent, 0) + COALESCE(v_dup.total_spent, 0);
  v_visits := COALESCE(v_primary.visit_count, 0) + COALESCE(v_dup.visit_count, 0);
  v_last_visit := CASE
    WHEN v_primary.last_visit_date IS NULL THEN v_dup.last_visit_date
    WHEN v_dup.last_visit_date IS NULL THEN v_primary.last_visit_date
    ELSE GREATEST(v_primary.last_visit_date, v_dup.last_visit_date)
  END;

  UPDATE public.customers
     SET loyalty_points = v_pts,
         total_spent = v_spend,
         visit_count = v_visits,
         last_visit_date = v_last_visit,
         loyalty_points_last_updated = now(),
         phone = COALESCE(NULLIF(TRIM(COALESCE(v_primary.phone, '')), ''), v_dup.phone),
         email = COALESCE(NULLIF(TRIM(COALESCE(v_primary.email, '')), ''), v_dup.email)
   WHERE id = p_primary_id
   RETURNING * INTO v_merged;
  GET DIAGNOSTICS v_updated = ROW_COUNT;
  IF v_updated <> 1 THEN
    RAISE EXCEPTION 'Primary customer could not be updated';
  END IF;

  DELETE FROM public.customers WHERE id = p_duplicate_id;
  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  IF v_deleted <> 1 THEN
    RAISE EXCEPTION 'Duplicate customer could not be deleted';
  END IF;

  RETURN jsonb_build_object(
    'primary_id', p_primary_id,
    'deleted_id', p_duplicate_id,
    'loyalty_points', v_pts,
    'total_spent', v_spend,
    'visit_count', v_visits,
    'last_visit_date', v_last_visit,
    'customer', to_jsonb(v_merged)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.merge_customers_atomic(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merge_customers_atomic(UUID, UUID) TO authenticated;
