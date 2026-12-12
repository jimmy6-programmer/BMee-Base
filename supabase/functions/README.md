# PawaPay Integration — Backend Foundation

Secure payment architecture where the **Flutter app and admin dashboard never
talk to PawaPay directly**. All PawaPay API calls are routed through Supabase
Edge Functions that hold the secret API key server-side.

```
Flutter App  ──►  Supabase Edge Function  ──►  PawaPay API
     ▲                  │                         │
     │                  ▼                         ▼
     └────  Supabase DB  ◄──  PawaPay Callback  ◄──┘
```

The PawaPay API key is **never** shipped to the client. The mobile app only
ever calls the Edge Functions.

---

## 1. Folder structure

```
supabase/
├── config.toml                      # Edge Function config (verify_jwt per fn)
└── functions/
    ├── _shared/
    │   ├── pawapay.ts               # API client: secrets, URL, retries
    │   └── pawapay-product-fulfillment.ts
    │                                 # Idempotent fulfillment/refund helpers
    ├── pawapay-initiate-payment/
    │   └── index.ts                 # POST  – create a PawaPay deposit
    ├── pawapay-callback/
    │   └── index.ts                 # POST  – webhook: deposits + refunds
    ├── pawapay-payment-status/
    │   └── index.ts                 # GET   – owner-checked status + reconciliation
    ├── pawapay-reconcile-pending/
    │   └── index.ts                 # POST  – scheduled stale-payment reconciler
    └── pawapay-refund/
        └── index.ts                 # POST  – admin or trusted internal refund
supabase/migrations/
├── 20260719_pawapay_payments.sql    # payments + payment_callbacks tables, RLS
└── 20261027120000_pawapay_product_order_fulfillment.sql
                                    # idempotent product stock fulfillment

apps/mobile/
├── lib/services/
│   ├── payment_service.dart         # Mobile: calls ONLY Edge Functions
│   └── admin_payment_service.dart   # Admin: history, callbacks, refunds
├── lib/features/admin/screens/
│   └── admin_payments_screen.dart   # History, status, refund, callback logs
└── lib/features/booking/screens/
    └── booking_mobile_money_screen.dart  # Wired to PawaPay via Edge Function

apps/mobile/.env.example             # Client env (no secrets)
supabase/config.toml                 # Function deployment config
```

---

## 2. Edge Function source code

Five functions (see folder structure). Key behaviours:

| Function | Method | JWT | Purpose |
| --- | --- | --- | --- |
| `pawapay-initiate-payment` | POST | ✅ | Validate input, call PawaPay `/deposits`, persist a `pending` payment row. Returns `paymentReference`, `transactionId`, `status`. |
| `pawapay-callback` | POST | ❌ | Verifies RFC 9421 signatures and audits callbacks. Unsigned/invalid callbacks only transition a payment after server-to-server pawaPay status verification. |
| `pawapay-payment-status` | GET | ✅ | Owner-checked lookup by `?reference=` or `?paymentId=`; reconciles pending rows with pawaPay. |
| `pawapay-reconcile-pending` | POST | ❌ | Secret-protected scheduled job that reconciles stale pending deposits/refunds without a mobile client. |
| `pawapay-refund` | POST | ✅ | Admin-gated for interactive requests; trusted server requests use the reconciliation secret. |

The shared module `supabase/functions/_shared/pawapay.ts` resolves the base URL
from `PAWAPAY_ENVIRONMENT`, attaches the API key from `PAWAPAY_API_KEY`, and
provides typed POST/GET helpers and standard JSON responses. Its deposit
configuration helper reads PawaPay's live active configuration and validates
the selected supported market, operational provider/currency, amount limits,
decimal precision, and phone number before initiation.

---

## 3. SQL migrations

`supabase/migrations/20260719_pawapay_payments.sql` creates:

- **`payments`** — reusable ledger for BOTH `booking_id` and
  `product_order_id` (a `CHECK` enforces exactly one parent). Fields:
  `id, booking_id, product_order_id, provider, provider_reference,
  transaction_id, amount, currency, country, phone_number, payment_method,
  status, operation_type, callback_payload (JSONB), created_at, updated_at`.
- **`payment_callbacks`** — raw audit log of every PawaPay callback.
- **`product_order_fulfillments`** — one idempotent stock outcome per order and
  payment. Completed PawaPay product deposits lock/check all order items and
  deduct inventory atomically. Insufficient stock cancels the order and queues
  an idempotent full refund. Order items are locked against changes after the
  order leaves `pending`.
- Indexes on `booking_id`, `product_order_id`, `provider_reference`,
  `transaction_id`, `status`, and timestamps.
- `updated_at` trigger + a trigger that marks the linked `product_orders` /
  `bookings` as paid when a deposit completes.
- RLS: owners + admins can read `payments`; only admins can update or read
  `payment_callbacks`. Edge Functions use the **service role** and bypass RLS.

---

## 4. Environment variables / secrets

Client `.env` (mobile) — **no secrets**:

```
SUPABASE_URL
SUPABASE_ANON_KEY
SUPABASE_FUNCTIONS_URL   # optional, derived from SUPABASE_URL if omitted
```

Supabase **Secrets** (server-side only, never in git):

| Secret | Required | Notes |
| --- | --- | --- |
| `PAWAPAY_API_KEY` | ✅ | PawaPay merchant API token |
| `PAWAPAY_ENVIRONMENT` | ✅ | `sandbox` or `production` |
| `PAWAPAY_RECONCILE_SECRET` | ✅ for scheduled reconciliation and automatic stock-out refunds | Long random server-only secret sent in `x-pawapay-reconcile-secret` |
| `SUPABASE_URL` | auto | Provided by Supabase at runtime |
| `SUPABASE_SERVICE_ROLE_KEY` | auto | Provided by Supabase at runtime |

Set secrets with:

```bash
supabase secrets set PAWAPAY_API_KEY=your_key
supabase secrets set PAWAPAY_ENVIRONMENT=sandbox
supabase secrets set PAWAPAY_RECONCILE_SECRET=<long-random-secret>
```

---

## 5. Flutter service changes

- `lib/services/payment_service.dart` — `PaymentService` exposes
  `initiateDeposit`, `getStatus`, `requestRefund` and `pollUntilFinal`
  (a `Stream<PaymentUiState>` covering **loading / pending / success / failure /
  timeout / cancellation**). It only ever calls the Edge Functions.
- Product checkout no longer deducts stock from the client. The database
  fulfillment record is authoritative; if stock is unavailable, the order is
  cancelled and a server-only, idempotent refund is started.
- `lib/shared/providers/providers.dart` — added `paymentServiceProvider`,
  `paymentStatusProvider` (live polling), `paymentRecordProvider` (one-shot),
  `adminPaymentServiceProvider`.
- `booking_mobile_money_screen.dart` — now initiates a real PawaPay deposit
  through the Edge Function and polls status, showing a "awaiting confirmation"
  banner. On success it completes the booking.
- `booking_service.dart` `createPayment` — updated to the new `payments` schema
  (used by cash / non-PawaPay flows).

The app **never** holds or sends the PawaPay API key.

---

## 6. Admin dashboard changes

`lib/services/admin_payment_service.dart` + `lib/features/admin/screens/
admin_payments_screen.dart` provide:

- **Payment history** — platform-wide list (admin RLS).
- **Payment status** — per-payment detail with optional live refresh.
- **Refunds** — initiate a refund through `pawapay-refund` (admin-enforced).
- **Callback logs** — raw callback audit (`payment_callbacks`) with a warning
  icon when a signature is invalid.

Route: `/admin/payments`.

---

## 7. Deployment commands

```bash
# One-time: login + link
supabase login
supabase link --project-ref <your-project-ref>

# Apply DB migrations
supabase db push

# Set secrets (server-side only)
supabase secrets set PAWAPAY_API_KEY=xxxx
supabase secrets set PAWAPAY_ENVIRONMENT=sandbox

# Deploy all functions
supabase functions deploy pawapay-initiate-payment
supabase functions deploy pawapay-callback
supabase functions deploy pawapay-payment-status
supabase functions deploy pawapay-reconcile-pending
supabase functions deploy pawapay-refund

# Or deploy everything at once
supabase functions deploy
```

Callback URL to configure in the PawaPay dashboard:

```
https://<your-project-ref>.supabase.co/functions/v1/pawapay-callback
```

Schedule a POST to
`https://<your-project-ref>.supabase.co/functions/v1/pawapay-reconcile-pending`
every five minutes with the `x-pawapay-reconcile-secret` header set to the
matching Supabase secret. The job checks at most 25 rows per run; retry non-2xx
responses. It also retries queued stock-out refunds and reconciles terminal
refund outcomes if a callback is lost. Do not put this secret in a URL, mobile
configuration, or callback payload.

Coordinate the mobile, Edge Function, and migration rollout. Pause product
checkout until clients consuming `fulfillmentStatus` are deployed (and older
clients are no longer allowed to initiate PawaPay product payments), because
older app versions still deduct stock themselves. The migration does not
backfill historical orders; it only fulfills future completed PawaPay product
deposits.

Local testing:

```bash
supabase start
supabase functions serve   # runs functions locally with hot reload
```

---

## 8. Setup steps before switching sandbox → production

1. **Secrets**: `supabase secrets set PAWAPAY_ENVIRONMENT=production` and set the
   **production** `PAWAPAY_API_KEY` (distinct from sandbox).
2. **Callback URLs**: In the PawaPay **production** dashboard
   (Developers → Callback URLs) set the callback to
   `https://<ref>.supabase.co/functions/v1/pawapay-callback` for deposits,
   refunds (and payouts if added).
3. **Correspondents**: Confirm the active mobile-money correspondents for each
   country in `COUNTRY_MAP` (`supabase/functions/_shared/pawapay.ts`) match your
   production configuration (e.g. `MTN_MOMO_RWA`, `MTN_MOMO_CMR`).
4. **Signed callbacks**: Enable signed callbacks for the same API token and
   environment used for these deposits. PawaPay's documented callback includes
   `Signature`, `Signature-Input`, `Signature-Date`, `Content-Type`, and
   `Content-Digest` headers. If they are all absent at the Edge Function, verify
   the callback settings for that exact environment/token and ask pawaPay to
   inspect a resent callback. The endpoint does not remove or rewrite these
   headers. Unsigned/invalid callbacks are not trusted; the backend checks the
   stored reference directly with pawaPay before a terminal update.
5. **IP allow-list**: Optionally restrict inbound callback requests to PawaPay's
   published platform IP ranges at the network layer.
6. **Reconciliation**: Set `PAWAPAY_RECONCILE_SECRET` and schedule the
   `pawapay-reconcile-pending` function every five minutes.
7. **Smoke test**: Use the pawaPay sandbox and confirm reconciled payment rows
   update the linked order/booking. Do not use real customer payments as tests.

---

## Security notes

- The PawaPay key is only read inside Edge Functions from Supabase Secrets.
- `pawapay-callback` has `verify_jwt = false` (PawaPay can't send a JWT). A
  callback without a valid signature cannot itself cause a payment transition;
  any fallback transition must match a server-to-server status response.
- `pawapay-reconcile-pending` has `verify_jwt = false` and requires the
  `PAWAPAY_RECONCILE_SECRET` header. Schedule it only from a trusted server.
- `pawapay-refund` requires an authenticated **admin** user for interactive
  requests. Automatic stock-out refunds require the server-only reconciliation
  secret and use a stable idempotency key.
- All client DB access to `payments` / `payment_callbacks` is governed by RLS.

---

## 9. Lifecycle & state synchronisation

Payment-driven status transitions (no client writes the status — only the
callback handler does, via the DB trigger):

| Entity | Lifecycle |
| --- | --- |
| Payment | `pending → completed \| failed \| cancelled \| expired` |
| Booking | `pending → paid → confirmed → completed → cancelled` |
| Product order | `pending → paid → processing → shipped → delivered → cancelled` |

- On a **completed** deposit callback or verified status reconciliation, the DB trigger `sync_payment_to_order`
  flips the linked booking/order from `pending` to `paid` (never directly to
  `completed`/`delivered`). Providers/admin advance the rest of the workflow.
- A separate database trigger atomically deducts stock for completed PawaPay
  product deposits. Duplicate callbacks/status checks return the existing
  fulfillment result without changing inventory a second time.
- For a product order cancelled before a late payment confirmation, or when
  stock is insufficient, no inventory is deducted and the full refund is
  queued. The scheduled reconciler retries refund submission failures and
  records terminal refund outcomes.
- The Flutter app and admin dashboard update **instantly via Supabase
  Realtime** (the `payments`, `bookings`, `product_orders` tables are added to
  the `supabase_realtime` publication). `PaymentService.watchPayment` subscribes
  to the `payments` row and polls the authenticated status function as a
  fallback. Pending references are saved locally and checked again when the
  app starts.

---

## 10. Sandbox readiness

**Required Supabase Secrets (server-side only):**
```
PAWAPAY_API_KEY            # from PawaPay sandbox dashboard
PAWAPAY_ENVIRONMENT=sandbox
PAWAPAY_RECONCILE_SECRET   # long random server-only value
# SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY are auto-provided at runtime
```

**Required client env (`apps/mobile/.env`):**
```
SUPABASE_URL
SUPABASE_ANON_KEY
SUPABASE_FUNCTIONS_URL     # optional, derived from SUPABASE_URL
```

**Callback URL (register in PawaPay sandbox → Developers → Callback URLs):**
```
https://<your-project-ref>.supabase.co/functions/v1/pawapay-callback
```

**Deployment:**
```bash
supabase db push
supabase secrets set PAWAPAY_API_KEY=xxxx
supabase secrets set PAWAPAY_ENVIRONMENT=sandbox
supabase secrets set PAWAPAY_RECONCILE_SECRET=<long-random-secret>
supabase functions deploy   # deploys all five functions
```

---

## 11. Testing checklist

Run each scenario in the sandbox and confirm the DB + UI update.

**Booking:**
- [ ] Booking payment success — callback `COMPLETED` → payment `completed`, booking `paid`.
- [ ] Booking payment failure — callback `FAILED` → payment `failed`, booking stays `pending`.
- [ ] Booking timeout — no final status within 5 min → UI offers "Check status" and does not report failure.
- [ ] Booking cancellation — user cancels → payment `cancelled`.
- [ ] Duplicate payment blocked — second initiate for same booking rejected (409).
- [ ] App receives callback while open — Realtime updates screen to success immediately.
- [ ] App receives callback while closed — reopening/refreshing shows `paid` state.
- [ ] Restart app during payment — saved reference triggers an authenticated status check.
- [ ] Stale pending payment — scheduled reconciler updates it without the app open.

**Product order:**
- [ ] Product payment success — callback `COMPLETED` → payment `completed`, order `paid`.
- [ ] Product payment failure — payment `failed`, order stays `pending`.

**Refund & callbacks:**
- [ ] Refund issued from admin → PawaPay `/refunds` called, refund row created, original marked `refunded_at`.
- [ ] Duplicate callback — second identical callback is a no-op (idempotent audit).
- [ ] Invalid callback — non-matching reference logged, 200 returned, no crash.
- [ ] Invalid booking/order — initiate returns 404/403.
- [ ] Admin: search by reference/merchant ref, filter by status, view callback history, see provider + merchant references.

---

## 12. Remaining manual work before real (production) payments

1. Set production secrets and register the production callback URL.
2. Verify correspondents in `COUNTRY_MAP` match the production account.
3. Verify that signed-callback headers arrive at the production callback URL
   for the configured API token. Do not rotate keys solely because headers are
   missing; first confirm the token/environment setting with pawaPay.
4. Set `PAWAPAY_RECONCILE_SECRET` and configure the trusted five-minute
   scheduled invocation.
5. Confirm the `supabase_realtime` publication is active on the project.
6. Verify the full payment flow in sandbox before enabling production payments.
