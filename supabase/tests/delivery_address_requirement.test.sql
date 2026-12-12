-- ============================================================
-- Test: delivery_address_requirement
--
-- Covers the server-side half of the "delivery address required"
-- rule (migration 20261021_require_delivery_address):
--
--   1. A product order for a customer without a delivery address is
--      rejected.
--   2. A booking for a customer without a delivery address is rejected.
--   3. Transaction-specific address data is preserved.
--   4. Missing transaction fields fall back to the saved profile.
--   5. Changing the profile address afterwards does NOT rewrite the
--      snapshot of an existing order.
--   6. Orders and bookings fall back to profile values when fields are omitted.
--
-- Run against a local Supabase instance:
--   supabase start
--   supabase test db supabase/tests/delivery_address_requirement.test.sql
-- (or `supabase test db` to run the whole suite).
-- ============================================================

BEGIN;

SELECT plan(26);

-- 0. Test users ------------------------------------------------------------
-- The public profile rows need matching auth users, so create them first.
-- The blocks tolerate a failure so the test still runs against a database
-- where the auth schema is not writable.

DO $$
DECLARE
  v_with_address    UUID := 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa';
  v_without_address UUID := 'bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb';
BEGIN
  BEGIN
    INSERT INTO auth.users (
      instance_id, id, aud, role, email, encrypted_password,
      email_confirmed_at, created_at, updated_at,
      raw_app_meta_data, raw_user_meta_data
    ) VALUES
      ('00000000-0000-0000-0000-000000000000', v_with_address,
       'authenticated', 'authenticated', 'with-address@example.com', '',
       now(), now(), now(), '{}', '{}'),
      ('00000000-0000-0000-0000-000000000000', v_without_address,
       'authenticated', 'authenticated', 'without-address@example.com', '',
       now(), now(), now(), '{}', '{}')
    ON CONFLICT (id) DO NOTHING;
  EXCEPTION WHEN others THEN
    RAISE NOTICE 'Could not create auth users: %', SQLERRM;
  END;

  DELETE FROM public.users
   WHERE id IN (v_with_address, v_without_address);

  BEGIN
    INSERT INTO public.users (id, email, full_name, role, delivery_address, city, address_notes)
    VALUES
      (v_with_address, 'with-address@example.com', 'With Address', 'customer',
       'KG 12 Kimihurura', 'Kigali', 'Gate next to the pharmacy'),
      (v_without_address, 'without-address@example.com', 'Without Address', 'customer',
       '   ', 'Kigali', NULL);
  EXCEPTION WHEN others THEN
    RAISE NOTICE 'Retrying without the role column: %', SQLERRM;
    DELETE FROM public.users
     WHERE id IN (v_with_address, v_without_address);
    INSERT INTO public.users (id, email, full_name, delivery_address, city, address_notes)
    VALUES
      (v_with_address, 'with-address@example.com', 'With Address',
       'KG 12 Kimihurura', 'Kigali', 'Gate next to the pharmacy'),
      (v_without_address, 'without-address@example.com', 'Without Address',
       '   ', 'Kigali', NULL);
  END;
END $$;

-- 1. The trigger exists on both tables --------------------------------------

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_trigger t
    JOIN pg_class c ON c.oid = t.tgrelid
    WHERE t.tgname = 'bookings_require_delivery_address'
      AND c.relname = 'bookings'
      AND NOT t.tgisinternal
  ),
  'bookings has the delivery address trigger'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_trigger t
    JOIN pg_class c ON c.oid = t.tgrelid
    WHERE t.tgname = 'product_orders_require_delivery_address'
      AND c.relname = 'product_orders'
      AND NOT t.tgisinternal
  ),
  'product_orders has the delivery address trigger'
);

-- 2. A product order without a delivery address is rejected ------------------

SELECT throws_ok(
  $sql$
    INSERT INTO public.product_orders (user_id, total_amount, currency, country, payment_method, status)
    VALUES ('bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb', 1000, 'RWF', 'RW', 'cash', 'pending');
  $sql$,
  'P0001',
  'delivery address is required',
  'product order is rejected when the customer has no delivery address'
);

-- 3. A booking without a delivery address is rejected ------------------------
-- The row trigger runs before the foreign key check, so the address error is
-- raised first even though the referenced service does not exist.

SELECT throws_ok(
  $sql$
    INSERT INTO public.bookings (
      user_id, service_id, provider_service_id, booking_date, booking_time,
      total_price, final_price, status
    ) VALUES (
      'bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb',
      'cccccccc-3333-4333-8333-cccccccccccc',
      'dddddddd-4444-4444-8444-dddddddddddd',
      current_date, '10:00:00', 1000, 1000, 'pending'
    );
  $sql$,
  'P0001',
  'delivery address is required',
  'booking is rejected when the customer has no delivery address'
);

-- 4. A transaction-specific product order address is preserved -------------

SELECT lives_ok(
  $sql$
    INSERT INTO public.product_orders (
      user_id, total_amount, currency, country, payment_method, status,
      delivery_address, delivery_city, delivery_notes
    ) VALUES (
      'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa', 1000, 'RWF', 'RW', 'cash', 'pending',
      'Different drop-off location', 'Huye', 'Call on arrival'
    );
  $sql$,
  'product order accepts transaction-specific address details'
);

SELECT is(
  (SELECT delivery_address FROM public.product_orders
    WHERE user_id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'
      AND total_amount = 1000 LIMIT 1),
  'Different drop-off location',
  'the order preserves the transaction-specific address'
);

SELECT is(
  (SELECT delivery_city FROM public.product_orders
    WHERE user_id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'
      AND total_amount = 1000 LIMIT 1),
  'Huye',
  'the order preserves the transaction-specific city'
);

SELECT is(
  (SELECT delivery_notes FROM public.product_orders
    WHERE user_id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'
      AND total_amount = 1000 LIMIT 1),
  'Call on arrival',
  'the order preserves transaction-specific delivery notes'
);

-- 5. Changing the profile address does not rewrite an existing snapshot -----

UPDATE public.users
   SET delivery_address = 'KK 45 Nyarutarama'
 WHERE id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa';

SELECT is(
  (SELECT delivery_address FROM public.product_orders
    WHERE user_id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'
      AND total_amount = 1000 LIMIT 1),
  'Different drop-off location',
  'a later profile change does not rewrite the transaction snapshot'
);

-- 6. Omitted values fall back to the saved profile --------------------------

SELECT lives_ok(
  $sql$
    INSERT INTO public.product_orders (
      user_id, total_amount, currency, country, payment_method, status
    ) VALUES (
      'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa', 2000, 'RWF', 'RW', 'cash', 'pending'
    );
  $sql$,
  'an order without supplied address fields falls back to the profile'
);

SELECT is(
  (SELECT delivery_address FROM public.product_orders
    WHERE user_id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'
      AND total_amount = 2000 LIMIT 1),
  'KK 45 Nyarutarama',
  'an omitted transaction address falls back to the saved profile address'
);

SELECT is(
  (SELECT delivery_city FROM public.product_orders
    WHERE user_id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'
      AND total_amount = 2000 LIMIT 1),
  'Kigali',
  'an omitted transaction city falls back to the saved profile city'
);

SELECT is(
  (SELECT delivery_notes FROM public.product_orders
    WHERE user_id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'
      AND total_amount = 2000 LIMIT 1),
  'Gate next to the pharmacy',
  'omitted transaction notes fall back to saved profile notes'
);

-- 7. The RPC persists all supplied values and retains its item relationship --

INSERT INTO public.products (
  id, name, price, stock_quantity, is_active, country
) VALUES (
  'eeeeeeee-5555-4555-8555-eeeeeeeeeeee',
  'Delivery address test product', 1000, 10, true, 'RW'
)
ON CONFLICT (id) DO NOTHING;

SELECT set_config(
  'request.jwt.claim.sub',
  'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
  true
);
SELECT set_config('request.jwt.claim.role', 'authenticated', true);

CREATE TEMP TABLE delivery_test_rpc_order (id UUID);
INSERT INTO delivery_test_rpc_order
SELECT public.create_validated_product_order(
  'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
  'eeeeeeee-5555-4555-8555-eeeeeeeeeeee',
  1, NULL, 'RWF', 'RW', 'cash',
  'RPC transaction address', 'Rubavu', 'Leave at reception'
);

SELECT is(
  (SELECT o.delivery_address
     FROM public.product_orders o
     JOIN delivery_test_rpc_order t ON t.id = o.id),
  'RPC transaction address',
  'validated order RPC persists the submitted address'
);

SELECT is(
  (SELECT o.delivery_city
     FROM public.product_orders o
     JOIN delivery_test_rpc_order t ON t.id = o.id),
  'Rubavu',
  'validated order RPC persists the submitted city'
);

SELECT is(
  (SELECT o.delivery_notes
     FROM public.product_orders o
     JOIN delivery_test_rpc_order t ON t.id = o.id),
  'Leave at reception',
  'validated order RPC persists the submitted notes'
);

SELECT is(
  (SELECT count(*)
     FROM public.product_order_items i
     JOIN delivery_test_rpc_order t ON t.id = i.order_id),
  1::bigint,
  'validated order RPC still creates its related order item'
);

SELECT throws_ok(
  $sql$
    SELECT public.create_validated_product_order(
      'bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb',
      'eeeeeeee-5555-4555-8555-eeeeeeeeeeee',
      1, NULL, 'RWF', 'RW', 'cash',
      'Mismatched user address', 'Kigali', NULL
    );
  $sql$,
  '42501',
  'User is not authenticated to create this order',
  'the RPC still requires the authenticated user to match the order user'
);

-- 8. The same trigger preserves transaction values for booking inserts -------
-- A trigger probe avoids depending on service/provider fixture requirements;
-- the trigger-installation assertion above verifies bookings uses this exact
-- shared function.

CREATE TEMP TABLE delivery_test_booking (
  user_id UUID,
  delivery_address TEXT,
  delivery_city TEXT,
  delivery_notes TEXT
);
CREATE TRIGGER delivery_test_booking_address
  BEFORE INSERT ON delivery_test_booking
  FOR EACH ROW EXECUTE FUNCTION public.enforce_delivery_address();

INSERT INTO delivery_test_booking
VALUES (
  'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
  'Booking-specific location', 'Musanze', 'Entrance by the garden'
);

SELECT is(
  (SELECT delivery_address FROM delivery_test_booking LIMIT 1),
  'Booking-specific location',
  'booking trigger preserves the submitted transaction address'
);

SELECT is(
  (SELECT delivery_city FROM delivery_test_booking LIMIT 1),
  'Musanze',
  'booking trigger preserves the submitted transaction city'
);

SELECT is(
  (SELECT delivery_notes FROM delivery_test_booking LIMIT 1),
  'Entrance by the garden',
  'booking trigger preserves the submitted transaction notes'
);

-- Empty optional notes are retained as empty/null instead of restoring the
-- saved profile note.
INSERT INTO delivery_test_booking
VALUES (
  'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
  'No notes location', 'Musanze', ''
);

SELECT is(
  (SELECT delivery_notes FROM delivery_test_booking
    WHERE delivery_address = 'No notes location'),
  NULL,
  'an explicitly cleared optional note stays empty'
);

INSERT INTO delivery_test_booking (user_id)
VALUES ('aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa');

SELECT is(
  (SELECT delivery_address FROM delivery_test_booking
    WHERE delivery_address = 'KK 45 Nyarutarama'),
  'KK 45 Nyarutarama',
  'booking trigger falls back to the saved profile address when omitted'
);

SELECT is(
  (SELECT delivery_city FROM delivery_test_booking
    WHERE delivery_address = 'KK 45 Nyarutarama'),
  'Kigali',
  'booking trigger falls back to the saved profile city when omitted'
);

SELECT is(
  (SELECT delivery_notes FROM delivery_test_booking
    WHERE delivery_address = 'KK 45 Nyarutarama'),
  'Gate next to the pharmacy',
  'booking trigger falls back to saved profile notes when omitted'
);

-- 9. Address and city remain required even when transaction values are sent --

UPDATE public.users SET city = NULL
 WHERE id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa';

SELECT throws_ok(
  $sql$
    INSERT INTO public.product_orders (
      user_id, total_amount, currency, country, payment_method, status,
      delivery_address
    ) VALUES (
      'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa', 3000, 'RWF', 'RW', 'cash',
      'pending', 'Address with no city'
    );
  $sql$,
  'P0001',
  'delivery city is required',
  'an order is rejected when both transaction and profile city are missing'
);

SELECT set_config('request.jwt.claim.role', 'postgres', true);
SELECT * FROM finish();
ROLLBACK;
