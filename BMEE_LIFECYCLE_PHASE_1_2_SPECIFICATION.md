# BMee — Lifecycle Specification (Phase 1.2 Revised Scope)

**Project:** D:\Base project  
**Branch:** main (HEAD: ac581f089e6c4caea10a4079a794f5c9be62e488)  
**Status:** READ-ONLY design specification — no code, migration, database, or production data modified  
**Purpose:** Revised specification focused exclusively on booking status management, product-order status management, customer notifications, review invitations/reviews, and status-change audit history.

---

## 1. Scope

### In scope

| Area | Description |
|------|-------------|
| Admin booking status management | `pending → confirmed`, `paid → confirmed`, `confirmed → in_progress`, `in_progress → completed`; cancellation from `pending`, `paid`, or `confirmed`; provider confirms cash bookings while payment pending |
| Admin product-order status management | `paid → processing`, `processing → shipped`, `shipped → delivered`; cancellation before shipment where permitted |
| Existing provider booking status management | Provider's own bookings only; correct provider authorization; `pending → confirmed`, `confirmed → in_progress`, `in_progress → completed` |
| Customer in-app and push notifications | Creation and relevant status-change notifications via existing BMee architecture |
| Review invitations and review submission eligibility | After booking `completed` / order `delivered`; dismiss and review later; duplicate prevention at DB level |
| Transactional status-change history | Previous status, new status, actor, timestamp, reason; transactionally consistent |

### Explicitly out of scope (do NOT touch)

| Area | Reason |
|------|--------|
| PawaPay initiation, callbacks, reconciliation, payment APIs | Existing payment functionality must not be modified |
| Existing payment triggers, payment records, payment-processing behavior | `sync_payment_to_order` and related payment DB architecture must not change |
| Existing cash-payment processing and settlement | Manual settlement only |
| Automatic refunds, refund APIs, refund workflows, refund notifications | Refunds are admin/manual settlement; app must not auto-issue refunds |
| Stock deduction, stock restoration, inventory, returns, fulfillment redesign | Existing fulfillment/inventory must not be modified |

**Refund policy:** If an order or booking is cancelled after payment, the admin contacts the customer and agrees on settlement manually outside the application workflow. The application must not automatically issue refunds.

**Do not expand the scope.**

---

## 2. Current verified behavior (baseline)

### 2.1 Booking status

| Aspect | Current state | Source |
|--------|--------------|--------|
| `bookings.status` CHECK (latest migration 20260719b) | `pending, paid, confirmed, completed, cancelled` | `supabase/migrations/20260719b_payments_lifecycle.sql:134` |
| Default status | `'pending'` | `supabase_schema.sql:84` |
| Booking creation | `create_authoritative_booking` RPC → status `'pending'` | `20261026120000_authoritative_booking_pricing.sql:223` |
| Payment trigger (current: 20260814) | Completed non-cash deposit → bookings `'paid'` (guard: `status='pending' AND payment_method <> 'cash'`) | `20260814_exclude_cash_from_paid_sync.sql:27-32` |
| Cash payments | `payments.status='pending'`; booking stays `'pending'` until provider acts | `booking_payment_screen.dart:753` |
| `in_progress` | Used by `ProviderBookings.tsx` UI but **missing** from DB CHECK constraint | `ProviderBookings.tsx:36` vs `20260719b:134` — CONFLICT |
| Provider transitions (ProviderBookings.tsx) | `pending`→`confirmed`, `pending`→`cancelled`, `confirmed`→`in_progress`, `in_progress`→`completed` | `ProviderBookings.tsx:211-248` |
| `bookings` UPDATE RLS policy | **None exists** — RLS denies all updates by default | `20260912_admin_dashboard_rls.sql:40-75` |
| Status history table | **None exists** | Phase 1 Section B.5 |

### 2.2 Product-order status

| Aspect | Current state | Source |
|--------|--------------|--------|
| `product_orders.status` CHECK (20260723) | `pending, paid, processing, shipped, delivered, cancelled, refunded` | `20260723_expand_product_orders_lifecycle.sql:18-26` |
| Default status | `'pending'` | `supabase_schema.sql:140` |
| Order creation | `create_validated_product_order` RPC → status `'pending'` | `product_checkout_screen.dart:880-902` |
| Payment trigger | Completed deposit → product_orders `'paid'` (guard: `status='pending'`) | `20260814:22-26` |
| Admin transitions | `pending`→`paid` only (`handleMarkPaid`) | `ProductOrders.tsx:198-209` |
| `processing`, `shipped`, `delivered` | In CHECK constraint but **no transition implemented** | CONFLICT |
| RLS UPDATE policy | `auth.role() = 'authenticated'` — any authenticated user can update any order | `20260616_products_module.sql:109` — CONFLICT (overly permissive) |
| `product_order_fulfillments` | `status: fulfilled/out_of_stock/cancelled`; `refund_status: not_required/pending/initiated/completed/failed` | `20261027120000_pawapay_product_order_fulfillment.sql:6-13` |

### 2.3 Admin authentication and authorization

| Mechanism | Description | Source |
|-----------|-------------|--------|
| `AdminRouteGuard` | Route-level guard; redirects non-users to `/`; blocks non-admin | `apps/admin/src/routes/bookings.tsx:8`, `product-orders.tsx:8` |
| `verifyAdmin` | Queries `users.role = 'admin'`; caches result; periodic revalidation | `apps/admin/src/providers/auth.tsx:180-319` |
| `isAdmin` | `user?.role === 'admin'` | `apps/admin/src/providers/auth.tsx:498` |
| Both admin pages | Wrapped in `AdminRouteGuard` + `AdminShell` | `bookings.tsx:6-13`, `product-orders.tsx:6-13` |

### 2.4 Notification architecture (existing)

| Component | Status | Source |
|-----------|--------|--------|
| `notifications` table | Exists | `supabase_schema.sql:1484` |
| `notification_deliveries` table | Exists in migrations | `20261118140000` |
| `notification_idempotency_keys` table | Exists in migrations | `20261118150000` |
| `create_notifications_with_deliveries` RPC | Exists, service_role only | `20261118180000` |
| `send-push-notification` Edge Function | Exists | `supabase/functions/send-push-notification/index.ts` |
| `retry-failed-deliveries` Edge Function | Exists | `supabase/functions/retry-failed-deliveries/index.ts` |
| Mobile notification list + realtime | Exists | `notifications_screen.dart`, `notification_realtime_service.dart` |
| Production deployment of notification chain | **UNVERIFIED** | Phase 1 Section D.4 |

### 2.5 Review architecture (existing)

| Aspect | Current state | Source |
|--------|--------------|--------|
| Review table used by mobile app | `reviews` (NOT `reviews_ratings`) | `booking_service.dart:151` |
| `reviews` RLS INSERT | Only `auth.uid() = user_id` (no status requirement) | `supabase_schema.sql:2996-3010` |
| Mobile review gate | `rating_screen.dart` blocks if status != `completed` (UI only) | `rating_screen.dart:67-82` |
| Duplicate check UI | `reviewExists()` in `my_bookings_screen.dart` | `my_bookings_screen.dart:367` |
| Duplicate check in submit | **None** — `rating_screen.dart` does not call `reviewExists()` | `rating_screen.dart:475` |
| DB UNIQUE on `(user_id, booking_id)` | **None** | Phase 1.1 Section 5 |
| Product review tables | **None exist** | Phase 1 Section E.2 |

---

## 3. Canonical status transitions

### 3.1 Booking lifecycle

```
pending ──(provider confirms, cash or paid)──► confirmed ──(provider starts)──► in_progress ──(provider completes)──► completed
   │                           ▲                                    │                    │
   │                           │                                    │                    │
   │                           │                                    │                    └──(no cancellation from completed)── terminal
   │                           │                                    │
   │                           │                                    └──(no cancellation from in_progress)── terminal
   │                           │
   │                           └──(paid → confirmed by provider)──► confirmed
   │
   └──(provider confirms cash booking while payment pending)──► confirmed
   │
   ├──(customer/admin/provider cancels from pending)──► cancelled
   ├──(admin cancels from paid)──► cancelled (+ manual settlement)
   ├──(admin/provider cancels from confirmed)──► cancelled (+ manual settlement)
   └──(no cancellation from in_progress or completed)── terminal
```

**Key business rules:**

- Existing payment logic remains responsible for changing a booking to `paid`. Do not change the payment trigger.
- A provider may confirm a cash booking while payment is still pending (`pending → confirmed`). Do not require a cash booking to become `paid` before provider confirmation.
- Cancellation is permitted from `pending`, `paid`, or `confirmed` only. No cancellation from `in_progress` or `completed`.
- Do not implement a new payment transition handler. Payment status changes remain handled by existing payment infrastructure.
- Add `in_progress` to the booking status CHECK constraint in a future migration; document this requirement here only.

### 3.2 Booking transition matrix

| Current status | Permitted next status | Who may perform | Required conditions | Notification? | Status-history? |
|----------------|----------------------|-----------------|---------------------|---------------|-----------------|
| `pending` | `confirmed` | Provider (own booking) | Cash booking or paid booking; status = `pending` | Yes | Yes |
| `pending` | `cancelled` | Customer, Admin, Provider | Status = `pending` | Yes | Yes |
| `paid` | `confirmed` | Provider (own booking) | Status = `paid` | Yes | Yes |
| `paid` | `cancelled` | Admin | Status = `paid`; manual settlement if applicable | Yes | Yes |
| `confirmed` | `in_progress` | Provider (own booking) | Status = `confirmed` | Yes | Yes |
| `confirmed` | `cancelled` | Admin, Provider | Status = `confirmed`; manual settlement if applicable | Yes | Yes |
| `in_progress` | `completed` | Provider (own booking) | Status = `in_progress` | Yes | Yes |
| `completed` | — | — | Terminal; no cancellation | — | — |
| `cancelled` | — | — | Terminal | — | — |

**Prohibited booking transitions:**
- Cancellation from `in_progress` or `completed` (terminal states)
- `completed` → any other status (terminal)
- `cancelled` → any other status (terminal)
- Customer → `confirmed`, `in_progress`, `completed` (customers cannot change booking status)
- `pending` → `paid` via admin handler (payment remains owned by existing payment infrastructure)
- Auto-trigger → anything except `paid` (existing payment trigger owns `pending → paid`)

### 3.3 Product-order lifecycle

```
pending ──(existing payment behavior preserves pending → paid)──► paid ──(admin starts)──► processing ──(admin ships)──► shipped ──(delivery confirmed)──► delivered
   │                                   │                             │                    │                  │
   │                                   │                             │                    │                  └──(terminal; no delivered → cancelled or delivered → refunded in this project)
   │                                   │                             │                    │
   │                                   │                             │                    └──(no cancellation after shipment in this project)
   │                                   │                             │
   │                                   │                             └──(admin cancels before ship)──► cancelled (+ manual settlement outside app)
   │                                   │
   │                                   └──(admin cancels after pay, before processing)──► cancelled (+ manual settlement outside app)
   │
   └──(customer cancels before shipment)──► cancelled (+ manual settlement outside app if paid)
```

**Key business rules:**

- Do not implement `pending → paid` as a new handler. Preserve existing payment behavior and existing mark-paid functionality.
- Status-management actions cover: `paid → processing`, `processing → shipped`, `shipped → delivered`, and cancellation before shipment where permitted.
- Do not implement `delivered → cancelled` or `delivered → refunded`.
- No refund status actions or refund notifications.
- No stock, inventory, return, restocking, or fulfillment side effects.
- `delivered`, `cancelled`, and existing `refunded` records are outside the normal forward status-management workflow. Do not remove existing database status values or rewrite existing payment/fulfillment logic.
- For cancellation, the admin handles any customer settlement manually outside the application workflow.

### 3.4 Product-order transition matrix

| Current status | Permitted next status | Who may perform | Required conditions | Notification? | Status-history? |
|----------------|----------------------|-----------------|---------------------|---------------|-----------------|
| `paid` | `processing` | Admin | Status = `paid` | Yes | Yes |
| `processing` | `shipped` | Admin | Status = `processing` | Yes | Yes |
| `shipped` | `delivered` | Admin / Delivery confirmation | Status = `shipped`; delivery confirmed | Yes | Yes |
| `pending` | `cancelled` | Customer, Admin | Status = `pending`; no payment | Yes | Yes |
| `paid` | `cancelled` | Admin | Status = `paid`; before processing; manual settlement outside app | Yes | Yes |
| `processing` | `cancelled` | Admin | Status = `processing`; before shipped; manual settlement outside app | Yes | Yes |
| `delivered` | — | — | Terminal in this project; no delivered → cancelled or delivered → refunded | — | — |
| `cancelled` | — | — | Terminal | — | — |
| `refunded` | — | — | Terminal; outside normal workflow | — | — |

**Prohibited product-order transitions:**
- `delivered` → `cancelled` or `refunded` (not in this project)
- `delivered` → `processing`/`shipped` (cannot go backward)
- `cancelled` → any other status (terminal)
- `refunded` → any other status (terminal)
- Customer → any product-order status change
- `pending` → `paid` via new handler (preserve existing payment behavior)
- Any stock, inventory, return, restocking, or fulfillment side effects

---

## 4. UI ownership and permissions

### 4.1 Actual pages and their responsibilities

| Page | Path | Responsibility |
|------|------|---------------|
| Admin booking status controls | `apps/admin/src/components/admin/pages/Bookings.tsx` | Admin manages booking statuses (`pending → confirmed`, `paid → confirmed`, `confirmed → in_progress`, `in_progress → completed`, cancellation from `pending`/`paid`/`confirmed`) |
| Admin product-order status controls | `apps/admin/src/components/admin/pages/ProductOrders.tsx` | Admin manages product-order statuses (`paid → processing`, `processing → shipped`, `shipped → delivered`, cancellation before shipment) |
| Provider's own booking transitions | `apps/admin/src/components/admin/pages/ProviderBookings.tsx` | Provider transitions only their own bookings (`pending → confirmed`, `confirmed → in_progress`, `in_progress → completed`) |

**Important:** Provider transitions are implemented in `ProviderBookings.tsx`, not in the admin `Bookings.tsx` page. The admin page handles admin-only status changes.

### 4.2 Actor permissions

| Actor | May change booking status? | May change product-order status? | Restrictions |
|-------|---------------------------|----------------------------------|--------------|
| Admin | Yes | Yes | All permitted transitions; manual settlement outside app for paid cancellations |
| Provider | Yes (own bookings only) | No | Only own bookings; `pending → confirmed`, `confirmed → in_progress`, `in_progress → completed`; no cancellation from `in_progress` or `completed` |
| Customer | No | No | Cannot change any status |

### 4.3 Database authorization requirement

`AdminRouteGuard` and `verifyAdmin` protect the frontend but are **not sufficient database authorization**. The eventual implementation must enforce authorization at the database level:

- Admin status changes must verify the actual admin role (`users.role = 'admin'`).
- Provider status changes must verify that the booking belongs to that provider (`bookings.provider_id` matches the provider's `service_providers.id`).
- Customers must not be able to update booking or product-order statuses.
- Do not rely on hiding buttons or frontend checks as security.

**Do not write or apply RLS policies in this task.** Document the requirement only.

---

## 5. Customer notifications

### 5.1 Notification events

| Event | Trigger point | Recipient | Customer-facing message | Type | Navigation | Verified / Proposed |
|-------|--------------|-----------|------------------------|------|------------|---------------------|
| Booking created | After successful booking creation | Customer | "Your booking has been created. We're processing your request." | `booking_created` | `/bookings/{bookingId}`* | PROPOSED |
| Product order created | After successful product-order creation | Customer | "Your order has been created. Awaiting payment confirmation." | `order_created` | `/product-orders/{orderId}`* | PROPOSED |
| Booking confirmed | After successful `pending → confirmed` or `paid → confirmed` | Customer | "Your booking has been confirmed by the provider." | `booking_confirmed` | `/bookings/{bookingId}`* | PROPOSED |
| Booking started | After successful `confirmed → in_progress` | Customer | "Your service has started. The provider is on the way." | `booking_started` | `/bookings/{bookingId}`* | PROPOSED |
| Booking completed | After successful `in_progress → completed` | Customer | "Your service is complete. Thank you for booking with us!" | `booking_completed` | `/bookings/{bookingId}`* | PROPOSED |
| Booking cancelled | After successful cancellation | Customer | "Your booking has been cancelled." | `booking_cancelled` | `/bookings/{bookingId}`* | PROPOSED |
| Order processing | After successful `paid → processing` | Customer | "Your order is being prepared." | `order_processing` | `/product-orders/{orderId}`* | PROPOSED |
| Order shipped | After successful `processing → shipped` | Customer | "Your order is on its way." | `order_shipped` | `/product-orders/{orderId}`* | PROPOSED |
| Order delivered | After successful `shipped → delivered` | Customer | "Your order has been delivered." | `order_delivered` | `/product-orders/{orderId}`* | PROPOSED |
| Order cancelled | After successful cancellation | Customer | "Your order has been cancelled." | `order_cancelled` | `/product-orders/{orderId}`* | PROPOSED |
| Review invitation | After booking `completed` or order `delivered` | Customer | "How was your experience? Leave a review." | `review_invitation` | `/rating?bookingId={id}`* or `/product-review?orderId={id}`* | PROPOSED |

\* **Route verification required:** These deep-link routes are proposed and must be verified against the codebase before implementation. If a specific detail screen does not exist, document it as a required UI task rather than inventing a route.

**Excluded from this project:** Payment-status notifications and refund-status notifications.

### 5.2 Notification transaction design

- A successful booking/order creation or status change must record its notification event reliably.
- The notification event and status-history record must be created **in the same database transaction** as the corresponding lifecycle change.
- Push delivery happens **asynchronously after commit** through the existing delivery worker (`send-push-notification` / `retry-failed-deliveries` Edge Functions).
- Use idempotency so retries or repeated requests do not create duplicate notifications.
- Do not create a separate notification system.

**Important correction on wording:** The event is recorded **inside the transaction** (not "after commit"). External push delivery happens after commit. Do not phrase this as "insert after commit."

### 5.3 `create_notifications_with_deliveries` RPC permissions

The existing `create_notifications_with_deliveries` RPC is described as service-role only. Do not assume that an authenticated admin/provider can call it directly. The implementation phase must inspect its actual permissions and determine a secure way for authorized database functions to create the notification event and delivery records without weakening service-role restrictions.

### 5.4 Idempotency keys

Use stable, entity-specific idempotency keys so a booking event cannot collide with an order event. Key format: `(entity_type, entity_id, event_type)` where `entity_type` is `booking` or `product_order`.

---

## 6. Review invitations and review management

### 6.1 Review eligibility

| Entity | Reviewable when | Who may review | Per transaction | Table |
|--------|----------------|----------------|-----------------|-------|
| Booking | Status = `completed` | Booking's `user_id` (customer owner) | One per `(user_id, booking_id)` | `reviews` |
| Product order | Status = `delivered`; order belongs to customer; product belongs to that order | Order's `user_id` (customer owner) | One per `(user_id, order_id, product_id)` | `product_reviews` (new) |

### 6.2 Review rules

- Invite after booking becomes `completed` (notification type `review_invitation`).
- Invite after order becomes `delivered` (notification type `review_invitation`).
- Review invitations must be dismissible without losing the ability to review later from the customer's booking/order history.
- **Service reviews:** Keep `reviews` as the canonical service-review table (verified usage by mobile app).
- **Product reviews:** Create `product_reviews` table (none exists today).
- Duplicate prevention at DB level: `UNIQUE (user_id, booking_id)` on `reviews`; `UNIQUE (user_id, order_id, product_id)` on `product_reviews`.
- Before adding the `UNIQUE (user_id, booking_id)` constraint, inspect existing records for duplicates and document how they would be handled. Do not delete or modify records in this task.
- App-level check via `reviewExists()` before showing "Leave Review" and before submission.
- `rating_screen.dart` currently submits to `reviews` without calling `reviewExists()` — must be fixed.
- Product reviews are **not** limited to one review per order regardless of product; they are one review per product per order.

### 6.3 Review table schemas

**`reviews` (existing, keep canonical):**
| Column | Type | Status |
|--------|------|--------|
| `id` | uuid PK | Exists |
| `booking_id` | uuid FK → bookings.id | Exists |
| `user_id` | uuid FK → auth.users.id | Exists |
| `provider_id` | uuid FK → service_providers.id | Exists |
| `service_id` | uuid FK → services.id | Exists |
| `rating` | integer 1-5 | Exists |
| `review_text` | text | Exists |
| `created_at` | timestamptz | Exists |
| `updated_at` | timestamptz | **MISSING — add** |
| `UNIQUE (user_id, booking_id)` | constraint | **MISSING — add** |

**`product_reviews` (new):**
| Column | Type | Status |
|--------|------|--------|
| `id` | uuid PK | NEW |
| `order_id` | uuid FK → product_orders.id | NEW |
| `product_id` | uuid FK → products.id | NEW |
| `user_id` | uuid FK → auth.users.id | NEW |
| `rating` | integer 1-5 | NEW |
| `review_text` | text | NEW |
| `created_at` | timestamptz | NEW |
| `updated_at` | timestamptz | NEW |
| `UNIQUE (user_id, order_id, product_id)` | constraint | NEW |

---

## 7. Status-change audit history

### 7.1 Requirement

Create status-history records for every booking and product-order status change. Each record must capture:

| Field | Description |
|-------|-------------|
| Previous status | Status before the change |
| New status | Status after the change |
| Actor ID | UUID of the user who performed the change; nullable for automated transitions |
| Actor type | Text/constrained value: `admin`, `provider`, or `system` |
| Timestamp | When the change occurred |
| Reason | Optional reason (e.g., "payment completed", "provider started service") |

**Important:** Do not use the literal string `system` in a UUID column. Use a nullable `changed_by` UUID column for automated transitions, paired with an `actor_type` column.

### 7.2 Transactional consistency

Status changes and history records must be transactionally consistent — either both succeed or neither. Recommended implementation via database triggers or RPCs that update the status and insert the history row in a single transaction.

### 7.3 Proposed schema

**`booking_status_history` (new):**
| Column | Type |
|--------|------|
| `id` | uuid PK |
| `booking_id` | uuid FK → bookings.id |
| `from_status` | text |
| `to_status` | text |
| `changed_by` | uuid (nullable — for automated/system transitions) |
| `actor_type` | text (constrained: `admin`, `provider`, `system`) |
| `changed_at` | timestamptz |
| `reason` | text |

**`product_order_status_history` (new):**
| Column | Type |
|--------|------|
| `id` | uuid PK |
| `order_id` | uuid FK → product_orders.id |
| `from_status` | text |
| `to_status` | text |
| `changed_by` | uuid (nullable — for automated/system transitions) |
| `actor_type` | text (constrained: `admin`, `provider`, `system`) |
| `changed_at` | timestamptz |
| `reason` | text |

---

## 8. Notification reliability

| Requirement | Implementation |
|-------------|---------------|
| Record lifecycle notification events reliably | Notification event and status-history created in same DB transaction as lifecycle change |
| Prevent duplicate events on repeated status submission | Idempotency key on `(entity_type, entity_id, event_type)`; check before inserting |
| Use existing delivery worker | `send-push-notification` and `retry-failed-deliveries` Edge Functions (async after commit) |
| No separate notification system | All notifications go through existing `notifications` / `notification_deliveries` tables |

---

## 9. Conflicts with current code or database constraints

| # | Conflict | Severity | Current state | Required change |
|---|----------|----------|---------------|-----------------|
| 1 | `in_progress` not in bookings CHECK constraint | High | `ProviderBookings.tsx` uses `in_progress`; DB rejects it | Add `'in_progress'` to `bookings_status_check` (document only in this task) |
| 2 | No `bookings` UPDATE RLS policy | High | No UPDATE policy exists (RLS denies all) | Add admin-only UPDATE policy (document only) |
| 3 | `product_orders` UPDATE policy too permissive | High | `auth.role() = 'authenticated'` allows any user to update any order | Restrict to admin only (document only) |
| 4 | No notification trigger on booking/order creation | High | No trigger/RPC ties notification to creation | Wire `create_notifications_with_deliveries` into creation RPCs |
| 5 | No product review table | High | No `product_reviews` table | Create `product_reviews` table |
| 6 | No DB UNIQUE constraint on `(user_id, booking_id)` for reviews | Medium | Duplicate reviews possible at DB level | Add UNIQUE constraint (inspect existing duplicates first) |
| 7 | Reviews allowed at `paid` status (UI) | Medium | `my_bookings_screen` shows "Leave Review" at `paid` | Gate review on `completed` only |
| 8 | No `processing`/`shipped`/`delivered` transitions implemented | Medium | In CHECK constraint but no code path | Implement admin handlers |
| 9 | No status history table | Medium | No audit trail for status changes | Create `booking_status_history` / `product_order_status_history` |
| 10 | No notification → specific booking/order navigation | Medium | Generic `/bookings` only | Add deep links (routes require verification) |
| 11 | Notification chain unverified in production | High | Migrations exist locally; production status unknown | Verify against production Supabase project |
| 12 | `reviews` table allows review without completed booking (RLS) | Medium | RLS only checks `auth.uid() = user_id` | Add RLS status requirement or rely on app gate + DB constraint |
| 13 | `rating_screen.dart` submits without `reviewExists()` check | Medium | No duplicate check at submission | Add `reviewExists()` call before submission |

---

## 10. Production verification requirements

Before implementation, verify against the production Supabase project:

| Item | Local status | Production status |
|------|-------------|-------------------|
| `create_notifications_with_deliveries` RPC | Exists in migrations | **Unknown** — must verify; confirm service-role-only restriction |
| `notification_deliveries` table | Exists in migrations | **Unknown** — must verify |
| `notification_idempotency_keys` table | Exists in migrations | **Unknown** — must verify |
| `send-push-notification` Edge Function | Exists locally | **Unknown** — must verify deployed |
| `retry-failed-deliveries` Edge Function | Exists locally | **Unknown** — must verify deployed |
| Service-role permissions | GRANT/REVOKE in migrations | **Unknown** — must verify applied |
| `in_progress` in bookings CHECK | Missing locally | **Unknown** — must verify production constraint |
| Detail routes `/bookings/{bookingId}`, `/product-orders/{orderId}`, `/rating?bookingId={id}`, `/product-review?orderId={id}` | Not verified | **Unknown** — must verify routes exist; if not, document as required UI task |

---

## 11. Ordered implementation phases

**Phase 1: Database foundation (constraints, authorization, history, production verification)**
1. Add `'in_progress'` to `bookings_status_check` constraint
2. Add `bookings` UPDATE RLS policy (admin only)
3. Restrict `product_orders` UPDATE RLS policy (admin only)
4. Create `booking_status_history` and `product_order_status_history` tables (foundation for all subsequent status changes)
5. Verify production deployment of notification migrations/RPCs (`create_notifications_with_deliveries`, `notification_deliveries`, `notification_idempotency_keys`, Edge Functions)
6. Verify deep-link routes exist (`/bookings/{id}`, `/product-orders/{id}`, `/rating?bookingId={id}`, `/product-review?orderId={id}`)

**Phase 2: Booking status management**
7. Implement admin booking status transitions (`pending → confirmed`, `paid → confirmed`, `confirmed → in_progress`, `in_progress → completed`, cancellation from `pending`/`paid`/`confirmed`)
8. Implement provider booking transitions in `ProviderBookings.tsx` (own bookings only)
9. Add status-history records for all booking transitions (transactional with status change)
10. Wire booking creation notification (after successful creation, even if payment pending)

**Phase 3: Product-order status management**
11. Implement admin product-order transitions (`paid → processing`, `processing → shipped`, `shipped → delivered`, cancellation before shipment)
12. Add status-history records for all product-order transitions (transactional with status change)
13. Wire product-order creation notification (after successful creation)

**Phase 4: Notifications wired to status changes**
14. Wire `create_notifications_with_deliveries` into all booking status-change handlers (confirmed, started, completed, cancelled)
15. Wire into all product-order status-change handlers (processing, shipped, delivered, cancelled)
16. Add idempotency keys to prevent duplicate notifications
17. Verify push delivery via existing delivery worker (async after commit)

**Phase 5: Review eligibility, invitations, and review-later**
18. Create `product_reviews` table with `UNIQUE (user_id, order_id, product_id)`
19. Add `UNIQUE (user_id, booking_id)` to `reviews` (after inspecting existing duplicates)
20. Gate service review submission on `completed` status (DB RLS + app)
21. Gate product-order review submission on `delivered` status
22. Add review invitation notification after booking completion / order delivery
23. Add "review later" UI in My Bookings / My Orders (dismissible without losing ability to review)
24. Fix `rating_screen.dart` to call `reviewExists()` before submission

**Phase 6: End-to-end testing**
25. Verify complete workflow end-to-end
26. Confirm excluded payment/refund/inventory systems remain untouched (no refund implementation in any phase)

---

## Summary

This revised specification defines a focused lifecycle for:

- **Bookings**: `pending → confirmed` (provider confirms cash or paid), `paid → confirmed`, `confirmed → in_progress`, `in_progress → completed`, with cancellation from `pending`/`paid`/`confirmed` only. Existing payment logic owns `pending → paid`. `in_progress` must be added to the DB CHECK constraint.
- **Product orders**: `paid → processing`, `processing → shipped`, `shipped → delivered`, with cancellation before shipment only. No `pending → paid` handler, no `delivered → cancelled` or `delivered → refunded`, no automatic refunds, no stock side effects.
- **Notifications**: 11 events using existing BMee architecture, transactionally recorded with status changes, idempotent, push delivered async after commit. No payment-status or refund-status notifications.
- **Reviews**: After `completed` (bookings) / `delivered` (orders), dismissible invitations, DB-level duplicate prevention (`UNIQUE (user_id, booking_id)` for services; `UNIQUE (user_id, order_id, product_id)` for products). `reviews` canonical for services; `product_reviews` new for products.
- **Status history**: Full audit trail with nullable `changed_by` UUID and `actor_type` (`admin`/`provider`/`system`), transactionally consistent.

No implementation has been performed. This is a read-only design document.
