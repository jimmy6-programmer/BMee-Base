-- ============================================================
-- Migration: 20261125120002 — Update product order transition rules and add cash payment recording
-- ============================================================
--
-- 1. Redefines update_product_order_status() to:
--    - Lock order row with FOR UPDATE
--    - Support pending -> processing for mobile-money (only if payment_status = 'paid')
--    - Support pending -> processing for cash (payment_status may remain pending)
--    - Atomic COD stock deduction with conditional update
--    - COD fulfillment handling: skip only valid COD fulfillment; reject invalid
--    - Mobile-money: verify valid PawaPay fulfilled record
--    - Allow pending -> cancelled (cancellation before shipment)
--    - COD stock restoration on cancellation from processing
--    - Preserve legacy paid -> processing and paid -> cancelled paths
--    - Does NOT manually insert history (trigger handles it)
--    - Sets transaction-local flag for trigger to allow pending->processing
-- 2. Creates record_cash_product_order_payment() for admin cash collection after delivery.
-- 3. Updates private.enforce_bmee_product_order_status_transition() to allow
--    pending -> processing only when the validated RPC path is active.
-- ============================================================

BEGIN;

-- ============================================================
-- 1. update_product_order_status() RPC
-- ============================================================

CREATE OR REPLACE FUNCTION public.update_product_order_status(
  p_order_id UUID,
  p_new_status TEXT,
  p_reason TEXT DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_current_status TEXT;
  v_payment_method TEXT;
  v_payment_status TEXT;
  v_item RECORD;
  v_stock_quantity INTEGER;
  v_has_items BOOLEAN := FALSE;
  v_out_of_stock BOOLEAN := FALSE;
  v_valid_cod_fulfillment BOOLEAN := FALSE;
  v_any_fulfillment BOOLEAN := FALSE;
  v_valid_pawapay_fulfillment BOOLEAN := FALSE;
  v_fulfillment_updated INTEGER := 0;
  v_prev_flag TEXT;
BEGIN
  -- Admin only
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Unauthorized: admin role required'
      USING ERRCODE = '42501';
  END IF;

  -- Lock the order row
  SELECT status, payment_method, payment_status
    INTO v_current_status, v_payment_method, v_payment_status
    FROM public.product_orders
    WHERE id = p_order_id
    FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product order not found: %', p_order_id
      USING ERRCODE = 'P0001';
  END IF;

  -- Validate transitions
  IF p_new_status = 'processing' THEN
    IF v_current_status = 'paid' THEN
      -- Legacy path: already marked paid (fulfillment status)
    ELSIF v_current_status = 'pending' THEN
      IF v_payment_method = 'cash' THEN
        -- COD: processing allowed; stock deducted below
      ELSIF v_payment_method = 'mobile_money' AND v_payment_status = 'paid' THEN
        -- Mobile money paid: verify valid PawaPay fulfilled record
        SELECT EXISTS (
          SELECT 1
          FROM public.product_order_fulfillments f
          JOIN public.payments p ON p.id = f.payment_id
          WHERE f.order_id = p_order_id
            AND f.status = 'fulfilled'
            AND f.payment_id IS NOT NULL
            AND p.product_order_id = p_order_id
            AND p.provider = 'pawapay'
            AND p.operation_type = 'deposit'
            AND p.status = 'completed'
        ) INTO v_valid_pawapay_fulfillment;
        IF NOT v_valid_pawapay_fulfillment THEN
          RAISE EXCEPTION 'No valid PawaPay fulfillment record found for paid order'
            USING ERRCODE = 'P0005';
        END IF;
      ELSE
        RAISE EXCEPTION 'Cannot process unpaid order (payment_status = %)', v_payment_status
          USING ERRCODE = 'P0003';
      END IF;
    ELSE
      RAISE EXCEPTION 'Cannot set product order to processing from status %', v_current_status
        USING ERRCODE = 'P0003';
    END IF;

  ELSIF p_new_status = 'shipped' THEN
    IF v_current_status <> 'processing' THEN
      RAISE EXCEPTION 'Cannot ship product order from status %', v_current_status
        USING ERRCODE = 'P0003';
    END IF;

  ELSIF p_new_status = 'delivered' THEN
    IF v_current_status <> 'shipped' THEN
      RAISE EXCEPTION 'Cannot deliver product order from status %', v_current_status
        USING ERRCODE = 'P0003';
    END IF;

  ELSIF p_new_status = 'cancelled' THEN
    IF v_current_status NOT IN ('pending', 'paid', 'processing') THEN
      RAISE EXCEPTION 'Cannot cancel product order from status % (cancellation only before shipment)', v_current_status
        USING ERRCODE = 'P0003';
    END IF;

  ELSE
    RAISE EXCEPTION 'Invalid target status %', p_new_status
      USING ERRCODE = 'P0004';
  END IF;

  -- No-op if status unchanged
  IF v_current_status = p_new_status THEN
    RETURN;
  END IF;

  -- COD stock deduction when transitioning pending -> processing
  IF p_new_status = 'processing' AND v_current_status = 'pending' AND v_payment_method = 'cash' THEN
    -- Check for any existing fulfillment
    SELECT EXISTS (
      SELECT 1 FROM public.product_order_fulfillments
      WHERE order_id = p_order_id
    ) INTO v_any_fulfillment;

    -- Check for valid COD fulfillment
    SELECT EXISTS (
      SELECT 1 FROM public.product_order_fulfillments
      WHERE order_id = p_order_id
        AND status = 'fulfilled'
        AND payment_id IS NULL
    ) INTO v_valid_cod_fulfillment;

    IF v_any_fulfillment AND NOT v_valid_cod_fulfillment THEN
      RAISE EXCEPTION 'Existing fulfillment record is not a valid COD fulfillment'
        USING ERRCODE = 'P0007';
    END IF;

    IF NOT v_valid_cod_fulfillment THEN
      -- Verify order has items
      SELECT EXISTS (
        SELECT 1 FROM public.product_order_items
        WHERE order_id = p_order_id
      ) INTO v_has_items;

      IF NOT v_has_items THEN
        RAISE EXCEPTION 'Order has no items'
          USING ERRCODE = 'P0006';
      END IF;

      -- Lock products in deterministic product-ID order and deduct stock
      FOR v_item IN
        SELECT product_id, SUM(quantity)::INTEGER AS quantity
        FROM public.product_order_items
        WHERE order_id = p_order_id
        GROUP BY product_id
        ORDER BY product_id
      LOOP
        -- Lock product row
        PERFORM 1
        FROM public.products
        WHERE id = v_item.product_id
        FOR UPDATE;

        -- Conditional update: only succeeds if sufficient stock
        UPDATE public.products
          SET stock_quantity = stock_quantity - v_item.quantity,
              updated_at = now()
        WHERE id = v_item.product_id
          AND stock_quantity >= v_item.quantity;

        IF NOT FOUND THEN
          RAISE EXCEPTION 'Insufficient stock for product %', v_item.product_id
            USING ERRCODE = 'P0006';
        END IF;
      END LOOP;

      -- Create exactly one COD fulfillment record with NULL payment_id
      INSERT INTO public.product_order_fulfillments (
        order_id, payment_id, status, refund_status
      )
      VALUES (
        p_order_id, NULL, 'fulfilled', 'not_required'
      );
    END IF;
  END IF;

  -- COD stock restoration when cancelling from processing
  IF p_new_status = 'cancelled' AND v_current_status = 'processing' AND v_payment_method = 'cash' THEN
    -- Check if COD fulfillment exists and is fulfilled with NULL payment_id
    SELECT EXISTS (
      SELECT 1 FROM public.product_order_fulfillments
      WHERE order_id = p_order_id
        AND status = 'fulfilled'
        AND payment_id IS NULL
    ) INTO v_valid_cod_fulfillment;

    IF v_valid_cod_fulfillment THEN
      -- Conditional update: only succeeds if still fulfilled with NULL payment_id
      UPDATE public.product_order_fulfillments
        SET status = 'cancelled', updated_at = now()
      WHERE order_id = p_order_id
        AND status = 'fulfilled'
        AND payment_id IS NULL;

      GET DIAGNOSTICS v_fulfillment_updated = ROW_COUNT;

      IF v_fulfillment_updated > 0 THEN
        -- Restore stock from product_order_items
        FOR v_item IN
          SELECT product_id, SUM(quantity)::INTEGER AS quantity
          FROM public.product_order_items
          WHERE order_id = p_order_id
          GROUP BY product_id
          ORDER BY product_id
        LOOP
          UPDATE public.products
            SET stock_quantity = stock_quantity + v_item.quantity,
                updated_at = now()
          WHERE id = v_item.product_id;
        END LOOP;
      END IF;
    END IF;
  END IF;

  -- Set transaction-local flag so the trigger allows pending -> processing.
  -- Capture previous value, set immediately before the update, restore after.
  IF p_new_status = 'processing' AND v_current_status = 'pending' THEN
    v_prev_flag := current_setting('app.bmee_validated_product_order_transition', true);
    PERFORM set_config('app.bmee_validated_product_order_transition', 'true', true);
  END IF;

  -- Perform the status update
  UPDATE public.product_orders
    SET status = p_new_status,
        updated_at = timezone('utc', now())
  WHERE id = p_order_id;

  -- Restore previous flag value immediately after the update
  IF p_new_status = 'processing' AND v_current_status = 'pending' THEN
    PERFORM set_config('app.bmee_validated_product_order_transition', COALESCE(v_prev_flag, ''), true);
  END IF;

END;
$$;

REVOKE ALL ON FUNCTION public.update_product_order_status(UUID, TEXT, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.update_product_order_status(UUID, TEXT, TEXT) FROM anon;
GRANT EXECUTE ON FUNCTION public.update_product_order_status(UUID, TEXT, TEXT) TO authenticated;

-- ============================================================
-- 2. record_cash_product_order_payment() RPC
-- ============================================================

CREATE OR REPLACE FUNCTION public.record_cash_product_order_payment(
  p_order_id UUID,
  p_reason TEXT DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_payment_method TEXT;
  v_payment_status TEXT;
  v_order_status TEXT;
  v_total_amount NUMERIC;
  v_currency TEXT;
  v_country TEXT;
  v_existing_payment UUID;
BEGIN
  -- Admin only
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Unauthorized: admin role required'
      USING ERRCODE = '42501';
  END IF;

  -- Lock the order row
  SELECT payment_method, payment_status, status, total_amount, currency, country
    INTO v_payment_method, v_payment_status, v_order_status, v_total_amount, v_currency, v_country
    FROM public.product_orders
    WHERE id = p_order_id
    FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product order not found: %', p_order_id
      USING ERRCODE = 'P0001';
  END IF;

  -- Accept only cash (reject NULL as well as non-cash)
  IF v_payment_method IS DISTINCT FROM 'cash' THEN
    RAISE EXCEPTION 'Order is not a cash order'
      USING ERRCODE = 'P0002';
  END IF;

  -- Require delivered status
  IF v_order_status <> 'delivered' THEN
    RAISE EXCEPTION 'Cash payment can only be recorded after delivery (current status: %)', v_order_status
      USING ERRCODE = 'P0004';
  END IF;

  -- Check for existing completed cash payment (idempotency)
  SELECT id INTO v_existing_payment
  FROM public.payments
  WHERE product_order_id = p_order_id
    AND payment_method = 'cash'
    AND provider = 'cash'
    AND status = 'completed'
    AND operation_type = 'deposit'
  LIMIT 1;

  IF v_existing_payment IS NOT NULL THEN
    -- Already recorded; ensure payment_status is paid
    UPDATE public.product_orders
      SET payment_status = 'paid', updated_at = timezone('utc', now())
    WHERE id = p_order_id
      AND payment_status IS DISTINCT FROM 'paid';
    RETURN;
  END IF;

  -- Reject already-paid orders without existing payment record
  IF v_payment_status = 'paid' THEN
    RAISE EXCEPTION 'Order payment already recorded'
      USING ERRCODE = 'P0003';
  END IF;

  -- Create auditable payment record
  INSERT INTO public.payments (
    product_order_id,
    amount,
    currency,
    country,
    payment_method,
    provider,
    status,
    operation_type,
    provider_status,
    completed_at,
    idempotency_key
  ) VALUES (
    p_order_id,
    v_total_amount,
    v_currency,
    v_country,
    'cash',
    'cash',
    'completed',
    'deposit',
    'completed',
    timezone('utc', now()),
    format('cash_product_order_payment_%s', p_order_id)
  );

  -- Set payment_status = 'paid' exactly once
  UPDATE public.product_orders
    SET payment_status = 'paid', updated_at = timezone('utc', now())
  WHERE id = p_order_id
    AND payment_status IS DISTINCT FROM 'paid';

END;
$$;

REVOKE ALL ON FUNCTION public.record_cash_product_order_payment(UUID, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.record_cash_product_order_payment(UUID, TEXT) FROM anon;
GRANT EXECUTE ON FUNCTION public.record_cash_product_order_payment(UUID, TEXT) TO authenticated;

-- ============================================================
-- 3. Update status enforcement trigger function
-- ============================================================
-- Production has trigger trg_bmee_enforce_product_order_status_transition
-- backed by private.enforce_bmee_product_order_status_transition().
-- This function is replaced (not the trigger) to allow pending -> processing
-- ONLY when the transaction-local flag is set by the validated RPC.
--
-- The trigger itself remains attached; only its function is replaced.

CREATE OR REPLACE FUNCTION private.enforce_bmee_product_order_status_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_validated BOOLEAN;
BEGIN
  -- If status is unchanged, allow
  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN
    RETURN NEW;
  END IF;

  -- Admin transitions (existing rules)
  IF public.is_admin() THEN
    -- Existing allowed transitions
    IF OLD.status = 'paid' AND NEW.status = 'processing' THEN
      RETURN NEW;
    END IF;
    IF OLD.status = 'processing' AND NEW.status = 'shipped' THEN
      RETURN NEW;
    END IF;
    IF OLD.status = 'shipped' AND NEW.status = 'delivered' THEN
      RETURN NEW;
    END IF;
    IF OLD.status IN ('pending', 'paid', 'processing') AND NEW.status = 'cancelled' THEN
      RETURN NEW;
    END IF;

    -- NEW: pending -> processing only via validated RPC path
    IF OLD.status = 'pending' AND NEW.status = 'processing' THEN
      v_validated := COALESCE(
        NULLIF(current_setting('app.bmee_validated_product_order_transition', true), ''),
        'false'
      )::boolean;
      IF v_validated THEN
        RETURN NEW;
      END IF;
      RAISE EXCEPTION 'Direct admin update cannot transition pending to processing; use update_product_order_status() RPC'
        USING ERRCODE = '42501';
    END IF;

    -- Reject all other admin transitions
    RAISE EXCEPTION 'Invalid product order status transition: % -> %', OLD.status, NEW.status
      USING ERRCODE = 'P0003';
  END IF;

  -- Trusted backend transitions (preserve original production behavior):
  -- The original production function uses auth.uid() IS NULL to identify
  -- trusted backend/service-role callers. This is preserved exactly.
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;

  -- Reject all other transitions
  RAISE EXCEPTION 'Unauthorized product order status transition: % -> %', OLD.status, NEW.status
    USING ERRCODE = '42501';
END;
$$;

COMMIT;
