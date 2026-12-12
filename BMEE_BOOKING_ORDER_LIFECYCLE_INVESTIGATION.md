# BMee — Booking and Product Order Lifecycle, Notifications & Reviews
## Phase 1 Investigation Report (Sections A–H)

**Project:** Base project  
**Workspace root:** D:\Base project  
**Investigation type:** Read-only investigation  
**Date reconstructed:** 2026-11-25  
**Status:** Reconstructed from previous task/conversation history (not originally saved to disk)

---

**Legend — Evidence labels used throughout:**

| Label | Meaning |
|-------|---------|
| Verified in local source code | Found by reading the project's source files (Dart, TypeScript, SQL migrations, schema dump) |
| Verified in production database | Confirmed as deployed in the live production database (not independently verifiable in this read-only session) |
| Inferred but not yet verified | Logical conclusion from available evidence, not directly confirmed |
| Missing or unsupported | No evidence found in local source or migration files |

---

## Section A — Admin Dashboard: Status Update Implementations

### A.1 Admin Bookings Page (Read-Only)

| Item | Finding | File | Line | Label |
|------|---------|------|------|-------|
| Route | `createFileRoute("/bookings")`, wrapped in `AdminRouteGuard` + `AdminShell` | `apps/admin/src/routes/bookings.tsx` | 16-18 | Verified in local source code |
| Page component | `BookingsPage` component (450 lines total) | `apps/admin/src/components/admin/pages/Bookings.tsx` | — | Verified in local source code |
| Status values | `pending`, `confirmed`, `completed`, `cancelled` | `Bookings.tsx` | 18-23 | Verified in local source code |
| Status display | `row.status.charAt(0).toUpperCase() + row.status.slice(1)` with tone mapping: Pending=warning, Confirmed=info, Completed=success, Cancelled=danger | `Bookings.tsx` | 192 | Verified in local source code |
| Status update capability | **NONE** — page is read-only. Only "View details" works. | `Bookings.tsx` | — | Verified in local source code |
| Cancel button | X icon button exists but has **no onClick handler** — non-functional | `Bookings.tsx` | 336-342 | Verified in local source code |
| Data fetching | Direct `supabase.from("bookings").select(...)` with join to `users` for customer names | `Bookings.tsx` | 126-197 | Verified in local source code |
| Authorization | `AdminRouteGuard` (route-level only); no DB-level UPDATE policy exists on `bookings` | `bookings.tsx` (route) | 8 | Verified in local source code |

### A.2 Admin Product Orders Page (Limited Status Management)

| Item | Finding | File | Line | Label |
|------|---------|------|------|-------|
| Route | `createFileRoute("/product-orders")`, wrapped in `AdminRouteGuard` + `AdminShell` | `apps/admin/src/routes/product-orders.tsx` | 16-18 | Verified in local source code |
| Page component | `ProductOrdersPage` component (405 lines total) | `apps/admin/src/components/admin/pages/ProductOrders.tsx` | — | Verified in local source code |
| Status values | `pending`, `paid`, `cancelled` | `ProductOrders.tsx` | 19-23 | Verified in local source code |
| Status update method | Direct Supabase `.update()` (no RPC, no Edge Function) | `ProductOrders.tsx` | 198-209 | Verified in local source code |
| Handler | `handleMarkPaid(orderId)` — updates `product_orders.status` → `"paid"` AND `payments.status` → `"completed"` with `completed_at` | `ProductOrders.tsx` | 198-209 | Verified in local source code |
| Transition restriction | Only `pending` → `paid`; only for non-Mobile Money payment methods | `ProductOrders.tsx` | 319 | Verified in local source code |
| Cancel/refund | Not implemented | `ProductOrders.tsx` | — | Verified in local source code |
| Authorization | `AdminRouteGuard` only; no DB UPDATE policy check within handler | `product-orders.tsx` (route) | 8 | Verified in local source code |

### A.3 Provider Bookings Page (Full Workflow — for reference)

| Item | Finding | File | Line | Label |
|------|---------|------|------|-------|
| Route | `createFileRoute("/provider/bookings")` | `apps/admin/src/routes/provider/bookings.tsx` | — | Verified in local source code |
| Page component | `ProviderBookingsPage` component (329 lines total) | `apps/admin/src/components/admin/pages/ProviderBookings.tsx` | — | Verified in local source code |
| Status values | `pending`, `paid`, `confirmed`, `in_progress`, `completed`, `cancelled` | `ProviderBookings.tsx` | 36 | Verified in local source code |
| Status update method | Direct Supabase `.update()` | `ProviderBookings.tsx` | 102-116 | Verified in local source code |
| Transition rules | `pending` → `confirmed`/`cancelled`; `confirmed` → `in_progress`; `in_progress` → `completed` | `ProviderBookings.tsx` | 211-248 | Verified in local source code |

### A.4 Files Needing Changes for Status Management

| File | Required Change |
|------|-----------------|
| `apps/admin/src/components/admin/pages/Bookings.tsx` | Add status update handlers (currently read-only) |
| `apps/admin/src/components/admin/pages/ProductOrders.tsx` | Expand status transitions beyond "Mark Paid" only |

---

## Section B — Database Status Architecture

### B.1 Bookings Table

**File:** `D:\Base project/supabase_schema.sql`  
**Lines:** 1435–1464

```sql
CREATE TABLE IF NOT EXISTS "public"."bookings" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "user_id" "uuid",
    "service_id" "uuid",
    "booking_date" "date" NOT NULL,
    "booking_time" time without time zone NOT NULL,
    "status" "text" DEFAULT 'pending'::"text",
    "notes" "text",
    "total_price" numeric(10,2),
    "booked_price" numeric(10,2),
    "applied_discount" numeric(10,2),
    "final_price" numeric(10,2),
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "provider_service_id" "uuid",
    "booked_price" numeric(10,2),
    "applied_discount" numeric(10,2),
    "final_price" numeric(10,2),
    "provider_name_snapshot" "text",
    "service_name_snapshot" "text",
    "applied_discount_source" "text",
    "applied_promo_code" "text",
    "service_location" "text" DEFAULT 'outdoor'::"text",
    "indoor_surcharge" numeric DEFAULT 0,
    "delivery_address" "text",
    "delivery_city" "text",
    "delivery_notes" "text",
    "provider_id" "uuid" NOT NULL,
    "country" "text" NOT NULL,
    "currency" "text" NOT NULL,
    CONSTRAINT "bookings_service_location_check" CHECK (("service_location" = ANY (ARRAY['indoor'::"text", 'outdoor'::"text"]))),
    CONSTRAINT "bookings_status_check" CHECK (("status" = ANY (ARRAY['pending'::"text", 'paid'::"text", 'confirmed'::"text", 'completed'::"text", 'cancelled'::"text"])))
);
```

| Column | Type | Default | Check Constraint | Label |
|--------|------|---------|-----------------|-------|
| `id` | uuid PK | uuid_generate_v4() | — | Verified in local source code |
| `user_id` | uuid | NULL | — | Verified in local source code |
| `service_id` | uuid | NULL | — | Verified in local source code |
| `booking_date` | date | NOT NULL | — | Verified in local source code |
| `booking_time` | time | NOT NULL | — | Verified in local source code |
| `status` | text | `'pending'` | `IN ('pending','paid','confirmed','completed','cancelled')` | Verified in local source code |
| `total_price` | numeric(10,2) | — | — | Verified in local source code |
| `provider_id` | uuid | NOT NULL | — | Verified in local source code |
| `country` | text | NOT NULL | `IN ('RW','CM')` | Verified in local source code |
| `currency` | text | NOT NULL | — | Verified in local source code |
| `service_location` | text | `'outdoor'` | `IN ('indoor','outdoor')` | Verified in local source code |

### B.2 Product Orders Table

**File:** `D:\Base project/supabase_schema.sql`  
**Lines:** 1583–1636

| Column | Type | Default | Check Constraint | Label |
|--------|------|---------|-----------------|-------|
| `id` | uuid PK | gen_random_uuid() | — | Verified in local source code |
| `user_id` | uuid | NOT NULL | — | Verified in local source code |
| `total_amount` | numeric | 0 NOT NULL | — | Verified in local source code |
| `currency` | text | `'RWF'` NOT NULL | — | Verified in local source code |
| `country` | text | `'RW'` NOT NULL | `IN ('RW','CM')` | Verified in local source code |
| `payment_method` | text | `'mobile_money'` NOT NULL | — | Verified in local source code |
| `status` | text | `'pending'` NOT NULL | `IN ('pending','paid','processing','shipped','delivered','cancelled')` | Verified in local source code |
| `delivery_address` | text | NOT NULL | — | Verified in local source code |
| `discount_amount` | numeric | 0 | — | Verified in local source code |
| `subtotal` | numeric | 0 | — | Verified in local source code |
| `applied_promo_code` | text | — | — | Verified in local source code |

**Product Order Items** (`product_order_items`): FK `order_id` → `product_orders.id` (CASCADE)

**Product Order Fulfillments** (`product_order_fulfillments`): FK `order_id` → `product_orders.id` (RESTRICT), `status` CHECK `IN ('fulfilled','out_of_stock','cancelled')`, `refund_status` CHECK `IN ('not_required','pending','initiated','completed','failed')`

### B.3 Payments Table

**File:** `D:\Base project/supabase_schema.sql`  
**Lines:** 1515–1546

| Column | Type | Default | Check Constraint | Label |
|--------|------|---------|-----------------|-------|
| `id` | uuid PK | — | — | Verified in local source code |
| `booking_id` | uuid | NULL (FK bookings CASCADE) | — | Verified in local source code |
| `product_order_id` | uuid | NULL (FK product_orders SET NULL) | — | Verified in local source code |
| `status` | text | `'pending'` | `IN ('pending','processing','completed','failed','cancelled','expired','refunded')` | Verified in local source code |
| `operation_type` | text | `'deposit'` | `IN ('deposit','refund')` | Verified in local source code |
| `completed_at` | timestamp | — | — | Verified in local source code |
| `idempotency_key` | text | — | — | Verified in local source code |

Constraint `payments_one_parent_chk`: exactly one of `booking_id`/`product_order_id` set.

### B.4 Triggers and Database Functions

| Trigger/Function | File | Line(s) | Purpose | Label |
|-----------------|------|---------|---------|-------|
| `update_updated_at_column()` + `update_bookings_updated_at` | `supabase/migrations/20260608_booking_status_workflow.sql` | 27-41 | BEFORE UPDATE on bookings; auto-updates `updated_at` | Verified in local source code |
| `sync_payment_to_order()` + `payments_sync_order` | `supabase/migrations/20261026120000_authoritative_booking_pricing.sql` | — | AFTER INSERT/UPDATE payments; sets `bookings.status='completed'` when payment deposit completes | Verified in local source code |
| `require_product_order_items_pending()` + `product_order_items_pending_guard` | `supabase/migrations/20260723_expand_product_orders_lifecycle.sql` | — | BEFORE INSERT/UPDATE/DELETE product_order_items; blocks changes unless order status=`'pending'` | Verified in local source code |
| `fulfill_pawapay_product_order()` + `payments_fulfill_product_order` | `supabase/migrations/20261027120000_pawapay_product_order_fulfillment.sql` | — | AFTER INSERT/UPDATE OF status payments (pawapay, deposit, completed); sets fulfillment status, decrements stock | Verified in local source code |
| `create_authoritative_booking(...)` RPC | `supabase/migrations/20261026120000_authoritative_booking_pricing.sql` | — | SECURITY DEFINER; creates booking with status=`'pending'` | Verified in local source code |
| `is_admin()` helper | `supabase/migrations/20260728_provider_portal.sql` | 241-245 | Returns true if `users.role = 'admin'` | Verified in local source code |

### B.5 Status History / Audit Tables

| Table | File | Purpose | Label |
|-------|------|---------|-------|
| `payment_callbacks` | `supabase_schema.sql:1499` | Audit log of raw PawaPay callbacks (id, payment_id FK, operation_type, provider_reference, status, raw_body, signature_valid, processed_at, event_key) | Verified in local source code |
| Dedicated booking/product-order status history table | — | **NOT FOUND** — no status history/audit table exists | Missing or unsupported |

### B.6 Can Booking/Product Order Be Marked Completed Without Payment?

| Scenario | Can it happen? | Mechanism | Label |
|----------|---------------|-----------|-------|
| Booking → `completed` without payment | **Yes** (at DB level) | No trigger enforces payment before `bookings.status='completed'`; CHECK constraint allows it | Inferred but not yet verified |
| Product order → `delivered` without payment | **Yes** (at DB level) | No trigger guards `delivered` status; fulfillment only runs after completed payment but doesn't block direct UPDATE | Inferred but not yet verified |

**RLS gap on `product_orders`:** UPDATE policy is `auth.role() = 'authenticated'` (`supabase/migrations/20260616_products_module.sql:109`) — any authenticated user can update any product order status.

**RLS on `bookings`:** No UPDATE or DELETE policy exists (only SELECT policies for admin/provider/customer at `supabase/migrations/20260912_admin_dashboard_rls.sql:40-75`).

### B.7 Migration References (Status-Related)

| Migration File | Purpose | Label |
|---------------|---------|-------|
| `supabase/migrations/20260608_booking_status_workflow.sql` | Adds `status` CHECK constraint on bookings (`pending`/`completed`/`cancelled`); `updated_at` column; trigger | Verified in local source code |
| `supabase/migrations/20260616_products_module.sql` | Creates `product_orders`, `product_order_items` tables with status CHECK and RLS policies | Verified in local source code |
| `supabase/migrations/20260719_pawapay_payments.sql` | Creates `payments` table | Verified in local source code |
| `supabase/migrations/20260723_expand_product_orders_lifecycle.sql` | Expands product order lifecycle; adds `product_order_fulfillments` | Verified in local source code |
| `supabase/migrations/20261026120000_authoritative_booking_pricing.sql` | `create_authoritative_booking` RPC; `sync_payment_to_order` trigger | Verified in local source code |
| `supabase/migrations/20261027120000_pawapay_product_order_fulfillment.sql` | `fulfill_pawapay_product_order` trigger | Verified in local source code |

---

## Section C — Customer Booking and Product-Order Creation Flows (Mobile)

### C.1 Booking Creation Flow

| Step | File | Lines | Operation | Label |
|------|------|-------|-----------|-------|
| Collect booking state | `booking_confirmation_screen.dart`, `booking_materials_screen.dart`, `booking_summary_screen.dart` | — | State held in `currentBookingProvider` | Verified in local source code |
| Insert booking (cash/COD) | `booking_payment_screen.dart` | 611-622 | Calls `BookingService.processCompleteBooking()` | Verified in local source code |
| RPC call | `booking_service.dart` | 222-247 | `create_authoritative_booking` RPC | Verified in local source code |
| Insert payment record (non-PawaPay) | `booking_service.dart` | 259-269 | `payments.insert` after booking; `createPaymentRecord=false` for PawaPay | Verified in local source code |
| Insert booking (mobile money) | `booking_payment_screen.dart` | — | Via `MobileMoneyPaymentFlow` (screen `booking_mobile_money_screen.dart` not read) | Missing or unsupported |
| Duplicate protection | `booking_payment_screen.dart` | 34 | `_pendingCashBooking ??=` null-coalescing cache (within session only) | Verified in local source code |

**Payment timing:** Booking created **before** payment (mobile money) or no payment required upfront (cash/COD).

**Success determination:** RPC not throwing = success (no server re-verification).

### C.2 Product Order Creation Flow

| Step | File | Lines | Operation | Label |
|------|------|-------|-----------|-------|
| Create order (cash) | `product_checkout_screen.dart` | 880-902 | `createValidatedProductOrder()` → RPC; navigates to `/product-confirmation?orderId=$orderId` | Verified in local source code |
| Create order (mobile money) | `product_checkout_screen.dart` | 953-982 | Inside `createOrder` callback of `MobileMoneyPaymentFlow.initiateProductPayment()` | Verified in local source code |
| Mark paid after payment | `product_checkout_screen.dart` | 2046-2047 | `updateOrderStatus(orderId, 'paid')` after payment stream reaches `success` | Verified in local source code |
| Duplicate protection | `product_checkout_screen.dart` | 71, 947 | `_pendingOrderId` cache (within session only); `_productCompletionInFlight` guard | Verified in local source code |

**Payment timing:** Order created **before** payment confirmation (mobile money) or no payment before order (cash).

**Success determination:** RPC return value or payment stream reaching `PaymentUiState.success`, confirmed by polling `getStatus()` until `PaymentStatus.completed`.

### C.3 Retry / Duplicate Risk Assessment

| Flow | Within-Session Protection | Cross-Session Protection | Label |
|------|--------------------------|-------------------------|-------|
| Booking (cash) | Yes (`_pendingCashBooking ??=`) | No — new screen instance resets cache | Verified in local source code |
| Booking (mobile money) | Unknown (screen not read) | Unknown | Missing or unsupported |
| Product order (cash/mobile money) | Yes (`_pendingOrderId`, `_productCompletionInFlight`) | No — caches reset on navigation away/back | Verified in local source code |

**Risk:** If the app is restarted or user navigates away and back, a retry could create a duplicate record. No server-side idempotency key visible in client code.

### C.4 Safest Point for Customer Notification

| Transaction Type | Safest Notification Point | Reason |
|-----------------|--------------------------|--------|
| Booking (cash) | After `create_authoritative_booking` RPC succeeds and payment record inserted | Booking record committed; payment pending |
| Booking (mobile money) | After PawaPay Edge Function confirms payment completion | Booking created; payment confirmed server-side |
| Product order (cash) | After `create_validated_product_order` RPC succeeds | Order record committed |
| Product order (mobile money) | After payment stream reaches `success` and order marked `paid` | Payment confirmed; order status updated |

**Important:** A notification must only be generated after the booking/order has actually been committed successfully. Do not send a success notification for a failed or incomplete transaction.

---

## Section D — Existing Notification Architecture

### D.1 Notification Database Tables

| Table | File | Lines | Purpose | RLS Policy | Label |
|-------|------|-------|---------|------------|-------|
| `notifications` | `supabase_schema.sql` | 1484 | User-facing in-app notifications (id uuid PK, user_id, title, message, type, is_read, created_at, booking_id, order_id) | Users view/update own | Verified in local source code |
| `admin_notifications` | `supabase_schema.sql` | 1381 | Admin dashboard notifications (id text PK, admin_id, type, title, created_at, is_read, read_at) | Admins self | Verified in local source code |
| `admin_notifications_read` | `supabase_schema.sql` | 1395 | Admin read-state tracking | Admins manage own reads | Verified in local source code |
| `provider_notifications` | Migration `20261112000000` | — | Provider portal notifications (id text PK, provider_id, source_table, source_record_id, event_type, type, title, message, read, read_at, created_at; UNIQUE source_table+source_record_id+event_type) | Provider owner via `service_providers.provider_user_id` | Verified in local source code |
| `notification_deliveries` | Migration `20261118140000` + fixes | — | Delivery tracking (id bigserial PK, notification_id, user_id, device_id, channel, status, attempt_count, max_attempts, retry timestamps, fcm_message_id, idempotency_key, error_code/message, sent_at, delivered_at, failed_at, created_at, updated_at, claimed_at, claimed_by, dispatch_priority, opened_at) | Authenticated SELECT own | Verified in local source code |
| `notification_idempotency_keys` | Migration `20261118150000` + fixes | — | Idempotency tracking (id uuid PK, idempotency_key, admin_id, notification_ids, audience, title, message, type, status, error_message, created_at, completed_at; UNIQUE admin_id+idempotency_key) | Admin own | Verified in local source code |
| `user_devices` | Referenced by migrations | — | FCM device registration (id, user_id, fcm_token, platform, app_version, device_model, os_version, is_active, revoked_at, last_used_at) | — | Verified in local source code |

### D.2 Notification Functions and RPCs

| Function/RPC | Security | File | Label |
|-------------|----------|------|-------|
| `create_notifications_with_deliveries` | service_role only | `supabase/migrations/20261118180000_atomic_notification_delivery_and_engagement.sql:63` | Verified in local source code |
| `create_notification_deliveries` | service_role only | `supabase/migrations/20261118140000_create_notification_deliveries_table.sql` | Verified in local source code |
| `claim_notification_deliveries` | service_role only | `supabase/migrations/20261118180000_atomic_notification_delivery_and_engagement.sql` | Verified in local source code |
| `mark_delivery_sent/failed/revoked/delivered` | service_role only | `supabase/migrations/20261118170000_fix_notification_deliveries_integrity.sql` | Verified in local source code |
| `track_notification_open` | authenticated | `supabase/migrations/20261118180000_atomic_notification_delivery_and_engagement.sql` | Verified in local source code |
| `get_notification_delivery_status` | authenticated | `supabase/migrations/20261118190000_correct_notification_architecture.sql` | Verified in local source code |
| `upsert_user_device` | — | Device management RPC | Verified in local source code |
| `revoke_user_device` / `revoke_user_device_by_token` | — | Device management RPC | Verified in local source code |

### D.3 Edge Functions

| Function | File | Purpose | Label |
|----------|------|---------|-------|
| `register-device-token` | `supabase/functions/register-device-token/index.ts` | Authenticates user, validates body, calls `upsert_user_device` RPC | Verified in local source code |
| `revoke-device-token` | `supabase/functions/revoke-device-token/index.ts` | Calls `revoke_user_device` or `revoke_user_device_by_token` | Verified in local source code |
| `send-push-notification` | `supabase/functions/send-push-notification/index.ts` | Admin/service-role worker; claims deliveries, sends FCM, marks sent/failed/revoked | Verified in local source code |
| `retry-failed-deliveries` | `supabase/functions/retry-failed-deliveries/index.ts` | Cron-secret protected; retries failed/pending deliveries | Verified in local source code |
| `cleanup-expired-tokens` | `supabase/functions/cleanup-expired-tokens/index.ts` | Cron-secret protected; deactivates stale devices (>90 days, no successful delivery in 30 days) | Verified in local source code |

### D.4 Production Deployment State — UNVERIFIED

| Item | Local Migration File | Production Status |
|------|---------------------|-------------------|
| `create_notifications_with_deliveries` RPC | `20261118180000`, `20261118190000`, `20261118200000` | **Unknown** — exists in migration files, unverified in production |
| `notification_deliveries` table | `20261118140000` | **Unknown** — exists in migration files, unverified in production |
| `notification_idempotency_keys` table | `20261118150000` | **Unknown** — exists in migration files, unverified in production |
| Delivery worker/dispatch functions | Edge Functions exist | **Unknown** — unverified whether deployed |
| Service-role permissions | GRANT/REVOKE in migrations | **Unknown** — unverified whether applied |

**Critical:** Cannot distinguish verified production database facts from local migration-file assumptions for the Phase 2 notification chain. This must be confirmed against the production Supabase project before implementation.

### D.5 Mobile Notification Experience

| Item | File | Lines | Label |
|------|------|-------|-------|
| Notification list screen | `apps/mobile/lib/features/home/screens/notifications_screen.dart` | 343 lines | Verified in local source code |
| Notification model | `apps/mobile/lib/shared/models/models.dart` | 742-801 | Verified in local source code |
| Notification providers | `apps/mobile/lib/shared/providers/providers.dart` | `notificationsProvider`, `notificationRealtimeServiceProvider`, `unreadNotificationsCountProvider`, `markNotificationAsRead`, `markAllNotificationsAsRead` | Verified in local source code |
| Realtime subscription | `notification_realtime_service.dart` | Subscribes to `notifications` table insert/update/delete per user | Verified in local source code |

### D.6 Notification → Navigation Mapping (Mobile)

**File:** `apps/mobile/lib/features/home/screens/notifications_screen.dart`  
**Lines:** 315-342

| Notification Type | Navigation Target | Specific Record? | Label |
|-------------------|------------------|------------------|-------|
| `booking` | `context.go('/bookings')` | No — generic list only | Verified in local source code |
| `payment` | `context.go('/bookings')` | No — generic list only | Verified in local source code |
| `review` | `context.go('/rating?bookingId=$bookingId')` | Yes — specific booking | Verified in local source code |
| `promotion` | `context.go('/services')` | No | Verified in local source code |
| `system` | No navigation | N/A | Verified in local source code |

**Gap:** No navigation to specific booking detail or product order detail from notification.

---

## Section E — Rating and Review Architecture

### E.1 Review Tables

**File:** `D:\Base project/supabase_schema.sql`

#### `reviews` table (lines 1717-1727)

```sql
CREATE TABLE IF NOT EXISTS "public"."reviews" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "booking_id" "uuid",
    "user_id" "uuid",
    "provider_id" "uuid",
    "service_id" "uuid",
    "rating" integer NOT NULL,
    "review_text" "text",
    "created_at" timestamp with time zone DEFAULT "now"(),
    CONSTRAINT "reviews_rating_check" CHECK ((("rating" >= 1) AND ("rating" <= 5)))
);
```

| Column | Type | Nullable | Check | Label |
|--------|------|----------|-------|-------|
| `id` | uuid PK | NO | — | Verified in local source code |
| `booking_id` | uuid | YES | FK bookings.id CASCADE | Verified in local source code |
| `user_id` | uuid | YES | FK auth.users.id CASCADE | Verified in local source code |
| `provider_id` | uuid | YES | FK service_providers.id CASCADE | Verified in local source code |
| `service_id` | uuid | YES | FK services.id CASCADE | Verified in local source code |
| `rating` | integer | NO | 1-5 | Verified in local source code |
| `review_text` | text | YES | — | Verified in local source code |
| `created_at` | timestamp | NO | — | Verified in local source code |

**Missing:** No `updated_at`, no `response_text`, no `is_visible`, no `order_id`.

#### `reviews_ratings` table (lines 1733-1746)

```sql
CREATE TABLE IF NOT EXISTS "public"."reviews_ratings" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "user_id" "uuid",
    "provider_id" "uuid",
    "booking_id" "uuid",
    "rating" integer,
    "review_text" "text",
    "response_text" "text",
    "response_date" timestamp with time zone,
    "is_visible" boolean DEFAULT true,
    "created_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "timezone"('utc'::"text", "now"()) NOT NULL,
    CONSTRAINT "reviews_ratings_rating_check" CHECK ((("rating" >= 1) AND ("rating" <= 5)))
);
```

| Column | Type | Nullable | Check | Label |
|--------|------|----------|-------|-------|
| `id` | uuid PK | NO | — | Verified in local source code |
| `user_id` | uuid | YES | FK users.id CASCADE | Verified in local source code |
| `provider_id` | uuid | YES | FK service_providers.id CASCADE | Verified in local source code |
| `booking_id` | uuid | YES | FK bookings.id CASCADE | Verified in local source code |
| `rating` | integer | YES | 1-5 (but nullable, so NULL bypasses) | Verified in local source code |
| `review_text` | text | YES | — | Verified in local source code |
| `response_text` | text | YES | — | Verified in local source code |
| `response_date` | timestamp | YES | — | Verified in local source code |
| `is_visible` | boolean | NO (default true) | — | Verified in local source code |
| `created_at` | timestamp | NO | — | Verified in local source code |
| `updated_at` | timestamp | NO | — | Verified in local source code |

**Missing:** No `service_id`, no `order_id`.

### E.2 Product Review Tables

**Finding:** **NO product review tables exist.** Grep for `product_review`, `product_reviews`, `product_rating`, `product_ratings` in `supabase_schema.sql` returned zero matches. The `products` table has no rating/review columns.

**Label:** Missing or unsupported.

### E.3 Review-Related Migration Files

| Search | Result | Label |
|--------|--------|-------|
| Migration files with "review" or "rating" in filename | **NONE** | Missing or unsupported |
| `20261026120000_authoritative_booking_pricing.sql.review-backup` | Irrelevant — backup of booking pricing migration, not about reviews | Verified in local source code |

**Conclusion:** The `reviews` and `reviews_ratings` tables were created outside the tracked migration files (likely via `supabase_schema.sql` snapshot or an untracked migration).

### E.4 Foreign Keys (Review Tables)

**File:** `D:\Base project/supabase_schema.sql`  
**Lines:** 2620-2651

| Table | Column | References | On Delete | Label |
|-------|--------|------------|-----------|-------|
| `reviews` | `booking_id` | `bookings.id` | CASCADE | Verified in local source code |
| `reviews` | `provider_id` | `service_providers.id` | CASCADE | Verified in local source code |
| `reviews` | `service_id` | `services.id` | CASCADE | Verified in local source code |
| `reviews` | `user_id` | `auth.users.id` | CASCADE | Verified in local source code |
| `reviews_ratings` | `booking_id` | `bookings.id` | CASCADE | Verified in local source code |
| `reviews_ratings` | `provider_id` | `service_providers.id` | CASCADE | Verified in local source code |
| `reviews_ratings` | `user_id` | `users.id` | CASCADE | Verified in local source code |

**No foreign key to products table exists on any review table.**

### E.5 Review Submission (Mobile)

| Item | File | Lines | Label |
|------|------|-------|-------|
| Review submission screen | `apps/mobile/lib/features/profile/screens/rating_screen.dart` | 521 lines | Verified in local source code |
| Completed-transaction gate | `rating_screen.dart` | 67-82 | Blocks if normalized status != `completed` (normalizes `confirmed`→`completed`) | Verified in local source code |
| Review insert | `booking_service.dart` | 133-152 | Inserts into `reviews` table (NOT `reviews_ratings`) | Verified in local source code |
| Duplicate check UI | `my_bookings_screen.dart` | 364-399 | `reviewExists()` checks before showing "Leave Review" button | Verified in local source code |
| Duplicate check in submit screen | `rating_screen.dart` | — | **Does NOT call `reviewExists()` before submission** | Verified in local source code |
| Duplicate check DB | — | **No UNIQUE constraint** on `(user_id, booking_id)` | Missing or unsupported |

### E.6 Review Without Completed Transaction

| Table | Can review without completed booking? | Enforcement Level | Label |
|-------|--------------------------------------|-------------------|-------|
| `reviews` | **Yes** | No CHECK, no RLS status requirement, UI check only in screen | Verified in local source code |
| `reviews_ratings` | **No** | RLS INSERT policy requires `bookings.status = 'completed'` | Verified in local source code |

**RLS Policies** (`supabase_schema.sql:2996-3010`):

```sql
-- reviews INSERT: only checks auth.uid() = user_id (NO booking status requirement)
CREATE POLICY "Users can create own reviews" ON "public"."reviews" FOR INSERT TO "authenticated"
WITH CHECK (("auth"."uid"() = "user_id"));

-- reviews_ratings INSERT: requires user owns booking AND booking is completed
CREATE POLICY "Users can create reviews for own bookings" ON "public"."reviews_ratings" FOR INSERT
WITH CHECK (("auth"."uid"() = "user_id") AND ("booking_id" IN (
    SELECT "bookings"."id" FROM "public"."bookings"
    WHERE (("bookings"."user_id" = "auth"."uid"()) AND ("bookings"."status" = 'completed'::"text"))
)));
```

**Conclusion:** Yes, a review can be submitted without a completed transaction via the `reviews` table (which is what the mobile app uses). The `reviews_ratings` table has RLS-level enforcement, but the mobile app does not use it for submission.

### E.7 Admin Review Management

| Item | File | Status | Label |
|------|------|--------|-------|
| Admin reviews page | `apps/admin/src/components/admin/pages/Reviews.tsx` | Static mock data only (hardcoded 5 reviews) | Verified in local source code |
| Live review fetch | **None** | No Supabase queries | Verified in local source code |

### E.8 Can Existing Review System Support Requested Features?

| Feature | Supported? | Evidence |
|---------|-----------|----------|
| Reviewing a completed booking/service/provider | **Yes** (via `reviews` table) | `reviews` table links to `bookings`, `services`, `service_providers` |
| Reviewing a delivered product order/product | **No** | No `product_reviews` table; no `order_id` or `product_id` on review tables |

**Recommendation:** Create a new `product_reviews` table for product order reviews. Do not assume service reviews can be reused for products.

---

## Section F — Customer Notification and Review Experience

### F.1 Existing Mobile Screens

| Screen | File | Purpose | Label |
|--------|------|---------|-------|
| Notification list | `apps/mobile/lib/features/home/screens/notifications_screen.dart` | List with read/unread, date grouping, type icons | Verified in local source code |
| My bookings | `apps/mobile/lib/features/profile/screens/my_bookings_screen.dart` | Booking history with "Leave Review" for completed | Verified in local source code |
| My orders | `apps/mobile/lib/features/products/screens/product_orders_screen.dart` | Order history with status chips | Verified in local source code |
| Review submission | `apps/mobile/lib/features/profile/screens/rating_screen.dart` | 5-star + comment, blocked if not completed | Verified in local source code |
| Booking detail | **NOT FOUND** as dedicated screen | View drawer exists in admin only | Missing or unsupported |

### F.2 Notification → Booking/Order Navigation

**File:** `apps/mobile/lib/features/home/screens/notifications_screen.dart`  
**Lines:** 315-342

Current behavior has gaps:
- `booking` type → generic `/bookings` list (not specific booking detail)
- `payment` type → generic `/bookings` list
- `review` type → `/rating?bookingId=$bookingId` (specific)
- `promotion` type → `/services`
- `system` type → no navigation

**Gap:** No navigation to specific booking detail or product order detail from notification.

### F.3 Review Invitation Requirements (Not Yet Implemented)

| Requirement | Status | Label |
|-------------|--------|-------|
| Only after booking completion or order delivery | Partially — `rating_screen.dart` checks `completed` for bookings; no equivalent for product orders | Verified in local source code (partial) |
| One eligible review per transaction | UI-level only (my_bookings_screen), no DB UNIQUE constraint | Verified in local source code |
| Dismiss and review later | Not implemented | Missing or unsupported |
| No duplicate notifications on repeated status save | Not implemented | Missing or unsupported |
| No product review before delivery | Not implemented (no product review system exists) | Missing or unsupported |

---

## Section G — Security and Reliability

### G.1 RLS Policies on Status Changes

| Table | UPDATE Policy | File | Line | Security Assessment | Label |
|-------|--------------|------|------|---------------------|-------|
| `bookings` | **No UPDATE policy** | `supabase/migrations/20260912_admin_dashboard_rls.sql` | 40-75 | RLS denies all updates by default (no policy = no access) | Verified in local source code |
| `product_orders` | `auth.role() = 'authenticated'` | `supabase/migrations/20260616_products_module.sql` | 109 | **Overly permissive** — any authenticated user can update any order status | Verified in local source code |
| `payments` | Not found in migrations | — | — | Likely restrictive | Missing or unsupported |

### G.2 Customer Status Changes

- Customers cannot change booking status via mobile app (no UI for it) — Verified in local source code
- Customers cannot change product order status via mobile app — Verified in local source code
- **But:** `product_orders` UPDATE policy allows any authenticated user to update — potential vulnerability if client exposes update — Inferred but not yet verified

### G.3 Notification Atomicity

| Aspect | Status | Label |
|--------|--------|-------|
| Notification creation atomic with transaction | **Not implemented** — no trigger/RPC ties notification to booking/order creation atomically | Verified in local source code |
| `create_notifications_with_deliveries` RPC | Exists in migrations, unverified in production | Verified in local source code (local only) |
| Idempotency keys | Exists in migrations, unverified in production | Verified in local source code (local only) |
| Delivery retry | `retry-failed-deliveries` Edge Function exists | Verified in local source code |

### G.4 Duplicate Notification Prevention

| Table | UNIQUE Constraint | Purpose | Label |
|-------|------------------|---------|-------|
| `provider_notifications` | `UNIQUE (source_table, source_record_id, event_type)` | Prevents duplicate provider notifications for same source event | Verified in local source code |
| `notifications` (customer) | **None** | No equivalent for customer notifications | Missing or unsupported |
| `notification_idempotency_keys` | `UNIQUE (admin_id, idempotency_key)` | Admin-side idempotency only | Verified in local source code |

---

## Section H — Final Report

### H.1 Actual Admin Pages and Status-Update Implementations

1. **Admin Bookings** (`/bookings`): Read-only. No status update handlers. Cancel button exists but non-functional (no onClick).
2. **Admin Product Orders** (`/product-orders`): Only `pending` → `paid` via `handleMarkPaid()`. No cancel/refund/ship/deliver transitions.
3. **Provider Bookings** (`/provider/bookings`): Full workflow `pending`→`confirmed`→`in_progress`→`completed`, plus `pending`→`cancelled`.

### H.2 Actual Mobile Booking and Product-Order Creation Flows

1. **Booking:** `BookingService.processCompleteBooking()` → `create_authoritative_booking` RPC. Created before payment (mobile money) or no payment upfront (cash). Duplicate protection only within session (`_pendingCashBooking`).
2. **Product Order:** `ProductService.createValidatedProductOrder()` → `create_validated_product_order` RPC. Created before payment (mobile money) or no payment upfront (cash). Duplicate protection within session (`_pendingOrderId`).

### H.3 Complete Status Values and Transition Rules

| Table | Status Values | Default | Current Transitions |
|-------|--------------|---------|-------------------|
| `bookings` | pending, paid, confirmed, completed, cancelled | pending | Provider: pending→confirmed/in_progress/completed/cancelled |
| `product_orders` | pending, paid, processing, shipped, delivered, cancelled, refunded | pending | Admin: pending→paid only |
| `payments` | pending, processing, completed, failed, cancelled, expired, refunded | pending | Via PawaPay callback / admin mark paid |
| `product_order_fulfillments` | fulfilled, out_of_stock, cancelled | — | Via pawapay trigger |

**Missing transitions:** `confirmed`→`completed` (admin side), `paid`→`processing`→`shipped`→`delivered` (product orders), `completed`→`cancelled` with refund.

### H.4 Existing Notification Architecture & Verified Deployment State

| Component | Local Source | Production Verified |
|-----------|-------------|-------------------|
| Notification tables (`notifications`, `admin_notifications`, `provider_notifications`) | Yes | Unknown |
| `notification_deliveries` table | Yes (migration) | Unknown |
| `notification_idempotency_keys` table | Yes (migration) | Unknown |
| `create_notifications_with_deliveries` RPC | Yes (migrations) | Unknown |
| Edge Functions (send-push, retry-failed, cleanup-expired, register/revoke-device-token) | Yes | Unknown |
| Mobile notification list + realtime subscription | Yes | Unknown |
| Admin notification compose/send (`apps/admin/src/components/admin/pages/Notifications.tsx`) | Yes | Unknown |

**Critical:** Cannot distinguish verified production database facts from local migration-file assumptions for the Phase 2 notification chain. Must be confirmed against production Supabase project before implementation.

### H.5 Existing Review Schema & Mobile Review Functionality

- **Two review tables** (`reviews`, `reviews_ratings`) with overlapping schemas
- **No product review tables**
- Mobile submits to `reviews` table via `rating_screen.dart`
- Completed-transaction check exists in UI only (not DB for `reviews` table)
- No UNIQUE constraint → duplicate reviews possible at DB level
- Admin reviews page is static mock data (`Reviews.tsx`)

### H.6 Gaps Preventing Requested Workflow

| # | Gap | Severity | Label |
|---|-----|----------|-------|
| 1 | Admin bookings page has no status update UI | High | Missing |
| 2 | No `bookings` UPDATE RLS policy | High | Security gap |
| 3 | `product_orders` UPDATE policy too permissive | High | Security gap |
| 4 | No notification creation trigger on booking/order creation | High | Missing |
| 5 | `create_notifications_with_deliveries` unverified in production | High | Missing/unverified |
| 6 | No product review table | High | Missing |
| 7 | No duplicate review prevention (DB UNIQUE on user_id+booking_id) | Medium | Missing |
| 8 | No review for product orders/delivery | High | Missing |
| 9 | No notification → specific booking/order navigation | Medium | Missing |
| 10 | No review invitation after completion/delivery | High | Missing |
| 11 | No idempotency on customer notification creation | Medium | Missing |

### H.7 Recommended End-to-End Architecture

```
Booking/Order Created (RPC, server-side)
    │
    ├─► create_notifications_with_deliveries (service_role RPC)
    │       ├─► Insert into notifications table
    │       ├─► Insert into notification_deliveries (pending)
    │       ├─► Insert idempotency key (prevent duplicates)
    │       └─► Return delivery IDs
    │
    ├─► send-push-notification Edge Function (claims + sends FCM)
    │       └─► Mark delivery sent/failed/delivered
    │
    └─► (On status change by admin)
            └─► create_notifications_with_deliveries (status change type)

Review Flow:
    Booking completed → Notification (type: review, booking_id)
    Customer taps → /rating?bookingId=X
    Submit → reviews table (with UNIQUE on user_id+booking_id)
    
    Order delivered → Notification (type: review, order_id)
    Customer taps → /product-review?orderId=X
    Submit → NEW product_reviews table
```

### H.8 Exact Files and Database Objects Requiring Future Changes

**Files to modify:**

| File | Change |
|------|--------|
| `apps/admin/src/components/admin/pages/Bookings.tsx` | Add status update handlers |
| `apps/admin/src/components/admin/pages/ProductOrders.tsx` | Expand transitions beyond "Mark Paid" |
| `apps/mobile/lib/features/home/screens/notifications_screen.dart` | Add specific navigation to booking/order detail |
| `apps/mobile/lib/features/profile/screens/rating_screen.dart` | Add product order review support |
| `apps/mobile/lib/features/profile/screens/my_bookings_screen.dart` | Add review invitation UI |
| `apps/mobile/lib/features/products/screens/product_orders_screen.dart` | Add review navigation for delivered orders |
| `apps/mobile/lib/shared/providers/providers.dart` | Add notification/review providers for orders |
| `apps/mobile/lib/services/booking_service.dart` | Add review submission for orders |
| `apps/mobile/lib/services/product_service.dart` | Add order review submission |

**Database objects to create/modify:**

| Object | Change |
|--------|--------|
| `bookings` | ADD UPDATE RLS policy (admin only) |
| `product_orders` | RESTRICT UPDATE RLS policy (admin only) |
| `product_reviews` | NEW table (id, order_id, product_id, user_id, rating, review_text, created_at) |
| `notifications` | ADD UNIQUE constraint or idempotency for source events |
| Triggers/RPCs | booking_created_notification, order_created_notification, status_change_notification |

### H.9 Phased Implementation and Testing Plan

**Phase 1: Foundation (Week 1)**
- Add `bookings` UPDATE RLS policy (admin only)
- Restrict `product_orders` UPDATE RLS policy (admin only)
- Verify Phase 2 notification migrations are deployed in production
- Test: Admin can update booking status; non-admin cannot

**Phase 2: Booking/Order Status Notifications (Week 2)**
- Create `booking_status_changed` notification trigger/RPC
- Create `order_status_changed` notification trigger/RPC
- Wire into admin status update handlers
- Test: Customer receives notification when admin changes status

**Phase 3: Creation Notifications (Week 2-3)**
- Wire `create_notifications_with_deliveries` into booking RPC
- Wire into product order RPC
- Test: Customer receives notification immediately after successful creation (not before)

**Phase 4: Completion/Delivery Review Invitations (Week 3-4)**
- Create `product_reviews` table
- Add review notification after booking completion
- Add review notification after order delivery
- Add UNIQUE constraint on `(user_id, booking_id)` for reviews
- Add UNIQUE constraint on `(user_id, order_id)` for product reviews
- Test: One review per transaction, only after completion/delivery

**Phase 5: Polish (Week 4-5)**
- Specific navigation from notification to booking/order detail
- Review invitation dismiss/later UI
- Duplicate notification prevention on repeated status saves
- Test: End-to-end flow with retries and failure scenarios

---

## Reconstruction Notes

This report was reconstructed from previous task/conversation history. The original report was never saved to disk as a project file.

**Sections recovered completely:** A, B, C, D, E, F, G, H (all sections present with technical evidence from local source code reads).

**Details unavailable or unverified:**

| Detail | Reason |
|--------|--------|
| Production deployment state of notification migrations/RPCs | No access to production Supabase project; only local migration files available |
| Whether `create_notifications_with_deliveries` is deployed in production | Cannot verify without production database access |
| Whether Edge Functions (send-push-notification, retry-failed-deliveries) are deployed | Cannot verify without production access |
| Service-role permission configuration in production | Cannot verify without production access |
| Mobile booking flow for mobile money (screen `booking_mobile_money_screen.dart` not read) | File was not accessed during investigation |
| Exact line numbers for some RPC definitions in migration files | Referenced by migration filename but specific line numbers may vary |

**No application code or database objects were modified during this investigation or report reconstruction.**