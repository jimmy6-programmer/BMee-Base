# Notification Chain Deployment Audit

## Verdict

**NO-GO** for uncontrolled production deployment.

The local SQL corrections are complete, but behavioral validation could not be executed because Docker/PostgreSQL was unavailable. The verification script therefore reports catalog evidence and explicitly leaves runtime checks **NOT VERIFIED**.

## Defects found and corrections

1. Nested dollar-quoting in the trigger-function `DO` block was corrected to use `$fn$` for the function body.
2. Partial unique-index conflict targets now include `WHERE idempotency_key IS NOT NULL` for both delivery creation functions.
3. The final `create_notifications_with_deliveries` state machine uses `INSERT ... ON CONFLICT DO NOTHING`, then `SELECT ... FOR UPDATE`.
   - Completed replay returns stored notification IDs.
   - Pending replay rejects duplicate concurrent processing.
   - Failed replay transitions to pending and clears the old result.
   - Empty audiences complete with an empty notification array.
   - Reused keys are rejected when audience, payload, target users, or dispatch fields differ.
   - Request payload state is stored in `request_payload`.
4. Delivery output variables no longer overlap ambiguous `RETURNS TABLE` column names.
5. Claim validation now rejects NULL limits and limits stale intervals to 24 hours.
6. Worker-owned sent, failed, and revoked updates retain `claimed_by = p_worker_id` predicates.
7. Direct authenticated `INSERT` and `UPDATE` grants and policies on `notification_idempotency_keys` were removed. Authenticated users retain SELECT access only.
8. Preflight function ACL inspection uses `COALESCE(p.proacl, acldefault('f', p.proowner))` and dynamically resolves PUBLIC and role names.
9. Preflight migration checks include `20261122160313_restrict_notifications_table_grants` and classify migration rows as present, missing, or broken.
10. Verification checks were replaced with explicit PASS/FAIL catalog checks and a NOT VERIFIED runtime-testing section.
11. The `track_notification_open` migration-order test now parses actual SQL assignment patterns and does not scan comments or unrelated source text.
12. The final idempotency function now rejects NULL target arrays, NULL/unsupported types, unknown idempotency statuses, and payload mismatches. Empty arrays complete with zero notification rows.
13. `public.update_updated_at_column()` is created before the notification-delivery trigger and the trigger invokes it with an explicit public schema qualification.
14. Device RPC ALTER FUNCTION signatures match the migration-defined signatures for upsert and revoke operations.

## Files changed

- `deploy-notification-chain.sql`
- `dashboard-preflight.sql`
- `verify-notification-chain.sql`

## Tests executed

- Inspected SQL sections and catalog assumptions.
- Ran `git diff --check` on the deployment package.
- Checked for forbidden nested trigger-dollar quoting.
- Checked for missing partial-index predicates.
- Checked for direct authenticated idempotency INSERT/UPDATE grants.
- Attempted `supabase status`; the local runtime could not start because the Docker daemon is unavailable.

## Tests not executed

- PostgreSQL parsing and execution.
- Deployment transaction replay against disposable PostgreSQL/Supabase.
- Preflight write-safety execution.
- Verification script against a local deployed schema.
- Partial-index conflict behavior.
- Empty-audience replay.
- Completed/pending/failed idempotency states.
- Concurrent idempotency requests.
- Worker ownership boundaries.
- NULL and out-of-range claim parameters.
- Role privilege boundaries.
- Cross-user delivery status access.
- Failed-transaction rollback consistency.

## Remaining risks

- Runtime behavior must be validated in a disposable PostgreSQL/Supabase environment before deployment.
- The payload comparison stores `target_user_ids` in the order supplied. This is safe from silent payload reuse, though semantically equivalent differently ordered audiences may be treated as mismatches.
- Transaction rollback naturally prevents an exception from leaving a pending row in the caller's transaction. A retry that manually remains in `failed` state is supported.
- No live Supabase project was contacted or modified.
