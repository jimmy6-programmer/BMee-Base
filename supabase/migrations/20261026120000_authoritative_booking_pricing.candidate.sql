-- Booking prices must be derived from provider/service and add-on records,
-- not from values supplied by a mobile client.

DO $$
DECLARE
  v_missing TEXT[] := ARRAY[]::TEXT[];
BEGIN
  IF to_regclass('public.bookings') IS NULL THEN
    v_missing := array_append(v_missing, 'public.bookings');
  END IF;
  IF to_regclass('public.service_provider_services') IS NULL THEN
    v_missing := array_append(v_missing, 'public.service_provider_services');
  END IF;
  IF to_regclass('public.service_providers') IS NULL THEN
    v_missing := array_append(v_missing, 'public.service_providers');
  END IF;
  IF to_regclass('public.services') IS NULL THEN
    v_missing := array_append(v_missing, 'public.services');
  END IF;
  IF to_regclass('public.service_addons') IS NULL THEN
    v_missing := array_append(v_missing, 'public.service_addons');
  END IF;
  IF to_regclass('public.booking_addons') IS NULL THEN
    v_missing := array_append(v_missing, 'public.booking_addons');
  END IF;
  IF to_regclass('public.promotions') IS NULL THEN
    v_missing := array_append(v_missing, 'public.promotions');
  END IF;

  IF cardinality(v_missing) > 0 THEN
    RAISE EXCEPTION 'Booking pricing migration prerequisites missing: %',
      array_to_string(v_missing, ', ');
  END IF;
IF NOT EXISTS (
    SELECT 1
    FROM pg_trigger t
    JOIN pg_class c ON c.oid = t.tgrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname = 'bookings'
      AND t.tgname = 'bookings_require_delivery_address'
      AND NOT t.tgisinternal
  ) THEN
    RAISE EXCEPTION 'Booking pricing prerequisite missing: bookings_require_delivery_address trigger';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_constraint c
    WHERE c.conrelid = 'public.bookings'::regclass
      AND c.contype = 'c'
      AND c.conname <> 'bookings_country_currency_supported_check'
      AND pg_get_constraintdef(c.oid) ~* '(^|[^a-z_])(country|currency)([^a-z_]|$)'
  ) THEN
    RAISE EXCEPTION
      'Review existing bookings country/currency CHECK constraints before applying booking market validation';
  END IF;
  SELECT array_agg(format('%s.%s', required.table_name, required.column_name))
    INTO v_missing
  FROM (VALUES
    ('bookings', 'id'),
    ('bookings', 'user_id'),
    ('bookings', 'service_id'),
    ('bookings', 'provider_service_id'),
    ('bookings', 'booking_date'),
    ('bookings', 'booking_time'),
    ('bookings', 'total_price'),
    ('bookings', 'final_price'),
    ('bookings', 'booked_price'),
    ('bookings', 'applied_discount'),
    ('bookings', 'applied_discount_source'),
    ('bookings', 'applied_promo_code'),
    ('bookings', 'provider_name_snapshot'),
    ('bookings', 'service_name_snapshot'),
    ('bookings', 'service_location'),
    ('bookings', 'indoor_surcharge'),
    ('bookings', 'delivery_address'),
    ('bookings', 'delivery_city'),
    ('bookings', 'delivery_notes'),
    ('bookings', 'status'),
    ('service_provider_services', 'id'),
    ('service_provider_services', 'provider_id'),
    ('service_provider_services', 'service_id'),
    ('service_provider_services', 'price'),
    ('service_provider_services', 'currency'),
    ('service_provider_services', 'is_available'),
    ('service_provider_services', 'discount_type'),
    ('service_provider_services', 'discount_value'),
    ('service_provider_services', 'is_discount_active'),
    ('service_provider_services', 'start_date'),
    ('service_provider_services', 'end_date'),
    ('service_providers', 'id'),
    ('service_providers', 'business_name'),
    ('service_providers', 'country'),
    ('service_providers', 'approval_status'),
    ('services', 'id'),
    ('services', 'title'),
    ('services', 'is_active'),
    ('services', 'approval_status'),
    ('service_addons', 'id'),
    ('service_addons', 'service_id'),
    ('service_addons', 'price'),
    ('service_addons', 'currency'),
    ('service_addons', 'is_active'),
    ('service_addons', 'is_required'),
    ('booking_addons', 'booking_id'),
    ('booking_addons', 'addon_id'),
    ('booking_addons', 'quantity'),
    ('booking_addons', 'addon_price'),
    ('promotions', 'promo_code'),
    ('promotions', 'is_active'),
    ('promotions', 'start_date'),
    ('promotions', 'end_date'),
    ('promotions', 'currency'),
    ('promotions', 'applicable_to'),
    ('promotions', 'applicable_ids'),
    ('promotions', 'discount_type'),
    ('promotions', 'discount_value'),
('promotions', 'usage_limit'),
('promotions', 'usage_count')
  ) AS required(table_name, column_name)
  WHERE NOT EXISTS (
    SELECT 1 FROM information_schema.columns c
    WHERE c.table_schema = 'public'
      AND c.table_name = required.table_name
      AND c.column_name = required.column_name
  );
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'Booking pricing migration schema mismatch: %',
      array_to_string(v_missing, ', ');
  END IF;
END;
$$;

ALTER TABLE public.bookings
  ADD COLUMN IF NOT EXISTS provider_id UUID,
  ADD COLUMN IF NOT EXISTS country TEXT,
  ADD COLUMN IF NOT EXISTS currency TEXT;

UPDATE public.bookings AS b
SET provider_id = sps.provider_id,
    country = upper(sp.country),
    currency = upper(sps.currency)
FROM public.service_provider_services AS sps
JOIN public.service_providers AS sp ON sp.id = sps.provider_id
WHERE sps.id = b.provider_service_id
  AND sps.service_id = b.service_id;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public.bookings b
    LEFT JOIN public.service_provider_services sps ON sps.id = b.provider_service_id
    LEFT JOIN public.service_providers sp ON sp.id = sps.provider_id
    WHERE b.provider_id IS NULL OR sps.id IS NULL OR sp.id IS NULL
       OR b.provider_id IS DISTINCT FROM sps.provider_id
       OR b.service_id IS DISTINCT FROM sps.service_id
       OR b.country IS DISTINCT FROM upper(sp.country)
       OR b.currency IS DISTINCT FROM upper(sps.currency)
  ) THEN
    RAISE EXCEPTION 'Booking pricing backfill failed: inconsistent provider or market data';
  END IF;
END;
$$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.bookings'::regclass
      AND conname = 'bookings_provider_id_fkey'
  ) THEN
    ALTER TABLE public.bookings
      ADD CONSTRAINT bookings_provider_id_fkey
      FOREIGN KEY (provider_id) REFERENCES public.service_providers(id) NOT VALID;
  END IF;
END;
$$;

ALTER TABLE public.bookings
  ALTER COLUMN provider_id SET NOT NULL,
  ALTER COLUMN country SET NOT NULL,
  ALTER COLUMN currency SET NOT NULL;

ALTER TABLE public.bookings VALIDATE CONSTRAINT bookings_provider_id_fkey;

CREATE OR REPLACE FUNCTION public.is_supported_booking_market_currency(
  p_country TEXT,
  p_currency TEXT
)
RETURNS BOOLEAN
LANGUAGE SQL
IMMUTABLE
PARALLEL SAFE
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

CREATE OR REPLACE FUNCTION public.booking_currency_decimal_places(p_currency TEXT)
RETURNS INTEGER
LANGUAGE SQL
IMMUTABLE
PARALLEL SAFE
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

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.bookings'::regclass
      AND conname = 'bookings_country_currency_supported_check'
  ) THEN
    ALTER TABLE public.bookings
      ADD CONSTRAINT bookings_country_currency_supported_check
      CHECK (public.is_supported_booking_market_currency(country, currency))
      NOT VALID;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.create_authoritative_booking(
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
$$;

REVOKE ALL ON FUNCTION public.create_authoritative_booking(
  UUID, UUID, UUID, DATE, TIME, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, JSONB
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_authoritative_booking(
  UUID, UUID, UUID, DATE, TIME, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, JSONB
) TO authenticated;
