-- ============================================================================
-- Migration: Venue Microsite, Menu Scheduling, Analytics, Staff PIN Sessions,
--            and Global QR Order Staff Approval
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 1. Extend restaurant_settings with venue microsite configuration
ALTER TABLE public.restaurant_settings
  ADD COLUMN IF NOT EXISTS venue_config JSONB DEFAULT '{}'::jsonb;

-- 2. Extend categories with menu scheduling
ALTER TABLE public.categories
  ADD COLUMN IF NOT EXISTS menu_type TEXT DEFAULT 'all_day',
  ADD COLUMN IF NOT EXISTS active_start_time TIME,
  ADD COLUMN IF NOT EXISTS active_end_time TIME;

-- 3. Extend menu_items with dietary tags and multi-language translations
ALTER TABLE public.menu_items
  ADD COLUMN IF NOT EXISTS dietary_tags TEXT[] DEFAULT '{}'::text[],
  ADD COLUMN IF NOT EXISTS translations JSONB DEFAULT '{}'::jsonb;

-- 4. Extend orders with QR staff approval audit columns
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS approved_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS approved_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS rejected_reason TEXT;

CREATE INDEX IF NOT EXISTS idx_orders_restaurant_qr_status
  ON public.orders (restaurant_id, status)
  WHERE is_qr_order = true;

-- 5. Extend qr_codes with scan & NFC tap counters
ALTER TABLE public.qr_codes
  ADD COLUMN IF NOT EXISTS qr_scan_count INTEGER DEFAULT 0,
  ADD COLUMN IF NOT EXISTS nfc_tap_count INTEGER DEFAULT 0;

-- 6. Helper table: venue_analytics_events
CREATE TABLE IF NOT EXISTS public.venue_analytics_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  restaurant_id UUID NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  qr_code_id UUID REFERENCES public.qr_codes(id) ON DELETE SET NULL,
  entity_type TEXT,
  entity_id UUID,
  source TEXT,
  event_type TEXT NOT NULL,
  target TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_venue_analytics_events_restaurant_created
  ON public.venue_analytics_events (restaurant_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_venue_analytics_events_qr_event
  ON public.venue_analytics_events (qr_code_id, event_type);

ALTER TABLE public.venue_analytics_events ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.venue_analytics_events FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.venue_analytics_events TO authenticated;
GRANT ALL ON TABLE public.venue_analytics_events TO service_role;

DROP POLICY IF EXISTS "Staff can read own restaurant venue analytics events" ON public.venue_analytics_events;
CREATE POLICY "Staff can read own restaurant venue analytics events"
  ON public.venue_analytics_events
  FOR SELECT
  TO authenticated
  USING (
    restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
    OR public.is_platform_admin()
  );

DROP POLICY IF EXISTS "Service role can insert venue analytics events" ON public.venue_analytics_events;
CREATE POLICY "Service role can insert venue analytics events"
  ON public.venue_analytics_events
  FOR INSERT
  TO service_role
  WITH CHECK (true);

-- Atomic counter increment helper for track-venue-event edge function
CREATE OR REPLACE FUNCTION public.increment_qr_code_counter(
  p_qr_code_id UUID,
  p_source TEXT DEFAULT 'qr'
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF p_qr_code_id IS NULL THEN
    RETURN;
  END IF;

  IF lower(trim(COALESCE(p_source, ''))) = 'nfc' THEN
    UPDATE public.qr_codes
    SET nfc_tap_count = COALESCE(nfc_tap_count, 0) + 1,
        updated_at = NOW()
    WHERE id = p_qr_code_id;
  ELSE
    UPDATE public.qr_codes
    SET qr_scan_count = COALESCE(qr_scan_count, 0) + 1,
        updated_at = NOW()
    WHERE id = p_qr_code_id;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.increment_qr_code_counter(UUID, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.increment_qr_code_counter(UUID, TEXT) TO service_role;

-- 7. Helper table: staff_device_sessions
CREATE TABLE IF NOT EXISTS public.staff_device_sessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  restaurant_id UUID NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  profile_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  role TEXT,
  device_label TEXT,
  session_token_hash TEXT NOT NULL,
  signed_in_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revoked_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_staff_device_sessions_restaurant_active
  ON public.staff_device_sessions (restaurant_id, revoked_at, signed_in_at DESC);

CREATE INDEX IF NOT EXISTS idx_staff_device_sessions_profile
  ON public.staff_device_sessions (profile_id, revoked_at);

CREATE INDEX IF NOT EXISTS idx_staff_device_sessions_token_hash
  ON public.staff_device_sessions (session_token_hash);

ALTER TABLE public.staff_device_sessions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Staff and managers can view restaurant device sessions" ON public.staff_device_sessions;
CREATE POLICY "Staff and managers can view restaurant device sessions"
  ON public.staff_device_sessions
  FOR SELECT
  TO authenticated
  USING (
    profile_id = auth.uid()
    OR restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
    OR public.is_platform_admin()
  );

DROP POLICY IF EXISTS "Staff and managers can insert device sessions" ON public.staff_device_sessions;
CREATE POLICY "Staff and managers can insert device sessions"
  ON public.staff_device_sessions
  FOR INSERT
  TO authenticated
  WITH CHECK (
    profile_id = auth.uid()
    OR (
      restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
      AND (
        public.user_is_admin_or_owner(auth.uid())
        OR public.has_any_role(auth.uid(), ARRAY['admin'::public.user_role, 'owner'::public.user_role, 'manager'::public.user_role])
        OR lower(COALESCE(public.get_user_role_name(auth.uid()), '')) IN ('admin', 'owner', 'manager')
      )
    )
    OR public.is_platform_admin()
  );

DROP POLICY IF EXISTS "Staff and managers can update device sessions" ON public.staff_device_sessions;
CREATE POLICY "Staff and managers can update device sessions"
  ON public.staff_device_sessions
  FOR UPDATE
  TO authenticated
  USING (
    profile_id = auth.uid()
    OR (
      restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
      AND (
        public.user_is_admin_or_owner(auth.uid())
        OR public.has_any_role(auth.uid(), ARRAY['admin'::public.user_role, 'owner'::public.user_role, 'manager'::public.user_role])
        OR lower(COALESCE(public.get_user_role_name(auth.uid()), '')) IN ('admin', 'owner', 'manager')
      )
    )
    OR public.is_platform_admin()
  )
  WITH CHECK (
    profile_id = auth.uid()
    OR (
      restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
      AND (
        public.user_is_admin_or_owner(auth.uid())
        OR public.has_any_role(auth.uid(), ARRAY['admin'::public.user_role, 'owner'::public.user_role, 'manager'::public.user_role])
        OR lower(COALESCE(public.get_user_role_name(auth.uid()), '')) IN ('admin', 'owner', 'manager')
      )
    )
    OR public.is_platform_admin()
  );

DROP POLICY IF EXISTS "Managers can delete device sessions" ON public.staff_device_sessions;
CREATE POLICY "Managers can delete device sessions"
  ON public.staff_device_sessions
  FOR DELETE
  TO authenticated
  USING (
    (
      restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
      AND (
        public.user_is_admin_or_owner(auth.uid())
        OR public.has_any_role(auth.uid(), ARRAY['admin'::public.user_role, 'owner'::public.user_role, 'manager'::public.user_role])
        OR lower(COALESCE(public.get_user_role_name(auth.uid()), '')) IN ('admin', 'owner', 'manager')
      )
    )
    OR public.is_platform_admin()
  );

-- 8. RPC: verify_staff_pin_session using existing profiles.pos_pin
CREATE OR REPLACE FUNCTION public.verify_staff_pin_session(
  p_restaurant_id UUID,
  p_pin TEXT,
  p_role TEXT DEFAULT NULL,
  p_device_label TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_clean_pin TEXT := trim(COALESCE(p_pin, ''));
  v_clean_role TEXT := NULLIF(lower(trim(COALESCE(p_role, ''))), '');
  v_clean_label TEXT := NULLIF(left(trim(COALESCE(p_device_label, '')), 120), '');
  v_profile RECORD;
  v_session_token TEXT;
  v_token_hash TEXT;
  v_session RECORD;
  v_effective_role TEXT;
BEGIN
  IF auth.uid() IS NULL OR p_restaurant_id IS NULL OR NOT (
    public.is_platform_admin()
    OR p_restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
  ) THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  IF length(v_clean_pin) < 4 THEN
    RETURN jsonb_build_object(
      'valid', false,
      'error', 'PIN must be at least 4 characters'
    );
  END IF;

  SELECT
    p.id,
    p.restaurant_id,
    p.first_name,
    p.last_name,
    p.role::text AS profile_role,
    p.role_name_text,
    r.name AS custom_role_name
  INTO v_profile
  FROM public.profiles p
  LEFT JOIN public.roles r ON r.id = p.role_id
  WHERE p.restaurant_id = p_restaurant_id
    AND p.pos_pin = v_clean_pin
    AND (
      v_clean_role IS NULL
      OR v_clean_role = 'staff'
      OR p.role::text = v_clean_role
      OR lower(COALESCE(p.role_name_text, '')) = v_clean_role
      OR lower(COALESCE(r.name, '')) = v_clean_role
      OR (v_clean_role = 'kitchen' AND (
        p.role::text = 'chef'
        OR lower(COALESCE(p.role_name_text, '')) IN ('kitchen', 'chef')
        OR lower(COALESCE(r.name, '')) IN ('kitchen', 'chef')
      ))
      OR (v_clean_role = 'counter' AND (
        p.role::text IN ('staff', 'waiter')
        OR lower(COALESCE(p.role_name_text, '')) IN ('counter', 'cashier', 'staff')
        OR lower(COALESCE(r.name, '')) IN ('counter', 'cashier', 'staff')
      ))
      OR p.role::text IN ('owner', 'admin', 'manager')
    )
  ORDER BY
    CASE
      WHEN v_clean_role IS NOT NULL AND p.role::text = v_clean_role THEN 0
      WHEN v_clean_role IS NOT NULL AND (
        lower(COALESCE(p.role_name_text, '')) = v_clean_role
        OR lower(COALESCE(r.name, '')) = v_clean_role
      ) THEN 1
      WHEN v_clean_role = 'kitchen' AND p.role::text = 'chef' THEN 2
      WHEN v_clean_role = 'counter' AND p.role::text = 'staff' THEN 2
      ELSE 3
    END,
    p.updated_at DESC
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object(
      'valid', false,
      'error', 'Invalid staff PIN'
    );
  END IF;

  v_effective_role := COALESCE(
    v_clean_role,
    NULLIF(lower(trim(COALESCE(v_profile.custom_role_name, v_profile.role_name_text, ''))), ''),
    v_profile.profile_role
  );
  v_session_token := encode(gen_random_bytes(32), 'hex');
  v_token_hash := encode(digest(v_session_token, 'sha256'), 'hex');

  INSERT INTO public.staff_device_sessions (
    restaurant_id,
    profile_id,
    role,
    device_label,
    session_token_hash
  )
  VALUES (
    p_restaurant_id,
    v_profile.id,
    v_effective_role,
    v_clean_label,
    v_token_hash
  )
  RETURNING id, signed_in_at
  INTO v_session;

  RETURN jsonb_build_object(
    'valid', true,
    'session_id', v_session.id,
    'session_token', v_session_token,
    'restaurant_id', p_restaurant_id,
    'profile_id', v_profile.id,
    'staff_name', NULLIF(trim(concat_ws(' ', v_profile.first_name, v_profile.last_name)), ''),
    'role', v_effective_role,
    'device_label', v_clean_label,
    'signed_in_at', v_session.signed_in_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.verify_staff_pin_session(UUID, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.verify_staff_pin_session(UUID, TEXT, TEXT, TEXT) TO authenticated;

-- 9. Sync kitchen_orders.status -> orders.status & kitchen_status while preserving QR 'ready' step
CREATE OR REPLACE FUNCTION public.sync_orders_status_from_kitchen()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  v_order RECORD;
  v_is_qr BOOLEAN := FALSE;
BEGIN
  IF NEW.order_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.source ILIKE 'QuickServe%' THEN
    RETURN NEW;
  END IF;

  SELECT status, is_qr_order, source
  INTO v_order
  FROM public.orders
  WHERE id = NEW.order_id;

  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  IF v_order.status IN ('completed', 'cancelled', 'nc') THEN
    RETURN NEW;
  END IF;

  v_is_qr := COALESCE(v_order.is_qr_order, FALSE)
    OR lower(COALESCE(v_order.source, NEW.source, '')) = 'qr';

  IF v_is_qr THEN
    IF NEW.status = 'preparing' THEN
      UPDATE public.orders
      SET status = 'preparing', kitchen_status = 'preparing', updated_at = now()
      WHERE id = NEW.order_id;
    ELSIF NEW.status = 'ready' THEN
      UPDATE public.orders
      SET status = 'ready', kitchen_status = 'ready', updated_at = now()
      WHERE id = NEW.order_id;
    ELSIF NEW.status = 'completed' THEN
      UPDATE public.orders
      SET status = 'completed', kitchen_status = 'served', updated_at = now()
      WHERE id = NEW.order_id;
    ELSIF NEW.status = 'held' THEN
      UPDATE public.orders
      SET status = 'held', kitchen_status = 'held', updated_at = now()
      WHERE id = NEW.order_id;
    ELSIF NEW.status = 'new' THEN
      UPDATE public.orders
      SET status = CASE WHEN v_order.status = 'confirmed' THEN 'confirmed' ELSE 'pending' END,
          kitchen_status = 'new',
          updated_at = now()
      WHERE id = NEW.order_id;
    END IF;
  ELSE
    IF NEW.status = 'preparing' THEN
      UPDATE public.orders SET status = 'preparing', updated_at = now() WHERE id = NEW.order_id;
    ELSIF NEW.status = 'ready' OR NEW.status = 'completed' THEN
      UPDATE public.orders SET status = 'completed', updated_at = now() WHERE id = NEW.order_id;
    ELSIF NEW.status = 'new' THEN
      UPDATE public.orders SET status = 'pending', updated_at = now() WHERE id = NEW.order_id;
    ELSIF NEW.status = 'held' THEN
      UPDATE public.orders SET status = 'held', updated_at = now() WHERE id = NEW.order_id;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;
