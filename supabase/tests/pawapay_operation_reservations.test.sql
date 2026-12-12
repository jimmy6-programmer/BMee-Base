BEGIN;

SELECT plan(9);

SELECT ok(
  to_regprocedure(
    'public.reserve_pawapay_deposit(text,uuid,uuid,uuid,text,numeric,text,text,text,text,text)'
  ) IS NOT NULL,
  'atomic deposit reservation RPC exists'
);

SELECT ok(
  to_regprocedure(
    'public.reserve_pawapay_refund(uuid,uuid,numeric,text,integer)'
  ) IS NOT NULL,
  'atomic refund reservation RPC exists'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_proc p
    WHERE p.oid = to_regprocedure(
      'public.reserve_pawapay_deposit(text,uuid,uuid,uuid,text,numeric,text,text,text,text,text)'
    )
      AND p.prosecdef
      AND array_to_string(p.proconfig, ',') LIKE '%search_path=public, pg_temp%'
  ),
  'deposit RPC uses SECURITY DEFINER with a fixed search path'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_proc p
    WHERE p.oid = to_regprocedure(
      'public.reserve_pawapay_refund(uuid,uuid,numeric,text,integer)'
    )
      AND p.prosecdef
      AND array_to_string(p.proconfig, ',') LIKE '%search_path=public, pg_temp%'
  ),
  'refund RPC uses SECURITY DEFINER with a fixed search path'
);

SELECT ok(
  has_function_privilege(
    'service_role',
    'public.reserve_pawapay_deposit(text,uuid,uuid,uuid,text,numeric,text,text,text,text,text)',
    'EXECUTE'
  ),
  'service_role can reserve deposits'
);

SELECT ok(
  has_function_privilege(
    'service_role',
    'public.reserve_pawapay_refund(uuid,uuid,numeric,text,integer)',
    'EXECUTE'
  ),
  'service_role can reserve refunds'
);

SELECT ok(
  NOT has_function_privilege(
    'anon',
    'public.reserve_pawapay_deposit(text,uuid,uuid,uuid,text,numeric,text,text,text,text,text)',
    'EXECUTE'
  ),
  'anon cannot reserve deposits'
);

SELECT ok(
  NOT has_function_privilege(
    'authenticated',
    'public.reserve_pawapay_refund(uuid,uuid,numeric,text,integer)',
    'EXECUTE'
  ),
  'authenticated users cannot call the refund reservation RPC directly'
);

SELECT ok(
  (
    SELECT COUNT(*) = 4
    FROM pg_indexes
    WHERE schemaname = 'public'
      AND indexname IN (
        'payments_refund_idempotency_key',
        'payments_one_pending_booking_deposit',
        'payments_one_pending_order_deposit',
        'payments_one_pending_parent_refund'
      )
  ),
  'operation idempotency indexes exist'
);

SELECT * FROM finish();
ROLLBACK;
