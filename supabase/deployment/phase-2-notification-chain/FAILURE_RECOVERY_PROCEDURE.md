# Phase 2 Notification Chain — Failure/Recovery Procedure

## Overview

This document describes the failure detection, rollback, and recovery procedures for the Phase 2 notification chain deployment (migrations 140000, 150000, 170000, 180000, 190000, 200000) against production database `gyvrgmpwaebbbcmvvhix`.

**Critical**: The deployment script (`deploy-notification-chain.sql`) wraps the main chain (Sections 1-6) in an explicit `BEGIN`/`COMMIT` transaction block. On any error, the entire transaction **automatically rolls back**, leaving the database in its pre-deployment state. The device-management RPC `ALTER FUNCTION` statements (Section 7) are in a separate transaction block.

---

## Failure Detection

### During Deployment (Dashboard SQL Editor)

1. **Syntax/Parse Errors**: Displayed immediately in SQL Editor output
2. **Runtime Errors**: `RAISE EXCEPTION` from verification DO blocks or constraint violations
3. **Transaction Abort**: If any statement fails, the transaction rolls back automatically

### Post-Deployment Verification

Run `verify-notification-chain.sql` and check for:
- Any `FAIL` status in the result sets
- Missing migration versions in `supabase.schema_migrations`
- Function signature mismatches
- Privilege isolation failures (PUBLIC/anon grants on backend functions)

---

## Recovery Procedures

### Scenario 1: Deployment Transaction Fails (Automatic Rollback)

**What happens**: The `BEGIN`/`COMMIT` block rolls back automatically on first error.

**Recovery**:
1. Read the error message from the SQL Editor output
2. Fix the root cause in the source migration file(s)
3. Re-run the **entire** `deploy-notification-chain.sql` from the beginning
4. Re-run `verify-notification-chain.sql`

**Why this is safe**: All statements use `CREATE OR REPLACE`, `IF NOT EXISTS`, `ADD COLUMN IF NOT EXISTS`. The rolled-back transaction leaves zero side effects.

**Do NOT**: Manually insert into `supabase.schema_migrations` or run individual migration files. The deployment script is designed for full re-execution after rollback.

---

### Scenario 2: Deployment Commits but Verification Fails

**What happens**: Transaction committed, but `verify-notification-chain.sql` shows `FAIL` statuses.

**Recovery**:

#### Option A: Re-run full deployment (Preferred)
```sql
-- 1. Run deploy-notification-chain.sql again (idempotent)
-- 2. Run verify-notification-chain.sql again
```

**Why this works**: All DDL uses `CREATE OR REPLACE FUNCTION`, `ALTER TABLE ... ADD COLUMN IF NOT EXISTS`, `CREATE INDEX IF NOT EXISTS`. Re-running converges to the correct state.

#### Option B: Targeted fix (If specific failure identified)
1. Identify the specific failing check from verification output
2. Create a minimal corrective SQL statement
3. Run corrective statement
4. Re-run verification

**Examples**:
- **Missing index**: `CREATE UNIQUE INDEX IF NOT EXISTS ...`
- **Wrong function signature**: `CREATE OR REPLACE FUNCTION ...` with correct signature
- **Missing grant**: `GRANT EXECUTE ON FUNCTION ... TO service_role;`
- **Extra grant**: `REVOKE EXECUTE ON FUNCTION ... FROM PUBLIC;`

**Do NOT**: Drop and recreate tables (would lose data). Use `ALTER`/`CREATE OR REPLACE` only.

---

### Scenario 3: Partial Verification Failures After Successful Deployment

**Common failure types and fixes**:

| Failure | Cause | Fix |
|---------|-------|-----|
| `index_conflict_compatibility_status = FAIL` | Old 4-param function still exists | Re-run migration 200000 section (drops 4-param, creates 5-param) |
| `backend_privilege_isolation_status = FAIL` | PUBLIC/anon grant leaked | `REVOKE EXECUTE ON FUNCTION ... FROM PUBLIC, anon, authenticated;` |
| `function_signatures_status = FAIL` | Function not created or wrong args | `CREATE OR REPLACE FUNCTION ...` with correct signature |
| `migration_history_status = FAIL` | Migration not recorded | Re-run deploy script (it's transactional, will re-apply) |

---

### Scenario 4: Device-Management RPC Section Fails (Separate Transaction)

**What happens**: The second `BEGIN`/`COMMIT` block (Section 7, lines 1845-1859) fails.

**Impact**: Main chain (Sections 1-6) already committed successfully. Only `ALTER FUNCTION ... SET search_path = ''` for device RPCs failed.

**Recovery**:
```sql
-- Run just the device RPC section:
BEGIN;
ALTER FUNCTION public.upsert_user_device(uuid, text, text, text, text, text, text) SET search_path = '';
ALTER FUNCTION public.revoke_user_device(uuid, text) SET search_path = '';
ALTER FUNCTION public.revoke_user_device_by_token(text) SET search_path = '';
COMMIT;
```

**Verification**: Re-run Section 12 of `verify-notification-chain.sql`.

---

## What NOT To Do

| ❌ Don't Do This | ✅ Do This Instead |
|-----------------|-------------------|
| Manually insert into `supabase.schema_migrations` | Re-run deploy script (records migrations correctly) |
| Drop tables to "start fresh" | Re-run deploy script (uses IF NOT EXISTS) |
| Run individual migration files out of order | Run full `deploy-notification-chain.sql` |
| Edit production data directly to "fix" verification | Fix the schema/function, re-verify |
| Assume partial re-run is safe | Full re-run is the only supported recovery |

---

## Pre-Deployment Checklist (Run Before Each Attempt)

1. **Preflight**: Run `dashboard-preflight.sql` in Dashboard SQL Editor
2. **Capture baselines**: Record row counts for `notifications`, `user_devices`
3. **Verify starting state**: Confirm no `notification_deliveries` or `notification_idempotency_keys` tables exist (or are empty)
4. **Confirm authorization**: Explicit production deployment approval obtained

---

## Post-Deployment Checklist (Run After Each Attempt)

1. **Verification**: Run `verify-notification-chain.sql` — ALL statuses must be `PASS`
2. **Row counts**: Verify `notifications` and `user_devices` counts unchanged from preflight
3. **Schema reload**: Execute `NOTIFY pgrst, 'reload schema';` (only after ALL PASS)
4. **Smoke test**: Trigger a test notification via admin API (if available)

---

## Escalation

If recovery attempts fail:
1. Capture full SQL Editor output (errors + verification results)
2. Document which migration section failed
3. Do NOT continue attempting fixes without review
4. Engage database administrator for manual intervention if needed

---

## Key Design Properties Enabling Safe Recovery

| Property | Benefit |
|----------|---------|
| `BEGIN`/`COMMIT` wrapping main chain | Atomic all-or-nothing; automatic rollback on error |
| `CREATE OR REPLACE FUNCTION` | Idempotent function updates |
| `IF NOT EXISTS` / `ADD COLUMN IF NOT EXISTS` | Idempotent DDL |
| No `CREATE INDEX CONCURRENTLY` | Transaction-compatible |
| No data-mutating statements in deployment | Rollback leaves data intact |
| Separate transaction for device RPCs | Isolates Phase 3 concerns |
| Explicit `REVOKE ALL` before `GRANT` | Prevents privilege accumulation on re-run |

---

*Document version: 1.0*  
*Applies to: Phase 2 notification chain deployment v20261123*  
*Target database: gyvrgmpwaebbbcmvvhix (West EU Ireland)*