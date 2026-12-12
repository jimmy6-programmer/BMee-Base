-- ============================================================
-- Migration: 2026-08-11 — Product promotion support
-- ============================================================
--
-- Adds promotion fields to products and product_orders,
-- plus secure RPCs for validating/applying product promo codes.
-- Fully idempotent — safe to re-run.
-- ============================================================

-- 1. Promotion columns on products
ALTER TABLE products ADD COLUMN IF NOT EXISTS is_discount_active BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE products ADD COLUMN IF NOT EXISTS discount_type TEXT CHECK (discount_type IN ('percentage', 'fixed_amount'));
ALTER TABLE products ADD COLUMN IF NOT EXISTS discount_value NUMERIC CHECK (discount_value > 0);
ALTER TABLE products ADD COLUMN IF NOT EXISTS promo_code TEXT;
ALTER TABLE products ADD COLUMN IF NOT EXISTS start_date TIMESTAMPTZ;
ALTER TABLE products ADD COLUMN IF NOT EXISTS end_date TIMESTAMPTZ;

-- 2. Promotion tracking on product_orders
ALTER TABLE product_orders ADD COLUMN IF NOT EXISTS applied_promo_code TEXT;
ALTER TABLE product_orders ADD COLUMN IF NOT EXISTS discount_amount NUMERIC NOT NULL DEFAULT 0;
ALTER TABLE product_orders ADD COLUMN IF NOT EXISTS subtotal NUMERIC NOT NULL DEFAULT 0;

-- 3. Date constraint (idempotent via DO block)
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'products_dates_check'
      AND conrelid = 'products'::regclass
  ) THEN
    ALTER TABLE products
      ADD CONSTRAINT products_dates_check
      CHECK (end_date IS NULL OR start_date IS NULL OR end_date > start_date);
  END IF;
END $$;

-- 4. Indexes
CREATE INDEX IF NOT EXISTS idx_products_promo_code
  ON products(promo_code) WHERE promo_code IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_product_orders_applied_promo_code
  ON product_orders(applied_promo_code) WHERE applied_promo_code IS NOT NULL;

-- 5. Server-side promo validation RPC
CREATE OR REPLACE FUNCTION public.validate_product_promo_code(
  p_product_id UUID,
  p_promo_code TEXT
)
RETURNS TABLE (
  is_valid BOOLEAN,
  original_price NUMERIC,
  discount_type TEXT,
  discount_value NUMERIC,
  promo_code TEXT,
  discount_amount NUMERIC,
  discounted_price NUMERIC
) AS $$
DECLARE
  v_product products%ROWTYPE;
  v_discount_amount NUMERIC;
BEGIN
  IF p_promo_code IS NULL OR trim(p_promo_code) = '' THEN
    RETURN QUERY SELECT false, NULL::NUMERIC, NULL::TEXT, NULL::NUMERIC, NULL::TEXT, NULL::NUMERIC, NULL::NUMERIC;
    RETURN;
  END IF;

  SELECT * INTO v_product FROM products WHERE id = p_product_id;

  IF NOT FOUND THEN
    RETURN QUERY SELECT false, NULL::NUMERIC, NULL::TEXT, NULL::NUMERIC, NULL::TEXT, NULL::NUMERIC, NULL::NUMERIC;
    RETURN;
  END IF;

  IF NOT v_product.is_discount_active THEN
    RETURN QUERY SELECT false, v_product.price, NULL::TEXT, NULL::NUMERIC, NULL::TEXT, 0::NUMERIC, v_product.price;
    RETURN;
  END IF;

  IF upper(trim(v_product.promo_code)) != upper(trim(p_promo_code)) THEN
    RETURN QUERY SELECT false, v_product.price, NULL::TEXT, NULL::NUMERIC, NULL::TEXT, 0::NUMERIC, v_product.price;
    RETURN;
  END IF;

  IF v_product.discount_type IS NULL OR v_product.discount_value IS NULL OR v_product.discount_value <= 0 THEN
    RETURN QUERY SELECT false, v_product.price, NULL::TEXT, NULL::NUMERIC, NULL::TEXT, 0::NUMERIC, v_product.price;
    RETURN;
  END IF;

  IF v_product.start_date IS NOT NULL AND now() < v_product.start_date THEN
    RETURN QUERY SELECT false, v_product.price, v_product.discount_type, v_product.discount_value, v_product.promo_code, 0::NUMERIC, v_product.price;
    RETURN;
  END IF;

  IF v_product.end_date IS NOT NULL AND now() > v_product.end_date THEN
    RETURN QUERY SELECT false, v_product.price, v_product.discount_type, v_product.discount_value, v_product.promo_code, 0::NUMERIC, v_product.price;
    RETURN;
  END IF;

  IF v_product.discount_type = 'percentage' THEN
    v_discount_amount := ROUND(v_product.price * v_product.discount_value / 100, 0);
  ELSE
    v_discount_amount := ROUND(least(v_product.discount_value, v_product.price), 0);
  END IF;

  RETURN QUERY SELECT
    true,
    ROUND(v_product.price, 0),
    v_product.discount_type,
    v_product.discount_value,
    v_product.promo_code,
    v_discount_amount,
    ROUND(v_product.price - v_discount_amount, 0);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 6. Server-side order creation with promo validation RPC
CREATE OR REPLACE FUNCTION public.create_validated_product_order(
  p_user_id UUID,
  p_product_id UUID,
  p_quantity INT,
  p_promo_code TEXT DEFAULT NULL,
  p_currency TEXT DEFAULT 'RWF',
  p_country TEXT DEFAULT 'RW',
  p_payment_method TEXT DEFAULT 'mobile_money'
)
RETURNS UUID AS $$
DECLARE
  v_product products%ROWTYPE;
  v_discount_amount NUMERIC := 0;
  v_subtotal NUMERIC;
  v_total_amount NUMERIC;
  v_order_id UUID;
  v_now TIMESTAMPTZ := now();
BEGIN
  IF p_quantity <= 0 THEN
    RAISE EXCEPTION 'Quantity must be greater than 0';
  END IF;

  SELECT * INTO v_product FROM products WHERE id = p_product_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product not found';
  END IF;

  IF NOT v_product.is_active THEN
    RAISE EXCEPTION 'Product is not active';
  END IF;

  v_subtotal := ROUND(v_product.price * p_quantity, 0);

  IF p_promo_code IS NOT NULL AND trim(p_promo_code) != '' THEN
    IF NOT v_product.is_discount_active THEN
      RAISE EXCEPTION 'Promo code not applicable: discount not active for this product';
    END IF;

    IF upper(trim(v_product.promo_code)) != upper(trim(p_promo_code)) THEN
      RAISE EXCEPTION 'Invalid promo code';
    END IF;

    IF v_product.discount_type IS NULL OR v_product.discount_value IS NULL OR v_product.discount_value <= 0 THEN
      RAISE EXCEPTION 'Promo code not applicable: invalid discount configuration';
    END IF;

    IF v_product.start_date IS NOT NULL AND now() < v_product.start_date THEN
      RAISE EXCEPTION 'Promo code not yet active';
    END IF;

    IF v_product.end_date IS NOT NULL AND now() > v_product.end_date THEN
      RAISE EXCEPTION 'Promo code has expired';
    END IF;

    IF v_product.discount_type = 'percentage' THEN
      v_discount_amount := ROUND(v_product.price * p_quantity * v_product.discount_value / 100, 0);
    ELSE
      v_discount_amount := ROUND(least(v_product.discount_value * p_quantity, v_subtotal), 0);
    END IF;
  END IF;

  v_total_amount := ROUND(v_subtotal - v_discount_amount, 0);

  INSERT INTO product_orders (
    user_id, total_amount, currency, country, payment_method, status,
    created_at, updated_at, applied_promo_code, discount_amount, subtotal
  ) VALUES (
    p_user_id, v_total_amount, p_currency, p_country, p_payment_method, 'pending',
    v_now, v_now,
    CASE WHEN p_promo_code IS NOT NULL AND trim(p_promo_code) != '' THEN upper(trim(p_promo_code)) ELSE NULL END,
    v_discount_amount,
    v_subtotal
  ) RETURNING id INTO v_order_id;

  INSERT INTO product_order_items (
    order_id, product_id, quantity, unit_price, subtotal
  ) VALUES (
    v_order_id, p_product_id, p_quantity, ROUND(v_product.price, 0), v_subtotal
  );

  RETURN v_order_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
