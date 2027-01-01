-- Atomic transactional RPCs for Financial invoice/payment/budget mutations.
-- SECURITY INVOKER ensures all existing restaurant/franchise RLS policies apply.

CREATE OR REPLACE FUNCTION public.settle_invoice_atomic(
  p_invoice_id UUID,
  p_payment_number TEXT,
  p_payment_method TEXT,
  p_payment_date DATE DEFAULT CURRENT_DATE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
DECLARE
  v_inv RECORD;
  v_balance NUMERIC(12,2);
  v_payment_id UUID;
BEGIN
  IF p_payment_method NOT IN ('cash', 'card', 'bank_transfer', 'cheque', 'online', 'upi') THEN
    RAISE EXCEPTION 'Invalid payment method: %', p_payment_method;
  END IF;

  -- Row-level lock prevents concurrent double-settlement of the same invoice.
  SELECT id, restaurant_id, status, total_amount, paid_amount
    INTO v_inv
    FROM public.invoices
   WHERE id = p_invoice_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invoice not found or access denied';
  END IF;

  IF v_inv.status IN ('paid', 'cancelled') THEN
    RAISE EXCEPTION 'Invoice is already %', v_inv.status;
  END IF;

  v_balance := GREATEST(0, COALESCE(v_inv.total_amount, 0) - COALESCE(v_inv.paid_amount, 0));

  IF v_balance > 0 THEN
    INSERT INTO public.payments (
      restaurant_id,
      payment_number,
      invoice_id,
      payment_date,
      amount,
      payment_method
    )
    VALUES (
      v_inv.restaurant_id,
      p_payment_number,
      v_inv.id,
      COALESCE(p_payment_date, CURRENT_DATE),
      v_balance,
      p_payment_method
    )
    RETURNING id INTO v_payment_id;
  END IF;

  UPDATE public.invoices
     SET status = 'paid',
         paid_amount = v_inv.total_amount,
         updated_at = now()
   WHERE id = v_inv.id;

  RETURN jsonb_build_object(
    'invoice_id', v_inv.id,
    'payment_id', v_payment_id,
    'settled_amount', v_balance
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.create_invoice_atomic(
  p_restaurant_id UUID,
  p_invoice_number TEXT,
  p_customer_name TEXT,
  p_customer_gstin TEXT,
  p_place_of_supply TEXT,
  p_invoice_date DATE,
  p_due_date DATE,
  p_subtotal NUMERIC(12,2),
  p_tax_amount NUMERIC(12,2),
  p_cgst_amount NUMERIC(12,2),
  p_sgst_amount NUMERIC(12,2),
  p_igst_amount NUMERIC(12,2),
  p_total_amount NUMERIC(12,2),
  p_description TEXT,
  p_hsn_code TEXT,
  p_quantity NUMERIC(10,2),
  p_unit_price NUMERIC(12,2),
  p_tax_rate NUMERIC(5,2)
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
DECLARE
  v_invoice_id UUID;
BEGIN
  IF COALESCE(TRIM(p_customer_name), '') = '' THEN
    RAISE EXCEPTION 'Customer name is required';
  END IF;
  IF COALESCE(p_quantity, 0) <= 0 OR COALESCE(p_unit_price, 0) <= 0 THEN
    RAISE EXCEPTION 'Quantity and unit price must be positive';
  END IF;

  INSERT INTO public.invoices (
    restaurant_id,
    invoice_number,
    customer_name,
    customer_gstin,
    place_of_supply,
    invoice_date,
    due_date,
    subtotal,
    tax_amount,
    cgst_amount,
    sgst_amount,
    igst_amount,
    total_amount,
    paid_amount,
    status
  )
  VALUES (
    p_restaurant_id,
    p_invoice_number,
    TRIM(p_customer_name),
    NULLIF(TRIM(COALESCE(p_customer_gstin, '')), ''),
    p_place_of_supply,
    p_invoice_date,
    p_due_date,
    p_subtotal,
    p_tax_amount,
    p_cgst_amount,
    p_sgst_amount,
    p_igst_amount,
    p_total_amount,
    0,
    'sent'
  )
  RETURNING id INTO v_invoice_id;

  INSERT INTO public.invoice_line_items (
    invoice_id,
    description,
    hsn_code,
    quantity,
    unit_price,
    tax_rate,
    total_price
  )
  VALUES (
    v_invoice_id,
    COALESCE(NULLIF(TRIM(p_description), ''), 'Restaurant Service'),
    COALESCE(NULLIF(TRIM(p_hsn_code), ''), '996331'),
    p_quantity,
    p_unit_price,
    COALESCE(p_tax_rate, 0),
    p_total_amount
  );

  RETURN jsonb_build_object(
    'id', v_invoice_id,
    'invoice_number', p_invoice_number
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.create_budget_atomic(
  p_restaurant_id UUID,
  p_budget_name TEXT,
  p_budget_type TEXT,
  p_budget_year INTEGER,
  p_account_id UUID,
  p_budgeted_amount NUMERIC(12,2),
  p_period_start DATE,
  p_period_end DATE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
DECLARE
  v_budget_id UUID;
BEGIN
  IF COALESCE(TRIM(p_budget_name), '') = '' THEN
    RAISE EXCEPTION 'Budget name is required';
  END IF;
  IF p_budget_type NOT IN ('annual', 'quarterly', 'monthly') THEN
    RAISE EXCEPTION 'Invalid budget type: %', p_budget_type;
  END IF;
  IF p_account_id IS NULL THEN
    RAISE EXCEPTION 'Account category is required';
  END IF;
  IF COALESCE(p_budgeted_amount, 0) <= 0 THEN
    RAISE EXCEPTION 'Budget amount must be positive';
  END IF;

  INSERT INTO public.budgets (
    restaurant_id,
    budget_name,
    budget_type,
    budget_year,
    status
  )
  VALUES (
    p_restaurant_id,
    TRIM(p_budget_name),
    p_budget_type,
    p_budget_year,
    'active'
  )
  RETURNING id INTO v_budget_id;

  INSERT INTO public.budget_line_items (
    budget_id,
    account_id,
    budgeted_amount,
    actual_amount,
    variance_amount,
    variance_percentage,
    period_start,
    period_end
  )
  VALUES (
    v_budget_id,
    p_account_id,
    p_budgeted_amount,
    0,
    0,
    0,
    p_period_start,
    p_period_end
  );

  RETURN jsonb_build_object(
    'id', v_budget_id,
    'budget_name', TRIM(p_budget_name)
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.settle_invoice_atomic(UUID, TEXT, TEXT, DATE) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_invoice_atomic(UUID, TEXT, TEXT, TEXT, TEXT, DATE, DATE, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, TEXT, TEXT, NUMERIC, NUMERIC, NUMERIC) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_budget_atomic(UUID, TEXT, TEXT, INTEGER, UUID, NUMERIC, DATE, DATE) TO authenticated;
