-- ============================================================
-- Test: notification_rpc_authorization
--
-- Covers the security properties of the notification RPCs
-- after migration 20261118200000_harden_notification_rpc_authorization:
--
-- Backend-only functions (service_role required):
--   1. create_notification_deliveries (4-param overload)
--   2. create_notification_deliveries (5-param overload)
--   3. claim_notification_deliveries
--   4. mark_delivery_sent
--   5. mark_delivery_failed
--   6. mark_delivery_revoked
--   7. mark_delivery_delivered
--   8. create_notifications_with_deliveries
--
-- User-facing functions (auth.uid() ownership required):
--   9. track_notification_open
--  10. get_notification_delivery_status
--
-- Run against a local Supabase instance:
--   supabase start
--   supabase test db supabase/tests/notification_rpc_authorization.test.sql
-- ============================================================

BEGIN;

SELECT plan(45);

-- ------------------------------------------------------------------
-- 0. Test users and setup
-- ------------------------------------------------------------------

DO $$
DECLARE
  v_user_a UUID := 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa';
  v_user_b UUID := 'bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb';
BEGIN
  BEGIN
    INSERT INTO auth.users (
      instance_id, id, aud, role, email, encrypted_password,
      email_confirmed_at, created_at, updated_at,
      raw_app_meta_data, raw_user_meta_data
    ) VALUES
      ('00000000-0000-0000-000000000000', v_user_a,
       'authenticated', 'authenticated', 'user-a@example.com', '',
       now(), now(), now(), '{}', '{}'),
      ('00000000-0000-0000-000000000000', v_user_b,
       'authenticated', 'authenticated', 'user-b@example.com', '',
       now(), now(), now(), '{}', '{}')
    ON CONFLICT (id) DO NOTHING;
  EXCEPTION WHEN others THEN
    RAISE NOTICE 'Could not create auth users: %', SQLERRM;
  END;

  DELETE FROM public.user_devices
   WHERE user_id IN (v_user_a, v_user_b);
  DELETE FROM public.notification_deliveries
   WHERE user_id IN (v_user_a, v_user_b);
  DELETE FROM public.notifications
   WHERE user_id IN (v_user_a, v_user_b);
END $$;

-- ------------------------------------------------------------------
-- 0. Functions exist
-- ------------------------------------------------------------------

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'create_notification_deliveries'
  ),
  'create_notification_deliveries function exists (at least one overload)'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'claim_notification_deliveries'
  ),
  'claim_notification_deliveries function exists'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'mark_delivery_sent'
  ),
  'mark_delivery_sent function exists'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'mark_delivery_failed'
  ),
  'mark_delivery_failed function exists'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'mark_delivery_revoked'
  ),
  'mark_delivery_revoked function exists'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'mark_delivery_delivered'
  ),
  'mark_delivery_delivered function exists'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'track_notification_open'
  ),
  'track_notification_open function exists'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'get_notification_delivery_status'
  ),
  'get_notification_delivery_status function exists'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'create_notifications_with_deliveries'
  ),
  'create_notifications_with_deliveries function exists'
);

-- ------------------------------------------------------------------
-- 1. Backend-only: PUBLIC/anon/authenticated EXECUTE denial
-- ------------------------------------------------------------------

-- Setup: insert a notification so delivery creation would succeed
-- if authorization were not enforced.
INSERT INTO public.notifications (id, user_id, title, message, type, is_read)
VALUES (
  'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
  'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
  'Pre-test notification', 'Setup only', 'system', false
)
ON CONFLICT (id) DO NOTHING;

SELECT set_config('request.jwt.claim.role', 'anon', true);
SELECT set_config('request.jwt.claim.sub', NULL, true);

SELECT throws_ok(
  $sql$ SELECT public.create_notification_deliveries(
    'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
    ARRAY['aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa']::uuid[],
    NULL, 'fcm'
  ) $sql$,
  '42501', 'Service role required',
  'anon cannot call create_notification_deliveries (4-param)'
);

-- Post-condition: no delivery row was created for the notification
SELECT is(
  (SELECT count(*) FROM public.notification_deliveries
    WHERE notification_id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'),
  0,
  'anon create_notification_deliveries (4-param) left no delivery rows'
);

SELECT throws_ok(
  $sql$ SELECT public.create_notification_deliveries(
    'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
    ARRAY['aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa']::uuid[],
    NULL, 'fcm', 0
  ) $sql$,
  '42501', 'Service role required',
  'anon cannot call create_notification_deliveries (5-param)'
);

-- Post-condition: no delivery row was created for the notification
SELECT is(
  (SELECT count(*) FROM public.notification_deliveries
    WHERE notification_id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'),
  0,
  'anon create_notification_deliveries (5-param) left no delivery rows'
);

SELECT throws_ok(
  $sql$ SELECT public.claim_notification_deliveries('worker-1') $sql$,
  '42501', 'Service role required',
  'anon cannot call claim_notification_deliveries'
);

SELECT throws_ok(
  $sql$ SELECT public.mark_delivery_sent(1, 'msg-1', 'worker-1') $sql$,
  '42501', 'Service role required',
  'anon cannot call mark_delivery_sent'
);

SELECT throws_ok(
  $sql$ SELECT public.mark_delivery_failed(1, 'code', 'msg', 'worker-1') $sql$,
  '42501', 'Service role required',
  'anon cannot call mark_delivery_failed'
);

SELECT throws_ok(
  $sql$ SELECT public.mark_delivery_revoked(1, 'worker-1') $sql$,
  '42501', 'Service role required',
  'anon cannot call mark_delivery_revoked'
);

SELECT throws_ok(
  $sql$ SELECT public.mark_delivery_delivered('msg-1') $sql$,
  '42501', 'Service role required',
  'anon cannot call mark_delivery_delivered'
);

SELECT throws_ok(
  $sql$ SELECT public.create_notifications_with_deliveries(
    'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
    ARRAY['aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa']::uuid[],
    'title', 'msg', 'system', 'idem-1', 'all',
    NULL, NULL, NULL, 0
  ) $sql$,
  '42501', 'Service role required',
  'anon cannot call create_notifications_with_deliveries'
);

-- ------------------------------------------------------------------
-- 2. Backend-only: authenticated EXECUTE denial
-- ------------------------------------------------------------------

SELECT set_config('request.jwt.claim.role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa', true);

SELECT throws_ok(
  $sql$ SELECT public.create_notification_deliveries(
    'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
    ARRAY['aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa']::uuid[],
    NULL, 'fcm'
  ) $sql$,
  '42501', 'Service role required',
  'authenticated user cannot call create_notification_deliveries (4-param)'
);

SELECT throws_ok(
  $sql$ SELECT public.create_notification_deliveries(
    'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
    ARRAY['aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa']::uuid[],
    NULL, 'fcm', 0
  ) $sql$,
  '42501', 'Service role required',
  'authenticated user cannot call create_notification_deliveries (5-param)'
);

SELECT throws_ok(
  $sql$ SELECT public.claim_notification_deliveries('worker-1') $sql$,
  '42501', 'Service role required',
  'authenticated user cannot call claim_notification_deliveries'
);

SELECT throws_ok(
  $sql$ SELECT public.mark_delivery_sent(1, 'msg-1', 'worker-1') $sql$,
  '42501', 'Service role required',
  'authenticated user cannot call mark_delivery_sent'
);

SELECT throws_ok(
  $sql$ SELECT public.mark_delivery_failed(1, 'code', 'msg', 'worker-1') $sql$,
  '42501', 'Service role required',
  'authenticated user cannot call mark_delivery_failed'
);

SELECT throws_ok(
  $sql$ SELECT public.mark_delivery_revoked(1, 'worker-1') $sql$,
  '42501', 'Service role required',
  'authenticated user cannot call mark_delivery_revoked'
);

SELECT throws_ok(
  $sql$ SELECT public.mark_delivery_delivered('msg-1') $sql$,
  '42501', 'Service role required',
  'authenticated user cannot call mark_delivery_delivered'
);

SELECT throws_ok(
  $sql$ SELECT public.create_notifications_with_deliveries(
    'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
    ARRAY['aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa']::uuid[],
    'title', 'msg', 'system', 'idem-1', 'all',
    NULL, NULL, NULL, 0
  ) $sql$,
  '42501', 'Service role required',
  'authenticated user cannot call create_notifications_with_deliveries'
);

-- Post-condition: no notification row was created by the rejected call
SELECT is(
  (SELECT count(*) FROM public.notifications
    WHERE id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'),
  1,
  'authenticated create_notifications_with_deliveries left notification count unchanged'
);

-- ------------------------------------------------------------------
-- 3. User-facing: anonymous rejection
-- ------------------------------------------------------------------

SELECT set_config('request.jwt.claim.role', 'anon', true);
SELECT set_config('request.jwt.claim.sub', NULL, true);

SELECT throws_ok(
  $sql$ SELECT public.track_notification_open(
    'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
    'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'
  ) $sql$,
  '42501', 'Authentication required',
  'anon cannot call track_notification_open'
);

SELECT throws_ok(
  $sql$ SELECT * FROM public.get_notification_delivery_status(
    'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
    'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'
  ) $sql$,
  '42501', 'Authentication required',
  'anon cannot call get_notification_delivery_status'
);

-- ------------------------------------------------------------------
-- 4. User-facing: user A accesses own notification (allowed)
-- ------------------------------------------------------------------

-- Setup: user A registers a device and has a delivery
SELECT set_config('request.jwt.claim.role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa', true);

SELECT lives_ok(
  $sql$
    SELECT public.upsert_user_device(
      'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
      'device-a-1', 'fcm-token-a-1', 'android',
      '1.0.0', 'Pixel 3a', 'Android 12'
    );
  $sql$,
  'user A registers device for delivery test'
);

-- Insert a notification and delivery directly (bypassing RPCs for test setup)
-- Use a notification_id distinct from the pre-test notification above.
INSERT INTO public.notifications (id, user_id, title, message, type, is_read)
VALUES (
  'bbbbbbbb-1111-4111-8111-bbbbbbbbbbbb',
  'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
  'User A notification', 'Test message', 'system', false
)
ON CONFLICT (id) DO NOTHING;

-- Insert delivery without specifying id to let bigserial assign it
INSERT INTO public.notification_deliveries (
  notification_id, user_id, device_id, channel, status, idempotency_key
) VALUES (
  'bbbbbbbb-1111-4111-8111-bbbbbbbbbbbb',
  'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
  NULL, 'fcm', 'sent', NULL
);

SELECT lives_ok(
  $sql$
    SELECT public.track_notification_open(
      'bbbbbbbb-1111-4111-8111-bbbbbbbbbbbb',
      'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'
    );
  $sql$,
  'user A can track own notification as opened'
);

SELECT is(
  (SELECT opened_at IS NOT NULL FROM public.notification_deliveries
    WHERE notification_id = 'bbbbbbbb-1111-4111-8111-bbbbbbbbbbbb'
      AND user_id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'),
  true,
  "user A's delivery opened_at is set"
);

SELECT is(
  (SELECT status FROM public.notification_deliveries
    WHERE notification_id = 'bbbbbbbb-1111-4111-8111-bbbbbbbbbbbb'
      AND user_id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'),
  'sent',
  "user A's delivery status unchanged (sent) after track_notification_open"
);

-- ------------------------------------------------------------------
-- 5. User-facing: user A accessing user B's notification (rejected)
-- ------------------------------------------------------------------

-- Insert a delivery belonging to user B
INSERT INTO public.notification_deliveries (
  notification_id, user_id, device_id, channel, status, idempotency_key
) VALUES (
  'bbbbbbbb-1111-4111-8111-bbbbbbbbbbbb',
  'bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb',
  NULL, 'fcm', 'sent', NULL
);

SELECT throws_ok(
  $sql$
    SELECT public.track_notification_open(
      'bbbbbbbb-1111-4111-8111-bbbbbbbbbbbb',
      'bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb'
    );
  $sql$,
  '42501', 'Cannot track another user notification',
  'user A cannot track user B notification as opened'
);

SELECT is(
  (SELECT opened_at FROM public.notification_deliveries
    WHERE notification_id = 'bbbbbbbb-1111-4111-8111-bbbbbbbbbbbb'
      AND user_id = 'bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb'),
  NULL,
  "user B's delivery opened_at remains NULL after rejected track attempt"
);

-- ------------------------------------------------------------------
-- 6. User-facing: user A querying user B's delivery status (rejected)
-- ------------------------------------------------------------------

SELECT throws_ok(
  $sql$
    SELECT * FROM public.get_notification_delivery_status(
      'bbbbbbbb-1111-4111-8111-bbbbbbbbbbbb',
      'bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb'
    );
  $sql$,
  '42501', 'Cannot view another user delivery status',
  'user A cannot query user B delivery status'
);

-- ------------------------------------------------------------------
-- 7. Regression: function privileges
-- ------------------------------------------------------------------

SELECT is(
  (SELECT count(*) FROM information_schema.routine_privileges
    WHERE routine_schema = 'public'
      AND routine_name = 'create_notification_deliveries'
      AND grantee = 'PUBLIC'
      AND privilege_type = 'EXECUTE'),
  0,
  'create_notification_deliveries has no PUBLIC execute privilege'
);

SELECT is(
  (SELECT count(*) FROM information_schema.routine_privileges
    WHERE routine_schema = 'public'
      AND routine_name = 'claim_notification_deliveries'
      AND grantee = 'authenticated'
      AND privilege_type = 'EXECUTE'),
  0,
  'claim_notification_deliveries has no authenticated execute privilege'
);

SELECT is(
  (SELECT count(*) FROM information_schema.routine_privileges
    WHERE routine_schema = 'public'
      AND routine_name = 'mark_delivery_sent'
      AND grantee = 'service_role'
      AND privilege_type = 'EXECUTE'),
  1,
  'mark_delivery_sent is executable by service_role'
);

SELECT is(
  (SELECT count(*) FROM information_schema.routine_privileges
    WHERE routine_schema = 'public'
      AND routine_name = 'track_notification_open'
      AND grantee = 'PUBLIC'
      AND privilege_type = 'EXECUTE'),
  0,
  'track_notification_open has no PUBLIC execute privilege'
);

SELECT is(
  (SELECT count(*) FROM information_schema.routine_privileges
    WHERE routine_schema = 'public'
      AND routine_name = 'track_notification_open'
      AND grantee = 'authenticated'
      AND privilege_type = 'EXECUTE'),
  1,
  'track_notification_open is executable by authenticated'
);

-- ------------------------------------------------------------------
-- 8. Regression: search_path configuration
-- ------------------------------------------------------------------

SELECT is(
  (SELECT count(*) FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'create_notification_deliveries'
      AND p.proargtypes[4] = 'integer'::regtype
      AND p.proconfig @> ARRAY['search_path = ']),
  1,
  'create_notification_deliveries (5-param) has search_path configured'
);

SELECT is(
  (SELECT count(*) FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'track_notification_open'
      AND p.proconfig @> ARRAY['search_path = ']),
  1,
  'track_notification_open has search_path configured'
);

-- ------------------------------------------------------------------
-- 9. rollback_notification_send: confirmed absent
-- ------------------------------------------------------------------

SELECT is(
  (SELECT count(*) FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'rollback_notification_send'),
  0,
  'rollback_notification_send is absent (intentionally not restored)'
);

SELECT * FROM finish();
ROLLBACK;
