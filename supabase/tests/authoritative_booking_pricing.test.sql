BEGIN;

SELECT plan(41);

SELECT is(public.is_supported_booking_market_currency('RW', 'RWF'), TRUE, 'Rwanda accepts RWF');
SELECT is(public.is_supported_booking_market_currency('CM', 'XAF'), TRUE, 'Cameroon accepts XAF');
SELECT is(public.is_supported_booking_market_currency('BJ', 'XOF'), TRUE, 'Benin accepts XOF');
SELECT is(public.is_supported_booking_market_currency('CI', 'XOF'), TRUE, 'Cote dIvoire accepts XOF');
SELECT is(public.is_supported_booking_market_currency('CD', 'CDF'), TRUE, 'DR Congo accepts CDF');
SELECT is(public.is_supported_booking_market_currency('CD', 'USD'), TRUE, 'DR Congo accepts USD');
SELECT is(public.is_supported_booking_market_currency('GA', 'XAF'), TRUE, 'Gabon accepts XAF');
SELECT is(public.is_supported_booking_market_currency('KE', 'KES'), TRUE, 'Kenya accepts KES');
SELECT is(public.is_supported_booking_market_currency('CG', 'XAF'), TRUE, 'Republic of Congo accepts XAF');
SELECT is(public.is_supported_booking_market_currency('SN', 'XOF'), TRUE, 'Senegal accepts XOF');
SELECT is(public.is_supported_booking_market_currency('SL', 'SLE'), TRUE, 'Sierra Leone accepts SLE');
SELECT is(public.is_supported_booking_market_currency('UG', 'UGX'), TRUE, 'Uganda accepts UGX');
SELECT is(public.is_supported_booking_market_currency('ZM', 'ZMW'), TRUE, 'Zambia accepts ZMW');

SELECT is(public.is_supported_booking_market_currency('RW', 'XAF'), FALSE, 'Rwanda rejects XAF');
SELECT is(public.is_supported_booking_market_currency('CM', 'RWF'), FALSE, 'Cameroon rejects RWF');
SELECT is(public.is_supported_booking_market_currency('CD', 'XAF'), FALSE, 'DR Congo rejects XAF');
SELECT is(public.is_supported_booking_market_currency('UG', 'USD'), FALSE, 'Uganda rejects USD');

SELECT is(public.booking_currency_decimal_places('RWF'), 0, 'RWF rounds to whole units');
SELECT is(public.booking_currency_decimal_places('XAF'), 0, 'XAF rounds to whole units');
SELECT is(public.booking_currency_decimal_places('XOF'), 0, 'XOF rounds to whole units');
SELECT is(public.booking_currency_decimal_places('CDF'), 0, 'CDF rounds to whole units');
SELECT is(public.booking_currency_decimal_places('UGX'), 0, 'UGX rounds to whole units');
SELECT is(public.booking_currency_decimal_places('USD'), 2, 'USD uses two decimals');
SELECT is(public.booking_currency_decimal_places('KES'), 2, 'KES uses two decimals');
SELECT is(public.booking_currency_decimal_places('SLE'), 2, 'SLE uses two decimals');
SELECT is(public.booking_currency_decimal_places('ZMW'), 2, 'ZMW uses two decimals');

SELECT ok(
  to_regprocedure('public.create_authoritative_booking(uuid,uuid,uuid,date,time without time zone,text,text,text,text,text,text,text,jsonb)') IS NOT NULL,
  'authoritative booking RPC is installed'
);
SELECT ok(
  (SELECT prosecdef FROM pg_proc
   WHERE oid = to_regprocedure('public.create_authoritative_booking(uuid,uuid,uuid,date,time without time zone,text,text,text,text,text,text,text,jsonb)')),
  'booking RPC runs with definer privileges'
);
SELECT ok(
  (SELECT pg_get_function_arguments(oid) NOT ILIKE '%p_total_price%'
          AND pg_get_function_arguments(oid) NOT ILIKE '%p_final_price%'
          AND pg_get_function_arguments(oid) NOT ILIKE '%p_discount%'
   FROM pg_proc
   WHERE oid = to_regprocedure('public.create_authoritative_booking(uuid,uuid,uuid,date,time without time zone,text,text,text,text,text,text,text,jsonb)')),
  'RPC does not accept client-calculated totals or discounts'
);
SELECT ok(
  (SELECT pg_get_functiondef(oid) ILIKE '%''pending''%'
          AND pg_get_functiondef(oid) NOT ILIKE '%INSERT INTO public.payments%'
   FROM pg_proc
   WHERE oid = to_regprocedure('public.create_authoritative_booking(uuid,uuid,uuid,date,time without time zone,text,text,text,text,text,text,text,jsonb)')),
  'booking starts pending and payment lifecycle remains separate'
);
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_trigger t
    JOIN pg_class c ON c.oid = t.tgrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname = 'bookings'
      AND t.tgname = 'bookings_require_delivery_address'
      AND NOT t.tgisinternal
  ),
  'existing delivery-address requirement remains installed'
);
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.bookings'::regclass
      AND conname = 'bookings_country_currency_supported_check'
      AND contype = 'c'
  ),
  'new booking rows must use a supported country/currency pair'
);


-- BOOKING_PRICING_HARDENING_REGRESSION_TESTS
SELECT ok(
  EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'bookings'
      AND column_name = 'provider_id' AND is_nullable = 'NO'
  ),
  'bookings.provider_id exists and is NOT NULL'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'bookings'
      AND column_name = 'country' AND is_nullable = 'NO'
  ),
  'bookings.country exists and is NOT NULL'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'bookings'
      AND column_name = 'currency' AND is_nullable = 'NO'
  ),
  'bookings.currency exists and is NOT NULL'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.bookings'::regclass
      AND conname = 'bookings_provider_id_fkey'
      AND contype = 'f' AND convalidated
  ),
  'booking provider foreign key exists and is validated'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'promotions'
      AND column_name = 'usage_limit'
  )
  AND EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'promotions'
      AND column_name = 'usage_count'
  ),
  'promotion usage-limit fields exist'
);

SELECT ok(
  position(
    'FOR UPDATE' IN upper(pg_get_functiondef(
      'public.create_authoritative_booking(uuid,uuid,uuid,date,time without time zone,text,text,text,text,text,text,text,jsonb)'::regprocedure
    ))
  ) > 0,
  'booking RPC locks the selected promotion row'
);

SELECT ok(
  position(
    'USAGE_LIMIT' IN upper(pg_get_functiondef(
      'public.create_authoritative_booking(uuid,uuid,uuid,date,time without time zone,text,text,text,text,text,text,text,jsonb)'::regprocedure
    ))
  ) > 0
  AND position(
    'USAGE_COUNT' IN upper(pg_get_functiondef(
      'public.create_authoritative_booking(uuid,uuid,uuid,date,time without time zone,text,text,text,text,text,text,text,jsonb)'::regprocedure
    ))
  ) > 0,
  'booking RPC enforces and increments promotion usage'
);

SELECT ok(
  position(
    'BETWEEN 1 AND 1000' IN upper(pg_get_functiondef(
      'public.create_authoritative_booking(uuid,uuid,uuid,date,time without time zone,text,text,text,text,text,text,text,jsonb)'::regprocedure
    ))
  ) > 0,
  'booking RPC caps add-on quantities at 1000'
);

SELECT ok(
  position(
    $$^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$$
    IN pg_get_functiondef(
      'public.create_authoritative_booking(uuid,uuid,uuid,date,time without time zone,text,text,text,text,text,text,text,jsonb)'::regprocedure
    )
  ) > 0,
  'booking RPC validates the full add-on UUID format'
);

SELECT * FROM finish();
ROLLBACK;
