-- ============================================================
-- Phase 2: Notification Chain Post-Deployment Verification
-- READ-ONLY: catalog-only checks. Runtime tests are not inferred.
-- ============================================================

WITH
signature_expectations(name, arguments) AS (
  VALUES
    ('create_notification_deliveries', 'uuid, uuid[], text, text, integer'),
    ('claim_notification_deliveries', 'text, integer, interval'),
    ('mark_delivery_sent', 'bigint, text, text'),
    ('mark_delivery_failed', 'bigint, text, text, text, interval'),
    ('mark_delivery_revoked', 'bigint, text'),
    ('mark_delivery_delivered', 'text, text'),
    ('create_notifications_with_deliveries', 'uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer'),
    ('track_notification_open', 'uuid, uuid'),
    ('get_notification_delivery_status', 'uuid, uuid'),
    ('upsert_user_device', 'uuid, text, text, text, text, text, text'),
    ('revoke_user_device', 'uuid, text'),
    ('revoke_user_device_by_token', 'text')
),
signature_checks(check_name, passed) AS (
  SELECT 'Function: ' || e.name || '(' || e.arguments || ')',
         EXISTS (
           SELECT 1
           FROM pg_proc p
           JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'public'
             AND p.proname = e.name
             AND pg_get_function_identity_arguments(p.oid) = e.arguments
         )
  FROM signature_expectations e
  UNION ALL
  SELECT 'Overload count: ' || e.name,
         (
           SELECT count(*)
           FROM pg_proc p
           JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'public'
             AND p.proname = e.name
             AND pg_get_function_identity_arguments(p.oid) = e.arguments
         ) = 1
  FROM signature_expectations e
),
object_checks(check_name, passed) AS (
  VALUES
    ('Table: public.notification_deliveries', to_regclass('public.notification_deliveries') IS NOT NULL),
    ('Table: public.notification_idempotency_keys', to_regclass('public.notification_idempotency_keys') IS NOT NULL),
    ('Table: public.notifications', to_regclass('public.notifications') IS NOT NULL),
    ('Table: public.user_devices', to_regclass('public.user_devices') IS NOT NULL),
    ('Obsolete 4-param create_notification_deliveries absent',
      NOT EXISTS (
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
        WHERE n.nspname='public' AND p.proname='create_notification_deliveries'
          AND pg_get_function_identity_arguments(p.oid)='uuid, uuid[], text, text'
      )),
    ('rollback_notification_send absent',
      NOT EXISTS (
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
        WHERE n.nspname='public' AND p.proname='rollback_notification_send'
      )),
    ('RLS: notification_deliveries enabled',
      EXISTS (
        SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE n.nspname='public' AND c.relname='notification_deliveries' AND c.relrowsecurity
      )),
    ('RLS: notification_idempotency_keys enabled',
      EXISTS (
        SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE n.nspname='public' AND c.relname='notification_idempotency_keys' AND c.relrowsecurity
      ))
),
index_checks(check_name, passed) AS (
  SELECT 'Partial unique index: idx_notification_deliveries_idempotent',
         EXISTS (
           SELECT 1
           FROM pg_index i
           JOIN pg_class c ON c.oid=i.indexrelid
           JOIN pg_namespace n ON n.oid=c.relnamespace
           WHERE n.nspname='public'
             AND c.relname='idx_notification_deliveries_idempotent'
             AND i.indisunique
             AND i.indisvalid
             AND i.indisready
             AND pg_get_expr(i.indpred, i.indrelid) IS NOT NULL
             AND pg_get_expr(i.indpred, i.indrelid) LIKE '%idempotency_key IS NOT NULL%'
             AND (
               SELECT array_agg(a.attname::text ORDER BY k.ordinality)
               FROM unnest(i.indkey::smallint[]) WITH ORDINALITY k(attnum, ordinality)
               JOIN pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=k.attnum
             )=ARRAY['notification_id','user_id','idempotency_key']::text[]
         )
  UNION ALL
  SELECT 'Unique admin/idempotency index: idx_notification_idempotency_admin_key',
         EXISTS (
           SELECT 1 FROM pg_index i JOIN pg_class c ON c.oid=i.indexrelid
           JOIN pg_namespace n ON n.oid=c.relnamespace
           WHERE n.nspname='public' AND c.relname='idx_notification_idempotency_admin_key'
             AND i.indisunique
             AND i.indisvalid
             AND i.indisready
             AND pg_get_expr(i.indpred, i.indrelid) IS NULL
             AND (
               SELECT array_agg(a.attname::text ORDER BY k.ordinality)
               FROM unnest(i.indkey::smallint[]) WITH ORDINALITY k(attnum, ordinality)
               JOIN pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=k.attnum
             )=ARRAY['admin_id','idempotency_key']::text[]
         )
),
security_checks(check_name, passed) AS (
  SELECT 'SECURITY DEFINER/search_path: ' || e.name,
         EXISTS (
           SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
           WHERE n.nspname='public' AND p.proname=e.name
             AND pg_get_function_identity_arguments(p.oid)=e.arguments
              AND p.prosecdef
              AND p.proconfig IS NOT NULL
              AND EXISTS (
                SELECT 1 FROM unnest(p.proconfig) cfg
                WHERE cfg LIKE 'search_path=%'
              )
         )
  FROM signature_expectations e
),
acl_checks(check_name, passed) AS (
  -- Backend-only functions: service_role must have EXECUTE; no PUBLIC/anon/authenticated
  SELECT 'Backend EXECUTE: service_role on ' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')',
         EXISTS (
           SELECT 1 FROM aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) acl
           WHERE acl.privilege_type='EXECUTE'
             AND pg_get_userbyid(acl.grantee) = 'service_role'
         )
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public'
    AND p.proname IN (
      'create_notification_deliveries','claim_notification_deliveries',
      'mark_delivery_sent','mark_delivery_failed','mark_delivery_revoked',
      'mark_delivery_delivered','create_notifications_with_deliveries'
    )
  UNION ALL
  SELECT 'Backend no-unexpected EXECUTE: ' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')',
         (
           SELECT count(*)
           FROM aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) acl
           WHERE acl.privilege_type='EXECUTE'
             AND CASE WHEN acl.grantee=0 THEN 'PUBLIC'
                      ELSE pg_get_userbyid(acl.grantee) END
                  NOT IN ('PUBLIC','anon','authenticated','service_role')
         )=0
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public'
    AND p.proname IN (
      'create_notification_deliveries','claim_notification_deliveries',
      'mark_delivery_sent','mark_delivery_failed','mark_delivery_revoked',
      'mark_delivery_delivered','create_notifications_with_deliveries'
    )
  UNION ALL
  -- User-facing and device-management functions: authenticated must have EXECUTE;
  -- no PUBLIC/anon/service_role
  SELECT 'User-facing EXECUTE: authenticated on ' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')',
         EXISTS (
           SELECT 1 FROM aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) acl
           WHERE acl.privilege_type='EXECUTE'
             AND pg_get_userbyid(acl.grantee) = 'authenticated'
         )
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public'
    AND p.proname IN (
      'track_notification_open','get_notification_delivery_status',
      'upsert_user_device','revoke_user_device','revoke_user_device_by_token'
    )
  UNION ALL
  SELECT 'User-facing no-unexpected EXECUTE: ' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')',
         (
           SELECT count(*)
           FROM aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) acl
           WHERE acl.privilege_type='EXECUTE'
             AND CASE WHEN acl.grantee=0 THEN 'PUBLIC'
                      ELSE pg_get_userbyid(acl.grantee) END
                  NOT IN ('PUBLIC','anon','authenticated','service_role')
         )=0
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public'
    AND p.proname IN (
      'track_notification_open','get_notification_delivery_status',
      'upsert_user_device','revoke_user_device','revoke_user_device_by_token'
    )
),
worker_checks(check_name, passed) AS (
  SELECT 'Worker ownership: mark_delivery_sent',
         EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                 WHERE n.nspname='public' AND p.proname='mark_delivery_sent'
                   AND pg_get_function_identity_arguments(p.oid)='bigint, text, text'
                   AND p.prosrc ~* 'where[[:space:]]+id[[:space:]]*=[[:space:]]*p_delivery_id'
                   AND p.prosrc ~* 'claimed_by[[:space:]]*=[[:space:]]*p_worker_id')
  UNION ALL
  SELECT 'Worker ownership: mark_delivery_revoked',
         EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                 WHERE n.nspname='public' AND p.proname='mark_delivery_revoked'
                   AND pg_get_function_identity_arguments(p.oid)='bigint, text'
                   AND p.prosrc ~* 'where[[:space:]]+id[[:space:]]*=[[:space:]]*p_delivery_id'
                   AND p.prosrc ~* 'claimed_by[[:space:]]*=[[:space:]]*p_worker_id')
  UNION ALL
  SELECT 'Worker ownership: mark_delivery_failed terminal branch',
         EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                 WHERE n.nspname='public' AND p.proname='mark_delivery_failed'
                   AND pg_get_function_identity_arguments(p.oid)='bigint, text, text, text, interval'
                   AND p.prosrc ~* 'if[[:space:]]+v_delivery\.attempt_count[[:space:]]*>=[[:space:]]*v_delivery\.max_attempts'
                    AND (regexp_count(p.prosrc, 'WHERE id = p_delivery_id', 1, 'i') >= 2)
                    AND (regexp_count(p.prosrc, 'claimed_by = p_worker_id', 1, 'i') >= 3))
   UNION ALL
  SELECT 'Worker ownership: mark_delivery_failed retry branch',
         EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                 WHERE n.nspname='public' AND p.proname='mark_delivery_failed'
                   AND pg_get_function_identity_arguments(p.oid)='bigint, text, text, text, interval'
                   AND p.prosrc ~* 'set[[:space:]]+status[[:space:]]*=[[:space:]]*''pending'''
                   AND p.prosrc ~* 'claimed_by[[:space:]]*=[[:space:]]*p_worker_id')
  UNION ALL
  SELECT 'track_notification_open excludes claimed status',
         EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                 WHERE n.nspname='public' AND p.proname='track_notification_open'
                   AND pg_get_function_identity_arguments(p.oid)='uuid, uuid'
                   AND p.prosrc ~* 'status[[:space:]]*IN[[:space:]]*\([^)]*''sent''[^)]*''pending''[^)]*''delivered''[^)]*\)'
                   AND p.prosrc NOT ~* ''''claimed'''')
),
idempotency_checks(check_name, passed) AS (
  SELECT 'Idempotency state machine',
         EXISTS (
           SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
           WHERE n.nspname='public'
             AND p.proname='create_notifications_with_deliveries'
             AND pg_get_function_identity_arguments(p.oid)=
               'uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer'
             AND p.prosrc ILIKE '%insert into public.notification_idempotency_keys%'
             AND p.prosrc ILIKE '%on conflict (admin_id, idempotency_key) do nothing%'
             AND p.prosrc ILIKE '%for update%'
             AND p.prosrc ILIKE '%v_idem_status = ''completed''%'
             AND p.prosrc ILIKE '%v_idem_status = ''pending''%'
             AND p.prosrc ILIKE '%v_idem_status = ''failed''%'
             AND p.prosrc ILIKE '%unknown idempotency status%'
             AND p.prosrc ILIKE '%idempotency key reused for a different request payload%'
             AND p.prosrc NOT ILIKE '%xmax = 0%'
         )
  UNION ALL
  SELECT 'Idempotency completed replay returns original IDs',
         EXISTS (
           SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
           WHERE n.nspname='public'
             AND p.proname='create_notifications_with_deliveries'
             AND pg_get_function_identity_arguments(p.oid)=
               'uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer'
             AND p.prosrc ILIKE '%return query%'
             AND p.prosrc ILIKE '%unnest%'
         )
),
 privilege_checks(check_name, passed) AS (
  SELECT 'Idempotency direct INSERT denied',
         NOT EXISTS (
           SELECT 1 FROM information_schema.table_privileges
           WHERE table_schema='public' AND table_name='notification_idempotency_keys'
             AND grantee='authenticated' AND privilege_type='INSERT'
         )
  UNION ALL
  SELECT 'Idempotency direct UPDATE denied',
         NOT EXISTS (
           SELECT 1 FROM information_schema.table_privileges
           WHERE table_schema='public' AND table_name='notification_idempotency_keys'
             AND grantee='authenticated' AND privilege_type='UPDATE'
         )
  UNION ALL
  SELECT 'rollback_notification_send no EXECUTE privilege',
         NOT EXISTS (
           SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
           CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) acl
           WHERE n.nspname='public'
             AND p.proname='rollback_notification_send'
             AND acl.privilege_type='EXECUTE'
         )
),
all_checks(check_name, result) AS (
  SELECT check_name,
         CASE WHEN passed THEN 'PASS' ELSE 'FAIL' END
  FROM (
    SELECT * FROM object_checks
    UNION ALL SELECT * FROM signature_checks
    UNION ALL SELECT * FROM index_checks
    UNION ALL SELECT * FROM security_checks
    UNION ALL SELECT * FROM acl_checks
    UNION ALL SELECT * FROM worker_checks
    UNION ALL SELECT * FROM idempotency_checks
    UNION ALL SELECT * FROM privilege_checks
  ) combined(check_name, passed)
)
SELECT check_name, result
FROM all_checks
ORDER BY check_name;

SELECT 'Runtime behavior tests (pgTAP not executed)' AS check_name,
       'NOT VERIFIED' AS result;

SELECT 'OVERALL',
       CASE
         WHEN EXISTS (SELECT 1 FROM all_checks WHERE result = 'FAIL') THEN 'NOT VERIFIED'
         ELSE 'NOT VERIFIED'
       END AS result;
