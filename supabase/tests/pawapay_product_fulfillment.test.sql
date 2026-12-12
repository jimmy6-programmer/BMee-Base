BEGIN;

SELECT plan(21);

DO $$
DECLARE
  v_user_id UUID := '88888888-8888-4888-8888-888888888801';
BEGIN
  INSERT INTO auth.users (
    instance_id, id, aud, role, email, encrypted_password,
    email_confirmed_at, created_at, updated_at,
    raw_app_meta_data, raw_user_meta_data
  ) VALUES (
    '00000000-0000-0000-0000-000000000000', v_user_id,
    'authenticated', 'authenticated', 'fulfillment-test@example.com', '',
    now(), now(), now(), '{}', '{}'
  )
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.users (
    id, email, full_name, role, delivery_address, city
  ) VALUES (
    v_user_id, 'fulfillment-test@example.com', 'Fulfillment Test',
    'customer', 'Test address', 'Kigali'
  )
  ON CONFLICT (id) DO UPDATE
  SET delivery_address = EXCLUDED.delivery_address,
      city = EXCLUDED.city;

  INSERT INTO public.products (id, name, price, stock_quantity, is_active)
  VALUES (
    '88888888-8888-4888-8888-888888888802',
    'Fulfillment test product', 1000, 10, true
  )
  ON CONFLICT (id) DO UPDATE SET stock_quantity = EXCLUDED.stock_quantity;

  INSERT INTO public.products (id, name, price, stock_quantity, is_active)
  VALUES (
    '88888888-8888-4888-8888-888888888803',
    'Out of stock fulfillment test product', 1000, 0, true
  )
  ON CONFLICT (id) DO UPDATE SET stock_quantity = EXCLUDED.stock_quantity;

  INSERT INTO public.product_orders (
    id, user_id, total_amount, currency, country, payment_method, status,
    delivery_address, delivery_city
  ) VALUES
    (
      '88888888-8888-4888-8888-888888888804', v_user_id, 2000, 'RWF',
      'RW', 'mobile_money', 'pending', 'Test address', 'Kigali'
    ),
    (
      '88888888-8888-4888-8888-888888888805', v_user_id, 1000, 'RWF',
      'RW', 'mobile_money', 'pending', 'Test address', 'Kigali'
    );

  INSERT INTO public.product_order_items (
    id, order_id, product_id, quantity, unit_price, subtotal
  ) VALUES
    (
      '88888888-8888-4888-8888-888888888806',
      '88888888-8888-4888-8888-888888888804',
      '88888888-8888-4888-8888-888888888802', 2, 1000, 2000
    ),
    (
      '88888888-8888-4888-8888-888888888807',
      '88888888-8888-4888-8888-888888888805',
      '88888888-8888-4888-8888-888888888803', 1, 1000, 1000
    );

  INSERT INTO public.payments (
    id, booking_id, product_order_id, provider, provider_reference,
    amount, currency, country, payment_method, status, operation_type
  ) VALUES
    (
      '88888888-8888-4888-8888-888888888808', NULL,
      '88888888-8888-4888-8888-888888888804', 'pawapay',
      'fulfillment-test-deposit', 2000, 'RWF', 'RW', 'mobile_money',
      'completed', 'deposit'
    ),
    (
      '88888888-8888-4888-8888-888888888809', NULL,
      '88888888-8888-4888-8888-888888888805', 'pawapay',
      'out-of-stock-test-deposit', 1000, 'RWF', 'RW', 'mobile_money',
      'completed', 'deposit'
    );
END;
$$;

SELECT ok(
  to_regclass('public.product_order_fulfillments') IS NOT NULL,
  'product order fulfillment ledger exists'
);

SELECT ok(
  to_regprocedure('public.fulfill_pawapay_product_order(uuid)') IS NOT NULL,
  'idempotent product fulfillment RPC exists'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_proc p
    WHERE p.oid = to_regprocedure(
      'public.fulfill_pawapay_product_order(uuid)'
    )
      AND p.prosecdef
      AND array_to_string(p.proconfig, ',') LIKE '%search_path=public, pg_temp%'
  ),
  'fulfillment RPC is SECURITY DEFINER with a fixed search path'
);

SELECT ok(
  has_function_privilege(
    'service_role',
    'public.fulfill_pawapay_product_order(uuid)',
    'EXECUTE'
  ),
  'service_role can reconcile product fulfillment'
);

SELECT ok(
  NOT has_function_privilege(
    'anon',
    'public.fulfill_pawapay_product_order(uuid)',
    'EXECUTE'
  ),
  'anon cannot call product fulfillment directly'
);

SELECT ok(
  NOT has_function_privilege(
    'authenticated',
    'public.fulfill_pawapay_product_order(uuid)',
    'EXECUTE'
  ),
  'authenticated users cannot call product fulfillment directly'
);

SELECT ok(
  has_table_privilege(
    'service_role',
    'public.product_order_fulfillments',
    'SELECT'
  )
    AND has_table_privilege(
      'service_role',
      'public.product_order_fulfillments',
      'UPDATE'
    ),
  'service_role can read and persist refund outcomes'
);

SELECT ok(
  NOT has_table_privilege(
    'authenticated',
    'public.product_order_fulfillments',
    'SELECT'
  )
    AND NOT has_table_privilege(
      'authenticated',
      'public.product_order_fulfillments',
      'UPDATE'
    ),
  'authenticated clients cannot read or mutate fulfillment records'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_trigger t
    JOIN pg_class c ON c.oid = t.tgrelid
    WHERE t.tgname = 'payments_fulfill_product_order'
      AND c.relname = 'payments'
      AND NOT t.tgisinternal
  ),
  'completed pawaPay deposits trigger product fulfillment'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_trigger t
    JOIN pg_class c ON c.oid = t.tgrelid
    WHERE t.tgname = 'product_order_items_pending_guard'
      AND c.relname = 'product_order_items'
      AND NOT t.tgisinternal
      AND (t.tgtype & 8) = 8
  ),
  'order items cannot be changed or deleted after an order leaves pending'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_indexes
    WHERE schemaname = 'public'
      AND indexname = 'product_order_fulfillments_refund_queue'
  ),
  'out-of-stock refund retries are indexed'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_indexes
    WHERE schemaname = 'public'
      AND indexname = 'product_order_fulfillments_payment_id_key'
  ),
  'one payment cannot fulfill multiple product orders'
);

SELECT is(
  (
    SELECT stock_quantity
    FROM public.products
    WHERE id = '88888888-8888-4888-8888-888888888802'
  ),
  8,
  'completed payment deducts stock exactly once'
);

SELECT is(
  (
    SELECT status
    FROM public.product_order_fulfillments
    WHERE order_id = '88888888-8888-4888-8888-888888888804'
  ),
  'fulfilled',
  'in-stock payment creates a fulfilled ledger row'
);

SELECT is(
  public.fulfill_pawapay_product_order(
    '88888888-8888-4888-8888-888888888808'
  ),
  'fulfilled',
  'repeated reconciliation returns the existing fulfillment'
);

SELECT is(
  (
    SELECT stock_quantity
    FROM public.products
    WHERE id = '88888888-8888-4888-8888-888888888802'
  ),
  8,
  'repeated reconciliation does not deduct stock twice'
);

SELECT throws_ok(
  $sql$
    DELETE FROM public.product_order_items
    WHERE id = '88888888-8888-4888-8888-888888888806'
  $sql$,
  'P0001',
  'Product order items can only change while the order is pending',
  'paid order items cannot be deleted'
);

SELECT is(
  (
    SELECT count(*)::INTEGER
    FROM public.product_order_items
    WHERE id = '88888888-8888-4888-8888-888888888806'
  ),
  1,
  'blocked deletion preserves the fulfilled order item'
);

SELECT is(
  (
    SELECT status
    FROM public.product_order_fulfillments
    WHERE order_id = '88888888-8888-4888-8888-888888888805'
  ),
  'out_of_stock',
  'insufficient stock records an out-of-stock fulfillment'
);

SELECT is(
  (
    SELECT status
    FROM public.product_orders
    WHERE id = '88888888-8888-4888-8888-888888888805'
  ),
  'cancelled',
  'insufficient stock cancels the product order'
);

SELECT is(
  (
    SELECT refund_status
    FROM public.product_order_fulfillments
    WHERE order_id = '88888888-8888-4888-8888-888888888805'
  ),
  'pending',
  'insufficient stock queues a refund for server reconciliation'
);

SELECT * FROM finish();
ROLLBACK;
