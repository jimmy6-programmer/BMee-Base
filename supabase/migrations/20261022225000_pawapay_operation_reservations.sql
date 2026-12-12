
-- Persist provider operation identity before contacting pawaPay.
--
-- Pending payment rows are durable reservations. Partial unique indexes
-- prevent concurrent duplicate deposits and refunds.
-- Provider references are persisted before submission and reused for recovery.
--
-- Existing pending PawaPay payments are marked unknown so they are reconciled
-- with the provider before another submission is attempted.

BEGIN;

-- 1. Add initiation and refund idempotency fields.
ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS initiation_state TEXT;

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS idempotency_key TEXT;

ALTER TABLE public.payments
  ALTER COLUMN initiation_state SET DEFAULT 'accepted';

-- Backfill only NULL values. Existing pending PawaPay operations must be
-- reconciled instead of being assumed to have been accepted.
UPDATE public.payments
SET initiation_state = CASE
  WHEN provider = 'pawapay'
       AND status = 'pending'
       AND provider_reference IS NOT NULL
    THEN 'unknown'
  ELSE 'accepted'
END
WHERE initiation_state IS NULL;

ALTER TABLE public.payments
  ALTER COLUMN initiation_state SET NOT NULL;

-- 2. Refuse to create a refund idempotency index over duplicate keys.
DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public.payments
    WHERE operation_type = 'refund'
      AND parent_payment_id IS NOT NULL
      AND idempotency_key IS NOT NULL
    GROUP BY idempotency_key
    HAVING COUNT(*) > 1
  ) THEN
    RAISE EXCEPTION
      'Duplicate refund idempotency keys exist; reconcile them before applying this migration';
  END IF;
END;
$$;

CREATE UNIQUE INDEX IF NOT EXISTS payments_refund_idempotency_key
  ON public.payments (idempotency_key)
  WHERE operation_type = 'refund'
    AND parent_payment_id IS NOT NULL
    AND idempotency_key IS NOT NULL;

-- 3. Validate initiation-state values for new or updated rows.
ALTER TABLE public.payments
  DROP CONSTRAINT IF EXISTS payments_initiation_state_check;

ALTER TABLE public.payments
  ADD CONSTRAINT payments_initiation_state_check
  CHECK (
    initiation_state IN (
      'reserved', 'submitting', 'unknown', 'accepted', 'rejected'
    )
  ) NOT VALID;

-- 4. Enforce allowed state transitions.
CREATE OR REPLACE FUNCTION public.enforce_pawapay_initiation_state()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  IF OLD.initiation_state = NEW.initiation_state THEN
    RETURN NEW;
  END IF;

  IF (
    OLD.initiation_state = 'reserved'
    AND NEW.initiation_state IN (
      'submitting', 'unknown', 'accepted', 'rejected'
    )
  ) OR (
    OLD.initiation_state = 'submitting'
    AND NEW.initiation_state IN ('unknown', 'accepted', 'rejected')
  ) OR (
    OLD.initiation_state = 'unknown'
    AND NEW.initiation_state IN ('submitting', 'accepted', 'rejected')
  ) THEN
    RETURN NEW;
  END IF;

  RAISE EXCEPTION
    'Illegal pawaPay initiation state transition: % -> %',
    OLD.initiation_state, NEW.initiation_state;
END;
$$;

DROP TRIGGER IF EXISTS payments_pawapay_initiation_state_guard
  ON public.payments;

CREATE TRIGGER payments_pawapay_initiation_state_guard
  BEFORE UPDATE OF initiation_state ON public.payments
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_pawapay_initiation_state();

-- 5. Check for existing duplicate pending operations before adding indexes.
DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public.payments
    WHERE operation_type = 'deposit'
      AND status = 'pending'
      AND booking_id IS NOT NULL
    GROUP BY booking_id
    HAVING COUNT(*) > 1
  ) OR EXISTS (
    SELECT 1
    FROM public.payments
    WHERE operation_type = 'deposit'
      AND status = 'pending'
      AND product_order_id IS NOT NULL
    GROUP BY product_order_id
    HAVING COUNT(*) > 1
  ) OR EXISTS (
    SELECT 1
    FROM public.payments
    WHERE operation_type = 'refund'
      AND status = 'pending'
      AND parent_payment_id IS NOT NULL
    GROUP BY parent_payment_id
    HAVING COUNT(*) > 1
  ) THEN
    RAISE EXCEPTION
      'Duplicate pending payment operations exist; reconcile them before applying reservation indexes';
  END IF;
END;
$$;

CREATE UNIQUE INDEX IF NOT EXISTS payments_one_pending_booking_deposit
  ON public.payments (booking_id)
  WHERE operation_type = 'deposit'
    AND status = 'pending'
    AND booking_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS payments_one_pending_order_deposit
  ON public.payments (product_order_id)
  WHERE operation_type = 'deposit'
    AND status = 'pending'
    AND product_order_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS payments_one_pending_parent_refund
  ON public.payments (parent_payment_id)
  WHERE operation_type = 'refund'
    AND status = 'pending'
    AND parent_payment_id IS NOT NULL;

-- 6. Reserve a deposit against a payable booking or product order.
CREATE OR REPLACE FUNCTION public.reserve_pawapay_deposit(
  p_parent_type TEXT,
  p_parent_id UUID,
  p_user_id UUID,
  p_provider_reference UUID,
  p_merchant_reference TEXT,
  p_amount NUMERIC,
  p_currency TEXT,
  p_country TEXT,
  p_operator TEXT,
  p_phone_number TEXT,
  p_payment_method TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_parent_user_id UUID;
  v_parent_status TEXT;
  v_parent_amount NUMERIC;
  v_parent_currency TEXT;
  v_parent_country TEXT;
  v_booking_id UUID;
  v_product_order_id UUID;
  v_existing public.payments%ROWTYPE;
  v_payment public.payments%ROWTYPE;
BEGIN
  IF p_parent_type = 'booking' THEN
    SELECT user_id, status, final_price, currency, country
    INTO v_parent_user_id, v_parent_status, v_parent_amount,
         v_parent_currency, v_parent_country
    FROM public.bookings
    WHERE id = p_parent_id
    FOR UPDATE;

    IF NOT FOUND THEN
      RETURN jsonb_build_object('ok', false, 'code', 'not_found');
    END IF;

    v_booking_id := p_parent_id;

  ELSIF p_parent_type = 'product_order' THEN
    SELECT user_id, status, total_amount, currency, country
    INTO v_parent_user_id, v_parent_status, v_parent_amount,
         v_parent_currency, v_parent_country
    FROM public.product_orders
    WHERE id = p_parent_id
    FOR UPDATE;

    IF NOT FOUND THEN
      RETURN jsonb_build_object('ok', false, 'code', 'not_found');
    END IF;

    v_product_order_id := p_parent_id;

  ELSE
    RETURN jsonb_build_object('ok', false, 'code', 'invalid_parent_type');
  END IF;

  IF v_parent_user_id IS DISTINCT FROM p_user_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'forbidden');
  END IF;

  IF v_parent_status IS DISTINCT FROM 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'parent_not_payable');
  END IF;

  IF v_parent_amount IS DISTINCT FROM p_amount
     OR v_parent_currency IS DISTINCT FROM p_currency
     OR v_parent_country IS DISTINCT FROM p_country THEN
    RETURN jsonb_build_object(
      'ok', false, 'code', 'payment_details_mismatch'
    );
  END IF;

  SELECT *
  INTO v_existing
  FROM public.payments
  WHERE operation_type = 'deposit'
    AND status = 'pending'
    AND (
      (v_booking_id IS NOT NULL AND booking_id = v_booking_id)
      OR
      (v_product_order_id IS NOT NULL
       AND product_order_id = v_product_order_id)
    )
  FOR UPDATE;

  IF FOUND THEN
    IF v_existing.provider IS DISTINCT FROM 'pawapay'
       OR v_existing.amount IS DISTINCT FROM p_amount
       OR v_existing.currency IS DISTINCT FROM p_currency
       OR v_existing.country IS DISTINCT FROM p_country
       OR (
         v_existing.operator IS NOT NULL
         AND v_existing.operator IS DISTINCT FROM p_operator
       )
       OR v_existing.phone_number IS DISTINCT FROM p_phone_number
       OR v_existing.payment_method IS DISTINCT FROM p_payment_method THEN
      RETURN jsonb_build_object('ok', false, 'code', 'operation_conflict');
    END IF;

    RETURN jsonb_build_object(
      'ok', true,
      'created', false,
      'payment', to_jsonb(v_existing)
    );
  END IF;

  INSERT INTO public.payments (
    booking_id,
    product_order_id,
    provider,
    provider_reference,
    merchant_reference,
    amount,
    currency,
    country,
    operator,
    phone_number,
    payment_method,
    status,
    operation_type,
    provider_status,
    initiation_state
  ) VALUES (
    v_booking_id,
    v_product_order_id,
    'pawapay',
    p_provider_reference::TEXT,
    p_merchant_reference,
    p_amount,
    p_currency,
    p_country,
    p_operator,
    p_phone_number,
    p_payment_method,
    'pending',
    'deposit',
    'RESERVED',
    'reserved'
  )
  RETURNING * INTO v_payment;

  RETURN jsonb_build_object(
    'ok', true,
    'created', true,
    'payment', to_jsonb(v_payment)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.reserve_pawapay_deposit(
  TEXT, UUID, UUID, UUID, TEXT, NUMERIC, TEXT, TEXT, TEXT, TEXT, TEXT
) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.reserve_pawapay_deposit(
  TEXT, UUID, UUID, UUID, TEXT, NUMERIC, TEXT, TEXT, TEXT, TEXT, TEXT
) TO service_role;

-- 7. Reserve a refund against a successfully completed PawaPay deposit.
-- The original payment row is locked to serialize refund reservations for it.
CREATE OR REPLACE FUNCTION public.reserve_pawapay_refund(
  p_payment_id UUID,
  p_refund_id UUID,
  p_amount NUMERIC,
  p_idempotency_key TEXT,
  p_decimal_places INTEGER
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_original public.payments%ROWTYPE;
  v_existing public.payments%ROWTYPE;
  v_refunded NUMERIC;
  v_refund public.payments%ROWTYPE;
BEGIN
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'Refund amount must be positive'
      USING ERRCODE = '22023';
  END IF;

  IF p_idempotency_key IS NULL
     OR length(p_idempotency_key) < 1
     OR length(p_idempotency_key) > 128 THEN
    RAISE EXCEPTION 'A valid refund idempotency key is required'
      USING ERRCODE = '22023';
  END IF;

  IF p_decimal_places IS NULL
     OR p_decimal_places < 0
     OR p_decimal_places > 3
     OR p_amount <> trunc(p_amount, p_decimal_places) THEN
    RAISE EXCEPTION 'Refund amount has unsupported currency precision'
      USING ERRCODE = '22023';
  END IF;

  SELECT *
  INTO v_original
  FROM public.payments
  WHERE id = p_payment_id
  FOR UPDATE;

  IF NOT FOUND
     OR v_original.operation_type <> 'deposit'
     OR v_original.status <> 'completed'
     OR v_original.provider <> 'pawapay'
     OR v_original.provider_reference IS NULL THEN
    RAISE EXCEPTION 'Payment is not refundable'
      USING ERRCODE = '23514';
  END IF;

  SELECT *
  INTO v_existing
  FROM public.payments
  WHERE idempotency_key = p_idempotency_key
    AND operation_type = 'refund'
  FOR UPDATE;

  IF FOUND THEN
    IF v_existing.parent_payment_id IS DISTINCT FROM p_payment_id
       OR v_existing.amount IS DISTINCT FROM p_amount
       OR v_existing.currency IS DISTINCT FROM v_original.currency THEN
      RAISE EXCEPTION
        'Refund idempotency key was already used with different parameters'
        USING ERRCODE = '22023';
    END IF;

    RETURN jsonb_build_object(
      'created', false,
      'payment', to_jsonb(v_existing)
    );
  END IF;

  SELECT *
  INTO v_existing
  FROM public.payments
  WHERE parent_payment_id = p_payment_id
    AND operation_type = 'refund'
    AND status = 'pending'
  FOR UPDATE;

  IF FOUND THEN
    IF v_existing.amount = p_amount
       AND v_existing.currency = v_original.currency THEN
      RETURN jsonb_build_object(
        'created', false,
        'payment', to_jsonb(v_existing)
      );
    END IF;

    RAISE EXCEPTION 'A different refund is already pending'
      USING ERRCODE = '23505';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.payments
    WHERE parent_payment_id = p_payment_id
      AND operation_type = 'refund'
      AND currency <> v_original.currency
  ) THEN
    RAISE EXCEPTION 'Existing refund currency does not match captured payment'
      USING ERRCODE = '23514';
  END IF;

  SELECT COALESCE(SUM(amount), 0)
  INTO v_refunded
  FROM public.payments
  WHERE parent_payment_id = p_payment_id
    AND operation_type = 'refund'
    AND status IN ('pending', 'completed');

  IF v_refunded + p_amount > v_original.amount THEN
    RAISE EXCEPTION 'Refund total exceeds captured amount'
      USING ERRCODE = '23514';
  END IF;

  INSERT INTO public.payments (
    booking_id,
    product_order_id,
    provider,
    provider_reference,
    parent_payment_id,
    merchant_reference,
    transaction_id,
    amount,
    currency,
    country,
    operator,
    phone_number,
    payment_method,
    status,
    provider_status,
    operation_type,
    initiation_state,
    idempotency_key
  ) VALUES (
    v_original.booking_id,
    v_original.product_order_id,
    'pawapay',
    p_refund_id::TEXT,
    v_original.id,
    v_original.merchant_reference,
    NULL,
    p_amount,
    v_original.currency,
    v_original.country,
    v_original.operator,
    v_original.phone_number,
    v_original.payment_method,
    'pending',
    'RESERVED',
    'refund',
    'reserved',
    p_idempotency_key
  )
  RETURNING * INTO v_refund;

  RETURN jsonb_build_object(
    'created', true,
    'payment', to_jsonb(v_refund)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.reserve_pawapay_refund(
  UUID, UUID, NUMERIC, TEXT, INTEGER
) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.reserve_pawapay_refund(
  UUID, UUID, NUMERIC, TEXT, INTEGER
) TO service_role;

COMMIT;
