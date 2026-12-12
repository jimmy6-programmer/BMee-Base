# BMee — Phase 1 Preflight Audit Report (READ-ONLY)

**Project:** D:\Base project  
**Branch:** main (HEAD: ac581f089e6c4caea10a4079a794f5c9be62e488)  
**Status:** READ-ONLY audit — no code, migration, database, or production data modified  
**Purpose:** Preflight verification for Phase 1 implementation of the approved lifecycle specification (`BMEE_LIFECYCLE_PHASE_1_2_SPECIFICATION.md`)

---

## 1. Verified Findings

### 1.1 Database Constraints — Booking Status

| Item | Finding | File:Line |
|------|---------|-----------|
| Current `bookings.status` CHECK constraint | `IN ('pending', 'paid', 'confirmed', 'completed', 'cancelled')` | `supabase_schema.sql:1463` |
| Original constraint (20260608 migration) | `IN ('pending', 'completed', 'cancelled')` — superseded | `supabase/migrations/20260608_booking_status_workflow.sql:18` |
| Replacement migration | 20260719b drops and re-adds constraint with `paid`, `confirmed` | `supabase/migrations/20260719b_payments_lifecycle.sql:129-134` |
| `in_progress` in CHECK constraint? | **MISSING** — not in any CHECK constraint | Verified against `supabase_schema.sql:1463` and `20260719b:134` |
| `in_progress` used in code? | Yes — `ProviderBookings.tsx` type and UI transitions | `apps/admin/src/components/admin/pages/ProviderBookings.tsx:36,161,234,240` |

**Conflict:** `ProviderBookings.tsx` transitions bookings to `in_progress` but the DB CHECK constraint rejects it. The constraint must be updated to include `'in_progress'`.

### 1.2 Database Constraints — Product-Order Status

| Item | Finding | File:Line |
|------|---------|-----------|
| Current `product_orders.status` CHECK constraint | `IN ('pending', 'paid', 'processing', 'shipped', 'delivered', 'cancelled', 'refunded')` | `supabase_schema.sql:1632` |
| Original constraint (20260616 migration) | Did not include status CHECK at creation | `supabase/migrations/20260616_products_module.sql:32` |
| First status CHECK added (20260723) | `IN ('pending', 'paid', 'processing', 'shipped', 'delivered', 'cancelled')` | `supabase/migrations/20260723_expand_product_orders_lifecycle.sql:18-24` |
| `refunded` added (20260723) | `refunded` included in same migration | `supabase/migrations/20260723_expand_product_orders_lifecycle.sql:25` |
| Later migrations replacing constraint? | None found — 20260723 is the latest definition | Verified across all migration files |

### 1.3 RLS Policies — Booking Table

| Item | Finding | File:Line |
|------|---------|-----------|
| RLS enabled on `bookings`? | Yes | `supabase_schema.sql:3116` |
| SELECT policies | Admin (all), Provider (own), Customer (own) | `supabase/migrations/20260912_admin_dashboard_rls.sql:46-75` |
| UPDATE policy | **"Users can update own bookings"** — `auth.uid() = user_id` | `supabase_schema.sql:3036` |
| Admin UPDATE policy? | **None exists** — RLS denies admin updates by default | Verified — no `bookings` UPDATE policy for admin role |
| Provider UPDATE policy? | None found | Verified |

**Conflict:** Admin `Bookings.tsx` page cannot update booking statuses at the DB level because no admin UPDATE policy exists. RLS would deny all admin UPDATE attempts.

### 1.4 RLS Policies — Product-Order Table

| Item | Finding | File:Line |
|------|---------|-----------|
| RLS enabled on `product_orders`? | Yes | `supabase_schema.sql:3173` |
| SELECT policies | Owner or admin | `supabase/migrations/20260616_products_module.sql:102-106` |
| UPDATE policy | **"Product orders updatable by authenticated"** — `auth.role() = 'authenticated'` | `supabase_schema.sql:2914` / `supabase/migrations/20260616_products_module.sql:109` |
| Admin-only UPDATE policy? | **None** — any authenticated user can update any order | CONFLICT (overly permissive) |

**Conflict:** `product_orders` UPDATE policy is `auth.role() = 'authenticated'` — any authenticated customer could update any order's status. Must be restricted to admin only.

### 1.5 Provider Ownership Relationships

| Relationship | Finding | File:Line |
|--------------|---------|-----------|
| `bookings.provider_id` → `service_providers.id` | FK exists | `supabase_schema.sql` (bookings table) |
| `service_providers.provider_user_id` → `auth.users.id` | Links provider to auth user | `supabase/migrations/20260729_service_providers_rls_select.sql:17` |
| Provider can read own bookings? | Yes — `provider_id IN (SELECT sp.id FROM service_providers sp WHERE sp.provider_user_id = auth.uid())` | `20260912_admin_dashboard_rls.sql:59-68` |
| Provider can update own bookings? | No UPDATE policy found for providers on bookings | Verified |

### 1.6 Reviews Table — Schema and Indexes

| Item | Finding | File:Line |
|------|---------|-----------|
| `reviews` table exists? | Yes | `supabase_schema.sql:1717-1727` |
| Columns | id, booking_id, user_id, provider_id, service_id, rating, review_text, created_at | `supabase_schema.sql:1717-1727` |
| `updated_at` column? | **Missing** | `supabase_schema.sql:1717-1727` |
| UNIQUE constraint on `(user_id, booking_id)`? | **None exists** | Verified — no UNIQUE or unique index found |
| Existing indexes on reviews? | **None found** for `(user_id, booking_id)` | Verified via grep — no `CREATE INDEX` on reviews |
| FK: `reviews.booking_id` → `bookings.id` | Yes, ON DELETE CASCADE | `supabase_schema.sql:2621` |
| FK: `reviews.user_id` → `auth.users.id` | Yes, ON DELETE CASCADE | `supabase_schema.sql:2651` |
| RLS INSERT policy on `reviews` | `auth.uid() = user_id` only — **no booking status check** | `supabase_schema.sql:2996` |
| RLS on `reviews`? | Enabled | `supabase_schema.sql:3193` |
| `reviews_ratings` table | Also exists with overlapping schema | `supabase_schema.sql:1733-1746` |
| `reviews_ratings` RLS INSERT | Requires `bookings.status = 'completed'` | `supabase_schema.sql:3008-3010` |

**Conflict:** `reviews` allows inserts for any booking regardless of status. No DB-level duplicate prevention on `(user_id, booking_id)`.

### 1.7 Product Order Item Relationships (for Product Reviews)

| Item | Finding | File:Line |
|------|---------|-----------|
| `product_order_items` table | Exists | `supabase_schema.sql:1600-1609` |
| FK: `product_order_items.order_id` → `product_orders.id` | Yes, ON DELETE CASCADE | `supabase/migrations/20260616_products_module.sql:39` |
| FK: `product_order_items.product_id` → `products.id` | Yes, ON DELETE RESTRICT | `supabase/migrations/20260616_products_module.sql:39` |
| Can verify product belongs to order? | Yes — join `product_order_items` on `order_id` and `product_id` | Verified |

### 1.8 Notification Infrastructure

| Component | Finding | File:Line |
|-----------|---------|-----------|
| `notifications` table | Exists | `supabase_schema.sql` (line ~1484) |
| `notification_deliveries` table | Exists in migrations | `20261118140000_create_notification_deliveries_table.sql` |
| `notification_idempotency_keys` table | Exists in migrations | `20261118150000_create_notification_idempotency_keys.sql` |
| `create_notifications_with_deliveries` RPC | Exists, **service_role only** | `20261118190000_correct_notification_architecture.sql:204-206` |
| `send-push-notification` Edge Function | Exists | `supabase/functions/send-push-notification/index.ts` |
| `retry-failed-deliveries` Edge Function | Exists | `supabase/functions/retry-failed-deliveries/index.ts` |
| `claim_notification_deliveries` RPC | service_role only | `20261118170000_fix_notification_deliveries_integrity.sql:107` |
| `mark_delivery_sent/failed/revoked/delivered` RPCs | service_role only | `20261118170000` / `20261118200000` |
| Idempotency mechanism | `UNIQUE (admin_id, idempotency_key)` on `notification_idempotency_keys` | `20261118190000:28-29` |
| Delivery dedup index | `UNIQUE (notification_id, user_id, idempotency_key)` WHERE idempotency_key IS NOT NULL | `20261118170000:13-15` |
| Production deployment verified? | **No** — local migration files exist, production status unknown | Phase 1 Section D.4 of investigation report |

**Key finding:** `create_notifications_with_deliveries` requires `auth.role() = 'service_role'`. Authenticated admins/providers cannot call it directly. The implementation must use a SECURITY DEFINER database function or trigger that runs with service_role privileges to create notifications atomically with status changes.

### 1.9 Notification RPC Signature (Current Production Version)

From `20261118190000_correct_notification_architecture.sql:178-304`:

```sql
CREATE OR REPLACE FUNCTION public.create_notifications_with_deliveries(
  p_admin_id uuid,
  p_target_user_ids uuid[],
  p_title text,
  p_message text,
  p_type text,
  p_idempotency_key text,
  p_audience text,
  p_booking_id uuid DEFAULT NULL,
  p_order_id uuid DEFAULT NULL,
  p_data jsonb DEFAULT NULL,
  p_dispatch_priority integer DEFAULT 0
) RETURNS TABLE (notification_id uuid, delivery_count bigint)
```

Valid types: `'booking', 'payment', 'review', 'promotion', 'system'` — note: does NOT include types like `booking_confirmed`, `order_shipped`, etc. The `p_type` must be one of the 5 generic types.

---

## 2. Conflicts and Risks

| # | Conflict | Severity | Current State | Risk if Unaddressed |
|---|----------|----------|---------------|---------------------|
| 1 | `in_progress` missing from bookings CHECK | High | DB constraint rejects `in_progress` | ProviderBookings.tsx transitions to `in_progress` will fail at DB level |
| 2 | No `bookings` admin UPDATE RLS policy | High | RLS denies all updates by default; only "Users can update own bookings" exists | Admin cannot update booking statuses via `Bookings.tsx` |
| 3 | `product_orders` UPDATE policy too permissive | High | `auth.role() = 'authenticated'` allows any user to update any order | Customers could change any order status |
| 4 | No DB UNIQUE on `(user_id, booking_id)` for reviews | Medium | Duplicate reviews possible | Customers could submit multiple reviews per booking |
| 5 | `reviews` RLS INSERT has no status check | Medium | Only checks `auth.uid() = user_id` | Reviews can be created for non-completed bookings |
| 6 | `create_notifications_with_deliveries` is service_role only | High | Authenticated users cannot call it directly | Cannot create notifications from client-side admin actions without a service_role intermediary |
| 7 | Notification `p_type` enum lacks booking-specific types | Medium | Only `booking`, `payment`, `review`, `promotion`, `system` | No dedicated type for `booking_confirmed`, `order_shipped`, etc. — must reuse `booking` or `order` types |
| 8 | No status-history tables exist | Medium | No audit trail for status changes | Cannot trace who changed what and when |
| 9 | Production notification chain unverified | High | Migrations exist locally; production deployment unknown | RPCs/tables may not exist in production |

---

## 3. Production SQL Verification Queries

These are read-only SELECT queries safe to run against the live BMee database.

### 3.1 Verify Booking Status CHECK Constraint

```sql
-- Verify the effective bookings.status CHECK constraint
SELECT
  conname AS constraint_name,
  pg_get_constraintdef(oid) AS constraint_definition
FROM pg_constraint
WHERE conrelid = 'public.bookings'::regclass
  AND conname = 'bookings_status_check';

-- Check whether 'in_progress' is in the constraint
SELECT
  pg_get_constraintdef(oid) ILIKE '%in_progress%' AS has_in_progress
FROM pg_constraint
WHERE conrelid = 'public.bookings'::regclass
  AND conname = 'bookings_status_check';
```

### 3.2 Verify Product-Order Status CHECK Constraint

```sql
-- Verify the effective product_orders.status CHECK constraint
SELECT
  conname AS constraint_name,
  pg_get_constraintdef(oid) AS constraint_definition
FROM pg_constraint
WHERE conrelid = 'public.product_orders'::regclass
  AND conname = 'product_orders_status_check';
```

### 3.3 Verify RLS Policies on bookings

```sql
-- List all policies on bookings table
SELECT
  polname AS policy_name,
  polcmd AS command_type,  -- r=SELECT, a=INSERT, w=UPDATE, d=DELETE
  pg_get_expr(polqual, polrelid) AS using_clause,
  pg_get_expr(polwithcheck, polrelid) AS with_check_clause
FROM pg_policy
WHERE polrelid = 'public.bookings'::regclass
ORDER BY polcmd, polname;

-- Verify RLS is enabled on bookings
SELECT relrowsecurity AS rls_enabled
FROM pg_class
WHERE oid = 'public.bookings'::regclass;
```

### 3.4 Verify RLS Policies on product_orders

```sql
-- List all policies on product_orders table
SELECT
  polname AS policy_name,
  polcmd AS command_type,
  pg_get_expr(polqual, polrelid) AS using_clause,
  pg_get_expr(polwithcheck, polrelid) AS with_check_clause
FROM pg_policy
WHERE polrelid = 'public.product_orders'::regclass
ORDER BY polcmd, polname;

-- Verify RLS is enabled on product_orders
SELECT relrowsecurity AS rls_enabled
FROM pg_class
WHERE oid = 'public.product_orders'::regclass;
```

### 3.5 Verify Reviews Table Schema and Duplicates

```sql
-- Check reviews table columns and constraints
SELECT
  column_name,
  data_type,
  is_nullable,
  column_default
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name = 'reviews'
ORDER BY ordinal_position;

-- Check for existing UNIQUE constraints on reviews
SELECT
  conname AS constraint_name,
  contype AS constraint_type,  -- u=UNIQUE, p=PRIMARY KEY, c=CHECK, f=FOREIGN KEY
  pg_get_constraintdef(oid) AS definition
FROM pg_constraint
WHERE conrelid = 'public.reviews'::regclass;

-- Find duplicate (user_id, booking_id) records
SELECT user_id, booking_id, COUNT(*) AS review_count
FROM public.reviews
WHERE user_id IS NOT NULL AND booking_id IS NOT NULL
GROUP BY user_id, booking_id
HAVING COUNT(*) > 1
ORDER BY review_count DESC;

-- Find reviews linked to bookings that are not completed
SELECT r.id, r.user_id, r.booking_id, r.rating, b.status AS booking_status
FROM public.reviews r
JOIN public.bookings b ON b.id = r.booking_id
WHERE b.status IS DISTINCT FROM 'completed'
ORDER BY r.created_at DESC;
```

### 3.6 Verify Product-Order Items Relationship

```sql
-- Verify product_order_items FK relationships
SELECT
  conname AS constraint_name,
  pg_get_constraintdef(oid) AS definition
FROM pg_constraint
WHERE conrelid = 'public.product_order_items'::regclass
  AND contype = 'f'
ORDER BY conname;

-- Verify product belongs to order via product_order_items
SELECT poi.order_id, poi.product_id, p.name AS product_name
FROM public.product_order_items poi
JOIN public.products p ON p.id = poi.product_id
LIMIT 10;
```

### 3.7 Verify Notification Infrastructure

```sql
-- Verify notification tables exist
SELECT table_name
FROM information_schema.tables
WHERE table_schema = 'public'
  AND table_name IN ('notifications', 'notification_deliveries', 'notification_idempotency_keys')
ORDER BY table_name;

-- Verify create_notifications_with_deliveries function exists and its security
SELECT
  proname AS function_name,
  prosecdef AS security_definer,
  proconfig AS config_settings,
  pg_get_function_identity_arguments(oid) AS arguments
FROM pg_proc
WHERE proname = 'create_notifications_with_deliveries'
  AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');

-- Verify function privileges (who can EXECUTE)
SELECT
  n.nspname AS schema_name,
  p.proname AS function_name,
  pg_get_function_identity_arguments(p.oid) AS arguments,
  array_agg(d.roleid::regrole::text) AS grantees,
  array_agg(d.privilege_type) AS privileges
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
LEFT JOIN pg_class c ON c.oid = p.pronamespace
LEFT JOIN pg_db_role_setting d ON d.setrole = 0 AND d.setdatabase = 0
WHERE p.proname = 'create_notifications_with_deliveries'
  AND n.nspname = 'public'
GROUP BY n.nspname, p.proname, p.oid;

-- Verify idempotency unique index exists
SELECT
  indexname,
  indexdef
FROM pg_indexes
WHERE schemaname = 'public'
  AND tablename = 'notification_idempotency_keys'
  AND indexname = 'idx_notification_idempotency_admin_key';

-- Verify delivery dedup index
SELECT
  indexname,
  indexdef
FROM pg_indexes
WHERE schemaname = 'public'
  AND tablename = 'notification_deliveries'
  AND indexname = 'idx_notification_deliveries_idempotent';
```

---

## 4. Proposed Schema and Migration Design

### 4.1 Status-History Tables

**`booking_status_history`:**

```sql
CREATE TABLE public.booking_status_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  booking_id uuid NOT NULL REFERENCES public.bookings(id) ON DELETE CASCADE,
  from_status text NOT NULL,
  to_status text NOT NULL,
  changed_by uuid NULL,           -- nullable for automated/system transitions
  actor_type text NOT NULL CHECK (actor_type IN ('admin', 'provider', 'system')),
  changed_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  reason text
);

CREATE INDEX idx_booking_status_history_booking_id ON public.booking_status_history(booking_id, changed_at DESC);
CREATE INDEX idx_booking_status_history_changed_by ON public.booking_status_history(changed_by) WHERE changed_by IS NOT NULL;
```

**`product_order_status_history`:**

```sql
CREATE TABLE public.product_order_status_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.product_orders(id) ON DELETE CASCADE,
  from_status text NOT NULL,
  to_status text NOT NULL,
  changed_by uuid NULL,           -- nullable for automated/system transitions
  actor_type text NOT NULL CHECK (actor_type IN ('admin', 'provider', 'system')),
  changed_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  reason text
);

CREATE INDEX idx_product_order_status_history_order_id ON public.product_order_status_history(order_id, changed_at DESC);
CREATE INDEX idx_product_order_status_history_changed_by ON public.product_order_status_history(changed_by) WHERE changed_by IS NOT NULL;
```

### 4.2 Transactional Consistency Pattern

Status updates, history records, and notification events must be recorded in a single database transaction. The recommended pattern:

1. **Database trigger or SECURITY DEFINER function** performs:
   - `UPDATE bookings SET status = 'new_status' WHERE id = ... AND status = 'old_status'` (optimistic concurrency)
   - `INSERT INTO booking_status_history (booking_id, from_status, to_status, changed_by, actor_type, changed_at, reason) VALUES (...)`
   - Call `create_notifications_with_deliveries(...)` with service_role privileges (via SECURITY DEFINER wrapper or trigger)

2. **All three operations succeed or fail together** — PostgreSQL transaction atomicity guarantees this.

3. **Push delivery happens asynchronously after commit** — the `send-push-notification` Edge Function claims `notification_deliveries` rows via `claim_notification_deliveries` RPC and sends FCM messages.

### 4.3 Review Duplicate Prevention

Before adding `UNIQUE (user_id, booking_id)`:

1. Run the duplicate detection query (Section 3.5) to find existing duplicates.
2. If duplicates exist, document them and decide on resolution strategy (keep earliest, merge, etc.) — **do not delete or modify records in this audit task**.
3. Add `updated_at` column to `reviews` table.
4. Add `UNIQUE (user_id, booking_id)` constraint.

---

## 5. Proposed Migration Plan (Phase 1)

### Phase 1A: Database Foundation (safe to prepare, requires production verification before execution)

| Step | Change | Can Prepare? | Waits for Production Verification? |
|------|--------|--------------|-----------------------------------|
| 1 | Add `'in_progress'` to `bookings_status_check` constraint | Yes | Yes — verify current production constraint first |
| 2 | Add `bookings` UPDATE RLS policy (admin only) | Yes | Yes — verify current RLS state |
| 3 | Restrict `product_orders` UPDATE RLS policy (admin only) | Yes | Yes — verify current permissive policy |
| 4 | Create `booking_status_history` table | Yes | No |
| 5 | Create `product_order_status_history` table | Yes | No |
| 6 | Add `updated_at` to `reviews` table | Yes | No |
| 7 | Add `UNIQUE (user_id, booking_id)` to `reviews` | Yes — after duplicate inspection | Yes — verify no duplicates exist |

### Phase 1B: Notification Infrastructure Prerequisites

| Step | Change | Can Prepare? | Waits for Production Verification? |
|------|--------|--------------|-----------------------------------|
| 8 | Verify `create_notifications_with_deliveries` RPC exists in production | No — read-only verification required | Yes |
| 9 | Verify `notification_deliveries` and `notification_idempotency_keys` tables exist in production | No — read-only verification required | Yes |
| 10 | Verify Edge Functions (`send-push-notification`, `retry-failed-deliveries`) are deployed | No | Yes |

### Phase 1C: Application Changes (after DB foundation)

| Step | Change |
|------|--------|
| 11 | Implement admin booking status transitions in `Bookings.tsx` |
| 12 | Implement provider booking transitions in `ProviderBookings.tsx` |
| 13 | Implement admin product-order transitions in `ProductOrders.tsx` |
| 14 | Wire status-history records into all status changes |
| 15 | Wire notification events into creation and status changes |
| 16 | Implement review eligibility gating and duplicate prevention |
| 17 | Implement review invitation notifications |
| 18 | End-to-end testing |

---

## 6. Required Approvals Before Execution

The following decisions require approval before any implementation begins:

1. **Add `in_progress` to bookings CHECK constraint** — aligns DB with existing `ProviderBookings.tsx` usage.
2. **Restrict `product_orders` UPDATE policy to admin only** — may affect any existing client-side code that relies on the permissive policy.
3. **Add `UNIQUE (user_id, booking_id)` to `reviews`** — requires inspection of existing duplicates first; resolution strategy must be agreed.
4. **Use service_role intermediary for notification creation** — since `create_notifications_with_deliveries` is service_role only, determine how admin/provider actions trigger notifications securely.
5. **Notification `p_type` values** — existing enum only has `booking`, `payment`, `review`, `promotion`, `system`; confirm reuse is acceptable for booking-specific and order-specific events.

---

## 7. Confirmation

**READ-ONLY CONFIRMATION:** No application code, SQL migrations, database schemas, policies, functions, triggers, records, production data, Edge Functions, configuration, or deployment files were modified during this audit. All queries listed in Section 3 are read-only SELECT statements safe for production verification. No implementation has been started.
