-- ============================================================
-- Test: device_management_security
--
-- Covers the security properties of the device-management RPCs
-- introduced by migration 20261118160000:
--
--   1. Authenticated user registers their own device.
--   2. Authenticated user cannot register a device for another user.
--   3. Authenticated user revokes their own device.
--   4. Authenticated user cannot revoke another user's device.
--   5. Authenticated user cannot revoke another user's device by FCM token.
--   6. Unauthenticated caller cannot register a device.
--   7. Unauthenticated caller cannot revoke a device.
--   8. Repeated registration does not create duplicate active records.
--   9. One user's registration does not modify another user's device.
--  10. Function privileges: no PUBLIC/anon execute, authenticated only.
--
-- Run against a local Supabase instance:
--   supabase start
--   supabase test db supabase/tests/device_management_security.test.sql
-- ============================================================

BEGIN;

SELECT plan(20);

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
END $$;

-- ------------------------------------------------------------------
-- 0. Functions exist
-- ------------------------------------------------------------------

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'upsert_user_device'
  ),
  'upsert_user_device function exists'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'revoke_user_device'
  ),
  'revoke_user_device function exists'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'revoke_user_device_by_token'
  ),
  'revoke_user_device_by_token function exists'
);

-- ------------------------------------------------------------------
-- 1. Authenticated user registers their own device
-- ------------------------------------------------------------------

SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa', true);
SELECT set_config('request.jwt.claim.role', 'authenticated', true);

SELECT lives_ok(
  $sql$
    SELECT public.upsert_user_device(
      'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
      'device-a-1', 'fcm-token-a-1', 'android',
      '1.0.0', 'Pixel 3a', 'Android 12'
    );
  $sql$,
  'authenticated user can register their own device'
);

SELECT is(
  (SELECT count(*) FROM public.user_devices
    WHERE user_id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'
      AND device_id = 'device-a-1'),
  1::bigint,
  'device record exists for user A'
);

-- ------------------------------------------------------------------
-- 2. Authenticated user cannot register a device for another user
-- ------------------------------------------------------------------

SELECT throws_ok(
  $sql$
    SELECT public.upsert_user_device(
      'bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb',
      'device-b-1', 'fcm-token-b-1', 'android',
      '1.0.0', 'Pixel 3a', 'Android 12'
    );
  $sql$,
  '42501',
  'Cannot register devices for another user',
  'user A cannot register a device for user B'
);

-- ------------------------------------------------------------------
-- 3. Authenticated user revokes their own device
-- ------------------------------------------------------------------

-- First, user B registers a device (switch context to user B)
SELECT set_config('request.jwt.claim.sub', 'bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb', true);

SELECT lives_ok(
  $sql$
    SELECT public.upsert_user_device(
      'bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb',
      'device-b-1', 'fcm-token-b-1', 'android',
      '1.0.0', 'Pixel 3a', 'Android 12'
    );
  $sql$,
  'user B can register their own device'
);

-- Then user B revokes their own device
SELECT lives_ok(
  $sql$
    SELECT public.revoke_user_device(
      'bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb',
      'device-b-1'
    );
  $sql$,
  'user B can revoke their own device'
);

SELECT is(
  (SELECT is_active FROM public.user_devices
    WHERE user_id = 'bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb'
      AND device_id = 'device-b-1'),
  false,
  "user B's device is revoked (is_active = false)"
);

-- ------------------------------------------------------------------
-- 4. Authenticated user cannot revoke another user's device
-- ------------------------------------------------------------------

-- Switch back to user A; try to revoke user B's device
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa', true);

SELECT throws_ok(
  $sql$
    SELECT public.revoke_user_device(
      'bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb',
      'device-b-1'
    );
  $sql$,
  '42501',
  'Cannot revoke devices for another user',
  'user A cannot revoke user B device by user_id'
);

-- ------------------------------------------------------------------
-- 5. Authenticated user cannot revoke another user's device by FCM token
-- ------------------------------------------------------------------

SELECT throws_ok(
  $sql$
    SELECT public.revoke_user_device_by_token('fcm-token-b-1');
  $sql$,
  '42501',
  'Cannot revoke devices for another user',
  'user A cannot revoke user B device by FCM token'
);

-- ------------------------------------------------------------------
-- 6. Unauthenticated caller cannot register a device
-- ------------------------------------------------------------------

SELECT set_config('request.jwt.claim.role', 'anon', true);
SELECT set_config('request.jwt.claim.sub', NULL, true);

SELECT throws_ok(
  $sql$
    SELECT public.upsert_user_device(
      'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
      'device-a-2', 'fcm-token-a-2', 'android',
      '1.0.0', 'Pixel 3a', 'Android 12'
    );
  $sql$,
  '42501',
  'Authentication required',
  'unauthenticated caller cannot register device'
);

-- ------------------------------------------------------------------
-- 7. Unauthenticated caller cannot revoke a device
-- ------------------------------------------------------------------

SELECT throws_ok(
  $sql$
    SELECT public.revoke_user_device(
      'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
      'device-a-1'
    );
  $sql$,
  '42501',
  'Authentication required',
  'unauthenticated caller cannot revoke device'
);

-- ------------------------------------------------------------------
-- 8. Repeated registration does not create duplicate active records
-- ------------------------------------------------------------------

SELECT set_config('request.jwt.claim.role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa', true);

SELECT lives_ok(
  $sql$
    SELECT public.upsert_user_device(
      'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa',
      'device-a-1', 'fcm-token-a-1-updated', 'android',
      '1.0.1', 'Pixel 3a', 'Android 12'
    );
  $sql$,
  'user A can re-register the same device (upsert)'
);

SELECT is(
  (SELECT count(*) FROM public.user_devices
    WHERE user_id = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa'
      AND device_id = 'device-a-1'
      AND is_active = true),
  1::bigint,
  're-registration does not create duplicate active records'
);

-- ------------------------------------------------------------------
-- 9. One user's registration does not modify another user's device
-- ------------------------------------------------------------------

-- User B's device should still be revoked and owned by user B
-- (user A's operations above must not have touched it)
SELECT is(
  (SELECT user_id FROM public.user_devices
    WHERE device_id = 'device-b-1'),
  'bbbbbbbb-2222-4222-8222-bbbbbbbbbbbb',
  "user B's device still belongs to user B"
);

-- ------------------------------------------------------------------
-- 10. Function privileges: no PUBLIC/anon, authenticated only
-- ------------------------------------------------------------------

SELECT is(
  (SELECT count(*) FROM information_schema.routine_privileges
    WHERE routine_schema = 'public'
      AND routine_name = 'upsert_user_device'
      AND grantee = 'PUBLIC'
      AND privilege_type = 'EXECUTE'),
  0,
  'upsert_user_device has no PUBLIC execute privilege'
);

SELECT is(
  (SELECT count(*) FROM information_schema.routine_privileges
    WHERE routine_schema = 'public'
      AND routine_name = 'upsert_user_device'
      AND grantee = 'authenticated'
      AND privilege_type = 'EXECUTE'),
  1,
  'upsert_user_device is executable by authenticated'
);

SELECT is(
  (SELECT count(*) FROM information_schema.routine_privileges
    WHERE routine_schema = 'public'
      AND routine_name = 'revoke_user_device'
      AND grantee = 'PUBLIC'
      AND privilege_type = 'EXECUTE'),
  0,
  'revoke_user_device has no PUBLIC execute privilege'
);

SELECT is(
  (SELECT count(*) FROM information_schema.routine_privileges
    WHERE routine_schema = 'public'
      AND routine_name = 'revoke_user_device_by_token'
      AND grantee = 'PUBLIC'
      AND privilege_type = 'EXECUTE'),
  0,
  'revoke_user_device_by_token has no PUBLIC execute privilege'
);

SELECT * FROM finish();
ROLLBACK;
