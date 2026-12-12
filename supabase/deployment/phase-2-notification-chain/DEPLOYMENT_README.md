# Phase 2: Notification Chain — Deployment README

## Target
- Supabase project: `gyvrgmpwaebbbcmvvhix`
- Production URL: `https://gyvrgmpwaebbbcmvvhix.supabase.co`

## Deployment Method

Use the **Supabase Dashboard SQL Editor** (not the CLI, which has database authentication issues):

1. Go to https://app.supabase.com
2. Select project `gyvrgmpwaebbbcmvvhix`
3. Open **SQL Editor** → **New query**
4. Paste and run each migration section in order

## Safe Deployment Order (MANDATORY)

Run the six migrations in this exact order:

| Order | Version | File |
|-------|---------|------|
| 1 | `20261118140000` | `supabase/migrations/20261118140000_create_notification_deliveries_table.sql` |
| 2 | `20261118150000` | `supabase/migrations/20261118150000_create_notification_idempotency_keys.sql` |
| 3 | `20261118170000` | `supabase/migrations/20261118170000_fix_notification_deliveries_integrity.sql` |
| 4 | `20261118180000` | `supabase/migrations/20261118180000_atomic_notification_delivery_and_engagement.sql` |
| 5 | `20261118190000` | `supabase/migrations/20261118190000_correct_notification_architecture.sql` |
| 6 | `20261118200000` | `supabase/migrations/20261118200000_harden_notification_rpc_authorization.sql` |

### Alternative: Combined Deployment Script

The file `supabase/deployment/phase-2-notification-chain/deploy-notification-chain.sql` contains all six migrations concatenated in the correct order. It can be run as a single script through the Dashboard SQL Editor.

## Pre-Deployment (REQUIRED)

Before running any migration, execute the read-only preflight:

`supabase/deployment/phase-2-notification-chain/dashboard-preflight.sql`

Capture all result sets and verify:
- `public.notifications` and `public.user_devices` exist
- `notification_deliveries` and `notification_idempotency_keys` do NOT yet exist (or note their current state)
- Phase 3 device RPCs (`upsert_user_device`, `revoke_user_device`, `revoke_user_device_by_token`) exist with `search_path = ''`
- Current row counts for `notifications` and `user_devices`
- Migration history for relevant versions

## Post-Deployment Verification (REQUIRED)

After all six migrations succeed, execute:

`supabase/deployment/phase-2-notification-chain/verify-notification-chain.sql`

Verify every section passes, especially:
- Both tables exist with correct columns and indexes
- RLS enabled with correct policies
- All 9 notification functions exist with correct signatures
- Backend functions: `service_role` EXECUTE only (no PUBLIC/anon/authenticated)
- User-facing functions: `authenticated` EXECUTE only (no PUBLIC/anon)
- `rollback_notification_send` absent (count = 0)
- 4-param `create_notification_deliveries` absent (count = 0)
- Device RPCs intact with `search_path = ''`
- Existing `notifications` row count unchanged

## Migration History Reconciliation (AFTER Verification)

After SQL deployment and successful verification, record migration versions using the Supabase CLI:

```bash
supabase migration repair 20261118140000 --linked --status applied
supabase migration repair 20261118150000 --linked --status applied
supabase migration repair 20261118170000 --linked --status applied
supabase migration repair 20261118180000 --linked --status applied
supabase migration repair 20261118190000 --linked --status applied
supabase migration repair 20261118200000 --linked --status applied
```

Then verify:
```bash
supabase migration list --linked
```

Confirm the six versions appear as applied, and that `20261118160000` and `20261120120000` remain excluded.

## PostgREST Schema Cache (AFTER Verification)

```sql
NOTIFY pgrst, 'reload schema';
```

## Exclusions (DO NOT DEPLOY)

- `20261118160000_create_device_management_functions.sql` — device RPCs already deployed via Phase 3 (`20261122090936`)
- `20261120120000_customer_contact_phone.sql` — outside this task scope
- Any payment, booking, product-order, or fulfillment migrations
- `supabase migration up --linked` — applies ALL pending migrations including excluded ones

## Stop Conditions

STOP immediately if:
- Preflight reveals unexpected schema drift
- Any migration section fails
- Verification section reports unexpected results
- Migration repair affects an unexpected version
- Function ACLs don't match the intended security matrix

## Rollback

There is no automated rollback. Each migration uses `CREATE OR REPLACE`, `IF NOT EXISTS`, and `ADD COLUMN IF NOT EXISTS` where applicable. If a partial failure occurs, inspect the database state and fix individual objects before re-running affected sections.
