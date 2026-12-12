-- ============================================================
-- Phase 2: Notification Chain — Read-Only Dashboard Preflight
-- Target: Live production database gyvrgmpwaebbbcmvvhix
--
-- READ-ONLY verification queries. Run these in the Supabase
-- Dashboard SQL Editor BEFORE deploying any migration.
-- No INSERT, UPDATE, DELETE, ALTER, DROP, CREATE, GRANT,
-- REVOKE, or TRUNCATE statements are included.
-- ============================================================

-- ------------------------------------------------------------------
-- 1. Relevant tables exist
-- ------------------------------------------------------------------
SELECT
  table_name,
  table_schema,
  table_type
FROM information_schema.tables
WHERE table_schema = 'public'
  AND table_name IN ('notifications', 'user_devices', 'notification_deliveries', 'notification_idempotency_keys')
ORDER BY table_name;

-- ------------------------------------------------------------------
-- 2. RLS status on tables (including forced row security)
-- ------------------------------------------------------------------
-- pg_tables.forcerowsecurity is not the correct column; must join to pg_class
-- with namespace matching to avoid cross-schema false positives.
SELECT
  pt.schemaname,
  pt.tablename,
  pt.rowsecurity AS rls_enabled,
  pc.relforcerowsecurity AS rls_forced
FROM pg_tables pt
JOIN pg_namespace pn ON pn.nspname = pt.schemaname
JOIN pg_class pc ON pc.relname = pt.tablename AND pc.relnamespace = pn.oid
WHERE pt.tablename IN ('notifications', 'user_devices', 'notification_deliveries', 'notification_idempotency_keys')
  AND pt.schemaname = 'public'
  AND pn.nspname = 'public'
ORDER BY pt.tablename;

-- ------------------------------------------------------------------
-- 3. Columns on notification tables (if they exist)
-- ------------------------------------------------------------------
SELECT
  table_name,
  column_name,
  data_type,
  is_nullable,
  column_default,
  ordinal_position
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name IN ('notification_deliveries', 'notification_idempotency_keys')
ORDER BY table_name, ordinal_position;

-- ------------------------------------------------------------------
-- 4. Columns on notifications table (existing schema check)
-- ------------------------------------------------------------------
SELECT
  table_name,
  column_name,
  data_type,
  is_nullable,
  column_default,
  ordinal_position
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name = 'notifications'
ORDER BY ordinal_position;

-- ------------------------------------------------------------------
-- 5. Columns on user_devices table (existing schema check)
-- ------------------------------------------------------------------
SELECT
  table_name,
  column_name,
  data_type,
  is_nullable,
  column_default,
  ordinal_position
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name = 'user_devices'
ORDER BY ordinal_position;

-- ------------------------------------------------------------------
-- 6. Existing RLS policies on notification tables
-- ------------------------------------------------------------------
SELECT
  polname AS policy_name,
  polrelid::regclass AS table_name,
  polcmd AS command,
  polqual::text AS using_clause,
  polwithcheck::text AS with_check_clause
FROM pg_policy
WHERE polrelid IN (
  to_regclass('public.notification_deliveries'),
  to_regclass('public.notification_idempotency_keys')
)
ORDER BY polrelid::regclass::text, polname;

-- ------------------------------------------------------------------
-- 7. Existing indexes on notification tables
-- ------------------------------------------------------------------
SELECT
  tablename,
  indexname,
  indexdef
FROM pg_indexes
WHERE schemaname = 'public'
  AND tablename IN ('notification_deliveries', 'notification_idempotency_keys')
ORDER BY tablename, indexname;

-- ------------------------------------------------------------------
-- 8. Existing triggers on notification tables
-- ------------------------------------------------------------------
SELECT
  tgname AS trigger_name,
  tgrelid::regclass AS table_name,
  tgenabled AS trigger_enabled,
  pg_get_triggerdef(oid) AS trigger_definition
FROM pg_trigger
WHERE tgrelid IN (
  to_regclass('public.notification_deliveries'),
  to_regclass('public.notification_idempotency_keys')
)
  AND NOT tgisinternal
ORDER BY tgrelid::regclass::text, tgname;

-- ------------------------------------------------------------------
-- 8b. Shared trigger function usage: every table using
--     public.update_updated_at_column()
--     (Section 7.C: determine whether migration 140000 would affect
--     unrelated tables.)
-- ------------------------------------------------------------------
SELECT
  tgrelid::regclass AS table_name,
  pg_get_triggerdef(oid) AS trigger_definition,
  pg_get_userbyid(tgowner) AS trigger_owner
FROM pg_trigger
WHERE pg_get_triggerdef(oid) ILIKE '%update_updated_at_column%'
  AND NOT tgisinternal
ORDER BY tgrelid::regclass::text;

-- ------------------------------------------------------------------
-- 8c. Shared trigger function definition and configuration
-- ------------------------------------------------------------------
SELECT
  p.proname AS function_name,
  pg_get_function_result(p.oid) AS return_type,
  p.prosecdef AS is_security_definer,
  p.proconfig AS function_config,
  p.proowner::regrole AS owner,
  pg_get_functiondef(p.oid) AS function_definition
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname = 'update_updated_at_column';

-- ------------------------------------------------------------------
-- 9. Notification function signatures, SECURITY DEFINER, search_path
-- ------------------------------------------------------------------
SELECT
  n.nspname AS schema_name,
  p.proname AS function_name,
  pg_get_function_identity_arguments(p.oid) AS argument_types,
  pg_get_function_result(p.oid) AS return_type,
  p.prosecdef AS is_security_definer,
  p.proconfig AS function_config,
  p.proowner::regrole AS owner
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname IN (
    'create_notification_deliveries',
    'claim_notification_deliveries',
    'mark_delivery_sent',
    'mark_delivery_failed',
    'mark_delivery_revoked',
    'mark_delivery_delivered',
    'create_notifications_with_deliveries',
    'track_notification_open',
    'get_notification_delivery_status',
    'rollback_notification_send',
    'update_updated_at_column',
    'upsert_user_device',
    'revoke_user_device',
    'revoke_user_device_by_token'
  )
ORDER BY p.proname, pg_get_function_identity_arguments(p.oid);

-- ------------------------------------------------------------------
-- 10. EXECUTE permissions on notification functions
--     Using pg_proc.proacl and aclexplode for exact overload resolution
-- ------------------------------------------------------------------
SELECT
  p.oid AS function_oid,
  p.proname AS function_name,
  pg_get_function_identity_arguments(p.oid) AS argument_types,
  CASE WHEN acl.grantee = 0 THEN 'PUBLIC'
       ELSE pg_get_userbyid(acl.grantee)
  END AS grantee,
  acl.privilege_type
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
CROSS JOIN LATERAL aclexplode(
  COALESCE(p.proacl, acldefault('f', p.proowner))
) AS acl(grantor, grantee, privilege_type, is_grantable)
WHERE n.nspname = 'public'
  AND p.proname IN (
    'create_notification_deliveries',
    'claim_notification_deliveries',
    'mark_delivery_sent',
    'mark_delivery_failed',
    'mark_delivery_revoked',
    'mark_delivery_delivered',
    'create_notifications_with_deliveries',
    'track_notification_open',
    'get_notification_delivery_status',
    'rollback_notification_send',
    'upsert_user_device',
    'revoke_user_device',
    'revoke_user_device_by_token'
  )
  AND acl.privilege_type = 'EXECUTE'
ORDER BY p.proname, pg_get_function_identity_arguments(p.oid), acl.grantee;

-- ------------------------------------------------------------------
-- 11. Existing notification row count
-- ------------------------------------------------------------------
SELECT count(*) AS notification_row_count FROM public.notifications;

-- ------------------------------------------------------------------
-- 12. Existing user_devices row count
-- ------------------------------------------------------------------
SELECT count(*) AS user_devices_row_count FROM public.user_devices;

-- ------------------------------------------------------------------
-- 13. Inspect supabase.schema_migrations structure before querying
--     (Section 7.E: verify actual columns exist before using them)
-- ------------------------------------------------------------------
SELECT
  column_name,
  data_type,
  is_nullable,
  ordinal_position
FROM information_schema.columns
WHERE table_schema = 'supabase'
  AND table_name = 'schema_migrations'
ORDER BY ordinal_position;

-- ------------------------------------------------------------------
-- 14. Migration history for relevant versions (read-only)
-- ------------------------------------------------------------------
SELECT
  version,
  name,
  broken,
  executed_at
FROM supabase.schema_migrations
WHERE version IN (
  '20261118120000',
  '20261118130000',
  '20261118140000',
  '20261118150000',
  '20261118160000',
  '20261118170000',
  '20261118180000',
  '20261118190000',
  '20261118200000',
  '20261120120000',
  '20261122083631',
  '20261122090936',
  '20261122160313_restrict_notifications_table_grants',
  '20261122160313'
)
ORDER BY version;

-- Migration-history classification
SELECT
  expected.version,
  CASE
    WHEN actual.version IS NULL THEN 'Missing'
    WHEN actual.broken THEN 'Present but broken'
    ELSE 'Present'
  END AS classification,
  actual.name,
  actual.broken,
  actual.executed_at
FROM (
  VALUES
    ('20261118140000'), ('20261118150000'), ('20261118170000'),
    ('20261118180000'), ('20261118190000'), ('20261118200000'),
    ('20261122090936'), ('20261122160313')
) AS expected(version)
LEFT JOIN supabase.schema_migrations actual USING (version)
ORDER BY expected.version;

-- ============================================================
-- END OF READ-ONLY PREFLIGHT
-- ============================================================