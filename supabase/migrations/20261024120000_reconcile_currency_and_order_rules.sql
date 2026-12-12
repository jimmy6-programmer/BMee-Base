
-- BMee: reconcile product currency rules and USD-aware pricing.
-- Do not use this migration to modify pawaPay payment lifecycle logic.
-- The existing delivery-address triggers must remain enabled.

BEGIN;

-- 1. Define supported product country/currency pairs.
CREATE OR REPLACE FUNCTION public.is_supported_product_currency(
    p_country TEXT,
    p_currency TEXT
)
RETURNS BOOLEAN
LANGUAGE SQL
IMMUTABLE
PARALLEL SAFE
AS $$
    SELECT
        (p_country = 'RW' AND p_currency = 'RWF')
        OR (p_country = 'CM' AND p_currency = 'XAF')
        OR (p_country = 'KE' AND p_currency = 'KES')
        OR (p_country = 'UG' AND p_currency = 'UGX')
        OR (p_country = 'TZ' AND p_currency = 'TZS')
        OR (p_country = 'CD' AND p_currency IN ('CDF', 'USD'))
        OR (p_country = 'GH' AND p_currency = 'GHS')
        OR (p_country = 'CI' AND p_currency = 'XOF')
        OR (p_country = 'NG' AND p_currency = 'NGN')
        OR (p_country = 'SN' AND p_currency = 'XOF')
        OR (p_country = 'ZM' AND p_currency = 'ZMW')
        OR (p_country = 'MW' AND p_currency = 'MWK')
        OR (p_country = 'BJ' AND p_currency = 'XOF')
        OR (p_country = 'GA' AND p_currency = 'XAF')
        OR (p_country = 'CG' AND p_currency = 'XAF')
        OR (p_country = 'SL' AND p_currency = 'SLE');
$$;

-- USD uses cents. Other supported currencies retain zero-decimal pricing.
CREATE OR REPLACE FUNCTION public.product_currency_decimal_places(
    p_currency TEXT
)
RETURNS INTEGER
LANGUAGE SQL
IMMUTABLE
PARALLEL SAFE
AS $$
    SELECT CASE WHEN p_currency = 'USD' THEN 2 ELSE 0 END;
$$;

-- PostgreSQL may evaluate these functions for CHECK constraints as app users.
GRANT EXECUTE ON FUNCTION
    public.is_supported_product_currency(TEXT, TEXT) TO PUBLIC;

GRANT EXECUTE ON FUNCTION
    public.product_currency_decimal_places(TEXT) TO PUBLIC;


-- 2. Replace independent country/currency constraints with a pair check.
ALTER TABLE public.product_orders
    DROP CONSTRAINT IF EXISTS product_orders_country_check;

ALTER TABLE public.product_orders
    DROP CONSTRAINT IF EXISTS product_orders_currency_check;

ALTER TABLE public.product_orders
    DROP CONSTRAINT IF EXISTS product_orders_country_currency_check;

ALTER TABLE public.product_orders
    ADD CONSTRAINT product_orders_country_currency_check
    CHECK (
        public.is_supported_product_currency(country, currency)
    ) NOT VALID;


-- 3. Replace the old two-argument promo RPC with a quantity-aware version.
-- Check dependencies before executing this migration in production:
-- DROP FUNCTION will fail if another database object depends on the old RPC.
DROP FUNCTION IF EXISTS public.validate_product_promo_code(UUID, TEXT);

CREATE FUNCTION public.validate_product_promo_code(
    p_product_id UUID,
    p_promo_code TEXT,
    p_quantity INT DEFAULT 1
)
RETURNS TABLE (
    is_valid BOOLEAN,
    original_price NUMERIC,
    discount_type TEXT,
    discount_value NUMERIC,
    promo_code TEXT,
    discount_amount NUMERIC,
    discounted_price NUMERIC
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_product public.products%ROWTYPE;
    v_decimal_places INTEGER;
    v_unit_price NUMERIC;
    v_subtotal NUMERIC;
    v_discount_amount NUMERIC := 0;
BEGIN
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Quantity must be greater than 0'
            USING ERRCODE = '22023';
    END IF;

    IF p_promo_code IS NULL OR trim(p_promo_code) = '' THEN
        RETURN QUERY
        SELECT false, NULL::NUMERIC, NULL::TEXT, NULL::NUMERIC,
               NULL::TEXT, NULL::NUMERIC, NULL::NUMERIC;
        RETURN;
    END IF;

    SELECT p.*
      INTO v_product
      FROM public.products AS p
     WHERE p.id = p_product_id;

    IF NOT FOUND
       OR NOT public.is_supported_product_currency(
           v_product.country, v_product.currency
       ) THEN
        RETURN QUERY
        SELECT false, NULL::NUMERIC, NULL::TEXT, NULL::NUMERIC,
               NULL::TEXT, NULL::NUMERIC, NULL::NUMERIC;
        RETURN;
    END IF;

    v_decimal_places :=
        public.product_currency_decimal_places(v_product.currency);

    v_unit_price := round(v_product.price, v_decimal_places);
    v_subtotal := round(
        v_unit_price * p_quantity, v_decimal_places
    );

    IF NOT v_product.is_discount_active
       OR upper(trim(v_product.promo_code))
          IS DISTINCT FROM upper(trim(p_promo_code))
       OR v_product.discount_type IS NULL
       OR v_product.discount_value IS NULL
       OR v_product.discount_value <= 0
       OR (v_product.start_date IS NOT NULL
           AND now() < v_product.start_date)
       OR (v_product.end_date IS NOT NULL
           AND now() > v_product.end_date) THEN
        RETURN QUERY
        SELECT false, v_subtotal, v_product.discount_type,
               v_product.discount_value, v_product.promo_code,
               0::NUMERIC, v_subtotal;
        RETURN;
    END IF;

    IF v_product.discount_type = 'percentage' THEN
        v_discount_amount := round(
            v_subtotal * v_product.discount_value / 100,
            v_decimal_places
        );
    ELSIF v_product.discount_type = 'fixed_amount' THEN
        v_discount_amount := round(
            least(
                v_product.discount_value * p_quantity,
                v_subtotal
            ),
            v_decimal_places
        );
    ELSE
        RETURN QUERY
        SELECT false, v_subtotal, v_product.discount_type,
               v_product.discount_value, v_product.promo_code,
               0::NUMERIC, v_subtotal;
        RETURN;
    END IF;

    RETURN QUERY
    SELECT true, v_subtotal, v_product.discount_type,
           v_product.discount_value, v_product.promo_code,
           v_discount_amount,
           round(v_subtotal - v_discount_amount, v_decimal_places);
END;
$$;

-- The mobile app needs authenticated access; anonymous access is not allowed.
REVOKE ALL ON FUNCTION
    public.validate_product_promo_code(UUID, TEXT, INT)
    FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
    public.validate_product_promo_code(UUID, TEXT, INT)
    TO authenticated, service_role;


-- 4. Replace the order RPC while preserving its ten-argument signature.
CREATE OR REPLACE FUNCTION public.create_validated_product_order(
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
    v_decimal_places INTEGER;
    v_unit_price NUMERIC;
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

    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Quantity must be greater than 0'
            USING ERRCODE = '22023';
    END IF;

    IF NOT public.is_supported_product_currency(
        p_country, p_currency
    ) THEN
        RAISE EXCEPTION 'Unsupported country and currency combination'
            USING ERRCODE = '22023';
    END IF;

    SELECT p.*
      INTO v_product
      FROM public.products AS p
     WHERE p.id = p_product_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product not found';
    END IF;

    IF NOT v_product.is_active THEN
        RAISE EXCEPTION 'Product is not active';
    END IF;

    IF v_product.country IS DISTINCT FROM p_country
       OR v_product.currency IS DISTINCT FROM p_currency THEN
        RAISE EXCEPTION 'Product country or currency does not match the order'
            USING ERRCODE = '22023';
    END IF;

    v_decimal_places :=
        public.product_currency_decimal_places(p_currency);

    v_unit_price := round(v_product.price, v_decimal_places);
    v_subtotal := round(
        v_unit_price * p_quantity, v_decimal_places
    );

    IF p_promo_code IS NOT NULL AND trim(p_promo_code) <> '' THEN
        IF NOT v_product.is_discount_active THEN
            RAISE EXCEPTION
                'Promo code not applicable: discount not active for this product';
        END IF;

        IF upper(trim(v_product.promo_code))
           IS DISTINCT FROM upper(trim(p_promo_code)) THEN
            RAISE EXCEPTION 'Invalid promo code';
        END IF;

        IF v_product.discount_type IS NULL
           OR v_product.discount_value IS NULL
           OR v_product.discount_value <= 0 THEN
            RAISE EXCEPTION
                'Promo code not applicable: invalid discount configuration';
        END IF;

        IF v_product.start_date IS NOT NULL
           AND now() < v_product.start_date THEN
            RAISE EXCEPTION 'Promo code not yet active';
        END IF;

        IF v_product.end_date IS NOT NULL
           AND now() > v_product.end_date THEN
            RAISE EXCEPTION 'Promo code has expired';
        END IF;

        IF v_product.discount_type = 'percentage' THEN
            v_discount_amount := round(
                v_subtotal * v_product.discount_value / 100,
                v_decimal_places
            );
        ELSIF v_product.discount_type = 'fixed_amount' THEN
            v_discount_amount := round(
                least(
                    v_product.discount_value * p_quantity,
                    v_subtotal
                ),
                v_decimal_places
            );
        ELSE
            RAISE EXCEPTION
                'Promo code not applicable: unsupported discount type';
        END IF;
    END IF;

    v_total_amount := round(
        v_subtotal - v_discount_amount, v_decimal_places
    );

    INSERT INTO public.product_orders (
        user_id, total_amount, currency, country, payment_method,
        status, created_at, updated_at, applied_promo_code,
        discount_amount, subtotal, delivery_address,
        delivery_city, delivery_notes
    )
    VALUES (
        p_user_id, v_total_amount, p_currency, p_country,
        p_payment_method, 'pending', v_now, v_now,
        CASE
            WHEN p_promo_code IS NOT NULL
                 AND trim(p_promo_code) <> ''
            THEN upper(trim(p_promo_code))
            ELSE NULL
        END,
        v_discount_amount, v_subtotal,
        p_delivery_address, p_delivery_city, p_delivery_notes
    )
    RETURNING id INTO v_order_id;

    -- The existing product_orders delivery trigger must remain enabled.
    -- It is responsible for profile fallback and address/city enforcement.
    INSERT INTO public.product_order_items (
        order_id, product_id, quantity, unit_price, subtotal
    )
    VALUES (
        v_order_id, p_product_id, p_quantity,
        v_unit_price, v_subtotal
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

COMMIT;
