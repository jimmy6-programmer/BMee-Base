-- Preserve transaction-specific delivery details while retaining profile
-- address fallback for older clients and direct inserts that omit them.

-- The previous delivery-columns migration added this placeholder default.
-- It is not a usable address and prevents the trigger from falling back to
-- the customer's saved address when an insert omits delivery_address.
ALTER TABLE public.product_orders
  ALTER COLUMN delivery_address DROP DEFAULT;

-- Replace the old seven-argument RPC rather than leaving an overloaded
-- function whose optional parameters could make PostgREST resolution
-- ambiguous.
DROP FUNCTION IF EXISTS public.create_validated_product_order(
  UUID, UUID, INT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT
);
DROP FUNCTION IF EXISTS public.create_validated_product_order(
  UUID, UUID, INT, TEXT, TEXT, TEXT, TEXT
);

CREATE FUNCTION public.create_validated_product_order(
  p_user_id UUID,
  p_product_id UUID,
  p_quantity INT,
  p_promo_code TEXT DEFAULT NULL,
  p_currency TEXT DEFAULT 'RWF',
  p_country TEXT DEFAULT 'RW',
  p_payment_method TEXT DEFAULT 'mobile_money',
  p_delivery_address TEXT DEFAULT NULL,
  p_delivery_city TEXT DEFAULT NULL,
  p_delivery_notes TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_product public.products%ROWTYPE;
  v_discount_amount NUMERIC := 0;
  v_subtotal NUMERIC;
  v_total_amount NUMERIC;
  v_order_id UUID;
  v_now TIMESTAMPTZ := now();
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role'
     AND auth.uid() IS DISTINCT FROM p_user_id THEN
    RAISE EXCEPTION 'User is not authenticated to create this order'
      USING ERRCODE = '42501';
  END IF;

  IF p_quantity <= 0 THEN
    RAISE EXCEPTION 'Quantity must be greater than 0';
  END IF;

  SELECT * INTO v_product FROM public.products WHERE id = p_product_id;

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

    IF v_product.discount_type IS NULL
       OR v_product.discount_value IS NULL
       OR v_product.discount_value <= 0 THEN
      RAISE EXCEPTION 'Promo code not applicable: invalid discount configuration';
    END IF;

    IF v_product.start_date IS NOT NULL AND now() < v_product.start_date THEN
      RAISE EXCEPTION 'Promo code not yet active';
    END IF;

    IF v_product.end_date IS NOT NULL AND now() > v_product.end_date THEN
      RAISE EXCEPTION 'Promo code has expired';
    END IF;

    IF v_product.discount_type = 'percentage' THEN
      v_discount_amount :=
        ROUND(v_product.price * p_quantity * v_product.discount_value / 100, 0);
    ELSE
      v_discount_amount :=
        ROUND(least(v_product.discount_value * p_quantity, v_subtotal), 0);
    END IF;
  END IF;

  v_total_amount := ROUND(v_subtotal - v_discount_amount, 0);

  INSERT INTO public.product_orders (
    user_id, total_amount, currency, country, payment_method, status,
    created_at, updated_at, applied_promo_code, discount_amount, subtotal,
    delivery_address, delivery_city, delivery_notes
  ) VALUES (
    p_user_id, v_total_amount, p_currency, p_country, p_payment_method, 'pending',
    v_now, v_now,
    CASE
      WHEN p_promo_code IS NOT NULL AND trim(p_promo_code) != ''
      THEN upper(trim(p_promo_code))
      ELSE NULL
    END,
    v_discount_amount,
    v_subtotal,
    p_delivery_address,
    p_delivery_city,
    p_delivery_notes
  ) RETURNING id INTO v_order_id;

  INSERT INTO public.product_order_items (
    order_id, product_id, quantity, unit_price, subtotal
  ) VALUES (
    v_order_id, p_product_id, p_quantity, ROUND(v_product.price, 0), v_subtotal
  );

  RETURN v_order_id;
END;
$$;

REVOKE ALL ON FUNCTION public.create_validated_product_order(
  UUID, UUID, INT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_validated_product_order(
  UUID, UUID, INT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT
) TO authenticated, service_role;

-- Resolve each transaction field independently: a supplied value wins, and
-- only a missing value falls back to the user's saved profile.
CREATE OR REPLACE FUNCTION public.enforce_delivery_address()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_profile_address TEXT;
  v_profile_city    TEXT;
  v_profile_notes   TEXT;
  v_action          TEXT;
BEGIN
  v_action := CASE TG_TABLE_NAME
    WHEN 'bookings'       THEN 'book a service'
    WHEN 'product_orders' THEN 'place an order'
    ELSE 'continue'
  END;

  SELECT u.delivery_address, u.city, u.address_notes
    INTO v_profile_address, v_profile_city, v_profile_notes
  FROM public.users u
  WHERE u.id = NEW.user_id;

  NEW.delivery_address :=
    COALESCE(NULLIF(btrim(NEW.delivery_address), ''),
             NULLIF(btrim(v_profile_address), ''));
  NEW.delivery_city :=
    COALESCE(NULLIF(btrim(NEW.delivery_city), ''),
             NULLIF(btrim(v_profile_city), ''));
  IF NEW.delivery_notes IS NULL THEN
    NEW.delivery_notes := NULLIF(btrim(v_profile_notes), '');
  ELSE
    NEW.delivery_notes := NULLIF(btrim(NEW.delivery_notes), '');
  END IF;

  IF NEW.delivery_address IS NULL THEN
    RAISE EXCEPTION
      'A delivery address is required to %. Add your delivery address in your profile before continuing.',
      v_action
      USING ERRCODE = 'P0001';
  END IF;

  IF NEW.delivery_city IS NULL THEN
    RAISE EXCEPTION
      'A delivery city is required to %. Add a city to this transaction or your profile before continuing.',
      v_action
      USING ERRCODE = 'P0001';
  END IF;

  RETURN NEW;
END;
$$;

-- Trigger definitions and existing RLS policies remain unchanged. Recreating
-- the function updates the behavior for both existing address triggers.
