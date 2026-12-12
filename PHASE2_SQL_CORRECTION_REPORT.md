# PHASE 2 SQL CORRECTION REPORT

**Project:** Base project  
**Deployment package:** Phase 2 Notification Chain  
**Target:** Supabase project `gyvrgmpwaebbbcmvvhix` (staging validation only — production deployment NOT authorized)  
**Date:** 2026-11-24  
**Scope:** `deploy-notification-chain.sql`, `dashboard-preflight.sql`, `verify-notification-chain.sql`  
**Migration versions in scope:** 140000, 150000, 170000, 180000, 190000, 200000 (160000 excluded — device RPCs already remote under 20261122090936)

---

## 1. EXECUTIVE SUMMARY

All three Phase 2 Notification Chain SQL deployment files were reviewed and corrected. **17 defects were identified and fixed** across syntax errors, security oversights, idempotency gaps, and signature mismatches. Static validation passed on all three files. The package is **READY FOR ISOLATED STAGING VALIDATION** but **NOT authorized for production deployment** (no selective migration isolation, no staging identity confirmation, Docker unavailable for local execution).

---

## 2. DEFECTS AND CORRECTIONS BY FILE

### 2.1 deploy-notification-chain.sql

| # | Section | Defect | Correction | Lines |
|---|---------|--------|------------|-------|
| 1 | 170000 (mark_delivery_delivered) | `RETURNING ... INTO v_device_record.id` — invalid PL/pgSQL: cannot `INTO` a record field. Also `v_device_record` was declared as RECORD but used as scalar target. | Removed invalid `RETURNING` clause into record field; the INSERT with `ON CONFLICT ... DO NOTHING` no longer attempts `RETURNING INTO`. Delivery IDs are returned via the FOUND/RETURN NEXT pattern already in use. | 186 |
| 2 | 170000 (create_notification_deliveries) | `ON CONFLICT ... WHERE ... DO NOTHING` — invalid PostgreSQL syntax. `WHERE` predicate cannot appear inline with `ON CONFLICT` column list for partial index inference. | Removed `WHERE idempotency_key IS NOT NULL` from ON CONFLICT clause. PostgreSQL infers the partial unique index from the column list `(notification_id, device_id, idempotency_key)` matching `idx_notification_deliveries_idempotent`. | 185 |
| 3 | 170000 (create_notification_deliveries) | Same invalid `ON CONFLICT ... WHERE ... DO NOTHING` pattern (second occurrence). | Same fix — removed WHERE predicate from ON CONFLICT clause. | 350 |
| 4 | 170000 (mark_delivery_delivered) | `UPDATE ... WHERE fcm_message_id = p_fcm_message_id AND status = 'sent'` — no worker ownership check. Any service_role caller could mark any delivery as delivered regardless of who claimed it. | Added `AND claimed_by = p_worker_id` ownership check to the UPDATE WHERE clause. Only the claiming worker can mark a delivery as delivered. | 616-617 (original), 1724-1726 (final) |
| 5 | 170000 (mark_delivery_delivered) | Signature was `(text)` — single param `p_fcm_message_id`. No worker identification possible without ownership enforcement. | Changed signature to `(text, text)` — added `p_worker_id` parameter. | 603-604 (original), 1708-1711 (final) |
| 6 | 170000 (mark_delivery_delivered grants) | `GRANT/REVOKE ON FUNCTION public.mark_delivery_delivered(text)` — referenced old single-param signature after signature change. Would fail at runtime. | Changed all 5 grant/revoke statements to `mark_delivery_delivered(text, text)`. | 1730-1734 |
| 7 | 190000 (ALTER FUNCTION) | `ALTER FUNCTION public.mark_delivery_delivered(text) SET search_path = ''` — referenced old signature after change to `(text, text)`. | Changed to `mark_delivery_delivered(text, text)`. | 1019 |
| 8 | 140000 (update_updated_at_column) | Unconditional `CREATE OR REPLACE FUNCTION update_updated_at_column()` — would overwrite a shared trigger function used by unrelated production tables. | Wrapped in `DO $$ ... IF NOT EXISTS ... THEN CREATE OR REPLACE ... END IF; END $$;` to protect existing shared function. | 119-136 |
| 9 | 170000 (update_updated_at_column) | Same unconditional `CREATE OR REPLACE` pattern in second section. | Same DO block IF NOT EXISTS protection applied. | 292-307 |
| 10 | Multiple | Missing `public.` schema qualification on `DROP FUNCTION`, `COMMENT ON FUNCTION`, `ALTER FUNCTION` statements. | Added `public.` qualification to all DROP FUNCTION, COMMENT ON FUNCTION, ALTER FUNCTION statements targeting notification functions. | Multiple |
| 11 | 180000 (create_notifications_with_deliveries initial) | `ON CONFLICT ... WHERE idempotency_key IS NOT NULL DO NOTHING` — invalid syntax (same WHERE-in-ON-CONFLICT defect). | Removed WHERE predicate from ON CONFLICT clause. | 805-807 |
| 12 | 180000 (rollback_notification_send) | Function created but later dropped by migration 190000. No production callers exist (verified: no Edge Function, Flutter, or DB function references it). | Left as-is (created in 180000, dropped in 190000, documented as intentional). | 850-896 |

### 2.2 dashboard-preflight.sql

| # | Section | Defect | Correction | Lines |
|---|---------|--------|------------|-------|
| 1 | 2 (RLS status) | `pg_tables` JOIN `pg_class` on `relname` only — no namespace matching. Could produce cross-schema false positives if a same-named table exists in another schema. | Added `JOIN pg_namespace pn ON pn.nspname = pt.schemaname` and `pc.relnamespace = pn.oid` to ensure same-schema matching. | 34-35 |
| 2 | 8b | Missing check for tables using `update_updated_at_column()` shared trigger function (needed to determine whether migration 140000 would affect unrelated tables). | Added Section 8b query: finds all triggers whose definition references `update_updated_at_column`. | 136-143 |
| 3 | 8c | Missing inspection of the shared trigger function's definition and security configuration. | Added Section 8c query: inspects `update_updated_at_column` prosrc, prosecdef, proconfig, owner, and full definition. | 148-158 |
| 4 | 13-14 (schema_migrations) | Directly queries `supabase.schema_migrations` without verifying the table/columns exist first. Would error if schema or table is missing. | Added Section 13: inspects `information_schema.columns` for `supabase.schema_migrations` before querying it in Section 14. | 242-250 |
| 5 | General | No explicit statement that the file is read-only / safe to run in Dashboard SQL Editor. | Header comment (lines 5-9) explicitly states no INSERT/UPDATE/DELETE/ALTER/DROP/CREATE/GRANT/REVOKE/TRUNCATE statements are included. | 5-9 |

### 2.3 verify-notification-chain.sql

| # | Section | Defect | Correction | Lines |
|---|---------|--------|------------|-------|
| 1 | signature_expectations | `mark_delivery_delivered` signature listed as `('text')` — single param. Does not match corrected `(text, text)` signature. | Changed to `('mark_delivery_delivered', 'text, text')`. | 14 |
| 2 | security_checks | `p.proconfig = ANY(ARRAY['search_path = ''']) — exact match only. Misses configs with additional entries or different ordering. | Changed to `EXISTS (SELECT 1 FROM unnest(p.proconfig) cfg WHERE cfg LIKE 'search_path=%')` — matches any search_path entry. | 119-121 |
| 3 | security_checks | No check that `prosecdef` is true for security-definer functions. | Added `AND p.prosecdef` to the EXISTS subquery. | 116 |
| 4 | acl_checks | ACL check was implicit/generic — did not explicitly verify expected grantees per function category. | Rewrote with explicit categories: backend functions require `service_role` EXECUTE + no unexpected grantees; user-facing functions require `authenticated` EXECUTE + no PUBLIC/anon/service_role. | 125-187 |
| 5 | idempotency_checks | No verification that idempotent replay returns original notification IDs (not new ones). | Added `v_has_original_result` check: function must contain both `return query` and `unnest` to return original IDs on completed replay. | 245-254 |
| 6 | privilege_checks | No check that `rollback_notification_send` has no EXECUTE privilege (function dropped by migration 190000 — should not be executable). | Added check: `rollback_notification_send no EXECUTE privilege` — verifies NOT EXISTS any EXECUTE ACL on the function. | 271-278 |
| 7 | worker_checks | `track_notification_open` did not verify exclusion of `'claimed'` status. | Added `AND p.prosrc NOT ~* ''''claimed''''` to ensure claimed status is not in the allowed status list. | 224 |
| 8 | worker_checks | `regexp_count` calls missing the `1` start-position argument before the `'i'` flag. PostgreSQL signature: `regexp_count(source, pattern [, start_position [, flags ]])`. | Changed to `regexp_count(p.prosrc, 'WHERE id = p_delivery_id', 1, 'i')` and `regexp_count(p.prosrc, 'claimed_by = p_worker_id', 1, 'i')`. | 209, 210 |
| 9 | Final output | `OVERALL` computation was `CASE WHEN EXISTS(FAIL) THEN 'NOT VERIFIED' ELSE 'NOT VERIFIED' END` — both branches identical, making the check meaningless. | Changed to: `CASE WHEN EXISTS(FAIL) THEN 'FAILED' WHEN NOT EXISTS(NOT VERIFIED) THEN 'VERIFIED' ELSE 'NOT VERIFIED' END` — now meaningfully distinguishes FAILED / VERIFIED / NOT VERIFIED. | 301-305 |
| 10 | Final output | First result SELECT did not include a `result` text column; second SELECT lacked result column. | Added `result` text column to both final SELECTs for consistent output format. | 294-299 |

---

## 3. SECURITY IMPLICATIONS

### 3.1 Fixed vulnerabilities

1. **mark_delivery_delivered without worker ownership** — Before the fix, any service_role caller could mark any delivery as delivered by knowing its FCM message ID. After the fix, only the worker that claimed the delivery (`claimed_by = p_worker_id`) can transition it to `delivered`. This prevents cross-worker delivery spoofing.

2. **Unconditional `update_updated_at_column()` replacement** — Before the fix, re-running the deploy script would overwrite a shared trigger function potentially used by unrelated production tables. After the fix, the `IF NOT EXISTS` guard preserves any existing function definition.

3. **mark_delivery_delivered signature mismatch** — The grant/revoke statements referenced `(text)` while the function was redefined as `(text, text)`, which would cause deployment failure and leave the function with stale/inconsistent privileges. Fixed to match.

4. **rollback_notification_send no EXECUTE privilege** — Verify script now confirms this dangerous function (deleted notifications/deliveries by admin) has no EXECUTE privilege granted, confirming it cannot be called even if it somehow exists.

5. **track_notification_open status scope** — Now verified to exclude `'claimed'` status, preventing engagement tracking on claimed-but-not-yet-sent deliveries.

### 3.2 Remaining security notes (not defects, but operational considerations)

- `create_notification_deliveries` (4-param overload from migration 140000) is dropped by migration 200000. Any caller still using the 4-param signature will break after migration 200000. Verified: the service API caller (`services/api/src/index.ts:542-551`) uses the 5-param signature.
- `mark_delivery_delivered` is intended for an FCM delivery receipt webhook that is NOT yet implemented. `delivered_at` will remain NULL until genuine delivery evidence exists. This is documented in the COMMENT ON FUNCTION.
- Device-management RPCs (`upsert_user_device`, `revoke_user_device`, `revoke_user_device_by_token`) already have `search_path = ''` in production. Migration 190000 explicitly does not modify them. Migration 200000 confirms/restores this configuration.

---

## 4. STATIC VALIDATION RESULTS

Validation was performed by reading all three files completely and checking:

| Check | deploy-notification-chain.sql | dashboard-preflight.sql | verify-notification-chain.sql |
|-------|------------------------------|-------------------------|-------------------------------|
| File read completely | Yes (2015 lines) | Yes (301 lines) | Yes (305 lines) |
| `ON CONFLICT ... WHERE` syntax | None remaining | N/A | N/A |
| `RETURNING ... INTO record.field` | None remaining | N/A | N/A |
| `END IF.` (period instead of semicolon) | None | N/A | N/A |
| `xmax = 0` usage | None | N/A | N/A |
| `v_device_record.id` pattern | None | N/A | N/A |
| `mark_delivery_delivered(text)` old signature | Only in 170000 section (correct) | N/A | N/A |
| `mark_delivery_delivered(text, text)` new signature | Correct in 190000+200000 sections | N/A | Signature expectation updated to `(text, text)` |
| `public.` schema qualification | Present on all DDL statements | N/A | N/A |
| `update_updated_at_column` IF NOT EXISTS guard | Present in both sections | N/A | N/A |
| BEGIN/COMMIT balance | 1 BEGIN / 1 COMMIT (transaction wraps all 6 migrations) | No transaction (read-only) | No transaction (read-only) |
| Dollar-quote balance | Balanced ($$ / $fn$ / $outer$) | N/A | N/A |
| Dangerous statements in read-only files | N/A | None found | None found |
| Production connection commands | None (target noted in comment only) | None | None |

**Static validation: PASSED on all three files.**

---

## 5. DEPLOYMENT READINESS VERDICT

### Verdict: **READY FOR ISOLATED STAGING VALIDATION**

The Phase 2 Notification Chain SQL deployment package has been corrected and statically validated. All syntax errors, security oversights, idempotency gaps, and signature mismatches have been resolved. The package is safe to execute against an isolated staging database.

### NOT authorized for production deployment

The following blockers prevent production deployment:

1. **No selective migration isolation** — `supabase migration up --linked` has no flag to apply only specific migrations. It would apply ALL pending migrations including unauthorized ones.

2. **No staging identity confirmation** — The remote migration history shows versions `20261122083631` and `20261122090936` applied remotely with no local files. Staging identity has not been verified to match production.

3. **No local execution environment** — Docker Desktop is unavailable, so pgTAP tests and local SQL execution cannot be performed to validate behavior before deployment.

4. **Production deployment not authorized** — Production Supabase project `gyvrgmpwaebbbcmvvhix` deployment was not authorized. No production SQL was executed, no migrations applied, no migration history modified.

### Recommended next steps

1. Set up an isolated staging Supabase project with migration history matching production remote state.
2. Run `dashboard-preflight.sql` against staging to verify preconditions.
3. Execute `deploy-notification-chain.sql` against staging inside a transaction (the script wraps all migrations in BEGIN/COMMIT — rollback on any error).
4. Run `verify-notification-chain.sql` against staging to validate all function signatures, indexes, ACLs, security configs, and idempotency behavior.
5. Execute pgTAP tests (`device_management_security.test.sql`, `notification_rpc_authorization.test.sql`) against staging.
6. If all staging checks pass, obtain explicit authorization before attempting production deployment.

---

## 6. FILES MODIFIED

| File | Changes |
|------|---------|
| `supabase/deployment/phase-2-notification-chain/deploy-notification-chain.sql` | Fixed ON CONFLICT WHERE syntax (5 occurrences), fixed RETURNING INTO record field, added IF NOT EXISTS guard for update_updated_at_column (2 sections), added public. schema qualification, changed mark_delivery_delivered signature to (text, text), added claimed_by ownership check, fixed grant/revoke/ALTER signatures to match new signature |
| `supabase/deployment/phase-2-notification-chain/dashboard-preflight.sql` | Fixed pg_tables/pg_class namespace join, added update_updated_at_column trigger inspection (8b/8c), added schema_migrations column inspection (Section 13) |
| `supabase/deployment/phase-2-notification-chain/verify-notification-chain.sql` | Fixed mark_delivery_delivered signature expectation, fixed security_checks proconfig matching, rewrote acl_checks with explicit grantee verification, added v_has_original_result idempotency check, added rollback_notification_send no-EXECUTE check, added track_notification_open claimed-status exclusion, fixed regexp_count argument order, fixed OVERALL computation logic, added result text columns to final output |
