# Dashboard Preflight — BMee Notification Chain Deployment

## Purpose

This README explains how to run the read-only preflight SQL through the Supabase Dashboard SQL Editor before deploying the Phase 2 notification-chain migration.

## Files

- `supabase/deployment/phase-2-notification-chain/dashboard-preflight.sql` — Read-only preflight queries.
- `supabase/deployment/phase-2-notification-chain/deploy-notification-chain.sql` — Approved deployment SQL (do not modify).
- `supabase/deployment/phase-2-notification-chain/verify-notification-chain.sql` — Post-deployment verification SQL (do not modify).

## Prerequisites

- You must have access to the Supabase Dashboard for project `gyvrgmpwaebbbcmvvhix`.
- Do NOT use the Supabase CLI `db query --linked` command — it is currently blocked by database authentication failures.
- Do NOT read `.env` files or extract database credentials.

## Steps

### 1. Open the correct Supabase Dashboard project

1. Go to https://app.supabase.com
2. Select the project named **"petszaria-sketch's Project"** with reference `gyvrgmpwaebbbcmvvhix`.
3. Confirm the project reference in the URL matches `gyvrgmpwaebbbcmvvhix`.
4. Do NOT rely on the display name alone — verify the project ID/reference.

### 2. Open SQL Editor

1. In the left sidebar, click **SQL Editor**.
2. Click **New query** to open an untitled query editor.

### 3. Run the preflight SQL

1. Open the file `supabase/deployment/phase-2-notification-chain/dashboard-preflight.sql` in a text editor.
2. Copy the entire contents.
3. Paste into the SQL Editor query window.
4. Click **Run** (or press the run button).
5. All queries are read-only SELECT statements — no data will be modified.

### 4. Result sets to capture

After running the preflight, capture and send back the following result sets for independent review:

| Result Set | What to verify |
|---|---|
| Tables (Section 1) | `notifications` and `user_devices` exist; `notification_deliveries` and `notification_idempotency_keys` starting state |
| RLS status (Section 2) | RLS enabled/forced flags on all four tables |
| Columns (Section 3-4) | Existing columns on notification tables, `notifications`, `user_devices` |
| Policies (Section 6) | Existing RLS policies on notification tables |
| Indexes (Section 7) | Existing indexes on notification tables |
| Triggers (Section 8) | Existing triggers (updated_at etc.) |
| Function signatures (Section 9) | All notification functions with signatures, SECURITY DEFINER, search_path |
| EXECUTE permissions (Section 10) | Permissions for PUBLIC, anon, authenticated, service_role on each function |
| Row counts (Sections 11-12) | Current `notifications` and `user_devices` counts |
| Migration history (Section 13) | Which versions are recorded as applied |

### 5. Confirm no writes were performed

- The preflight SQL contains ONLY SELECT statements.
- No INSERT, UPDATE, DELETE, ALTER, DROP, CREATE, GRANT, REVOKE, or TRUNCATE appears anywhere in the file.
- After running, verify that row counts in Sections 11 and 12 match what you expect — if they changed unexpectedly, STOP and report it.
- The Supabase Dashboard SQL Editor will show query results but does not auto-commit data modifications for SELECT-only queries.

## Next steps after preflight review

Once the preflight results are reviewed and the database starting state is confirmed, the deployment SQL (`deploy-notification-chain.sql`) can be executed through the same SQL Editor, followed by the verification SQL (`verify-notification-chain.sql`). That step requires separate explicit authorization.

## Deployment Transaction Behavior

The deployment script (`deploy-notification-chain.sql`) is wrapped in an explicit transaction block:

- **Main deployment (Sections 1-6)**: Executes inside `BEGIN` / `COMMIT`. All DDL/DML statements are transaction-compatible (no `CREATE INDEX CONCURRENTLY`, no `VACUUM`, no `CREATE/DROP DATABASE`). On any error, the entire transaction rolls back, leaving the database in its pre-deployment state. The script can be safely re-run after fixing the error.
- **Device-management RPCs (Phase 3)**: Executed in a separate `BEGIN` / `COMMIT` block after the main deployment commits. These are `ALTER FUNCTION` statements for already-deployed Phase 3 functions.
- **Verification SQL**: Run separately after deployment commits (read-only, no transaction needed).

## Exclusions

- Migration `20261118160000` is NOT part of this deployment.
- Migration `20261120120000_customer_contact_phone.sql` is NOT part of this deployment.
- Phase 3 device RPCs (`20261122090936`) are already deployed remotely and must not be redeployed.
