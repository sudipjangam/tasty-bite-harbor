-- ============================================================================
-- Migration: Fix kitchen_orders order_type normalization + Bill Cancel Theft Prevention
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 1. Normalize kitchen_orders.order_type before constraint check so legacy,
--    mixed-case, padded, or hyphenated values map cleanly to canonical values.
CREATE OR REPLACE FUNCTION public.normalize_kitchen_order_type()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF NEW.order_type IS NOT NULL THEN
    CASE lower(trim(NEW.order_type))
      WHEN 'non-chargeable' THEN NEW.order_type := 'nc';
      WHEN 'non_chargeable' THEN NEW.order_type := 'nc';
      WHEN 'dine-in' THEN NEW.order_type := 'dine_in';
      WHEN 'dine in' THEN NEW.order_type := 'dine_in';
      WHEN 'take-away' THEN NEW.order_type := 'takeaway';
      WHEN 'take_away' THEN NEW.order_type := 'takeaway';
      WHEN 'room-service' THEN NEW.order_type := 'room_service';
      WHEN 'room service' THEN NEW.order_type := 'room_service';
      ELSE
        NEW.order_type := lower(trim(NEW.order_type));
    END CASE;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_normalize_kitchen_order_type ON public.kitchen_orders;
CREATE TRIGGER trg_normalize_kitchen_order_type
  BEFORE INSERT OR UPDATE ON public.kitchen_orders
  FOR EACH ROW
  EXECUTE FUNCTION public.normalize_kitchen_order_type();

-- 2. Add soft-cancel audit columns to orders (preserve cancelled bills in DB)
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS cancellation_reason TEXT,
  ADD COLUMN IF NOT EXISTS cancelled_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS cancelled_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS cancelled_by_name TEXT,
  ADD COLUMN IF NOT EXISTS cancel_approved_by TEXT;

-- Ensure pos_transactions.status CHECK constraint permits 'cancelled'
DO $$
DECLARE
  v_conname TEXT;
BEGIN
  IF to_regclass('public.pos_transactions') IS NOT NULL THEN
    SELECT c.conname INTO v_conname
    FROM pg_constraint c
    WHERE c.conrelid = 'public.pos_transactions'::regclass
      AND c.contype = 'c'
      AND pg_get_constraintdef(c.oid) ILIKE '%status%'
    LIMIT 1;

    IF v_conname IS NOT NULL THEN
      EXECUTE format('ALTER TABLE public.pos_transactions DROP CONSTRAINT %I', v_conname);
    END IF;

    ALTER TABLE public.pos_transactions
      ADD CONSTRAINT pos_transactions_status_check
      CHECK (status IN ('pending', 'completed', 'failed', 'refunded', 'cancelled'));
  END IF;
END;
$$;

-- 3. Anti-theft policy toggles on restaurant_settings (protected from non-admin/owner tampering)
ALTER TABLE public.restaurant_settings
  ADD COLUMN IF NOT EXISTS require_manager_pin_for_cancel BOOLEAN NOT NULL DEFAULT TRUE,
  ADD COLUMN IF NOT EXISTS alert_owner_on_cancel BOOLEAN NOT NULL DEFAULT TRUE;

-- Locked-down secrets table for hashed Manager PIN & lockout state (zero client RLS policies)
CREATE TABLE IF NOT EXISTS public.restaurant_security_secrets (
  restaurant_id UUID PRIMARY KEY REFERENCES public.restaurants(id) ON DELETE CASCADE,
  manager_pin_hash TEXT,
  manager_pin_failed_attempts INTEGER NOT NULL DEFAULT 0,
  manager_pin_lockout_until TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.restaurant_security_secrets ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.restaurant_security_secrets FROM PUBLIC, anon, authenticated;

-- Migrate any legacy plaintext PIN columns off restaurant_settings if previously created
DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'restaurant_settings'
      AND column_name = 'manager_pin'
  ) THEN
    INSERT INTO public.restaurant_security_secrets (
      restaurant_id,
      manager_pin_hash,
      manager_pin_failed_attempts,
      manager_pin_lockout_until,
      updated_at
    )
    SELECT
      rs.restaurant_id,
      CASE
        WHEN rs.manager_pin IS NOT NULL AND length(trim(rs.manager_pin)) >= 4
          THEN crypt(trim(rs.manager_pin), gen_salt('bf'))
        ELSE NULL
      END,
      COALESCE(rs.manager_pin_failed_attempts, 0),
      rs.manager_pin_lockout_until,
      NOW()
    FROM public.restaurant_settings rs
    WHERE rs.manager_pin IS NOT NULL
       OR COALESCE(rs.manager_pin_failed_attempts, 0) > 0
       OR rs.manager_pin_lockout_until IS NOT NULL
    ON CONFLICT (restaurant_id) DO UPDATE
    SET manager_pin_hash = COALESCE(EXCLUDED.manager_pin_hash, public.restaurant_security_secrets.manager_pin_hash),
        manager_pin_failed_attempts = EXCLUDED.manager_pin_failed_attempts,
        manager_pin_lockout_until = EXCLUDED.manager_pin_lockout_until,
        updated_at = NOW();

    ALTER TABLE public.restaurant_settings
      DROP COLUMN IF EXISTS manager_pin,
      DROP COLUMN IF EXISTS manager_pin_failed_attempts,
      DROP COLUMN IF EXISTS manager_pin_lockout_until;
  END IF;
END;
$$;

-- Trigger: Prevent non-admin/owner staff from disabling PIN enforcement or owner alerts on restaurant_settings
CREATE OR REPLACE FUNCTION public.guard_restaurant_cancel_security_settings()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_is_privileged BOOLEAN := FALSE;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NEW.require_manager_pin_for_cancel IS NOT DISTINCT FROM OLD.require_manager_pin_for_cancel
       AND NEW.alert_owner_on_cancel IS NOT DISTINCT FROM OLD.alert_owner_on_cancel THEN
      RETURN NEW;
    END IF;
  ELSIF TG_OP = 'INSERT' THEN
    IF COALESCE(NEW.require_manager_pin_for_cancel, TRUE) = TRUE
       AND COALESCE(NEW.alert_owner_on_cancel, TRUE) = TRUE THEN
      RETURN NEW;
    END IF;
  END IF;

  IF (auth.jwt() ->> 'role') = 'service_role'
     OR current_user IN ('postgres', 'supabase_admin') THEN
    RETURN NEW;
  END IF;

  IF auth.uid() IS NOT NULL THEN
    v_is_privileged := public.is_platform_admin()
      OR (
        NEW.restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
        AND public.user_is_admin_or_owner(auth.uid())
      );
  END IF;

  IF NOT v_is_privileged THEN
    RAISE EXCEPTION 'Only owner or admin can modify bill cancellation security settings';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_guard_restaurant_cancel_security_settings ON public.restaurant_settings;
CREATE TRIGGER trg_guard_restaurant_cancel_security_settings
  BEFORE INSERT OR UPDATE ON public.restaurant_settings
  FOR EACH ROW
  EXECUTE FUNCTION public.guard_restaurant_cancel_security_settings();

-- RPC: Check if manager PIN is configured without exposing PIN or hash
CREATE OR REPLACE FUNCTION public.check_manager_pin_exists(p_restaurant_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT (
    public.is_platform_admin()
    OR p_restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
  ) THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM public.restaurant_security_secrets
    WHERE restaurant_id = p_restaurant_id
      AND manager_pin_hash IS NOT NULL
      AND length(trim(manager_pin_hash)) > 0
  );
END;
$$;

REVOKE ALL ON FUNCTION public.check_manager_pin_exists(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.check_manager_pin_exists(UUID) TO authenticated;

-- RPC: Owner/Admin sets Manager Cancel PIN (stored as bcrypt hash via pgcrypto)
CREATE OR REPLACE FUNCTION public.set_manager_pin_by_owner(p_restaurant_id UUID, p_pin TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  IF NOT (
    public.is_platform_admin()
    OR (
      p_restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
      AND public.user_is_admin_or_owner(auth.uid())
    )
  ) THEN
    RAISE EXCEPTION 'Only owner or admin can update Manager Cancel PIN';
  END IF;

  IF p_pin IS NULL OR trim(p_pin) !~ '^[0-9]{4,6}$' THEN
    RAISE EXCEPTION 'Manager PIN must be 4 to 6 digits';
  END IF;

  INSERT INTO public.restaurant_security_secrets (
    restaurant_id,
    manager_pin_hash,
    manager_pin_failed_attempts,
    manager_pin_lockout_until,
    updated_at
  )
  VALUES (
    p_restaurant_id,
    crypt(trim(p_pin), gen_salt('bf')),
    0,
    NULL,
    NOW()
  )
  ON CONFLICT (restaurant_id) DO UPDATE
  SET manager_pin_hash = crypt(trim(p_pin), gen_salt('bf')),
      manager_pin_failed_attempts = 0,
      manager_pin_lockout_until = NULL,
      updated_at = NOW();

  RETURN TRUE;
END;
$$;

REVOKE ALL ON FUNCTION public.set_manager_pin_by_owner(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_manager_pin_by_owner(UUID, TEXT) TO authenticated;

-- RPC: Verify Manager Cancel PIN with 5-attempt lockout protection
CREATE OR REPLACE FUNCTION public.verify_manager_pin(p_restaurant_id UUID, p_pin TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_secret RECORD;
  v_clean_pin TEXT := trim(COALESCE(p_pin, ''));
BEGIN
  IF auth.uid() IS NULL OR NOT (
    public.is_platform_admin()
    OR p_restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
  ) THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  SELECT manager_pin_hash, manager_pin_failed_attempts, manager_pin_lockout_until
  INTO v_secret
  FROM public.restaurant_security_secrets
  WHERE restaurant_id = p_restaurant_id
  FOR UPDATE;

  IF NOT FOUND OR v_secret.manager_pin_hash IS NULL THEN
    RETURN FALSE;
  END IF;

  IF v_secret.manager_pin_lockout_until IS NOT NULL
     AND v_secret.manager_pin_lockout_until > NOW() THEN
    RAISE EXCEPTION 'LOCKED_OUT';
  END IF;

  IF v_secret.manager_pin_hash = crypt(v_clean_pin, v_secret.manager_pin_hash) THEN
    UPDATE public.restaurant_security_secrets
    SET manager_pin_failed_attempts = 0,
        manager_pin_lockout_until = NULL,
        updated_at = NOW()
    WHERE restaurant_id = p_restaurant_id;
    RETURN TRUE;
  ELSE
    IF COALESCE(v_secret.manager_pin_failed_attempts, 0) + 1 >= 5 THEN
      UPDATE public.restaurant_security_secrets
      SET manager_pin_failed_attempts = COALESCE(manager_pin_failed_attempts, 0) + 1,
          manager_pin_lockout_until = NOW() + INTERVAL '5 minutes',
          updated_at = NOW()
      WHERE restaurant_id = p_restaurant_id;
    ELSE
      UPDATE public.restaurant_security_secrets
      SET manager_pin_failed_attempts = COALESCE(manager_pin_failed_attempts, 0) + 1,
          updated_at = NOW()
      WHERE restaurant_id = p_restaurant_id;
    END IF;
    RETURN FALSE;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.verify_manager_pin(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.verify_manager_pin(UUID, TEXT) TO authenticated;

-- 4. Full Bill Cancellation & Attempt Audit Log Table
CREATE TABLE IF NOT EXISTS public.bill_cancellation_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  restaurant_id UUID NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  restaurant_name TEXT,
  order_id UUID REFERENCES public.orders(id) ON DELETE SET NULL,
  kitchen_order_id UUID,
  bill_number TEXT,
  customer_name TEXT,
  bill_amount NUMERIC(12, 2) NOT NULL DEFAULT 0,
  payment_method TEXT,
  order_status_before TEXT,
  attempt_status TEXT NOT NULL CHECK (attempt_status IN ('approved', 'denied')),
  attempted_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  attempted_by_name TEXT NOT NULL DEFAULT 'Staff',
  staff_role TEXT,
  approved_by_role TEXT,
  reason TEXT,
  items_summary TEXT,
  source TEXT NOT NULL DEFAULT 'pos',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.bill_cancellation_logs
  ADD COLUMN IF NOT EXISTS restaurant_name TEXT,
  ADD COLUMN IF NOT EXISTS staff_role TEXT,
  ADD COLUMN IF NOT EXISTS items_summary TEXT;

-- Auto-populate restaurant_name and cap field sizes to protect log ingestion & storage
CREATE OR REPLACE FUNCTION public.fill_bill_cancellation_log_defaults()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.restaurant_name IS NULL OR length(trim(NEW.restaurant_name)) = 0 THEN
    SELECT left(name, 80) INTO NEW.restaurant_name
    FROM public.restaurants
    WHERE id = NEW.restaurant_id;
  ELSE
    NEW.restaurant_name := left(trim(NEW.restaurant_name), 80);
  END IF;

  NEW.attempted_by_name := left(COALESCE(NULLIF(trim(NEW.attempted_by_name), ''), 'Staff'), 80);
  NEW.staff_role := NULLIF(left(trim(COALESCE(NEW.staff_role, '')), 40), '');
  NEW.bill_number := NULLIF(left(trim(COALESCE(NEW.bill_number, '')), 60), '');
  NEW.customer_name := NULLIF(left(trim(COALESCE(NEW.customer_name, '')), 80), '');
  NEW.reason := NULLIF(left(trim(COALESCE(NEW.reason, '')), 240), '');
  NEW.items_summary := NULLIF(left(trim(COALESCE(NEW.items_summary, '')), 160), '');
  NEW.source := left(COALESCE(NULLIF(trim(NEW.source), ''), 'pos'), 30);
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_fill_bill_cancellation_log_defaults ON public.bill_cancellation_logs;
CREATE TRIGGER trg_fill_bill_cancellation_log_defaults
  BEFORE INSERT ON public.bill_cancellation_logs
  FOR EACH ROW
  EXECUTE FUNCTION public.fill_bill_cancellation_log_defaults();

-- Retention helper to bound long-term table growth (e.g., invoke via pg_cron or admin)
CREATE OR REPLACE FUNCTION public.prune_old_bill_cancellation_logs(p_retention_days INTEGER DEFAULT 180)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_deleted INTEGER := 0;
  v_days INTEGER := GREATEST(30, COALESCE(p_retention_days, 180));
BEGIN
  IF NOT (
    (auth.jwt() ->> 'role') = 'service_role'
    OR current_user IN ('postgres', 'supabase_admin')
    OR public.is_platform_admin()
  ) THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  DELETE FROM public.bill_cancellation_logs
  WHERE created_at < NOW() - make_interval(days => v_days);
  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  RETURN v_deleted;
END;
$$;

REVOKE ALL ON FUNCTION public.prune_old_bill_cancellation_logs(INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.prune_old_bill_cancellation_logs(INTEGER) TO authenticated;

CREATE INDEX IF NOT EXISTS idx_bill_cancel_logs_restaurant_created
  ON public.bill_cancellation_logs (restaurant_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_bill_cancel_logs_restaurant_status
  ON public.bill_cancellation_logs (restaurant_id, attempt_status, created_at DESC);

ALTER TABLE public.bill_cancellation_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Franchise-aware bill_cancellation_logs select" ON public.bill_cancellation_logs;
CREATE POLICY "Franchise-aware bill_cancellation_logs select"
  ON public.bill_cancellation_logs FOR SELECT TO authenticated
  USING (
    public.is_platform_admin()
    OR (
      restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
      AND (
        public.user_is_admin_or_owner(auth.uid())
        OR public.has_any_role(auth.uid(), ARRAY['admin'::user_role, 'owner'::user_role, 'manager'::user_role])
        OR lower(COALESCE(public.get_user_role_name(auth.uid()), '')) IN ('admin', 'owner', 'manager')
        OR EXISTS (
          SELECT 1
          FROM public.organization_members om
          JOIN public.restaurants r ON r.organization_id = om.organization_id
          WHERE om.user_id = auth.uid()
            AND r.id = bill_cancellation_logs.restaurant_id
            AND lower(om.role::text) IN ('admin', 'owner', 'manager')
        )
      )
    )
  );

DROP POLICY IF EXISTS "Franchise-aware bill_cancellation_logs insert" ON public.bill_cancellation_logs;
CREATE POLICY "Franchise-aware bill_cancellation_logs insert"
  ON public.bill_cancellation_logs FOR INSERT TO authenticated
  WITH CHECK (
    restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
    OR public.is_platform_admin()
  );

-- Atomic RPC: Verify PIN (if enabled), soft-cancel orders/kitchen_orders/pos_transactions, and log audit trail
CREATE OR REPLACE FUNCTION public.authorize_and_cancel_bill(
  p_restaurant_id UUID,
  p_order_id UUID,
  p_kitchen_order_id UUID,
  p_pin TEXT,
  p_reason TEXT,
  p_source TEXT,
  p_bill_number TEXT,
  p_customer_name TEXT,
  p_bill_amount NUMERIC,
  p_payment_method TEXT,
  p_order_status_before TEXT,
  p_staff_name TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_require_pin BOOLEAN := TRUE;
  v_secret RECORD;
  v_clean_pin TEXT := trim(COALESCE(p_pin, ''));
  v_clean_reason TEXT := COALESCE(NULLIF(trim(p_reason), ''), 'Not provided');
  v_clean_source TEXT := COALESCE(NULLIF(trim(p_source), ''), 'pos');
  v_staff_name TEXT := COALESCE(NULLIF(trim(p_staff_name), ''), 'Staff');
  v_approved_by TEXT;
  v_log_id UUID;
BEGIN
  IF auth.uid() IS NULL OR NOT (
    public.is_platform_admin()
    OR p_restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
  ) THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  SELECT COALESCE(require_manager_pin_for_cancel, TRUE)
  INTO v_require_pin
  FROM public.restaurant_settings
  WHERE restaurant_id = p_restaurant_id;

  v_require_pin := COALESCE(v_require_pin, TRUE);

  IF v_require_pin THEN
    SELECT manager_pin_hash, manager_pin_failed_attempts, manager_pin_lockout_until
    INTO v_secret
    FROM public.restaurant_security_secrets
    WHERE restaurant_id = p_restaurant_id
    FOR UPDATE;

    IF NOT FOUND OR v_secret.manager_pin_hash IS NULL THEN
      RAISE EXCEPTION 'PIN_NOT_CONFIGURED';
    END IF;

    IF v_secret.manager_pin_lockout_until IS NOT NULL
       AND v_secret.manager_pin_lockout_until > NOW() THEN
      INSERT INTO public.bill_cancellation_logs (
        restaurant_id, order_id, kitchen_order_id, bill_number, customer_name,
        bill_amount, payment_method, order_status_before, attempt_status,
        attempted_by, attempted_by_name, approved_by_role, reason, source
      ) VALUES (
        p_restaurant_id, p_order_id, p_kitchen_order_id, p_bill_number, p_customer_name,
        COALESCE(p_bill_amount, 0), p_payment_method, p_order_status_before, 'denied',
        auth.uid(), v_staff_name, NULL, v_clean_reason || ' (PIN locked out)', v_clean_source
      )
      RETURNING id INTO v_log_id;

      RETURN jsonb_build_object(
        'authorized', FALSE,
        'locked_out', TRUE,
        'approved_by_role', NULL,
        'log_id', v_log_id
      );
    END IF;

    IF v_secret.manager_pin_hash <> crypt(v_clean_pin, v_secret.manager_pin_hash) THEN
      IF COALESCE(v_secret.manager_pin_failed_attempts, 0) + 1 >= 5 THEN
        UPDATE public.restaurant_security_secrets
        SET manager_pin_failed_attempts = COALESCE(manager_pin_failed_attempts, 0) + 1,
            manager_pin_lockout_until = NOW() + INTERVAL '5 minutes',
            updated_at = NOW()
        WHERE restaurant_id = p_restaurant_id;
      ELSE
        UPDATE public.restaurant_security_secrets
        SET manager_pin_failed_attempts = COALESCE(manager_pin_failed_attempts, 0) + 1,
            updated_at = NOW()
        WHERE restaurant_id = p_restaurant_id;
      END IF;

      INSERT INTO public.bill_cancellation_logs (
        restaurant_id, order_id, kitchen_order_id, bill_number, customer_name,
        bill_amount, payment_method, order_status_before, attempt_status,
        attempted_by, attempted_by_name, approved_by_role, reason, source
      ) VALUES (
        p_restaurant_id, p_order_id, p_kitchen_order_id, p_bill_number, p_customer_name,
        COALESCE(p_bill_amount, 0), p_payment_method, p_order_status_before, 'denied',
        auth.uid(), v_staff_name, NULL, v_clean_reason, v_clean_source
      )
      RETURNING id INTO v_log_id;

      RETURN jsonb_build_object(
        'authorized', FALSE,
        'locked_out', FALSE,
        'approved_by_role', NULL,
        'log_id', v_log_id
      );
    END IF;

    UPDATE public.restaurant_security_secrets
    SET manager_pin_failed_attempts = 0,
        manager_pin_lockout_until = NULL,
        updated_at = NOW()
    WHERE restaurant_id = p_restaurant_id;

    v_approved_by := 'manager_pin';
  ELSE
    v_approved_by := 'no_pin_policy';
  END IF;

  IF p_kitchen_order_id IS NOT NULL THEN
    UPDATE public.kitchen_orders
    SET status = 'cancelled',
        bumped_at = COALESCE(bumped_at, NOW()),
        updated_at = NOW()
    WHERE id = p_kitchen_order_id
      AND restaurant_id = p_restaurant_id;
  END IF;

  IF p_order_id IS NOT NULL THEN
    UPDATE public.orders
    SET status = 'cancelled',
        cancellation_reason = v_clean_reason,
        cancelled_at = NOW(),
        cancelled_by = auth.uid(),
        cancelled_by_name = v_staff_name,
        cancel_approved_by = v_approved_by,
        updated_at = NOW()
    WHERE id = p_order_id
      AND restaurant_id = p_restaurant_id;

    IF p_kitchen_order_id IS NULL THEN
      UPDATE public.kitchen_orders
      SET status = 'cancelled',
          bumped_at = COALESCE(bumped_at, NOW()),
          updated_at = NOW()
      WHERE order_id = p_order_id
        AND restaurant_id = p_restaurant_id;
    END IF;

    UPDATE public.pos_transactions
    SET status = 'cancelled',
        updated_at = NOW()
    WHERE order_id = p_order_id
      AND restaurant_id = p_restaurant_id;
  ELSIF p_kitchen_order_id IS NOT NULL THEN
    UPDATE public.pos_transactions
    SET status = 'cancelled',
        updated_at = NOW()
    WHERE kitchen_order_id = p_kitchen_order_id
      AND restaurant_id = p_restaurant_id;
  END IF;

  INSERT INTO public.bill_cancellation_logs (
    restaurant_id, order_id, kitchen_order_id, bill_number, customer_name,
    bill_amount, payment_method, order_status_before, attempt_status,
    attempted_by, attempted_by_name, approved_by_role, reason, source
  ) VALUES (
    p_restaurant_id, p_order_id, p_kitchen_order_id, p_bill_number, p_customer_name,
    COALESCE(p_bill_amount, 0), p_payment_method, p_order_status_before, 'approved',
    auth.uid(), v_staff_name, v_approved_by, v_clean_reason, v_clean_source
  )
  RETURNING id INTO v_log_id;

  RETURN jsonb_build_object(
    'authorized', TRUE,
    'locked_out', FALSE,
    'approved_by_role', v_approved_by,
    'log_id', v_log_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.authorize_and_cancel_bill(UUID, UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, NUMERIC, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.authorize_and_cancel_bill(UUID, UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, NUMERIC, TEXT, TEXT, TEXT) TO authenticated;

-- Automatic owner alert trigger (pushes to owner_notifications -> FCM mobile push + realtime toast)
CREATE OR REPLACE FUNCTION public.notify_owner_on_bill_cancellation()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_alert_enabled BOOLEAN := TRUE;
  v_bill_label TEXT;
  v_title TEXT;
  v_msg TEXT;
BEGIN
  SELECT COALESCE(alert_owner_on_cancel, TRUE)
  INTO v_alert_enabled
  FROM public.restaurant_settings
  WHERE restaurant_id = NEW.restaurant_id;

  IF NOT COALESCE(v_alert_enabled, TRUE) THEN
    RETURN NEW;
  END IF;

  v_bill_label := COALESCE(NULLIF(NEW.bill_number, ''), NULLIF(NEW.customer_name, ''), 'Bill');

  IF NEW.attempt_status = 'denied' THEN
    v_title := '🚨 ACCESS DENIED: Bill Cancel Attempt';
    v_msg := format(
      '%s tried to cancel %s (₹%s, %s) without valid Manager PIN. Reason: %s',
      COALESCE(NEW.attempted_by_name, 'Staff'),
      v_bill_label,
      to_char(COALESCE(NEW.bill_amount, 0), 'FM999999990.00'),
      UPPER(COALESCE(NEW.payment_method, 'UNPAID')),
      COALESCE(NULLIF(NEW.reason, ''), 'Not provided')
    );
  ELSE
    v_title := '⚠️ Bill Cancelled (PIN Approved)';
    v_msg := format(
      '%s cancelled %s (₹%s, %s) with Manager PIN. Reason: %s',
      COALESCE(NEW.attempted_by_name, 'Staff'),
      v_bill_label,
      to_char(COALESCE(NEW.bill_amount, 0), 'FM999999990.00'),
      UPPER(COALESCE(NEW.payment_method, 'UNPAID')),
      COALESCE(NULLIF(NEW.reason, ''), 'Not provided')
    );
  END IF;

  INSERT INTO public.owner_notifications (
    restaurant_id,
    type,
    title,
    message,
    staff_name,
    reference_id,
    action_url
  ) VALUES (
    NEW.restaurant_id,
    CASE WHEN NEW.attempt_status = 'denied' THEN 'bill_cancel_denied' ELSE 'bill_cancelled' END,
    v_title,
    v_msg,
    COALESCE(NEW.attempted_by_name, 'Staff'),
    COALESCE(NEW.order_id, NEW.id),
    '/reports'
  );

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_owner_on_bill_cancellation ON public.bill_cancellation_logs;
CREATE TRIGGER trg_notify_owner_on_bill_cancellation
  AFTER INSERT ON public.bill_cancellation_logs
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_owner_on_bill_cancellation();

-- 5. Shift-End Cash Drawer Reconciliation Table
CREATE TABLE IF NOT EXISTS public.cash_drawer_reconciliations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  restaurant_id UUID NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  shift_date DATE NOT NULL DEFAULT CURRENT_DATE,
  shift_label TEXT NOT NULL DEFAULT 'Full Day',
  opening_cash NUMERIC(12, 2) NOT NULL DEFAULT 0,
  pos_cash_sales NUMERIC(12, 2) NOT NULL DEFAULT 0,
  cash_expenses NUMERIC(12, 2) NOT NULL DEFAULT 0,
  expected_drawer_cash NUMERIC(12, 2) NOT NULL DEFAULT 0,
  actual_drawer_cash NUMERIC(12, 2) NOT NULL DEFAULT 0,
  variance NUMERIC(12, 2) NOT NULL DEFAULT 0,
  cancelled_cash_bills_count INTEGER NOT NULL DEFAULT 0,
  cancelled_cash_bills_amount NUMERIC(12, 2) NOT NULL DEFAULT 0,
  denied_cancel_attempts INTEGER NOT NULL DEFAULT 0,
  notes TEXT,
  reconciled_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  reconciled_by_name TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_cash_drawer_recon_restaurant_date
  ON public.cash_drawer_reconciliations (restaurant_id, shift_date DESC, created_at DESC);

ALTER TABLE public.cash_drawer_reconciliations ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Franchise-aware cash_drawer_reconciliations select" ON public.cash_drawer_reconciliations;
CREATE POLICY "Franchise-aware cash_drawer_reconciliations select"
  ON public.cash_drawer_reconciliations FOR SELECT TO authenticated
  USING (
    restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
    OR public.is_platform_admin()
  );

DROP POLICY IF EXISTS "Franchise-aware cash_drawer_reconciliations insert" ON public.cash_drawer_reconciliations;
CREATE POLICY "Franchise-aware cash_drawer_reconciliations insert"
  ON public.cash_drawer_reconciliations FOR INSERT TO authenticated
  WITH CHECK (
    restaurant_id = ANY(public.get_user_accessible_restaurants(auth.uid()))
    OR public.is_platform_admin()
  );

-- Alert owner when shift-end drawer cash has a short or excess mismatch
CREATE OR REPLACE FUNCTION public.notify_owner_on_cash_variance()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_label TEXT;
BEGIN
  IF ABS(COALESCE(NEW.variance, 0)) < 1 THEN
    RETURN NEW;
  END IF;

  v_label := CASE WHEN NEW.variance > 0 THEN 'EXCESS CASH' ELSE 'CASH SHORT' END;

  INSERT INTO public.owner_notifications (
    restaurant_id,
    type,
    title,
    message,
    staff_name,
    reference_id,
    action_url
  ) VALUES (
    NEW.restaurant_id,
    'cash_drawer_variance',
    format('💵 Shift-End %s: %s₹%s', v_label, CASE WHEN NEW.variance > 0 THEN '+' ELSE '-' END, to_char(ABS(NEW.variance), 'FM999999990.00')),
    format(
      '%s closed %s (%s). Expected: ₹%s | Drawer: ₹%s | Cancelled cash bills today: %s (₹%s).',
      COALESCE(NEW.reconciled_by_name, 'Staff'),
      COALESCE(NEW.shift_label, 'Shift'),
      NEW.shift_date,
      to_char(NEW.expected_drawer_cash, 'FM999999990.00'),
      to_char(NEW.actual_drawer_cash, 'FM999999990.00'),
      NEW.cancelled_cash_bills_count,
      to_char(NEW.cancelled_cash_bills_amount, 'FM999999990.00')
    ),
    COALESCE(NEW.reconciled_by_name, 'Staff'),
    NEW.id,
    '/reports'
  );

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_owner_on_cash_variance ON public.cash_drawer_reconciliations;
CREATE TRIGGER trg_notify_owner_on_cash_variance
  AFTER INSERT ON public.cash_drawer_reconciliations
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_owner_on_cash_variance();
