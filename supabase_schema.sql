


SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;


CREATE SCHEMA IF NOT EXISTS "public";


ALTER SCHEMA "public" OWNER TO "pg_database_owner";


COMMENT ON SCHEMA "public" IS 'standard public schema';



CREATE OR REPLACE FUNCTION "public"."admin_notify"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
BEGIN
  IF (TG_OP = 'INSERT') THEN
    IF (TG_TABLE_NAME = 'bookings') THEN
      INSERT INTO admin_notifications (id, admin_id, type, title, created_at, is_read)
      SELECT
        'booking:' || NEW.id,
        u.id,
        'booking',
        COALESCE(c.full_name, 'A customer') || ' booked ' || COALESCE(s.title, 'a service'),
        NEW.created_at,
        false
      FROM users u
      LEFT JOIN users c ON c.id = NEW.user_id
      LEFT JOIN services s ON s.id = NEW.service_id
      WHERE u.role = 'admin';
    ELSIF (TG_TABLE_NAME = 'users') THEN
      INSERT INTO admin_notifications (id, admin_id, type, title, created_at, is_read)
      SELECT
        'user:' || NEW.id,
        u.id,
        'user',
        COALESCE(NEW.full_name, 'A user') || ' registered as a new user',
        NEW.created_at,
        false
      FROM users u
      WHERE u.role = 'admin';
    ELSIF (TG_TABLE_NAME = 'service_providers') THEN
      INSERT INTO admin_notifications (id, admin_id, type, title, created_at, is_read)
      SELECT
        'provider:' || NEW.id,
        u.id,
        'provider',
        'Provider ' || COALESCE(NEW.business_name, 'Unknown') || ' submitted documents',
        NEW.created_at,
        false
      FROM users u
      WHERE u.role = 'admin';
    ELSIF (TG_TABLE_NAME = 'reviews') THEN
      INSERT INTO admin_notifications (id, admin_id, type, title, created_at, is_read)
      SELECT
        'review:' || NEW.id,
        u.id,
        'review',
        COALESCE(c.full_name, 'A customer') || ' left a review',
        NEW.created_at,
        false
      FROM users u
      LEFT JOIN users c ON c.id = NEW.user_id
      WHERE u.role = 'admin';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."admin_notify"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."booking_currency_decimal_places"("p_currency" "text") RETURNS integer
    LANGUAGE "sql" IMMUTABLE PARALLEL SAFE
    AS $$
  SELECT CASE upper(p_currency)
    WHEN 'USD' THEN 2
    WHEN 'KES' THEN 2
    WHEN 'SLE' THEN 2
    WHEN 'ZMW' THEN 2
    WHEN 'RWF' THEN 0
    WHEN 'XAF' THEN 0
    WHEN 'XOF' THEN 0
    WHEN 'CDF' THEN 0
    WHEN 'UGX' THEN 0
    ELSE NULL
  END
$$;


ALTER FUNCTION "public"."booking_currency_decimal_places"("p_currency" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."create_authoritative_booking"("p_service_id" "uuid", "p_provider_id" "uuid", "p_provider_service_id" "uuid", "p_booking_date" "date", "p_booking_time" time without time zone, "p_country" "text", "p_currency" "text", "p_service_location" "text", "p_delivery_address" "text", "p_delivery_city" "text", "p_delivery_notes" "text" DEFAULT NULL::"text", "p_promo_code" "text" DEFAULT NULL::"text", "p_addons" "jsonb" DEFAULT '[]'::"jsonb") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $_$
DECLARE
  v_user_id UUID := auth.uid();
  v_provider_service public.service_provider_services%ROWTYPE;
  v_provider public.service_providers%ROWTYPE;
  v_service public.services%ROWTYPE;
  v_booking_id UUID;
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
ORDER BY id
LIMIT 1
FOR UPDATE;
    IF NOT FOUND THEN
            RAISE EXCEPTION 'Promo code is invalid or expired';
        END IF;

        IF v_promo.usage_limit IS NOT NULL
           AND COALESCE(v_promo.usage_count, 0) >= v_promo.usage_limit THEN
            RAISE EXCEPTION 'Promo code usage limit has been reached';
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

        IF v_discount_source = 'promo' THEN
            UPDATE public.promotions
            SET usage_count = COALESCE(usage_count, 0) + 1
            WHERE id = v_promo.id
              AND (usage_limit IS NULL OR COALESCE(usage_count, 0) < usage_limit);

            IF NOT FOUND THEN
                RAISE EXCEPTION 'Promo code usage limit has been reached';
            END IF;
        END IF;

  IF p_service_location = 'outdoor' THEN
    v_surcharge := round(v_base_price * 0.25, v_precision);
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements(p_addons) AS item(value)
    WHERE jsonb_typeof(item.value) IS DISTINCT FROM 'object'
       OR COALESCE(item.value->>'addon_id', '') !~
          '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
       OR CASE
            WHEN COALESCE(item.value->>'quantity', '') ~ '^[0-9]{1,4}$'
            THEN (item.value->>'quantity')::INTEGER BETWEEN 1 AND 1000
            ELSE FALSE
          END IS NOT TRUE
  ) THEN
    RAISE EXCEPTION 'Each add-on requires a valid UUID and quantity between 1 and 1000';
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
    country, currency, status
  ) VALUES (
    v_user_id, p_provider_id, p_service_id, p_provider_service_id,
    p_booking_date, p_booking_time, v_total, v_total, v_base_price,
    v_discount, v_discount_source,
    CASE WHEN v_discount_source = 'promo' THEN v_promo_code ELSE NULL END,
    v_provider.business_name, v_service.title, p_service_location,
    v_surcharge, p_delivery_address, p_delivery_city, p_delivery_notes,
    upper(p_country), upper(p_currency), 'pending'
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
$_$;


ALTER FUNCTION "public"."create_authoritative_booking"("p_service_id" "uuid", "p_provider_id" "uuid", "p_provider_service_id" "uuid", "p_booking_date" "date", "p_booking_time" time without time zone, "p_country" "text", "p_currency" "text", "p_service_location" "text", "p_delivery_address" "text", "p_delivery_city" "text", "p_delivery_notes" "text", "p_promo_code" "text", "p_addons" "jsonb") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."create_validated_product_order"("p_user_id" "uuid", "p_product_id" "uuid", "p_quantity" integer, "p_promo_code" "text" DEFAULT NULL::"text", "p_currency" "text" DEFAULT 'RWF'::"text", "p_country" "text" DEFAULT 'RW'::"text", "p_payment_method" "text" DEFAULT 'mobile_money'::"text", "p_delivery_address" "text" DEFAULT NULL::"text", "p_delivery_city" "text" DEFAULT NULL::"text", "p_delivery_notes" "text" DEFAULT NULL::"text") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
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
  IF auth.role() IS DISTINCT FROM 'service_role' AND auth.uid() IS DISTINCT FROM p_user_id THEN
    RAISE EXCEPTION 'User is not authenticated to create this order' USING ERRCODE = '42501';
  END IF;

  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'Quantity must be greater than 0';
  END IF;
  IF p_product_id IS NULL THEN
    RAISE EXCEPTION 'Product ID is required';
  END IF;

  SELECT p.* INTO v_product
  FROM public.products AS p
  WHERE p.id = p_product_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product not found';
  END IF;
  IF NOT coalesce(v_product.is_active, false) THEN
    RAISE EXCEPTION 'Product is not active';
  END IF;

  IF upper(coalesce(p_currency, '')) IS DISTINCT FROM upper(coalesce(v_product.currency, '')) THEN
    RAISE EXCEPTION 'Order currency must match product currency';
  END IF;

  v_decimal_places := public.product_currency_decimal_places(v_product.currency);
  v_unit_price := round(v_product.price, v_decimal_places);
  v_subtotal := round(v_unit_price * p_quantity, v_decimal_places);

  IF p_promo_code IS NOT NULL AND trim(p_promo_code) <> '' THEN
    IF NOT coalesce(v_product.is_discount_active, false) THEN
      RAISE EXCEPTION 'Promo code not applicable: discount not active for this product';
    END IF;
    IF upper(trim(coalesce(v_product.promo_code, ''))) IS DISTINCT FROM upper(trim(p_promo_code)) THEN
      RAISE EXCEPTION 'Invalid promo code';
    END IF;
    IF v_product.discount_type IS NULL OR v_product.discount_value IS NULL OR v_product.discount_value <= 0 THEN
      RAISE EXCEPTION 'Promo code not applicable: invalid discount configuration';
    END IF;
    IF v_product.start_date IS NOT NULL AND v_now < v_product.start_date THEN
      RAISE EXCEPTION 'Promo code not yet active';
    END IF;
    IF v_product.end_date IS NOT NULL AND v_now > v_product.end_date THEN
      RAISE EXCEPTION 'Promo code has expired';
    END IF;

    IF v_product.discount_type = 'percentage' THEN
      v_discount_amount := round(v_subtotal * v_product.discount_value / 100, v_decimal_places);
    ELSIF v_product.discount_type = 'fixed_amount' THEN
      v_discount_amount := round(least(v_product.discount_value * p_quantity, v_subtotal), v_decimal_places);
    ELSE
      RAISE EXCEPTION 'Promo code not applicable: unsupported discount type';
    END IF;
  END IF;

  v_discount_amount := least(greatest(v_discount_amount, 0), v_subtotal);
  v_total_amount := round(greatest(v_subtotal - v_discount_amount, 0), v_decimal_places);

  INSERT INTO public.product_orders (
    user_id, total_amount, currency, country, payment_method, status,
    created_at, updated_at, applied_promo_code, discount_amount, subtotal,
    delivery_address, delivery_city, delivery_notes
  ) VALUES (
    p_user_id, v_total_amount, p_currency, p_country, p_payment_method, 'pending',
    v_now, v_now,
    CASE WHEN p_promo_code IS NOT NULL AND trim(p_promo_code) <> ''
         THEN upper(trim(p_promo_code)) ELSE NULL END,
    v_discount_amount, v_subtotal,
    p_delivery_address, p_delivery_city, p_delivery_notes
  ) RETURNING id INTO v_order_id;

  INSERT INTO public.product_order_items (
    order_id, product_id, quantity, unit_price, subtotal
  ) VALUES (
    v_order_id, p_product_id, p_quantity, v_unit_price, v_subtotal
  );

  RETURN v_order_id;
END;
$$;


ALTER FUNCTION "public"."create_validated_product_order"("p_user_id" "uuid", "p_product_id" "uuid", "p_quantity" integer, "p_promo_code" "text", "p_currency" "text", "p_country" "text", "p_payment_method" "text", "p_delivery_address" "text", "p_delivery_city" "text", "p_delivery_notes" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."deduct_product_stock"("p_product_id" "uuid", "p_quantity" integer) RETURNS boolean
    LANGUAGE "plpgsql" SECURITY DEFINER
    AS $$
BEGIN
  IF p_quantity <= 0 THEN
    RETURN FALSE;
  END IF;

  UPDATE products
    SET stock_quantity = stock_quantity - p_quantity,
        updated_at = now()
    WHERE id = p_product_id
      AND stock_quantity >= p_quantity;

  RETURN FOUND;
END;
$$;


ALTER FUNCTION "public"."deduct_product_stock"("p_product_id" "uuid", "p_quantity" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."enforce_delivery_address"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
DECLARE
  v_profile_address TEXT;
  v_profile_city TEXT;
  v_profile_notes TEXT;
  v_requires_address BOOLEAN;
  v_action TEXT;
BEGIN
  IF TG_TABLE_NAME = 'bookings' THEN
    -- Indoor appointments do not require an outdoor service address.
    IF lower(trim(COALESCE(NEW.service_location, ''))) <> 'outdoor' THEN
      RETURN NEW;
    END IF;

    v_requires_address := TRUE;
    v_action := 'book an outdoor service';

  ELSIF TG_TABLE_NAME = 'product_orders' THEN
    v_requires_address := TRUE;
    v_action := 'place an order';

  ELSE
    RAISE EXCEPTION 'Unsupported table for delivery address validation: %',
      TG_TABLE_NAME;
  END IF;

  -- Use the saved profile details only when transaction details are absent.
  SELECT
    u.delivery_address,
    u.city,
    u.address_notes
  INTO
    v_profile_address,
    v_profile_city,
    v_profile_notes
  FROM public.users AS u
  WHERE u.id = NEW.user_id;

  NEW.delivery_address :=
    COALESCE(
      NULLIF(btrim(NEW.delivery_address), ''),
      NULLIF(btrim(v_profile_address), '')
    );

  NEW.delivery_city :=
    COALESCE(
      NULLIF(btrim(NEW.delivery_city), ''),
      NULLIF(btrim(v_profile_city), '')
    );

  NEW.delivery_notes :=
    COALESCE(
      NULLIF(btrim(NEW.delivery_notes), ''),
      NULLIF(btrim(v_profile_notes), '')
    );

  IF v_requires_address AND NEW.delivery_address IS NULL THEN
    RAISE EXCEPTION
      'A delivery address is required to %. Add your delivery address in your profile before continuing.',
      v_action
      USING ERRCODE = 'P0001';
  END IF;

  IF v_requires_address AND NEW.delivery_city IS NULL THEN
    RAISE EXCEPTION
      'A delivery city is required to %. Add a city to this transaction or your profile before continuing.',
      v_action
      USING ERRCODE = 'P0001';
  END IF;

  RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."enforce_delivery_address"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."enforce_pawapay_initiation_state"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO 'public', 'pg_temp'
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


ALTER FUNCTION "public"."enforce_pawapay_initiation_state"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."fulfill_pawapay_product_order"("p_payment_id" "uuid") RETURNS "text"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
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


ALTER FUNCTION "public"."fulfill_pawapay_product_order"("p_payment_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."fulfill_pawapay_product_order_after_payment"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
BEGIN
  PERFORM public.fulfill_pawapay_product_order(NEW.id);
  RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."fulfill_pawapay_product_order_after_payment"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_current_user_role"() RETURNS "text"
    LANGUAGE "plpgsql" STABLE
    AS $$
BEGIN
  RETURN (SELECT role FROM users WHERE id = auth.uid());
END;
$$;


ALTER FUNCTION "public"."get_current_user_role"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."is_admin"() RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.users
    WHERE id = (SELECT auth.uid())
      AND role = 'admin'
  );
$$;


ALTER FUNCTION "public"."is_admin"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."is_supported_booking_market_currency"("p_country" "text", "p_currency" "text") RETURNS boolean
    LANGUAGE "sql" IMMUTABLE PARALLEL SAFE
    AS $$
  SELECT CASE upper(p_country)
    WHEN 'RW' THEN upper(p_currency) = 'RWF'
    WHEN 'CM' THEN upper(p_currency) = 'XAF'
    WHEN 'BJ' THEN upper(p_currency) = 'XOF'
    WHEN 'CI' THEN upper(p_currency) = 'XOF'
    WHEN 'CD' THEN upper(p_currency) IN ('CDF', 'USD')
    WHEN 'GA' THEN upper(p_currency) = 'XAF'
    WHEN 'KE' THEN upper(p_currency) = 'KES'
    WHEN 'CG' THEN upper(p_currency) = 'XAF'
    WHEN 'SN' THEN upper(p_currency) = 'XOF'
    WHEN 'SL' THEN upper(p_currency) = 'SLE'
    WHEN 'UG' THEN upper(p_currency) = 'UGX'
    WHEN 'ZM' THEN upper(p_currency) = 'ZMW'
    ELSE FALSE
  END
$$;


ALTER FUNCTION "public"."is_supported_booking_market_currency"("p_country" "text", "p_currency" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."prevent_unauthorized_admin_role_assignment"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
BEGIN
    IF NEW.role = 'admin'
       AND COALESCE(auth.role(), '') <> 'service_role'
       AND NOT public.is_admin()
    THEN
        RAISE EXCEPTION 'Only an administrator can assign the admin role.'
            USING ERRCODE = '42501';
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."prevent_unauthorized_admin_role_assignment"() OWNER TO "postgres";


COMMENT ON FUNCTION "public"."prevent_unauthorized_admin_role_assignment"() IS 'Prevents non-admin authenticated users from assigning the admin application role.';



CREATE OR REPLACE FUNCTION "public"."product_currency_decimal_places"("p_currency" "text") RETURNS integer
    LANGUAGE "sql" IMMUTABLE PARALLEL SAFE
    AS $$
  SELECT CASE WHEN upper(coalesce(p_currency, '')) = 'USD' THEN 2 ELSE 0 END;
$$;


ALTER FUNCTION "public"."product_currency_decimal_places"("p_currency" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."require_product_order_items_pending"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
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


ALTER FUNCTION "public"."require_product_order_items_pending"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."reserve_pawapay_deposit"("p_parent_type" "text", "p_parent_id" "uuid", "p_user_id" "uuid", "p_provider_reference" "uuid", "p_merchant_reference" "text", "p_amount" numeric, "p_currency" "text", "p_country" "text", "p_operator" "text", "p_phone_number" "text", "p_payment_method" "text") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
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


ALTER FUNCTION "public"."reserve_pawapay_deposit"("p_parent_type" "text", "p_parent_id" "uuid", "p_user_id" "uuid", "p_provider_reference" "uuid", "p_merchant_reference" "text", "p_amount" numeric, "p_currency" "text", "p_country" "text", "p_operator" "text", "p_phone_number" "text", "p_payment_method" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."reserve_pawapay_refund"("p_payment_id" "uuid", "p_refund_id" "uuid", "p_amount" numeric, "p_idempotency_key" "text", "p_decimal_places" integer) RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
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


ALTER FUNCTION "public"."reserve_pawapay_refund"("p_payment_id" "uuid", "p_refund_id" "uuid", "p_amount" numeric, "p_idempotency_key" "text", "p_decimal_places" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."restore_product_stock"("p_product_id" "uuid", "p_quantity" integer) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    AS $$
BEGIN
  IF p_quantity <= 0 THEN
    RETURN;
  END IF;

  UPDATE products
    SET stock_quantity = stock_quantity + p_quantity,
        updated_at = now()
    WHERE id = p_product_id;
END;
$$;


ALTER FUNCTION "public"."restore_product_stock"("p_product_id" "uuid", "p_quantity" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."sync_payment_to_order"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
BEGIN
  IF NEW.operation_type = 'deposit' AND NEW.status = 'completed' THEN
    IF NEW.product_order_id IS NOT NULL THEN
      UPDATE product_orders
        SET status = 'paid', updated_at = now()
        WHERE id = NEW.product_order_id AND status = 'pending';
    END IF;
    IF NEW.booking_id IS NOT NULL THEN
      UPDATE bookings
        SET status = 'paid', updated_at = now()
        WHERE id = NEW.booking_id AND status = 'pending';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."sync_payment_to_order"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."update_payments_updated_at"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."update_payments_updated_at"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."update_product_categories_updated_at"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."update_product_categories_updated_at"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."update_product_orders_updated_at"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."update_product_orders_updated_at"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."update_products_updated_at"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."update_products_updated_at"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."update_updated_at_column"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END $$;


ALTER FUNCTION "public"."update_updated_at_column"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."validate_product_promo_code"("p_product_id" "uuid", "p_promo_code" "text", "p_quantity" integer DEFAULT 1) RETURNS TABLE("is_valid" boolean, "original_price" numeric, "discount_type" "text", "discount_value" numeric, "promo_code" "text", "discount_amount" numeric, "discounted_price" numeric)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
DECLARE
  v_product public.products%ROWTYPE;
  v_decimal_places INTEGER;
  v_unit_price NUMERIC;
  v_subtotal NUMERIC;
  v_discount_amount NUMERIC := 0;
  v_discounted_total NUMERIC;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' AND auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'Quantity must be greater than 0';
  END IF;

  IF p_product_id IS NULL OR p_promo_code IS NULL OR trim(p_promo_code) = '' THEN
    RETURN QUERY SELECT false, NULL::NUMERIC, NULL::TEXT, NULL::NUMERIC,
                        NULL::TEXT, NULL::NUMERIC, NULL::NUMERIC;
    RETURN;
  END IF;

  SELECT p.* INTO v_product
  FROM public.products AS p
  WHERE p.id = p_product_id;

  IF NOT FOUND THEN
    RETURN QUERY SELECT false, NULL::NUMERIC, NULL::TEXT, NULL::NUMERIC,
                        NULL::TEXT, NULL::NUMERIC, NULL::NUMERIC;
    RETURN;
  END IF;

  v_decimal_places := public.product_currency_decimal_places(v_product.currency);
  v_unit_price := round(v_product.price, v_decimal_places);
  v_subtotal := round(v_unit_price * p_quantity, v_decimal_places);

  IF NOT coalesce(v_product.is_active, false)
     OR NOT coalesce(v_product.is_discount_active, false)
     OR upper(trim(coalesce(v_product.promo_code, ''))) IS DISTINCT FROM upper(trim(p_promo_code))
     OR v_product.discount_type IS NULL
     OR v_product.discount_value IS NULL
     OR v_product.discount_value <= 0
     OR (v_product.start_date IS NOT NULL AND now() < v_product.start_date)
     OR (v_product.end_date IS NOT NULL AND now() > v_product.end_date) THEN
    RETURN QUERY SELECT false, v_subtotal, v_product.discount_type,
                        v_product.discount_value, v_product.promo_code,
                        0::NUMERIC, v_subtotal;
    RETURN;
  END IF;

  IF v_product.discount_type = 'percentage' THEN
    v_discount_amount := round(v_subtotal * v_product.discount_value / 100, v_decimal_places);
  ELSIF v_product.discount_type = 'fixed_amount' THEN
    v_discount_amount := round(least(v_product.discount_value * p_quantity, v_subtotal), v_decimal_places);
  ELSE
    RETURN QUERY SELECT false, v_subtotal, v_product.discount_type,
                        v_product.discount_value, v_product.promo_code,
                        0::NUMERIC, v_subtotal;
    RETURN;
  END IF;

  v_discount_amount := least(v_discount_amount, v_subtotal);
  v_discounted_total := round(greatest(v_subtotal - v_discount_amount, 0), v_decimal_places);

  -- Prices and discount_amount are totals for p_quantity, not per-unit values.
  RETURN QUERY SELECT true, v_subtotal, v_product.discount_type,
                      v_product.discount_value, v_product.promo_code,
                      v_discount_amount, v_discounted_total;
END;
$$;


ALTER FUNCTION "public"."validate_product_promo_code"("p_product_id" "uuid", "p_promo_code" "text", "p_quantity" integer) OWNER TO "postgres";

SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."admin_notifications" (
    "id" "text" NOT NULL,
    "admin_id" "uuid" NOT NULL,
    "type" "text" NOT NULL,
    "title" "text" NOT NULL,
    "created_at" timestamp with time zone NOT NULL,
    "is_read" boolean DEFAULT false NOT NULL,
    "read_at" timestamp with time zone
);


ALTER TABLE "public"."admin_notifications" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."admin_notifications_read" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "admin_id" "uuid" NOT NULL,
    "notification_id" "text" NOT NULL,
    "read_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."admin_notifications_read" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."admin_users" (
    "id" "uuid" NOT NULL,
    "email" "text" NOT NULL,
    "full_name" "text",
    "role_id" "uuid",
    "status" "text" DEFAULT 'active'::"text" NOT NULL,
    "last_login_at" timestamp with time zone,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "admin_users_status_check" CHECK (("status" = ANY (ARRAY['active'::"text", 'suspended'::"text"])))
);


ALTER TABLE "public"."admin_users" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."booking_addons" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "booking_id" "uuid",
    "addon_id" "uuid",
    "quantity" integer DEFAULT 1,
    "addon_price" numeric(10,2),
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL
);


ALTER TABLE "public"."booking_addons" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."bookings" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "user_id" "uuid",
    "service_id" "uuid",
    "booking_date" "date" NOT NULL,
    "booking_time" time without time zone NOT NULL,
    "status" "text" DEFAULT 'pending'::"text",
    "notes" "text",
    "total_price" numeric(10,2),
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "provider_service_id" "uuid",
    "booked_price" numeric(10,2),
    "applied_discount" numeric(10,2),
    "final_price" numeric(10,2),
    "provider_name_snapshot" "text",
    "service_name_snapshot" "text",
    "applied_discount_source" "text",
    "applied_promo_code" "text",
    "service_location" "text" DEFAULT 'outdoor'::"text",
    "indoor_surcharge" numeric DEFAULT 0,
    "delivery_address" "text",
    "delivery_city" "text",
    "delivery_notes" "text",
    "provider_id" "uuid" NOT NULL,
    "country" "text" NOT NULL,
    "currency" "text" NOT NULL,
    CONSTRAINT "bookings_service_location_check" CHECK (("service_location" = ANY (ARRAY['indoor'::"text", 'outdoor'::"text"]))),
    CONSTRAINT "bookings_status_check" CHECK (("status" = ANY (ARRAY['pending'::"text", 'paid'::"text", 'confirmed'::"text", 'completed'::"text", 'cancelled'::"text"])))
);


ALTER TABLE "public"."bookings" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."categories" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "name" "text" NOT NULL,
    "description" "text",
    "image_url" "text",
    "is_active" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL
);


ALTER TABLE "public"."categories" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."notifications" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "user_id" "uuid",
    "title" "text" NOT NULL,
    "message" "text",
    "type" "text",
    "is_read" boolean DEFAULT false,
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    CONSTRAINT "notifications_type_check" CHECK (("type" = ANY (ARRAY['booking'::"text", 'payment'::"text", 'review'::"text", 'promotion'::"text", 'system'::"text"])))
);


ALTER TABLE "public"."notifications" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."payment_callbacks" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "payment_id" "uuid",
    "operation_type" "text" NOT NULL,
    "provider_reference" "text",
    "status" "text",
    "raw_body" "jsonb" NOT NULL,
    "signature_valid" boolean,
    "processed_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "event_key" "text"
);


ALTER TABLE "public"."payment_callbacks" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."payments" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "booking_id" "uuid",
    "amount" numeric(10,2) NOT NULL,
    "currency" "text" DEFAULT 'USD'::"text",
    "status" "text" DEFAULT 'pending'::"text",
    "payment_method" "text",
    "transaction_id" "text",
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "provider" "text",
    "provider_reference" "text",
    "provider_status" "text" DEFAULT 'completed'::"text",
    "product_order_id" "uuid",
    "country" "text" DEFAULT 'RW'::"text" NOT NULL,
    "phone_number" "text",
    "operation_type" "text" DEFAULT 'deposit'::"text" NOT NULL,
    "callback_payload" "jsonb",
    "merchant_reference" "text",
    "operator" "text",
    "completed_at" timestamp with time zone,
    "failed_at" timestamp with time zone,
    "cancelled_at" timestamp with time zone,
    "expired_at" timestamp with time zone,
    "refunded_at" timestamp with time zone,
    "parent_payment_id" "uuid",
    "initiation_state" "text" DEFAULT 'accepted'::"text" NOT NULL,
    "idempotency_key" "text",
    CONSTRAINT "payments_country_chk" CHECK (("country" = ANY (ARRAY['RW'::"text", 'CM'::"text"]))),
    CONSTRAINT "payments_currency_chk" CHECK (("currency" = ANY (ARRAY['RWF'::"text", 'XAF'::"text"]))),
    CONSTRAINT "payments_status_check" CHECK (("status" = ANY (ARRAY['pending'::"text", 'processing'::"text", 'completed'::"text", 'failed'::"text", 'cancelled'::"text", 'expired'::"text", 'refunded'::"text"])))
);


ALTER TABLE "public"."payments" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."permissions" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "code" "text" NOT NULL,
    "description" "text",
    "module" "text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."permissions" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."product_categories" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "name" "text" NOT NULL,
    "slug" "text",
    "description" "text",
    "image" "text",
    "image_url" "text",
    "sort_order" integer DEFAULT 0,
    "status" "text" DEFAULT 'active'::"text",
    "is_active" boolean DEFAULT true,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "product_categories_status_check" CHECK (("status" = ANY (ARRAY['active'::"text", 'inactive'::"text"])))
);


ALTER TABLE "public"."product_categories" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."product_order_fulfillments" (
    "order_id" "uuid" NOT NULL,
    "payment_id" "uuid" NOT NULL,
    "status" "text" NOT NULL,
    "refund_status" "text" NOT NULL,
    "refund_reference" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "product_order_fulfillments_refund_status_check" CHECK (("refund_status" = ANY (ARRAY['not_required'::"text", 'pending'::"text", 'initiated'::"text", 'completed'::"text", 'failed'::"text"]))),
    CONSTRAINT "product_order_fulfillments_status_check" CHECK (("status" = ANY (ARRAY['fulfilled'::"text", 'out_of_stock'::"text", 'cancelled'::"text"])))
);


ALTER TABLE "public"."product_order_fulfillments" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."product_order_items" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "order_id" "uuid" NOT NULL,
    "product_id" "uuid" NOT NULL,
    "quantity" integer NOT NULL,
    "unit_price" numeric NOT NULL,
    "subtotal" numeric NOT NULL,
    CONSTRAINT "product_order_items_quantity_check" CHECK (("quantity" > 0)),
    CONSTRAINT "product_order_items_subtotal_check" CHECK (("subtotal" >= (0)::numeric)),
    CONSTRAINT "product_order_items_unit_price_check" CHECK (("unit_price" >= (0)::numeric))
);


ALTER TABLE "public"."product_order_items" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."product_orders" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "total_amount" numeric DEFAULT 0 NOT NULL,
    "currency" "text" DEFAULT 'RWF'::"text" NOT NULL,
    "country" "text" DEFAULT 'RW'::"text" NOT NULL,
    "payment_method" "text" DEFAULT 'mobile_money'::"text" NOT NULL,
    "status" "text" DEFAULT 'pending'::"text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "applied_promo_code" "text",
    "discount_amount" numeric DEFAULT 0 NOT NULL,
    "subtotal" numeric DEFAULT 0 NOT NULL,
    "delivery_address" "text" NOT NULL,
    "delivery_city" "text",
    "delivery_notes" "text",
    CONSTRAINT "product_orders_country_check" CHECK (("country" = ANY (ARRAY['RW'::"text", 'CM'::"text"]))),
    CONSTRAINT "product_orders_status_check" CHECK (("status" = ANY (ARRAY['pending'::"text", 'paid'::"text", 'processing'::"text", 'shipped'::"text", 'delivered'::"text", 'cancelled'::"text"])))
);


ALTER TABLE "public"."product_orders" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."products" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "name" "text" NOT NULL,
    "description" "text",
    "ingredients" "text",
    "usage_instructions" "text",
    "image_url" "text",
    "price" numeric NOT NULL,
    "original_price" numeric,
    "stock_quantity" integer DEFAULT 0 NOT NULL,
    "is_active" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "country" "text" DEFAULT 'RW'::"text" NOT NULL,
    "is_discount_active" boolean DEFAULT false NOT NULL,
    "discount_type" "text",
    "discount_value" numeric,
    "promo_code" "text",
    "start_date" timestamp with time zone,
    "end_date" timestamp with time zone,
    "currency" "text" DEFAULT 'RWF'::"text" NOT NULL,
    "image_urls" "text"[] DEFAULT '{}'::"text"[],
    "category_id" "uuid",
    CONSTRAINT "products_dates_check" CHECK ((("end_date" IS NULL) OR ("start_date" IS NULL) OR ("end_date" > "start_date"))),
    CONSTRAINT "products_discount_type_check" CHECK (("discount_type" = ANY (ARRAY['percentage'::"text", 'fixed_amount'::"text"]))),
    CONSTRAINT "products_discount_value_check" CHECK (("discount_value" > (0)::numeric)),
    CONSTRAINT "products_original_price_check" CHECK (("original_price" >= (0)::numeric)),
    CONSTRAINT "products_price_check" CHECK (("price" >= (0)::numeric)),
    CONSTRAINT "products_stock_quantity_check" CHECK (("stock_quantity" >= 0))
);


ALTER TABLE "public"."products" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."profiles" (
    "id" "uuid" NOT NULL,
    "full_name" "text",
    "email" "text",
    "phone" "text",
    "avatar_url" "text",
    "status" "text" DEFAULT 'active'::"text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "profiles_status_check" CHECK (("status" = ANY (ARRAY['active'::"text", 'suspended'::"text"])))
);


ALTER TABLE "public"."profiles" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."promotions" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "title" "text" NOT NULL,
    "description" "text",
    "discount_type" "text",
    "discount_value" numeric(10,2),
    "valid_from" timestamp with time zone,
    "valid_until" timestamp with time zone,
    "is_active" boolean DEFAULT true,
    "applicable_to" "text" DEFAULT 'all'::"text",
    "applicable_ids" "uuid"[],
    "usage_limit" integer,
    "usage_count" integer DEFAULT 0,
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "promo_code" "text",
    "start_date" timestamp with time zone,
    "end_date" timestamp with time zone,
    "currency" "text" DEFAULT 'RWF'::"text",
    CONSTRAINT "promotions_applicable_to_check" CHECK (("applicable_to" = ANY (ARRAY['all'::"text", 'services'::"text", 'providers'::"text"]))),
    CONSTRAINT "promotions_discount_type_check" CHECK (("discount_type" = ANY (ARRAY['percentage'::"text", 'fixed_amount'::"text"])))
);


ALTER TABLE "public"."promotions" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."reviews" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "booking_id" "uuid",
    "user_id" "uuid",
    "provider_id" "uuid",
    "service_id" "uuid",
    "rating" integer NOT NULL,
    "review_text" "text",
    "created_at" timestamp with time zone DEFAULT "now"(),
    CONSTRAINT "reviews_rating_check" CHECK ((("rating" >= 1) AND ("rating" <= 5)))
);


ALTER TABLE "public"."reviews" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."reviews_ratings" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "user_id" "uuid",
    "provider_id" "uuid",
    "booking_id" "uuid",
    "rating" integer,
    "review_text" "text",
    "response_text" "text",
    "response_date" timestamp with time zone,
    "is_visible" boolean DEFAULT true,
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    CONSTRAINT "reviews_ratings_rating_check" CHECK ((("rating" >= 1) AND ("rating" <= 5)))
);


ALTER TABLE "public"."reviews_ratings" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."role_permissions" (
    "role_id" "uuid" NOT NULL,
    "permission_id" "uuid" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."role_permissions" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."roles" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "name" "text" NOT NULL,
    "description" "text",
    "is_system" boolean DEFAULT false NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."roles" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."service_addons" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "service_id" "uuid",
    "title" "text" NOT NULL,
    "description" "text",
    "price" numeric(10,2) DEFAULT 0 NOT NULL,
    "currency" "text" DEFAULT 'RWF'::"text",
    "is_required" boolean DEFAULT false,
    "is_active" boolean DEFAULT true,
    "image_url" "text",
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL
);


ALTER TABLE "public"."service_addons" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."service_provider_discounts" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "service_id" "uuid",
    "service_provider_id" "uuid",
    "promo_code" "text",
    "discount_type" "text",
    "discount_value" numeric(10,2) NOT NULL,
    "start_date" timestamp with time zone,
    "end_date" timestamp with time zone,
    "is_active" boolean DEFAULT true,
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    CONSTRAINT "service_provider_discounts_discount_type_check" CHECK (("discount_type" = ANY (ARRAY['percentage'::"text", 'fixed_amount'::"text"])))
);


ALTER TABLE "public"."service_provider_discounts" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."service_provider_services" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "service_id" "uuid",
    "provider_id" "uuid",
    "price" numeric(10,2) NOT NULL,
    "discount_type" "text",
    "discount_value" numeric(10,2),
    "promo_code" "text",
    "start_date" timestamp with time zone,
    "end_date" timestamp with time zone,
    "is_discount_active" boolean DEFAULT true,
    "is_available" boolean DEFAULT true,
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "currency" "text" DEFAULT 'RWF'::"text",
    CONSTRAINT "service_provider_services_discount_type_check" CHECK (("discount_type" = ANY (ARRAY['percentage'::"text", 'fixed_amount'::"text"])))
);


ALTER TABLE "public"."service_provider_services" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."service_providers" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "user_id" "uuid",
    "business_name" "text" NOT NULL,
    "description" "text",
    "category" "text",
    "location" "text",
    "rating" numeric(3,2) DEFAULT 0,
    "total_reviews" integer DEFAULT 0,
    "is_verified" boolean DEFAULT false,
    "image_url" "text",
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "country" "text",
    "provider_user_id" "uuid",
    "provider_claim_token" "text",
    "provider_claim_expires_at" timestamp with time zone,
    "provider_claim_used_at" timestamp with time zone,
    "approval_status" "text",
    "approved_at" timestamp with time zone,
    "rejected_at" timestamp with time zone,
    "rejection_reason" "text",
    CONSTRAINT "service_providers_approval_status_check" CHECK ((("approval_status" IS NULL) OR ("approval_status" = ANY (ARRAY['pending'::"text", 'approved'::"text", 'rejected'::"text", 'suspended'::"text"])))),
    CONSTRAINT "service_providers_country_check" CHECK (("country" = ANY (ARRAY['RW'::"text", 'CM'::"text"])))
);


ALTER TABLE "public"."service_providers" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."services" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "title" "text" NOT NULL,
    "description" "text",
    "category" "text",
    "duration_minutes" integer,
    "image_url" "text",
    "is_active" boolean DEFAULT true,
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "category_id" "uuid",
    "created_by_provider_id" "uuid",
    "approval_status" "text" DEFAULT 'pending'::"text" NOT NULL,
    CONSTRAINT "services_approval_status_check" CHECK (("approval_status" = ANY (ARRAY['draft'::"text", 'pending'::"text", 'approved'::"text", 'rejected'::"text", 'archived'::"text"])))
);


ALTER TABLE "public"."services" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."support_tickets" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "user_id" "uuid",
    "subject" "text" NOT NULL,
    "description" "text",
    "status" "text" DEFAULT 'open'::"text",
    "priority" "text" DEFAULT 'medium'::"text",
    "assigned_to" "uuid",
    "category" "text",
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    CONSTRAINT "support_tickets_priority_check" CHECK (("priority" = ANY (ARRAY['low'::"text", 'medium'::"text", 'high'::"text", 'urgent'::"text"]))),
    CONSTRAINT "support_tickets_status_check" CHECK (("status" = ANY (ARRAY['open'::"text", 'in_progress'::"text", 'resolved'::"text", 'closed'::"text"])))
);


ALTER TABLE "public"."support_tickets" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."ticket_messages" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "ticket_id" "uuid",
    "sender_id" "uuid",
    "message" "text" NOT NULL,
    "is_admin" boolean DEFAULT false,
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL
);


ALTER TABLE "public"."ticket_messages" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."trigger_log" (
    "id" integer NOT NULL,
    "message" "text",
    "created_at" timestamp with time zone DEFAULT "now"()
);


ALTER TABLE "public"."trigger_log" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."trigger_log_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."trigger_log_id_seq" OWNER TO "postgres";


ALTER SEQUENCE "public"."trigger_log_id_seq" OWNED BY "public"."trigger_log"."id";



CREATE TABLE IF NOT EXISTS "public"."users" (
    "id" "uuid" NOT NULL,
    "email" "text" NOT NULL,
    "full_name" "text",
    "role" "text" DEFAULT 'customer'::"text",
    "phone" "text",
    "avatar_url" "text",
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "delivery_address" "text",
    "city" "text",
    "address_notes" "text",
    "phone_number" "text",
    CONSTRAINT "users_role_check" CHECK (("role" = ANY (ARRAY['customer'::"text", 'provider'::"text", 'admin'::"text"])))
);


ALTER TABLE "public"."users" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."vehicles" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "profile_id" "uuid" NOT NULL,
    "make" "text" NOT NULL,
    "model" "text" NOT NULL,
    "year" integer,
    "plate" "text",
    "color" "text",
    "vin" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."vehicles" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."wishlist" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "service_id" "uuid" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"()
);


ALTER TABLE "public"."wishlist" OWNER TO "postgres";


ALTER TABLE ONLY "public"."trigger_log" ALTER COLUMN "id" SET DEFAULT "nextval"('"public"."trigger_log_id_seq"'::"regclass");



ALTER TABLE ONLY "public"."admin_notifications"
    ADD CONSTRAINT "admin_notifications_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."admin_notifications_read"
    ADD CONSTRAINT "admin_notifications_read_admin_id_notification_id_key" UNIQUE ("admin_id", "notification_id");



ALTER TABLE ONLY "public"."admin_notifications_read"
    ADD CONSTRAINT "admin_notifications_read_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."admin_users"
    ADD CONSTRAINT "admin_users_email_key" UNIQUE ("email");



ALTER TABLE ONLY "public"."admin_users"
    ADD CONSTRAINT "admin_users_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."booking_addons"
    ADD CONSTRAINT "booking_addons_pkey" PRIMARY KEY ("id");



ALTER TABLE "public"."bookings"
    ADD CONSTRAINT "bookings_country_currency_supported_check" CHECK ("public"."is_supported_booking_market_currency"("country", "currency")) NOT VALID;



ALTER TABLE ONLY "public"."bookings"
    ADD CONSTRAINT "bookings_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."categories"
    ADD CONSTRAINT "categories_name_key" UNIQUE ("name");



ALTER TABLE ONLY "public"."categories"
    ADD CONSTRAINT "categories_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."notifications"
    ADD CONSTRAINT "notifications_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."payment_callbacks"
    ADD CONSTRAINT "payment_callbacks_pkey" PRIMARY KEY ("id");



ALTER TABLE "public"."payments"
    ADD CONSTRAINT "payments_initiation_state_check" CHECK (("initiation_state" = ANY (ARRAY['reserved'::"text", 'submitting'::"text", 'unknown'::"text", 'accepted'::"text", 'rejected'::"text"]))) NOT VALID;



ALTER TABLE ONLY "public"."payments"
    ADD CONSTRAINT "payments_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."payments"
    ADD CONSTRAINT "payments_provider_reference_key" UNIQUE ("provider_reference");



ALTER TABLE ONLY "public"."permissions"
    ADD CONSTRAINT "permissions_code_key" UNIQUE ("code");



ALTER TABLE ONLY "public"."permissions"
    ADD CONSTRAINT "permissions_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."product_categories"
    ADD CONSTRAINT "product_categories_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."product_categories"
    ADD CONSTRAINT "product_categories_slug_key" UNIQUE ("slug");



ALTER TABLE ONLY "public"."product_order_fulfillments"
    ADD CONSTRAINT "product_order_fulfillments_payment_id_key" UNIQUE ("payment_id");



ALTER TABLE ONLY "public"."product_order_fulfillments"
    ADD CONSTRAINT "product_order_fulfillments_pkey" PRIMARY KEY ("order_id");



ALTER TABLE ONLY "public"."product_order_items"
    ADD CONSTRAINT "product_order_items_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."product_orders"
    ADD CONSTRAINT "product_orders_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."products"
    ADD CONSTRAINT "products_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_email_key" UNIQUE ("email");



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."promotions"
    ADD CONSTRAINT "promotions_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."promotions"
    ADD CONSTRAINT "promotions_promo_code_key" UNIQUE ("promo_code");



ALTER TABLE ONLY "public"."reviews"
    ADD CONSTRAINT "reviews_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."reviews_ratings"
    ADD CONSTRAINT "reviews_ratings_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."role_permissions"
    ADD CONSTRAINT "role_permissions_pkey" PRIMARY KEY ("role_id", "permission_id");



ALTER TABLE ONLY "public"."roles"
    ADD CONSTRAINT "roles_name_key" UNIQUE ("name");



ALTER TABLE ONLY "public"."roles"
    ADD CONSTRAINT "roles_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."service_addons"
    ADD CONSTRAINT "service_addons_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."service_provider_discounts"
    ADD CONSTRAINT "service_provider_discounts_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."service_provider_discounts"
    ADD CONSTRAINT "service_provider_discounts_service_id_service_provider_id_p_key" UNIQUE ("service_id", "service_provider_id", "promo_code");



ALTER TABLE ONLY "public"."service_provider_services"
    ADD CONSTRAINT "service_provider_services_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."service_provider_services"
    ADD CONSTRAINT "service_provider_services_service_id_provider_id_key" UNIQUE ("service_id", "provider_id");



ALTER TABLE ONLY "public"."service_providers"
    ADD CONSTRAINT "service_providers_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."service_providers"
    ADD CONSTRAINT "service_providers_provider_user_id_unique" UNIQUE ("provider_user_id");



ALTER TABLE ONLY "public"."services"
    ADD CONSTRAINT "services_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."support_tickets"
    ADD CONSTRAINT "support_tickets_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."ticket_messages"
    ADD CONSTRAINT "ticket_messages_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."trigger_log"
    ADD CONSTRAINT "trigger_log_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."users"
    ADD CONSTRAINT "users_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."vehicles"
    ADD CONSTRAINT "vehicles_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."wishlist"
    ADD CONSTRAINT "wishlist_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."wishlist"
    ADD CONSTRAINT "wishlist_user_id_service_id_key" UNIQUE ("user_id", "service_id");



CREATE INDEX "idx_admin_notifications_admin_unread" ON "public"."admin_notifications" USING "btree" ("admin_id", "is_read", "created_at" DESC);



CREATE INDEX "idx_admin_notifications_read_admin" ON "public"."admin_notifications_read" USING "btree" ("admin_id");



CREATE INDEX "idx_admin_notifications_read_notification" ON "public"."admin_notifications_read" USING "btree" ("notification_id");



CREATE INDEX "idx_admin_users_email" ON "public"."admin_users" USING "btree" ("email");



CREATE INDEX "idx_admin_users_role_id" ON "public"."admin_users" USING "btree" ("role_id");



CREATE INDEX "idx_bookings_applied_promo_code" ON "public"."bookings" USING "btree" ("applied_promo_code");



CREATE INDEX "idx_bookings_service_location" ON "public"."bookings" USING "btree" ("service_location");



CREATE INDEX "idx_categories_active" ON "public"."categories" USING "btree" ("is_active");



CREATE INDEX "idx_categories_name" ON "public"."categories" USING "btree" ("name");



CREATE INDEX "idx_payment_callbacks_payment_id" ON "public"."payment_callbacks" USING "btree" ("payment_id");



CREATE INDEX "idx_payment_callbacks_provider_reference" ON "public"."payment_callbacks" USING "btree" ("provider_reference");



CREATE INDEX "idx_payments_booking_id" ON "public"."payments" USING "btree" ("booking_id");



CREATE INDEX "idx_payments_created_at" ON "public"."payments" USING "btree" ("created_at" DESC);



CREATE INDEX "idx_payments_product_order_id" ON "public"."payments" USING "btree" ("product_order_id");



CREATE INDEX "idx_payments_provider_reference" ON "public"."payments" USING "btree" ("provider_reference");



CREATE INDEX "idx_payments_status" ON "public"."payments" USING "btree" ("status");



CREATE INDEX "idx_payments_transaction_id" ON "public"."payments" USING "btree" ("transaction_id");



CREATE INDEX "idx_product_categories_is_active" ON "public"."product_categories" USING "btree" ("is_active");



CREATE INDEX "idx_product_categories_slug" ON "public"."product_categories" USING "btree" ("slug");



CREATE INDEX "idx_product_categories_sort_order" ON "public"."product_categories" USING "btree" ("sort_order");



CREATE INDEX "idx_product_categories_status" ON "public"."product_categories" USING "btree" ("status");



CREATE INDEX "idx_product_order_items_order_id" ON "public"."product_order_items" USING "btree" ("order_id");



CREATE INDEX "idx_product_order_items_product_id" ON "public"."product_order_items" USING "btree" ("product_id");



CREATE INDEX "idx_product_orders_applied_promo_code" ON "public"."product_orders" USING "btree" ("applied_promo_code") WHERE ("applied_promo_code" IS NOT NULL);



CREATE INDEX "idx_product_orders_created_at" ON "public"."product_orders" USING "btree" ("created_at" DESC);



CREATE INDEX "idx_product_orders_status" ON "public"."product_orders" USING "btree" ("status");



CREATE INDEX "idx_product_orders_user_id" ON "public"."product_orders" USING "btree" ("user_id");



CREATE INDEX "idx_products_category_id" ON "public"."products" USING "btree" ("category_id");



CREATE INDEX "idx_products_country" ON "public"."products" USING "btree" ("country");



CREATE INDEX "idx_products_created_at" ON "public"."products" USING "btree" ("created_at" DESC);



CREATE INDEX "idx_products_is_active" ON "public"."products" USING "btree" ("is_active");



CREATE INDEX "idx_products_promo_code" ON "public"."products" USING "btree" ("promo_code") WHERE ("promo_code" IS NOT NULL);



CREATE INDEX "idx_profiles_email" ON "public"."profiles" USING "btree" ("email");



CREATE INDEX "idx_profiles_phone" ON "public"."profiles" USING "btree" ("phone");



CREATE INDEX "idx_role_permissions_perm_id" ON "public"."role_permissions" USING "btree" ("permission_id");



CREATE INDEX "idx_role_permissions_role_id" ON "public"."role_permissions" USING "btree" ("role_id");



CREATE INDEX "idx_service_providers_approval_status" ON "public"."service_providers" USING "btree" ("approval_status");



CREATE UNIQUE INDEX "idx_service_providers_claim_token" ON "public"."service_providers" USING "btree" ("provider_claim_token") WHERE ("provider_claim_token" IS NOT NULL);



CREATE INDEX "idx_service_providers_country" ON "public"."service_providers" USING "btree" ("country");



CREATE UNIQUE INDEX "idx_service_providers_provider_user_id" ON "public"."service_providers" USING "btree" ("provider_user_id");



CREATE INDEX "idx_services_approval_status" ON "public"."services" USING "btree" ("approval_status");



CREATE INDEX "idx_services_category_id" ON "public"."services" USING "btree" ("category_id");



CREATE INDEX "idx_services_created_by_provider_id" ON "public"."services" USING "btree" ("created_by_provider_id");



CREATE INDEX "idx_vehicles_profile_id" ON "public"."vehicles" USING "btree" ("profile_id");



CREATE UNIQUE INDEX "payment_callbacks_event_key_key" ON "public"."payment_callbacks" USING "btree" ("event_key");



CREATE UNIQUE INDEX "payments_one_pending_booking_deposit" ON "public"."payments" USING "btree" ("booking_id") WHERE (("operation_type" = 'deposit'::"text") AND ("status" = 'pending'::"text") AND ("booking_id" IS NOT NULL));



CREATE UNIQUE INDEX "payments_one_pending_order_deposit" ON "public"."payments" USING "btree" ("product_order_id") WHERE (("operation_type" = 'deposit'::"text") AND ("status" = 'pending'::"text") AND ("product_order_id" IS NOT NULL));



CREATE UNIQUE INDEX "payments_one_pending_parent_refund" ON "public"."payments" USING "btree" ("parent_payment_id") WHERE (("operation_type" = 'refund'::"text") AND ("status" = 'pending'::"text") AND ("parent_payment_id" IS NOT NULL));



CREATE UNIQUE INDEX "payments_pending_booking_deposit_uidx" ON "public"."payments" USING "btree" ("booking_id") WHERE (("operation_type" = 'deposit'::"text") AND ("status" = 'pending'::"text") AND ("booking_id" IS NOT NULL));



CREATE UNIQUE INDEX "payments_pending_product_order_deposit_uidx" ON "public"."payments" USING "btree" ("product_order_id") WHERE (("operation_type" = 'deposit'::"text") AND ("status" = 'pending'::"text") AND ("product_order_id" IS NOT NULL));



CREATE UNIQUE INDEX "payments_pending_refund_parent_uidx" ON "public"."payments" USING "btree" ("parent_payment_id") WHERE (("operation_type" = 'refund'::"text") AND ("status" = 'pending'::"text") AND ("parent_payment_id" IS NOT NULL));



CREATE UNIQUE INDEX "payments_refund_idempotency_key" ON "public"."payments" USING "btree" ("idempotency_key") WHERE (("operation_type" = 'refund'::"text") AND ("parent_payment_id" IS NOT NULL) AND ("idempotency_key" IS NOT NULL));



CREATE INDEX "product_order_fulfillments_refund_queue" ON "public"."product_order_fulfillments" USING "btree" ("created_at") WHERE (("status" = ANY (ARRAY['out_of_stock'::"text", 'cancelled'::"text"])) AND ("refund_status" = 'pending'::"text"));



CREATE OR REPLACE TRIGGER "bookings_require_delivery_address" BEFORE INSERT OR UPDATE OF "user_id", "service_location", "delivery_address", "delivery_city", "delivery_notes" ON "public"."bookings" FOR EACH ROW EXECUTE FUNCTION "public"."enforce_delivery_address"();



CREATE OR REPLACE TRIGGER "payments_fulfill_product_order" AFTER INSERT OR UPDATE OF "status" ON "public"."payments" FOR EACH ROW WHEN ((("new"."provider" = 'pawapay'::"text") AND ("new"."operation_type" = 'deposit'::"text") AND ("new"."status" = 'completed'::"text") AND ("new"."product_order_id" IS NOT NULL))) EXECUTE FUNCTION "public"."fulfill_pawapay_product_order_after_payment"();



CREATE OR REPLACE TRIGGER "payments_pawapay_initiation_state_guard" BEFORE UPDATE OF "initiation_state" ON "public"."payments" FOR EACH ROW EXECUTE FUNCTION "public"."enforce_pawapay_initiation_state"();



CREATE OR REPLACE TRIGGER "payments_sync_order" AFTER INSERT OR UPDATE ON "public"."payments" FOR EACH ROW EXECUTE FUNCTION "public"."sync_payment_to_order"();



CREATE OR REPLACE TRIGGER "payments_updated_at" BEFORE UPDATE ON "public"."payments" FOR EACH ROW EXECUTE FUNCTION "public"."update_payments_updated_at"();



CREATE OR REPLACE TRIGGER "product_categories_updated_at" BEFORE UPDATE ON "public"."product_categories" FOR EACH ROW EXECUTE FUNCTION "public"."update_product_categories_updated_at"();



CREATE OR REPLACE TRIGGER "product_order_items_pending_guard" BEFORE INSERT OR DELETE OR UPDATE ON "public"."product_order_items" FOR EACH ROW EXECUTE FUNCTION "public"."require_product_order_items_pending"();



CREATE OR REPLACE TRIGGER "product_orders_require_delivery_address" BEFORE INSERT OR UPDATE OF "user_id", "delivery_address", "delivery_city", "delivery_notes" ON "public"."product_orders" FOR EACH ROW EXECUTE FUNCTION "public"."enforce_delivery_address"();



CREATE OR REPLACE TRIGGER "product_orders_updated_at" BEFORE UPDATE ON "public"."product_orders" FOR EACH ROW EXECUTE FUNCTION "public"."update_product_orders_updated_at"();



CREATE OR REPLACE TRIGGER "products_updated_at" BEFORE UPDATE ON "public"."products" FOR EACH ROW EXECUTE FUNCTION "public"."update_products_updated_at"();



CREATE OR REPLACE TRIGGER "trg_admin_notify_bookings" AFTER INSERT ON "public"."bookings" FOR EACH ROW EXECUTE FUNCTION "public"."admin_notify"();



CREATE OR REPLACE TRIGGER "trg_admin_notify_providers" AFTER INSERT ON "public"."service_providers" FOR EACH ROW EXECUTE FUNCTION "public"."admin_notify"();



CREATE OR REPLACE TRIGGER "trg_admin_notify_reviews" AFTER INSERT ON "public"."reviews" FOR EACH ROW EXECUTE FUNCTION "public"."admin_notify"();



CREATE OR REPLACE TRIGGER "trg_admin_notify_users" AFTER INSERT ON "public"."users" FOR EACH ROW EXECUTE FUNCTION "public"."admin_notify"();



CREATE OR REPLACE TRIGGER "trg_prevent_unauthorized_admin_role_assignment" BEFORE INSERT OR UPDATE OF "role" ON "public"."users" FOR EACH ROW EXECUTE FUNCTION "public"."prevent_unauthorized_admin_role_assignment"();



CREATE OR REPLACE TRIGGER "update_bookings_updated_at" BEFORE UPDATE ON "public"."bookings" FOR EACH ROW EXECUTE FUNCTION "public"."update_updated_at_column"();



ALTER TABLE ONLY "public"."admin_notifications"
    ADD CONSTRAINT "admin_notifications_admin_id_fkey" FOREIGN KEY ("admin_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."admin_notifications_read"
    ADD CONSTRAINT "admin_notifications_read_admin_id_fkey" FOREIGN KEY ("admin_id") REFERENCES "public"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."admin_users"
    ADD CONSTRAINT "admin_users_id_fkey" FOREIGN KEY ("id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."admin_users"
    ADD CONSTRAINT "admin_users_role_id_fkey" FOREIGN KEY ("role_id") REFERENCES "public"."roles"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."booking_addons"
    ADD CONSTRAINT "booking_addons_addon_id_fkey" FOREIGN KEY ("addon_id") REFERENCES "public"."service_addons"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."booking_addons"
    ADD CONSTRAINT "booking_addons_booking_id_fkey" FOREIGN KEY ("booking_id") REFERENCES "public"."bookings"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."bookings"
    ADD CONSTRAINT "bookings_provider_id_fkey" FOREIGN KEY ("provider_id") REFERENCES "public"."service_providers"("id");



ALTER TABLE ONLY "public"."bookings"
    ADD CONSTRAINT "bookings_provider_service_id_fkey" FOREIGN KEY ("provider_service_id") REFERENCES "public"."service_provider_services"("id");



ALTER TABLE ONLY "public"."bookings"
    ADD CONSTRAINT "bookings_service_id_fkey" FOREIGN KEY ("service_id") REFERENCES "public"."services"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."bookings"
    ADD CONSTRAINT "bookings_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."notifications"
    ADD CONSTRAINT "notifications_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."payment_callbacks"
    ADD CONSTRAINT "payment_callbacks_payment_id_fkey" FOREIGN KEY ("payment_id") REFERENCES "public"."payments"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."payments"
    ADD CONSTRAINT "payments_booking_id_fkey" FOREIGN KEY ("booking_id") REFERENCES "public"."bookings"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."payments"
    ADD CONSTRAINT "payments_parent_payment_id_fkey" FOREIGN KEY ("parent_payment_id") REFERENCES "public"."payments"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."payments"
    ADD CONSTRAINT "payments_product_order_id_fkey" FOREIGN KEY ("product_order_id") REFERENCES "public"."product_orders"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."product_order_fulfillments"
    ADD CONSTRAINT "product_order_fulfillments_order_id_fkey" FOREIGN KEY ("order_id") REFERENCES "public"."product_orders"("id") ON DELETE RESTRICT;



ALTER TABLE ONLY "public"."product_order_fulfillments"
    ADD CONSTRAINT "product_order_fulfillments_payment_id_fkey" FOREIGN KEY ("payment_id") REFERENCES "public"."payments"("id") ON DELETE RESTRICT;



ALTER TABLE ONLY "public"."product_order_items"
    ADD CONSTRAINT "product_order_items_order_id_fkey" FOREIGN KEY ("order_id") REFERENCES "public"."product_orders"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."product_order_items"
    ADD CONSTRAINT "product_order_items_product_id_fkey" FOREIGN KEY ("product_id") REFERENCES "public"."products"("id") ON DELETE RESTRICT;



ALTER TABLE ONLY "public"."product_orders"
    ADD CONSTRAINT "product_orders_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."products"
    ADD CONSTRAINT "products_category_id_fkey" FOREIGN KEY ("category_id") REFERENCES "public"."product_categories"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_id_fkey" FOREIGN KEY ("id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."reviews"
    ADD CONSTRAINT "reviews_booking_id_fkey" FOREIGN KEY ("booking_id") REFERENCES "public"."bookings"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."reviews"
    ADD CONSTRAINT "reviews_provider_id_fkey" FOREIGN KEY ("provider_id") REFERENCES "public"."service_providers"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."reviews_ratings"
    ADD CONSTRAINT "reviews_ratings_booking_id_fkey" FOREIGN KEY ("booking_id") REFERENCES "public"."bookings"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."reviews_ratings"
    ADD CONSTRAINT "reviews_ratings_provider_id_fkey" FOREIGN KEY ("provider_id") REFERENCES "public"."service_providers"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."reviews_ratings"
    ADD CONSTRAINT "reviews_ratings_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."reviews"
    ADD CONSTRAINT "reviews_service_id_fkey" FOREIGN KEY ("service_id") REFERENCES "public"."services"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."reviews"
    ADD CONSTRAINT "reviews_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."role_permissions"
    ADD CONSTRAINT "role_permissions_permission_id_fkey" FOREIGN KEY ("permission_id") REFERENCES "public"."permissions"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."role_permissions"
    ADD CONSTRAINT "role_permissions_role_id_fkey" FOREIGN KEY ("role_id") REFERENCES "public"."roles"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."service_addons"
    ADD CONSTRAINT "service_addons_service_id_fkey" FOREIGN KEY ("service_id") REFERENCES "public"."services"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."service_provider_discounts"
    ADD CONSTRAINT "service_provider_discounts_service_id_fkey" FOREIGN KEY ("service_id") REFERENCES "public"."services"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."service_provider_discounts"
    ADD CONSTRAINT "service_provider_discounts_service_provider_id_fkey" FOREIGN KEY ("service_provider_id") REFERENCES "public"."service_providers"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."service_provider_services"
    ADD CONSTRAINT "service_provider_services_provider_id_fkey" FOREIGN KEY ("provider_id") REFERENCES "public"."service_providers"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."service_provider_services"
    ADD CONSTRAINT "service_provider_services_service_id_fkey" FOREIGN KEY ("service_id") REFERENCES "public"."services"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."service_providers"
    ADD CONSTRAINT "service_providers_provider_user_id_fkey" FOREIGN KEY ("provider_user_id") REFERENCES "auth"."users"("id");



ALTER TABLE ONLY "public"."service_providers"
    ADD CONSTRAINT "service_providers_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."services"
    ADD CONSTRAINT "services_category_id_fkey" FOREIGN KEY ("category_id") REFERENCES "public"."categories"("id");



ALTER TABLE ONLY "public"."services"
    ADD CONSTRAINT "services_created_by_provider_id_fkey" FOREIGN KEY ("created_by_provider_id") REFERENCES "public"."service_providers"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."support_tickets"
    ADD CONSTRAINT "support_tickets_assigned_to_fkey" FOREIGN KEY ("assigned_to") REFERENCES "public"."users"("id");



ALTER TABLE ONLY "public"."support_tickets"
    ADD CONSTRAINT "support_tickets_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."ticket_messages"
    ADD CONSTRAINT "ticket_messages_sender_id_fkey" FOREIGN KEY ("sender_id") REFERENCES "public"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."ticket_messages"
    ADD CONSTRAINT "ticket_messages_ticket_id_fkey" FOREIGN KEY ("ticket_id") REFERENCES "public"."support_tickets"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."users"
    ADD CONSTRAINT "users_id_fkey" FOREIGN KEY ("id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."vehicles"
    ADD CONSTRAINT "vehicles_profile_id_fkey" FOREIGN KEY ("profile_id") REFERENCES "public"."profiles"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."wishlist"
    ADD CONSTRAINT "wishlist_service_id_fkey" FOREIGN KEY ("service_id") REFERENCES "public"."services"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."wishlist"
    ADD CONSTRAINT "wishlist_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



CREATE POLICY "Admin full access to promotions" ON "public"."promotions" USING ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text"))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "Admins can delete providers" ON "public"."service_providers" FOR DELETE USING ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "Admins can delete services" ON "public"."services" FOR DELETE USING ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "Admins can insert providers" ON "public"."service_providers" FOR INSERT WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "Admins can insert services" ON "public"."services" FOR INSERT WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "Admins can manage all provider discounts" ON "public"."service_provider_discounts" USING ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "Admins can manage all provider services" ON "public"."service_provider_services" USING ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "Admins can manage service addons" ON "public"."service_addons" USING ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "Admins can update providers" ON "public"."service_providers" FOR UPDATE USING ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text"))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "Admins can update services" ON "public"."services" FOR UPDATE USING ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text"))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "Admins can view all bookings" ON "public"."bookings" FOR SELECT TO "authenticated" USING ("public"."is_admin"());



CREATE POLICY "Admins can view all payments" ON "public"."payments" FOR SELECT TO "authenticated" USING ("public"."is_admin"());



CREATE POLICY "Admins can view all providers" ON "public"."service_providers" FOR SELECT TO "authenticated" USING ("public"."is_admin"());



CREATE POLICY "Admins can view all tickets" ON "public"."support_tickets" FOR SELECT USING ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "Admins can view all users" ON "public"."users" FOR SELECT TO "authenticated" USING ("public"."is_admin"());



CREATE POLICY "Admins can view and send messages" ON "public"."ticket_messages" USING ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "Admins manage own notification reads" ON "public"."admin_notifications_read" TO "authenticated" USING (("auth"."uid"() = "admin_id")) WITH CHECK (("auth"."uid"() = "admin_id"));



CREATE POLICY "Anyone can view reviews" ON "public"."reviews" FOR SELECT TO "authenticated" USING (true);



CREATE POLICY "Anyone can view services" ON "public"."services" FOR SELECT USING (("is_active" = true));



CREATE POLICY "Callbacks readable by admin" ON "public"."payment_callbacks" FOR SELECT TO "authenticated" USING ("public"."is_admin"());



CREATE POLICY "Payments insertable by authenticated" ON "public"."payments" FOR INSERT TO "authenticated" WITH CHECK (true);



CREATE POLICY "Payments readable by owner or admin" ON "public"."payments" FOR SELECT TO "authenticated" USING (("public"."is_admin"() OR ("booking_id" IN ( SELECT "bookings"."id"
   FROM "public"."bookings"
  WHERE ("bookings"."user_id" = "auth"."uid"()))) OR ("product_order_id" IN ( SELECT "product_orders"."id"
   FROM "public"."product_orders"
  WHERE ("product_orders"."user_id" = "auth"."uid"())))));



CREATE POLICY "Payments updatable by admin only" ON "public"."payments" FOR UPDATE TO "authenticated" USING ("public"."is_admin"());



CREATE POLICY "Product categories deletable by authenticated" ON "public"."product_categories" FOR DELETE USING (("auth"."role"() = 'authenticated'::"text"));



CREATE POLICY "Product categories insertable by authenticated" ON "public"."product_categories" FOR INSERT WITH CHECK (("auth"."role"() = 'authenticated'::"text"));



CREATE POLICY "Product categories readable by all" ON "public"."product_categories" FOR SELECT USING (true);



CREATE POLICY "Product categories updatable by authenticated" ON "public"."product_categories" FOR UPDATE USING (("auth"."role"() = 'authenticated'::"text"));



CREATE POLICY "Product order items insertable by authenticated" ON "public"."product_order_items" FOR INSERT WITH CHECK (("auth"."role"() = 'authenticated'::"text"));



CREATE POLICY "Product order items selectable by order owner or admin" ON "public"."product_order_items" FOR SELECT USING ((EXISTS ( SELECT 1
   FROM "public"."product_orders"
  WHERE (("product_orders"."id" = "product_order_items"."order_id") AND (("product_orders"."user_id" = "auth"."uid"()) OR (EXISTS ( SELECT 1
           FROM "public"."users"
          WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))))))));



CREATE POLICY "Product orders insertable by authenticated" ON "public"."product_orders" FOR INSERT WITH CHECK (("auth"."role"() = 'authenticated'::"text"));



CREATE POLICY "Product orders selectable by owner or admin" ON "public"."product_orders" FOR SELECT USING ((("auth"."role"() = 'authenticated'::"text") AND (("user_id" = "auth"."uid"()) OR (EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))))));



CREATE POLICY "Product orders updatable by authenticated" ON "public"."product_orders" FOR UPDATE USING (("auth"."role"() = 'authenticated'::"text"));



CREATE POLICY "Products deletable by authenticated" ON "public"."products" FOR DELETE USING (("auth"."role"() = 'authenticated'::"text"));



CREATE POLICY "Products insertable by authenticated" ON "public"."products" FOR INSERT WITH CHECK (("auth"."role"() = 'authenticated'::"text"));



CREATE POLICY "Products readable by all" ON "public"."products" FOR SELECT USING (true);



CREATE POLICY "Products updatable by authenticated" ON "public"."products" FOR UPDATE USING (("auth"."role"() = 'authenticated'::"text"));



CREATE POLICY "Providers can insert own" ON "public"."service_providers" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Providers can manage own discounts" ON "public"."service_provider_discounts" USING (("service_provider_id" IN ( SELECT "service_providers"."id"
   FROM "public"."service_providers"
  WHERE ("service_providers"."user_id" = "auth"."uid"()))));



CREATE POLICY "Providers can respond to reviews" ON "public"."reviews_ratings" FOR UPDATE USING (("provider_id" IN ( SELECT "service_providers"."id"
   FROM "public"."service_providers"
  WHERE ("service_providers"."user_id" = "auth"."uid"()))));



CREATE POLICY "Providers can update own" ON "public"."service_providers" FOR UPDATE USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Public can view active promotions" ON "public"."promotions" FOR SELECT USING ((("is_active" = true) AND (("start_date" IS NULL) OR ("start_date" <= "now"())) AND (("end_date" IS NULL) OR ("end_date" >= "now"()))));



CREATE POLICY "Public can view active provider discounts" ON "public"."service_provider_discounts" FOR SELECT USING ((("is_active" = true) AND ("start_date" <= "now"()) AND (("end_date" IS NULL) OR ("end_date" >= "now"()))));



CREATE POLICY "Public can view active provider services" ON "public"."service_provider_services" FOR SELECT USING (("is_available" = true));



CREATE POLICY "Public can view active service addons" ON "public"."service_addons" FOR SELECT USING (("is_active" = true));



CREATE POLICY "Public can view providers" ON "public"."service_providers" FOR SELECT USING (true);



CREATE POLICY "Public can view reviews" ON "public"."reviews_ratings" FOR SELECT USING (("is_visible" = true));



CREATE POLICY "Public can view services" ON "public"."services" FOR SELECT USING (("is_active" = true));



CREATE POLICY "Public view active promotions" ON "public"."promotions" FOR SELECT USING (("is_active" = true));



CREATE POLICY "Users can create bookings" ON "public"."bookings" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can create own booking addons" ON "public"."booking_addons" FOR INSERT WITH CHECK (("booking_id" IN ( SELECT "bookings"."id"
   FROM "public"."bookings"
  WHERE ("bookings"."user_id" = "auth"."uid"()))));



CREATE POLICY "Users can create own reviews" ON "public"."reviews" FOR INSERT TO "authenticated" WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can create own wishlist" ON "public"."wishlist" FOR INSERT TO "authenticated" WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can create payments" ON "public"."payments" FOR INSERT TO "authenticated" WITH CHECK (("auth"."uid"() IS NOT NULL));



CREATE POLICY "Users can create reviews for own bookings" ON "public"."reviews_ratings" FOR INSERT WITH CHECK ((("auth"."uid"() = "user_id") AND ("booking_id" IN ( SELECT "bookings"."id"
   FROM "public"."bookings"
  WHERE (("bookings"."user_id" = "auth"."uid"()) AND ("bookings"."status" = 'completed'::"text"))))));



CREATE POLICY "Users can create their own payments" ON "public"."payments" FOR INSERT TO "authenticated" WITH CHECK (("auth"."uid"() IS NOT NULL));



CREATE POLICY "Users can create tickets" ON "public"."support_tickets" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can delete own wishlist" ON "public"."wishlist" FOR DELETE TO "authenticated" USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own profile" ON "public"."users" FOR INSERT WITH CHECK (("auth"."uid"() = "id"));



CREATE POLICY "Users can send messages in own tickets" ON "public"."ticket_messages" FOR INSERT WITH CHECK ((("ticket_id" IN ( SELECT "support_tickets"."id"
   FROM "public"."support_tickets"
  WHERE ("support_tickets"."user_id" = "auth"."uid"()))) AND ("sender_id" = "auth"."uid"())));



CREATE POLICY "Users can update own bookings" ON "public"."bookings" FOR UPDATE USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can update own notifications" ON "public"."notifications" FOR UPDATE USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can update own profile" ON "public"."users" FOR UPDATE USING (("auth"."uid"() = "id"));



CREATE POLICY "Users can view messages in own tickets" ON "public"."ticket_messages" FOR SELECT USING (("ticket_id" IN ( SELECT "support_tickets"."id"
   FROM "public"."support_tickets"
  WHERE ("support_tickets"."user_id" = "auth"."uid"()))));



CREATE POLICY "Users can view own booking addons" ON "public"."booking_addons" FOR SELECT USING (("booking_id" IN ( SELECT "bookings"."id"
   FROM "public"."bookings"
  WHERE ("bookings"."user_id" = "auth"."uid"()))));



CREATE POLICY "Users can view own bookings" ON "public"."bookings" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view own notifications" ON "public"."notifications" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view own payments" ON "public"."payments" FOR SELECT USING (("booking_id" IN ( SELECT "bookings"."id"
   FROM "public"."bookings"
  WHERE ("bookings"."user_id" = "auth"."uid"()))));



CREATE POLICY "Users can view own profile" ON "public"."users" FOR SELECT USING (("auth"."uid"() = "id"));



CREATE POLICY "Users can view own tickets" ON "public"."support_tickets" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view own wishlist" ON "public"."wishlist" FOR SELECT TO "authenticated" USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view their own payments" ON "public"."payments" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."bookings"
  WHERE (("bookings"."id" = "payments"."booking_id") AND ("bookings"."user_id" = "auth"."uid"())))));



ALTER TABLE "public"."admin_notifications" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."admin_notifications_read" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "admin_notifications_self" ON "public"."admin_notifications" TO "authenticated" USING (("admin_id" = "auth"."uid"())) WITH CHECK (("admin_id" = "auth"."uid"()));



ALTER TABLE "public"."admin_users" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "admin_users_select_own" ON "public"."admin_users" FOR SELECT TO "authenticated" USING (("auth"."uid"() = "id"));



CREATE POLICY "admin_users_update_own_profile" ON "public"."admin_users" FOR UPDATE TO "authenticated" USING (("auth"."uid"() = "id")) WITH CHECK (("auth"."uid"() = "id"));



ALTER TABLE "public"."booking_addons" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."bookings" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."categories" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "categories_delete_admin" ON "public"."categories" FOR DELETE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "categories_insert_admin" ON "public"."categories" FOR INSERT TO "authenticated" WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "categories_select_active" ON "public"."categories" FOR SELECT USING (("is_active" = true));



CREATE POLICY "categories_select_all" ON "public"."categories" FOR SELECT USING (true);



CREATE POLICY "categories_update_admin" ON "public"."categories" FOR UPDATE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



ALTER TABLE "public"."notifications" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."payment_callbacks" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."payments" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."permissions" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "permissions_select_all" ON "public"."permissions" FOR SELECT TO "authenticated" USING (true);



ALTER TABLE "public"."product_categories" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."product_order_fulfillments" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."product_order_items" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."product_orders" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."products" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."profiles" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "profiles_select_own" ON "public"."profiles" FOR SELECT TO "authenticated" USING (("auth"."uid"() = "id"));



CREATE POLICY "profiles_update_own" ON "public"."profiles" FOR UPDATE TO "authenticated" USING (("auth"."uid"() = "id")) WITH CHECK (("auth"."uid"() = "id"));



ALTER TABLE "public"."promotions" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."reviews" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."reviews_ratings" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."role_permissions" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "role_permissions_select_all" ON "public"."role_permissions" FOR SELECT TO "authenticated" USING (true);



ALTER TABLE "public"."roles" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "roles_select_all" ON "public"."roles" FOR SELECT TO "authenticated" USING (true);



ALTER TABLE "public"."service_addons" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."service_provider_discounts" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."service_provider_services" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "service_provider_services_delete_own" ON "public"."service_provider_services" FOR DELETE TO "authenticated" USING (("provider_id" IN ( SELECT "service_providers"."id"
   FROM "public"."service_providers"
  WHERE ("service_providers"."provider_user_id" = "auth"."uid"()))));



CREATE POLICY "service_provider_services_insert_own" ON "public"."service_provider_services" FOR INSERT TO "authenticated" WITH CHECK (("provider_id" IN ( SELECT "service_providers"."id"
   FROM "public"."service_providers"
  WHERE ("service_providers"."provider_user_id" = "auth"."uid"()))));



CREATE POLICY "service_provider_services_select_own" ON "public"."service_provider_services" FOR SELECT TO "authenticated" USING (("provider_id" IN ( SELECT "service_providers"."id"
   FROM "public"."service_providers"
  WHERE ("service_providers"."provider_user_id" = "auth"."uid"()))));



CREATE POLICY "service_provider_services_update_own" ON "public"."service_provider_services" FOR UPDATE TO "authenticated" USING (("provider_id" IN ( SELECT "service_providers"."id"
   FROM "public"."service_providers"
  WHERE ("service_providers"."provider_user_id" = "auth"."uid"())))) WITH CHECK (("provider_id" IN ( SELECT "service_providers"."id"
   FROM "public"."service_providers"
  WHERE ("service_providers"."provider_user_id" = "auth"."uid"()))));



ALTER TABLE "public"."service_providers" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "service_providers_select_admin" ON "public"."service_providers" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "service_providers_select_approved" ON "public"."service_providers" FOR SELECT TO "authenticated" USING (("approval_status" = 'approved'::"text"));



CREATE POLICY "service_providers_select_owner" ON "public"."service_providers" FOR SELECT TO "authenticated" USING (("provider_user_id" = "auth"."uid"()));



CREATE POLICY "service_providers_update_claim" ON "public"."service_providers" FOR UPDATE TO "authenticated" USING ((("provider_claim_used_at" IS NULL) AND ("provider_user_id" IS NULL) AND ("provider_claim_token" IS NOT NULL))) WITH CHECK ((("provider_user_id" = "auth"."uid"()) AND ("provider_claim_used_at" IS NOT NULL)));



ALTER TABLE "public"."services" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "services_delete_owner" ON "public"."services" FOR DELETE TO "authenticated" USING (("created_by_provider_id" IN ( SELECT "service_providers"."id"
   FROM "public"."service_providers"
  WHERE (("service_providers"."provider_user_id" = "auth"."uid"()) OR ("service_providers"."user_id" = "auth"."uid"())))));



CREATE POLICY "services_insert_provider" ON "public"."services" FOR INSERT TO "authenticated" WITH CHECK (("created_by_provider_id" IN ( SELECT "service_providers"."id"
   FROM "public"."service_providers"
  WHERE (("service_providers"."provider_user_id" = "auth"."uid"()) OR ("service_providers"."user_id" = "auth"."uid"())))));



CREATE POLICY "services_select_admin" ON "public"."services" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."users"
  WHERE (("users"."id" = "auth"."uid"()) AND ("users"."role" = 'admin'::"text")))));



CREATE POLICY "services_select_approved" ON "public"."services" FOR SELECT TO "authenticated" USING ((("approval_status" = 'approved'::"text") AND ("is_active" = true)));



CREATE POLICY "services_select_owner" ON "public"."services" FOR SELECT TO "authenticated" USING (("created_by_provider_id" IN ( SELECT "service_providers"."id"
   FROM "public"."service_providers"
  WHERE (("service_providers"."provider_user_id" = "auth"."uid"()) OR ("service_providers"."user_id" = "auth"."uid"())))));



CREATE POLICY "services_update_owner" ON "public"."services" FOR UPDATE TO "authenticated" USING (("created_by_provider_id" IN ( SELECT "service_providers"."id"
   FROM "public"."service_providers"
  WHERE (("service_providers"."provider_user_id" = "auth"."uid"()) OR ("service_providers"."user_id" = "auth"."uid"())))));



ALTER TABLE "public"."support_tickets" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."ticket_messages" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."trigger_log" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."users" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."vehicles" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "vehicles_delete_own" ON "public"."vehicles" FOR DELETE TO "authenticated" USING (("profile_id" = "auth"."uid"()));



CREATE POLICY "vehicles_insert_own" ON "public"."vehicles" FOR INSERT TO "authenticated" WITH CHECK (("profile_id" = "auth"."uid"()));



CREATE POLICY "vehicles_select_own" ON "public"."vehicles" FOR SELECT TO "authenticated" USING (("profile_id" = "auth"."uid"()));



CREATE POLICY "vehicles_update_own" ON "public"."vehicles" FOR UPDATE TO "authenticated" USING (("profile_id" = "auth"."uid"())) WITH CHECK (("profile_id" = "auth"."uid"()));



ALTER TABLE "public"."wishlist" ENABLE ROW LEVEL SECURITY;


GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";



GRANT ALL ON FUNCTION "public"."admin_notify"() TO "anon";
GRANT ALL ON FUNCTION "public"."admin_notify"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."admin_notify"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."booking_currency_decimal_places"("p_currency" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."booking_currency_decimal_places"("p_currency" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."booking_currency_decimal_places"("p_currency" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."create_authoritative_booking"("p_service_id" "uuid", "p_provider_id" "uuid", "p_provider_service_id" "uuid", "p_booking_date" "date", "p_booking_time" time without time zone, "p_country" "text", "p_currency" "text", "p_service_location" "text", "p_delivery_address" "text", "p_delivery_city" "text", "p_delivery_notes" "text", "p_promo_code" "text", "p_addons" "jsonb") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_authoritative_booking"("p_service_id" "uuid", "p_provider_id" "uuid", "p_provider_service_id" "uuid", "p_booking_date" "date", "p_booking_time" time without time zone, "p_country" "text", "p_currency" "text", "p_service_location" "text", "p_delivery_address" "text", "p_delivery_city" "text", "p_delivery_notes" "text", "p_promo_code" "text", "p_addons" "jsonb") TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_authoritative_booking"("p_service_id" "uuid", "p_provider_id" "uuid", "p_provider_service_id" "uuid", "p_booking_date" "date", "p_booking_time" time without time zone, "p_country" "text", "p_currency" "text", "p_service_location" "text", "p_delivery_address" "text", "p_delivery_city" "text", "p_delivery_notes" "text", "p_promo_code" "text", "p_addons" "jsonb") TO "service_role";



REVOKE ALL ON FUNCTION "public"."create_validated_product_order"("p_user_id" "uuid", "p_product_id" "uuid", "p_quantity" integer, "p_promo_code" "text", "p_currency" "text", "p_country" "text", "p_payment_method" "text", "p_delivery_address" "text", "p_delivery_city" "text", "p_delivery_notes" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_validated_product_order"("p_user_id" "uuid", "p_product_id" "uuid", "p_quantity" integer, "p_promo_code" "text", "p_currency" "text", "p_country" "text", "p_payment_method" "text", "p_delivery_address" "text", "p_delivery_city" "text", "p_delivery_notes" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_validated_product_order"("p_user_id" "uuid", "p_product_id" "uuid", "p_quantity" integer, "p_promo_code" "text", "p_currency" "text", "p_country" "text", "p_payment_method" "text", "p_delivery_address" "text", "p_delivery_city" "text", "p_delivery_notes" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."deduct_product_stock"("p_product_id" "uuid", "p_quantity" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."deduct_product_stock"("p_product_id" "uuid", "p_quantity" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."deduct_product_stock"("p_product_id" "uuid", "p_quantity" integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."enforce_delivery_address"() TO "anon";
GRANT ALL ON FUNCTION "public"."enforce_delivery_address"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."enforce_delivery_address"() TO "service_role";



GRANT ALL ON FUNCTION "public"."enforce_pawapay_initiation_state"() TO "anon";
GRANT ALL ON FUNCTION "public"."enforce_pawapay_initiation_state"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."enforce_pawapay_initiation_state"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."fulfill_pawapay_product_order"("p_payment_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."fulfill_pawapay_product_order"("p_payment_id" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."fulfill_pawapay_product_order_after_payment"() TO "anon";
GRANT ALL ON FUNCTION "public"."fulfill_pawapay_product_order_after_payment"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."fulfill_pawapay_product_order_after_payment"() TO "service_role";



GRANT ALL ON FUNCTION "public"."get_current_user_role"() TO "anon";
GRANT ALL ON FUNCTION "public"."get_current_user_role"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_current_user_role"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."is_admin"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."is_admin"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."is_admin"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."is_supported_booking_market_currency"("p_country" "text", "p_currency" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."is_supported_booking_market_currency"("p_country" "text", "p_currency" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."is_supported_booking_market_currency"("p_country" "text", "p_currency" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."prevent_unauthorized_admin_role_assignment"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."prevent_unauthorized_admin_role_assignment"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."product_currency_decimal_places"("p_currency" "text") FROM PUBLIC;



GRANT ALL ON FUNCTION "public"."require_product_order_items_pending"() TO "anon";
GRANT ALL ON FUNCTION "public"."require_product_order_items_pending"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."require_product_order_items_pending"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."reserve_pawapay_deposit"("p_parent_type" "text", "p_parent_id" "uuid", "p_user_id" "uuid", "p_provider_reference" "uuid", "p_merchant_reference" "text", "p_amount" numeric, "p_currency" "text", "p_country" "text", "p_operator" "text", "p_phone_number" "text", "p_payment_method" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."reserve_pawapay_deposit"("p_parent_type" "text", "p_parent_id" "uuid", "p_user_id" "uuid", "p_provider_reference" "uuid", "p_merchant_reference" "text", "p_amount" numeric, "p_currency" "text", "p_country" "text", "p_operator" "text", "p_phone_number" "text", "p_payment_method" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."reserve_pawapay_refund"("p_payment_id" "uuid", "p_refund_id" "uuid", "p_amount" numeric, "p_idempotency_key" "text", "p_decimal_places" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."reserve_pawapay_refund"("p_payment_id" "uuid", "p_refund_id" "uuid", "p_amount" numeric, "p_idempotency_key" "text", "p_decimal_places" integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."restore_product_stock"("p_product_id" "uuid", "p_quantity" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."restore_product_stock"("p_product_id" "uuid", "p_quantity" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."restore_product_stock"("p_product_id" "uuid", "p_quantity" integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."sync_payment_to_order"() TO "anon";
GRANT ALL ON FUNCTION "public"."sync_payment_to_order"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."sync_payment_to_order"() TO "service_role";



GRANT ALL ON FUNCTION "public"."update_payments_updated_at"() TO "anon";
GRANT ALL ON FUNCTION "public"."update_payments_updated_at"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_payments_updated_at"() TO "service_role";



GRANT ALL ON FUNCTION "public"."update_product_categories_updated_at"() TO "anon";
GRANT ALL ON FUNCTION "public"."update_product_categories_updated_at"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_product_categories_updated_at"() TO "service_role";



GRANT ALL ON FUNCTION "public"."update_product_orders_updated_at"() TO "anon";
GRANT ALL ON FUNCTION "public"."update_product_orders_updated_at"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_product_orders_updated_at"() TO "service_role";



GRANT ALL ON FUNCTION "public"."update_products_updated_at"() TO "anon";
GRANT ALL ON FUNCTION "public"."update_products_updated_at"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_products_updated_at"() TO "service_role";



GRANT ALL ON FUNCTION "public"."update_updated_at_column"() TO "anon";
GRANT ALL ON FUNCTION "public"."update_updated_at_column"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_updated_at_column"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."validate_product_promo_code"("p_product_id" "uuid", "p_promo_code" "text", "p_quantity" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."validate_product_promo_code"("p_product_id" "uuid", "p_promo_code" "text", "p_quantity" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."validate_product_promo_code"("p_product_id" "uuid", "p_promo_code" "text", "p_quantity" integer) TO "service_role";



GRANT ALL ON TABLE "public"."admin_notifications" TO "anon";
GRANT ALL ON TABLE "public"."admin_notifications" TO "authenticated";
GRANT ALL ON TABLE "public"."admin_notifications" TO "service_role";



GRANT ALL ON TABLE "public"."admin_notifications_read" TO "anon";
GRANT ALL ON TABLE "public"."admin_notifications_read" TO "authenticated";
GRANT ALL ON TABLE "public"."admin_notifications_read" TO "service_role";



GRANT ALL ON TABLE "public"."admin_users" TO "anon";
GRANT ALL ON TABLE "public"."admin_users" TO "authenticated";
GRANT ALL ON TABLE "public"."admin_users" TO "service_role";



GRANT ALL ON TABLE "public"."booking_addons" TO "anon";
GRANT ALL ON TABLE "public"."booking_addons" TO "authenticated";
GRANT ALL ON TABLE "public"."booking_addons" TO "service_role";



GRANT ALL ON TABLE "public"."bookings" TO "anon";
GRANT ALL ON TABLE "public"."bookings" TO "authenticated";
GRANT ALL ON TABLE "public"."bookings" TO "service_role";



GRANT ALL ON TABLE "public"."categories" TO "anon";
GRANT ALL ON TABLE "public"."categories" TO "authenticated";
GRANT ALL ON TABLE "public"."categories" TO "service_role";



GRANT ALL ON TABLE "public"."notifications" TO "anon";
GRANT ALL ON TABLE "public"."notifications" TO "authenticated";
GRANT ALL ON TABLE "public"."notifications" TO "service_role";



GRANT ALL ON TABLE "public"."payment_callbacks" TO "anon";
GRANT ALL ON TABLE "public"."payment_callbacks" TO "authenticated";
GRANT ALL ON TABLE "public"."payment_callbacks" TO "service_role";



GRANT ALL ON TABLE "public"."payments" TO "anon";
GRANT ALL ON TABLE "public"."payments" TO "authenticated";
GRANT ALL ON TABLE "public"."payments" TO "service_role";



GRANT ALL ON TABLE "public"."permissions" TO "anon";
GRANT ALL ON TABLE "public"."permissions" TO "authenticated";
GRANT ALL ON TABLE "public"."permissions" TO "service_role";



GRANT ALL ON TABLE "public"."product_categories" TO "anon";
GRANT ALL ON TABLE "public"."product_categories" TO "authenticated";
GRANT ALL ON TABLE "public"."product_categories" TO "service_role";



GRANT ALL ON TABLE "public"."product_order_fulfillments" TO "service_role";



GRANT ALL ON TABLE "public"."product_order_items" TO "anon";
GRANT ALL ON TABLE "public"."product_order_items" TO "authenticated";
GRANT ALL ON TABLE "public"."product_order_items" TO "service_role";



GRANT ALL ON TABLE "public"."product_orders" TO "anon";
GRANT ALL ON TABLE "public"."product_orders" TO "authenticated";
GRANT ALL ON TABLE "public"."product_orders" TO "service_role";



GRANT ALL ON TABLE "public"."products" TO "anon";
GRANT ALL ON TABLE "public"."products" TO "authenticated";
GRANT ALL ON TABLE "public"."products" TO "service_role";



GRANT ALL ON TABLE "public"."profiles" TO "anon";
GRANT ALL ON TABLE "public"."profiles" TO "authenticated";
GRANT ALL ON TABLE "public"."profiles" TO "service_role";



GRANT ALL ON TABLE "public"."promotions" TO "anon";
GRANT ALL ON TABLE "public"."promotions" TO "authenticated";
GRANT ALL ON TABLE "public"."promotions" TO "service_role";



GRANT ALL ON TABLE "public"."reviews" TO "anon";
GRANT ALL ON TABLE "public"."reviews" TO "authenticated";
GRANT ALL ON TABLE "public"."reviews" TO "service_role";



GRANT ALL ON TABLE "public"."reviews_ratings" TO "anon";
GRANT ALL ON TABLE "public"."reviews_ratings" TO "authenticated";
GRANT ALL ON TABLE "public"."reviews_ratings" TO "service_role";



GRANT ALL ON TABLE "public"."role_permissions" TO "anon";
GRANT ALL ON TABLE "public"."role_permissions" TO "authenticated";
GRANT ALL ON TABLE "public"."role_permissions" TO "service_role";



GRANT ALL ON TABLE "public"."roles" TO "anon";
GRANT ALL ON TABLE "public"."roles" TO "authenticated";
GRANT ALL ON TABLE "public"."roles" TO "service_role";



GRANT ALL ON TABLE "public"."service_addons" TO "anon";
GRANT ALL ON TABLE "public"."service_addons" TO "authenticated";
GRANT ALL ON TABLE "public"."service_addons" TO "service_role";



GRANT ALL ON TABLE "public"."service_provider_discounts" TO "anon";
GRANT ALL ON TABLE "public"."service_provider_discounts" TO "authenticated";
GRANT ALL ON TABLE "public"."service_provider_discounts" TO "service_role";



GRANT ALL ON TABLE "public"."service_provider_services" TO "anon";
GRANT ALL ON TABLE "public"."service_provider_services" TO "authenticated";
GRANT ALL ON TABLE "public"."service_provider_services" TO "service_role";



GRANT ALL ON TABLE "public"."service_providers" TO "anon";
GRANT ALL ON TABLE "public"."service_providers" TO "authenticated";
GRANT ALL ON TABLE "public"."service_providers" TO "service_role";



GRANT ALL ON TABLE "public"."services" TO "anon";
GRANT ALL ON TABLE "public"."services" TO "authenticated";
GRANT ALL ON TABLE "public"."services" TO "service_role";



GRANT ALL ON TABLE "public"."support_tickets" TO "anon";
GRANT ALL ON TABLE "public"."support_tickets" TO "authenticated";
GRANT ALL ON TABLE "public"."support_tickets" TO "service_role";



GRANT ALL ON TABLE "public"."ticket_messages" TO "anon";
GRANT ALL ON TABLE "public"."ticket_messages" TO "authenticated";
GRANT ALL ON TABLE "public"."ticket_messages" TO "service_role";



GRANT ALL ON TABLE "public"."trigger_log" TO "anon";
GRANT ALL ON TABLE "public"."trigger_log" TO "authenticated";
GRANT ALL ON TABLE "public"."trigger_log" TO "service_role";



GRANT ALL ON SEQUENCE "public"."trigger_log_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."trigger_log_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."trigger_log_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."users" TO "anon";
GRANT ALL ON TABLE "public"."users" TO "authenticated";
GRANT ALL ON TABLE "public"."users" TO "service_role";



GRANT ALL ON TABLE "public"."vehicles" TO "anon";
GRANT ALL ON TABLE "public"."vehicles" TO "authenticated";
GRANT ALL ON TABLE "public"."vehicles" TO "service_role";



GRANT ALL ON TABLE "public"."wishlist" TO "anon";
GRANT ALL ON TABLE "public"."wishlist" TO "authenticated";
GRANT ALL ON TABLE "public"."wishlist" TO "service_role";



ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";







