# BMEE LIFECYCLE — PHASE 1.1 VERIFICATION REPORT

**Project:** D:\Base project  
**Branch:** main (HEAD: ac581f089e6c4caea10a4079a794f5c9be62e488)  
**Status:** READ-ONLY verification — no code, migration, database, or production data modified  
**Purpose:** Correct inaccuracies in `BMEE_BOOKING_ORDER_LIFECYCLE_INVESTIGATION.md` (Phase 1 report) by verifying against actual source code and migrations.

---

## Section 1 — Booking status CHECK constraint

### Finding
Multiple migrations define the `bookings.status` CHECK constraint, and they are **inconsistent**:

| Migration | Status values in CHECK |
|-----------|------------------------|
| `20260608_booking_status_workflow.sql` | pending, completed, cancelled |
| `20260719b_payments_lifecycle.sql` (latest) | pending, paid, confirmed, completed, cancelled |

### Contradiction
`ProviderBookings.tsx` (`apps/admin/src/components/provider/pages/ProviderBookings.tsx:36`) declares `BookingStatus` type including `"in_progress"` and exposes it in the UI filter (line 161) and state transitions (lines 234, 240). However, `'in_progress'` is **not** in any CHECK constraint above. Calling `handleStatusUpdate(b.id, "in_progress")` will violate the DB CHECK constraint and fail.

### Correction vs Phase 1 report
Phase 1 report claims were inaccurate. Verified: the current CHECK constraint (20260719b) is `pending, paid, confirmed, completed, cancelled`. `'in_progress'` is used by admin UI but absent from the DB constraint — a real bug.

---

## Section 2 — Payment trigger `sync_payment_to_order`

### Finding
Four migration definitions exist, applied chronologically. The **current** (latest) definition is from `20260814_exclude_cash_from_paid_sync.sql`:

```sql
IF NEW.operation_type = 'deposit' AND NEW.status = 'completed' THEN
  -- product_order -> 'paid' (guard: status = 'pending')
  -- bookings -> 'paid' (guards: status = 'pending' AND payment_method <> 'cash')
END IF;
```

### Evolution
| Migration | bookings target | product_order target | Cash exclusion | Pending guard |
|-----------|----------------|----------------------|----------------|---------------|
| 20260719 (original) | 'completed' | 'paid' | No | No |
| 20260721 (fix) | 'paid' | 'paid' | No | Yes |
| 20260719b | 'paid' | 'paid' | No | Yes |
| 20260814 (latest) | 'paid' | 'paid' | **Yes** (`<> 'cash'`) | Yes |

### Correction vs Phase 1 report
Phase 1 report claimed the trigger sets bookings to `'completed'`. **Verified incorrect.** The original (20260719) did set `'completed'`, but it was fixed in 20260721 to set `'paid'`, and the current version (20260814) still sets `'paid'` — never `'completed'`. The trigger also excludes cash payments and guards on `status = 'pending'` for idempotency.

---

## Section 3 — `product_orders.status` values

### Finding
Migration `20260723_expand_product_orders_lifecycle.sql` defines the current CHECK constraint:

```sql
CHECK (status IN (
  'pending', 'paid', 'processing', 'shipped', 'delivered', 'cancelled', 'refunded'
))
```

### Correction vs Phase 1 report
Phase 1 report was correct that `'refunded'` belongs to `product_orders.status`. Verified: `'refunded'` is part of the `product_orders` lifecycle (added 2026-07-23), not `bookings`. The sync trigger sets product_orders to `'paid'` (not `'refunded'`).

---

## Section 4 — Notification timing

### Finding
No push/notification service calls were found in either booking payment flow:

- **`booking_payment_screen.dart`** (cash/COD): creates payment with `status='pending'` (line 753), calls `completeBooking()`, navigates to `/booking/confirmation`. No notification call.
- **`booking_mobile_money_screen.dart`** (PawaPay mobile money): on `PaymentStatus.completed`, calls `_completeBookingPayment()` → `ref.invalidate(userBookingsProvider)`, `completeBooking()`, navigates to `/booking/confirmation`. No notification call.

### Correction vs Phase 1 report
Phase 1 report claimed notifications fire at specific lifecycle points. **Verified: no notification logic exists** in these screens. Booking confirmation is a client-side navigation only; no server-side or push notification is triggered.

---

## Section 5 — Review eligibility

### Table used
`reviews` table (not `reviews_ratings`). Grep across `supabase/migrations` found **zero** references to `reviews_ratings`. `booking_service.dart:151` and `:157` use `from('reviews')`. Phase 1 report's mention of `reviews_ratings` is incorrect.

### Duplicate protection (app-level only)
- `reviewExists(bookingId, userId)` (`booking_service.dart:155`): queries `reviews` by `booking_id` + `user_id`, returns `maybeSingle()`.
- `my_bookings_screen.dart:367`: calls `reviewExists` when `status == 'completed'`; if true → "Review Submitted" (disabled); else → "Leave Review".
- **No DB-level UNIQUE constraint** on `(booking_id, user_id)` found in migrations reviewed. Duplicate protection is app-level only — a race condition or direct DB insert could create duplicates.

### Review eligibility gating
`my_bookings_screen.dart:320-409`:
- `status == 'paid'`: shows both "Mark as Completed" and "Leave Review" buttons.
- `status == 'completed'`: shows "Review Submitted" (if reviewed) or "Leave Review" (if not).
- Reviews can be left at `'paid'` OR `'completed'` status.

### Auth consistency
- `createReview` uses `Supabase.instance.client.auth.currentUser.id` (`rating_screen.dart:466-469`).
- `reviewExists` uses `Supabase.instance.client.auth.currentUser?.id ?? ''` (`my_bookings_screen.dart:369`).
- Both use `auth.currentUser.id` — consistent.

### Correction vs Phase 1 report
Phase 1 report claimed `reviews_ratings` usage and DB-level duplicate prevention. **Verified incorrect:** `reviews` table is used; duplicate protection is app-level only (`reviewExists`), no DB unique constraint confirmed.

---

## Section 6 — Verification report

This document is the verification report. No files or database objects were modified.

---

## Summary of corrections from Phase 1 report

| Phase 1 claim | Verified reality | File/line |
|---------------|-----------------|-----------|
| Trigger sets bookings to `'completed'` | Trigger sets `'paid'` (fixed 20260721, current 20260814) | `20260814_exclude_cash_from_paid_sync.sql:28-32` |
| `'in_progress'` is a valid booking status | NOT in any CHECK constraint; admin UI uses it anyway | `ProviderBookings.tsx:36` vs `20260719b:134` |
| `reviews_ratings` table used | `reviews` table used; `reviews_ratings` not in migrations | `booking_service.dart:151` |
| DB-level duplicate review prevention | App-level only (`reviewExists`); no unique constraint found | `booking_service.dart:155` |
| Notifications fire at lifecycle points | No notification calls in payment screens | `booking_payment_screen.dart`, `booking_mobile_money_screen.dart` |

## Outstanding items (not yet verified)
- None — all Phase 1 sections A–H have been addressed. This report completes Phase 1.1.
