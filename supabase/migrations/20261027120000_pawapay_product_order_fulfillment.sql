BEGIN;

CREATE TABLE public.product_order_fulfillments (
  order_id UUID PRIMARY KEY REFERENCES public.product_orders(id) ON DELETE RESTRICT,
  payment_id UUID NOT NULL UNIQUE REFERENCES public.payments(id) ON DELETE RESTRICT,
  status TEXT NOT NULL CHECK (
    status IN ('fulfilled', 'out_of_stock', 'cancelled')
  ),
  refund_status TEXT NOT NULL CHECK (
    refund_status IN (
      'not_required', 'pending', 'initiated', 'completed', 'failed'
    )
  ),
  refund_reference TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.product_order_fulfillments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.product_order_fulfillments FROM PUBLIC, anon, authenticated;
GRANT SELECT, UPDATE ON public.product_order_fulfillments TO service_role;

CREATE INDEX product_order_fulfillments_refund_queue
  ON public.product_order_fulfillments (created_at)
  WHERE status IN ('out_of_stock', 'cancelled')
    AND refund_status = 'pending';

CREATE OR REPLACE FUNCTION public.require_product_order_items_pending()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order_status TEXT;
BEGIN
  IF TG_OP = 'DELETE' THEN
    SELECT status
    INTO v_order_status
    FROM public.product_orders
    WHERE id = OLD.order_id
    FOR UPDATE;

    IF NOT FOUND OR v_order_status <> 'pending' THEN
      RAISE EXCEPTION 'Product order items can only change while the order is pending';
    END IF;
    RETURN OLD;
  END IF;

  IF TG_OP = 'UPDATE' AND OLD.order_id <> NEW.order_id THEN
    RAISE EXCEPTION 'Product order items cannot be moved to another order';
  END IF;

  SELECT status
  INTO v_order_status
  FROM public.product_orders
  WHERE id = NEW.order_id
  FOR UPDATE;

  IF NOT FOUND OR v_order_status <> 'pending' THEN
    RAISE EXCEPTION 'Product order items can only change while the order is pending';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS product_order_items_pending_guard
  ON public.product_order_items;
CREATE TRIGGER product_order_items_pending_guard
  BEFORE INSERT OR UPDATE OR DELETE ON public.product_order_items
  FOR EACH ROW
  EXECUTE FUNCTION public.require_product_order_items_pending();

CREATE OR REPLACE FUNCTION public.fulfill_pawapay_product_order(
  p_payment_id UUID
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_payment public.payments%ROWTYPE;
  v_existing public.product_order_fulfillments%ROWTYPE;
  v_order_status TEXT;
  v_product_id UUID;
  v_item RECORD;
  v_stock_quantity INTEGER;
  v_has_items BOOLEAN := FALSE;
  v_out_of_stock BOOLEAN := FALSE;
BEGIN
  SELECT *
  INTO v_payment
  FROM public.payments
  WHERE id = p_payment_id
  FOR UPDATE;

  IF NOT FOUND OR v_payment.provider <> 'pawapay'
     OR v_payment.operation_type <> 'deposit'
     OR v_payment.status <> 'completed'
     OR v_payment.product_order_id IS NULL THEN
    RAISE EXCEPTION 'Payment is not a completed pawaPay product deposit';
  END IF;

  SELECT status
  INTO v_order_status
  FROM public.product_orders
  WHERE id = v_payment.product_order_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product order for payment does not exist';
  END IF;

  SELECT *
  INTO v_existing
  FROM public.product_order_fulfillments
  WHERE order_id = v_payment.product_order_id
  FOR UPDATE;

  IF FOUND THEN
    IF v_existing.payment_id <> p_payment_id THEN
      RAISE EXCEPTION 'Product order was fulfilled by a different payment';
    END IF;
    RETURN v_existing.status;
  END IF;

  IF v_order_status NOT IN ('pending', 'paid') THEN
    INSERT INTO public.product_order_fulfillments (
      order_id, payment_id, status, refund_status
    )
    VALUES (
      v_payment.product_order_id, p_payment_id, 'cancelled', 'pending'
    );
    RETURN 'cancelled';
  END IF;

  FOR v_product_id IN
    SELECT DISTINCT product_id
    FROM public.product_order_items
    WHERE order_id = v_payment.product_order_id
    ORDER BY product_id
  LOOP
    v_has_items := TRUE;
    PERFORM 1
    FROM public.products
    WHERE id = v_product_id
    FOR UPDATE;
  END LOOP;

  IF NOT v_has_items THEN
    v_out_of_stock := TRUE;
  ELSE
    FOR v_item IN
      SELECT product_id, SUM(quantity)::INTEGER AS quantity
      FROM public.product_order_items
      WHERE order_id = v_payment.product_order_id
      GROUP BY product_id
      ORDER BY product_id
    LOOP
      SELECT stock_quantity
      INTO v_stock_quantity
      FROM public.products
      WHERE id = v_item.product_id;

      IF NOT FOUND OR v_stock_quantity < v_item.quantity THEN
        v_out_of_stock := TRUE;
        EXIT;
      END IF;
    END LOOP;
  END IF;

  IF v_out_of_stock THEN
    INSERT INTO public.product_order_fulfillments (
      order_id, payment_id, status, refund_status
    )
    VALUES (
      v_payment.product_order_id, p_payment_id, 'out_of_stock', 'pending'
    );
    UPDATE public.product_orders
    SET status = 'cancelled', updated_at = now()
    WHERE id = v_payment.product_order_id
      AND status IN ('pending', 'paid');
    RETURN 'out_of_stock';
  END IF;

  FOR v_item IN
    SELECT product_id, SUM(quantity)::INTEGER AS quantity
    FROM public.product_order_items
    WHERE order_id = v_payment.product_order_id
    GROUP BY product_id
    ORDER BY product_id
  LOOP
    UPDATE public.products
    SET stock_quantity = stock_quantity - v_item.quantity,
        updated_at = now()
    WHERE id = v_item.product_id;
  END LOOP;

  INSERT INTO public.product_order_fulfillments (
    order_id, payment_id, status, refund_status
  )
  VALUES (
    v_payment.product_order_id, p_payment_id, 'fulfilled', 'not_required'
  );
  RETURN 'fulfilled';
END;
$$;

REVOKE ALL ON FUNCTION public.fulfill_pawapay_product_order(UUID)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fulfill_pawapay_product_order(UUID)
  TO service_role;

CREATE OR REPLACE FUNCTION public.fulfill_pawapay_product_order_after_payment()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  PERFORM public.fulfill_pawapay_product_order(NEW.id);
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS payments_fulfill_product_order ON public.payments;
CREATE TRIGGER payments_fulfill_product_order
  AFTER INSERT OR UPDATE OF status ON public.payments
  FOR EACH ROW
  WHEN (
    NEW.provider = 'pawapay'
    AND NEW.operation_type = 'deposit'
    AND NEW.status = 'completed'
    AND NEW.product_order_id IS NOT NULL
  )
  EXECUTE FUNCTION public.fulfill_pawapay_product_order_after_payment();

COMMIT;
