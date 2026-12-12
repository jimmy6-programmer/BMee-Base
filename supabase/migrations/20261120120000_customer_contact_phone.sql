-- Persist the customer contact phone at the transaction level for both
-- service bookings and product orders.
--
-- The contact phone is the number BMee, the service provider, or the delivery
-- team may use to reach the customer about the booking or order. It is
-- deliberately independent of the Mobile Money payment number, which lives on
-- `payments.phone_number` (the number a PawaPay deposit is requested on).
--
-- Backwards compatibility:
--   * `contact_phone` is nullable so historical bookings and product orders
--     remain readable and manageable. No historical value is fabricated and a
--     historical payment number is never copied into it.
--   * New transactions created through the application RPCs must supply a
--     contact phone; the RPCs below reject missing or malformed values.
--   * The format CHECK is NOT VALID so pre-existing rows are never rewritten
--     or blocked from being updated for unrelated reasons.

BEGIN;

ALTER TABLE public.bookings
  ADD COLUMN IF NOT EXISTS contact_phone TEXT;

ALTER TABLE public.product_orders
  ADD COLUMN IF NOT EXISTS contact_phone TEXT;

COMMENT ON COLUMN public.bookings.contact_phone IS
  'E.164 phone number the customer can be reached on about this booking. Independent of the Mobile Money payment number.';

COMMENT ON COLUMN public.product_orders.contact_phone IS
  'E.164 phone number the customer can be reached on about this order. Independent of the Mobile Money payment number.';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.bookings'::regclass
      AND conname = 'bookings_contact_phone_format_check'
  ) THEN
    ALTER TABLE public.bookings
      ADD CONSTRAINT bookings_contact_phone_format_check
      CHECK (contact_phone IS NULL OR contact_phone ~ '^\+[1-9][0-9]{6,14}$')
      NOT VALID;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.product_orders'::regclass
      AND conname = 'product_orders_contact_phone_format_check'
  ) THEN
    ALTER TABLE public.product_orders
      ADD CONSTRAINT product_orders_contact_phone_format_check
      CHECK (contact_phone IS NULL OR contact_phone ~ '^\+[1-9][0-9]{6,14}$')
      NOT VALID;
  END IF;
END;
$$;

-- Replace the RPCs rather than adding overloads: an optional parameter would
-- create a second function and make PostgREST resolution ambiguous.
DROP FUNCTION IF EXISTS public.create_authoritative_booking(
  UUID, UUID, UUID, DATE, TIME, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, JSONB
);

CREATE FUNCTION public.create_authoritative_booking(
  p_service_id UUID,
  p_provider_id UUID,
  p_provider_service_id UUID,
  p_booking_date DATE,
  p_booking_time TIME,
  p_country TEXT,
  p_currency TEXT,
  p_service_location TEXT,
  p_delivery_address TEXT,
  p_delivery_city TEXT,
  p_contact_phone TEXT,
  p_delivery_notes TEXT DEFAULT NULL,
  p_promo_code TEXT DEFAULT NULL,
  p_addons JSONB DEFAULT '[]'::JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id UUID := auth.uid();
  v_provider_service public.service_provider_services%ROWTYPE;
  v_provider public.service_providers%ROWTYPE;
  v_service public.services%ROWTYPE;
  v_booking_id UUID;
  v_contact_phone TEXT := NULLIF(btrim(p_contact_phone), '');
  v_now TIMESTAMPTZ := now();
  v_precision INTEGER;
  v_discount NUMERIC := 0;
  v_promo_discount NUMERIC := 0;
  v_discount_source TEXT;
  v_promo_code TEXT := NULLIF(upper(btrim(p_promo_code)), '');
  v_surcharge NUMERIC := 0;
  v_addons_total NUMERIC := 0;
  v_base_price NUMERIC;
  v_total NUMERIC;
  v_addon JSONB;
  v_addon_id UUID;
  v_quantity INTEGER;
  v_addon_price NUMERIC;
  v_addon_currency TEXT;
  v_addon_active BOOLEAN;
  v_promo RECORD;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required to create a booking'
      USING ERRCODE = '42501';
  END IF;
  IF v_contact_phone IS NULL THEN
    RAISE EXCEPTION 'A contact phone number is required for every booking'
      USING ERRCODE = '22023';
  END IF;
  IF v_contact_phone !~ '^\+[1-9][0-9]{6,14}$' THEN
    RAISE EXCEPTION 'A valid contact phone number in E.164 format (+countrycode...) is required for every booking'
      USING ERRCODE = '22023';
  END IF;
  IF NOT public.is_supported_booking_market_currency(p_country, p_currency) THEN
    RAISE EXCEPTION 'Currency % is not supported in market %', p_currency, p_country;
  END IF;
  v_precision := public.booking_currency_decimal_places(p_currency);
  IF v_precision IS NULL THEN
    RAISE EXCEPTION 'Unsupported booking currency %', p_currency;
  END IF;
  IF p_service_location IS NULL OR p_service_location NOT IN ('indoor', 'outdoor') THEN
    RAISE EXCEPTION 'Invalid service location';
  END IF;
  IF p_booking_date IS NULL OR p_booking_time IS NULL THEN
    RAISE EXCEPTION 'Booking date and time are required';
  END IF;
  IF p_addons IS NULL OR jsonb_typeof(p_addons) <> 'array' THEN
    RAISE EXCEPTION 'Add-ons must be supplied as an array';
  END IF;

  SELECT * INTO v_provider_service
  FROM public.service_provider_services
  WHERE id = p_provider_service_id
    AND service_id = p_service_id
    AND provider_id = p_provider_id
    AND is_available = TRUE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'The selected provider does not offer this service';
  END IF;

  SELECT * INTO v_provider
  FROM public.service_providers
  WHERE id = p_provider_id
    AND country = upper(p_country)
    AND approval_status = 'approved';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Provider is unavailable in the selected market';
  END IF;

  SELECT * INTO v_service
  FROM public.services
  WHERE id = p_service_id
    AND is_active = TRUE
    AND approval_status = 'approved';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Service is not available';
  END IF;
  IF upper(v_provider_service.currency) IS DISTINCT FROM upper(p_currency) THEN
    RAISE EXCEPTION 'Selected currency does not match the provider service price';
  END IF;

  v_base_price := round(v_provider_service.price, v_precision);

  IF v_provider_service.is_discount_active
     AND v_provider_service.discount_value > 0
     AND (v_provider_service.start_date IS NULL OR v_now >= v_provider_service.start_date)
     AND (v_provider_service.end_date IS NULL OR v_now <= v_provider_service.end_date) THEN
    IF v_provider_service.discount_type = 'percentage' THEN
      v_discount := round(v_base_price * v_provider_service.discount_value / 100, v_precision);
    ELSIF v_provider_service.discount_type = 'fixed_amount' THEN
      v_discount := round(least(v_base_price, v_provider_service.discount_value), v_precision);
    END IF;
  END IF;

  IF v_promo_code IS NOT NULL THEN
    SELECT * INTO v_promo
    FROM public.promotions
    WHERE upper(btrim(promo_code)) = v_promo_code
      AND is_active = TRUE
      AND (start_date IS NULL OR v_now >= start_date)
      AND (end_date IS NULL OR v_now <= end_date)
    LIMIT 1;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Promo code is invalid or expired';
    END IF;
    IF v_promo.currency IS NOT NULL AND upper(v_promo.currency) <> upper(p_currency) THEN
      RAISE EXCEPTION 'Promo code currency does not match the booking currency';
    END IF;
    IF v_promo.applicable_to <> 'all'
       AND NOT (v_promo.applicable_to = 'services'
                AND to_jsonb(v_promo.applicable_ids) @> jsonb_build_array(p_service_id::TEXT)) THEN
      RAISE EXCEPTION 'Promo code does not apply to this service';
    END IF;
    IF v_promo.discount_value IS NULL OR v_promo.discount_value <= 0 THEN
      RAISE EXCEPTION 'Promo code has an invalid discount value';
    END IF;
    IF v_promo.discount_type = 'percentage' THEN
      v_promo_discount := round(v_base_price * v_promo.discount_value / 100, v_precision);
    ELSIF v_promo.discount_type = 'fixed_amount' THEN
      v_promo_discount := round(least(v_base_price, v_promo.discount_value), v_precision);
    ELSE
      RAISE EXCEPTION 'Promo code has an unsupported discount configuration';
    END IF;
  END IF;

  IF v_promo_discount > v_discount THEN
    v_discount := v_promo_discount;
    v_discount_source := 'promo';
  ELSIF v_discount > 0 THEN
    v_discount_source := 'provider';
  END IF;

  IF p_service_location = 'outdoor' THEN
    v_surcharge := round(v_base_price * 0.25, v_precision);
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements(p_addons) AS item(value)
    WHERE jsonb_typeof(item.value) <> 'object'
       OR NULLIF(item.value->>'addon_id', '') IS NULL
       OR COALESCE((item.value->>'quantity')::INTEGER, 0) <= 0
  ) THEN
    RAISE EXCEPTION 'Each add-on requires a valid addon_id and positive quantity';
  END IF;
  IF EXISTS (
    SELECT item.value->>'addon_id'
    FROM jsonb_array_elements(p_addons) AS item(value)
    GROUP BY item.value->>'addon_id'
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'Duplicate add-ons are not allowed';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.service_addons sa
    WHERE sa.service_id = p_service_id
      AND sa.is_active = TRUE
      AND sa.is_required = TRUE
      AND NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(p_addons) AS item(value)
        WHERE item.value->>'addon_id' = sa.id::TEXT
      )
  ) THEN
    RAISE EXCEPTION 'All required add-ons must be selected';
  END IF;

  FOR v_addon IN
    SELECT item.value FROM jsonb_array_elements(p_addons) AS item(value)
  LOOP
    v_addon_id := (v_addon->>'addon_id')::UUID;
    v_quantity := (v_addon->>'quantity')::INTEGER;
    SELECT price, currency, is_active
      INTO v_addon_price, v_addon_currency, v_addon_active
    FROM public.service_addons
    WHERE id = v_addon_id AND service_id = p_service_id;
    IF NOT FOUND OR NOT v_addon_active THEN
      RAISE EXCEPTION 'Selected add-on is unavailable for this service';
    END IF;
    IF upper(v_addon_currency) IS DISTINCT FROM upper(p_currency) THEN
      RAISE EXCEPTION 'Add-on currency does not match the booking currency';
    END IF;
    v_addon_price := round(v_addon_price * v_quantity, v_precision);
    v_addons_total := v_addons_total + v_addon_price;
  END LOOP;

  v_discount := least(v_base_price, round(v_discount, v_precision));
  v_surcharge := round(v_surcharge, v_precision);
  v_addons_total := round(v_addons_total, v_precision);
  v_total := round(v_base_price - v_discount + v_surcharge + v_addons_total, v_precision);

  INSERT INTO public.bookings (
    user_id, provider_id, service_id, provider_service_id,
    booking_date, booking_time, total_price, final_price, booked_price,
    applied_discount, applied_discount_source, applied_promo_code,
    provider_name_snapshot, service_name_snapshot, service_location,
    indoor_surcharge, delivery_address, delivery_city, delivery_notes,
    country, currency, status, contact_phone
  ) VALUES (
    v_user_id, p_provider_id, p_service_id, p_provider_service_id,
    p_booking_date, p_booking_time, v_total, v_total, v_base_price,
    v_discount, v_discount_source,
    CASE WHEN v_discount_source = 'promo' THEN v_promo_code ELSE NULL END,
    v_provider.business_name, v_service.title, p_service_location,
    v_surcharge, p_delivery_address, p_delivery_city, p_delivery_notes,
    upper(p_country), upper(p_currency), 'pending', v_contact_phone
  ) RETURNING id INTO v_booking_id;

  FOR v_addon IN
    SELECT item.value FROM jsonb_array_elements(p_addons) AS item(value)
  LOOP
    v_addon_id := (v_addon->>'addon_id')::UUID;
    v_quantity := (v_addon->>'quantity')::INTEGER;
    SELECT round(price * v_quantity, v_precision) INTO v_addon_price
    FROM public.service_addons
    WHERE id = v_addon_id AND service_id = p_service_id;
    INSERT INTO public.booking_addons (booking_id, addon_id, quantity, addon_price)
    VALUES (v_booking_id, v_addon_id, v_quantity, v_addon_price);
  END LOOP;

  RETURN jsonb_build_object(
    'booking_id', v_booking_id,
    'booked_price', v_base_price,
    'applied_discount', v_discount,
    'applied_discount_source', v_discount_source,
    'location_surcharge', v_surcharge,
    'addons_total', v_addons_total,
    'final_price', v_total,
    'country', upper(p_country),
    'currency', upper(p_currency),
    'status', 'pending'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.create_authoritative_booking(
  UUID, UUID, UUID, DATE, TIME, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, JSONB
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_authoritative_booking(
  UUID, UUID, UUID, DATE, TIME, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, JSONB
) TO authenticated, service_role;

DROP FUNCTION IF EXISTS public.create_validated_product_order(
  UUID, UUID, INT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT
);

CREATE FUNCTION public.create_validated_product_order(
  p_user_id UUID,
  p_product_id UUID,
  p_quantity INT,
  p_contact_phone TEXT,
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
    v_contact_phone TEXT := NULLIF(btrim(p_contact_phone), '');
    v_now TIMESTAMPTZ := now();
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role'
       AND auth.uid() IS DISTINCT FROM p_user_id THEN
        RAISE EXCEPTION 'User is not authenticated to create this order'
            USING ERRCODE = '42501';
    END IF;

    IF v_contact_phone IS NULL THEN
        RAISE EXCEPTION 'A contact phone number is required for every order'
            USING ERRCODE = '22023';
    END IF;

    IF v_contact_phone !~ '^\+[1-9][0-9]{6,14}$' THEN
        RAISE EXCEPTION 'A valid contact phone number in E.164 format (+countrycode...) is required for every order'
            USING ERRCODE = '22023';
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
        delivery_city, delivery_notes, contact_phone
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
        p_delivery_address, p_delivery_city, p_delivery_notes,
        v_contact_phone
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
    UUID, UUID, INT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT
) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.create_validated_product_order(
    UUID, UUID, INT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT
) TO authenticated, service_role;

COMMIT;
