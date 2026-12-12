# BMee Notification Infrastructure – Technical Audit

**Date:** 2026-11-18  
**Scope:** Investigation-only — no code modifications, migrations, or deployments.

---

## 1. Existing Notification Architecture

### 1.1 Database Tables

| Table | Purpose | Primary Key | Owner |
|-------|---------|-------------|-------|
| `notifications` | User-facing in-app notifications | `id` (uuid) | Customer users |
| `admin_notifications` | Admin dashboard notifications | `id` (text, format `type:uuid`) | Admin users |
| `admin_notifications_read` | Admin read-state tracking | (`admin_id`, `notification_id`) | Admin users |
| `provider_notifications` | Provider portal notifications | `id` (text, format `source_table:source_record_id:event_type`) | Service providers |

### 1.2 `notifications` (User-Facing) – Exact Schema

```sql
CREATE TABLE public.notifications (
  id           uuid PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id      uuid,
  title        text NOT NULL,
  message      text,
  type         text CHECK (type IN ('booking','payment','review','promotion','system')),
  is_read      boolean DEFAULT false,
  created_at   timestamptz DEFAULT timezone('utc', now()) NOT NULL
);
```

**Indexes (from schema dump):**
- No explicit indexes shown in `supabase_schema.sql` for this table. The Flutter provider queries `.eq('user_id', user.id).order('created_at', ascending: false)` — a composite index on `(user_id, created_at DESC)` would benefit this.

**RLS Policies:**
```sql
-- SELECT
CREATE POLICY "Users can view own notifications"
  ON public.notifications FOR SELECT
  USING (auth.uid() = user_id);

-- UPDATE (mark read)
CREATE POLICY "Users can update own notifications"
  ON public.notifications FOR UPDATE
  USING (auth.uid() = user_id);
```

**Missing:**
- No `INSERT` policy (clients cannot create notifications directly — only the admin API does this via service role).
- No `DELETE` policy.
- No index on `(user_id, is_read, created_at DESC)` for unread-count queries.

### 1.3 `admin_notifications` – Exact Schema

```sql
CREATE TABLE public.admin_notifications (
  id        text PRIMARY KEY,          -- format: 'booking:<uuid>', 'user:<uuid>', etc.
  admin_id  uuid REFERENCES auth.users(id) ON DELETE CASCADE,
  type      text NOT NULL,             -- 'booking' | 'user' | 'provider' | 'review'
  title     text NOT NULL,
  created_at timestamptz NOT NULL,
  is_read   boolean DEFAULT false,
  read_at   timestamptz
);
```

**Indexes:**
- `idx_admin_notifications_admin_unread` on `(admin_id, is_read, created_at DESC)`

**RLS:**
```sql
CREATE POLICY "admin_notifications_self"
  ON public.admin_notifications FOR ALL
  TO authenticated
  USING (admin_id = auth.uid())
  WITH CHECK (admin_id = auth.uid());
```

**Triggers (auto-population):**
- `trg_admin_notify_bookings` AFTER INSERT ON `bookings`
- `trg_admin_notify_users` AFTER INSERT ON `users`
- `trg_admin_notify_providers` AFTER INSERT ON `service_providers`
- `trg_admin_notify_reviews` AFTER INSERT ON `reviews`
All call `admin_notify()` (SECURITY DEFINER) which inserts one row per admin user.

### 1.4 `provider_notifications` – Exact Schema

```sql
CREATE TABLE public.provider_notifications (
  id              text PRIMARY KEY,
  provider_id     uuid REFERENCES service_providers(id) ON DELETE CASCADE,
  source_table    text NOT NULL,
  source_record_id uuid NOT NULL,
  event_type      text NOT NULL,
  type            text NOT NULL DEFAULT 'system'
                  CHECK (type IN ('booking','review','approval','system','admin')),
  title           text NOT NULL,
  message         text,
  read            boolean DEFAULT false,
  read_at         timestamptz,
  created_at      timestamptz DEFAULT timezone('utc', now()) NOT NULL
);
```

**Indexes:**
- `idx_provider_notifications_source_event` UNIQUE on `(source_table, source_record_id, event_type)` — prevents duplicates.
- `idx_provider_notifications_provider_id` on `(provider_id)`.
- `idx_provider_notifications_provider_unread` on `(provider_id, read, created_at DESC)`.

**RLS:** Four policies (SELECT/INSERT/UPDATE/DELETE) all scoped to `service_providers.provider_user_id = auth.uid()`.

**Triggers:** No sync migration found in the codebase — the table exists but nothing automatically populates it yet.

---

## 2. Flutter Application – Relevant Files & Responsibilities

| File | Responsibility |
|------|----------------|
| `lib/shared/providers/providers.dart:1438–1468` | **`notificationsProvider`** – `StreamProvider` using `Supabase.instance.client.from('notifications').stream(primaryKey: ['id']).eq('user_id', user.id).order('created_at', ascending: false)` — PostgREST server-sent events (not Supabase Realtime).<br>**`unreadNotificationsCountProvider`** – `FutureProvider<int>` counting `is_read = false`.<br>**`markNotificationAsRead()`** – Updates `is_read=true`, invalidates both providers. |
| `lib/features/home/screens/notifications_screen.dart` | List screen: groups by date (Today/Yesterday/Date), shows unread indicator, tap → mark read + navigate by `type` (`booking`→/bookings, `payment`→/bookings, `review`→/rating, `promotion`→/services). |
| `lib/features/home/screens/home_screen.dart:262–292` | AppBar notification bell with red badge (`unreadAsync.value > 0`). Tap → `/notifications`. |
| `lib/core/router/app_router.dart:180` | Route `/notifications` → `NotificationsScreen`. |
| `lib/main.dart` | App bootstrap: Supabase init, `DeepLinkService.init()` in `postFrameCallback`. |
| `lib/core/services/deep_link_service.dart` | Handles Supabase auth deep links (`reset-password`, `access_token`). **No FCM/deep-link handling for notifications.** |
| `lib/shared/providers/auth_provider.dart` | `AuthNotifier` with login/logout, invalidates dependent providers on logout. |

### 2.1 Notification Initialization
- **No explicit initialization.** The `notificationsProvider` is lazy — it activates when first watched (e.g., HomeScreen badge or NotificationsScreen).
- Uses PostgREST streaming (`.stream()`), **not** Supabase Realtime (`channel('realtime:...')`).

### 2.2 Fetching & Synchronization
- **Real-time:** PostgREST SSE stream — reconnects automatically on network changes.
- **Initial load:** Stream emits current snapshot first, then deltas.
- **Badge count:** Separate `FutureProvider` re-fetches on `invalidate()`.

### 2.3 Mark-as-Read / Mark-All-as-Read
- **Single:** `markNotificationAsRead(id, ref)` → `UPDATE ... SET is_read=true WHERE id=...` + `ref.invalidate(...)`.
- **Mark-all-as-read:** **Not implemented** in Flutter (admin dashboard has it for `admin_notifications`).

### 2.4 Global State & Auth
- `authProvider` (Riverpod `NotifierProvider`) holds current user.
- On logout: `Supabase.auth.signOut()` + invalidate all user-scoped providers.
- Notifications stream filters by `auth.uid()` via `.eq('user_id', user.id)`.

### 2.5 Application Lifecycle
- `main.dart` → `WidgetsFlutterBinding.ensureInitialized()` → `Supabase.initialize()` → `runApp()`.
- `DeepLinkService.init()` runs in `postFrameCallback` (after first frame).
- **No background message handler, no `WidgetBindingObserver` for lifecycle events.**

### 2.6 Deep Linking & Navigation
- `go_router` with `ShellRoute` for bottom nav.
- `DeepLinkService` only handles Supabase auth links.
- Notification tap navigation handled inline in `NotificationsScreen._handleNavigation()` via `context.go()`.

### 2.7 Best Integration Point for Global Realtime Subscription
- **Current:** `notificationsProvider` is a `StreamProvider` — lives in Riverpod, tied to widget tree.
- **Recommended:** Move to a **long-lived singleton service** (e.g., `NotificationRealtimeService`) initialized in `main.dart` after `Supabase.initialize()`, holding a `RealtimeChannel` subscription to `notifications` table with `filter=user_id=eq.<uid>`. This survives route changes and works in background (with `background_fetch` / `flutter_background_service` for terminated state).

---

## 3. Firebase / FCM Readiness

| Component | Status | Evidence |
|-----------|--------|----------|
| `firebase_core` dependency | ❌ Missing | `pubspec.yaml` — not listed |
| `firebase_messaging` dependency | ❌ Missing | `pubspec.yaml` — not listed |
| `flutter_local_notifications` | ❌ Missing | `pubspec.yaml` — not listed |
| Android `google-services.json` | ❌ Missing | `android/app/` — not present |
| iOS `GoogleService-Info.plist` | ❌ Missing | `ios/Runner/` — not present |
| Android `build.gradle.kts` Firebase plugins | ❌ Missing | `android/app/build.gradle.kts` — only Flutter/Kotlin plugins |
| iOS `Podfile` Firebase pods | ❌ Missing | `ios/Podfile` — only Flutter pods |
| `AppDelegate.swift` Firebase init | ❌ Missing | `ios/Runner/AppDelegate.swift` — no `FirebaseApp.configure()` |
| `MainActivity.kt` Firebase init | ❌ Missing | `android/app/src/main/kotlin/.../MainActivity.kt` — standard Flutter only |
| Notification permission handling | ❌ Missing | No permission request code anywhere |
| Foreground message handler | ❌ Missing | No `FirebaseMessaging.onMessage` listener |
| Background message handler | ❌ Missing | No `@pragma('vm:entry-point')` handler |
| Terminated-app message handler | ❌ Missing | No `getInitialMessage()` check |
| Local notification display (foreground) | ❌ Missing | No `flutter_local_notifications` setup |
| Device token registration & upload | ❌ Missing | No token logic, no DB column for tokens |
| Topic subscription (global announcements) | ❌ Missing | Not implemented |

**Verdict:** **Zero Firebase/FCM infrastructure exists.** Full greenfield implementation required.

---

## 4. Supabase Realtime & Edge Functions

### 4.1 Supabase Realtime
- **Enabled in `config.toml`:** `[realtime] enabled = true`
- **Tables in `supabase_realtime` publication:** `payments`, `bookings`, `product_orders` (via migration `20260719b_payments_lifecycle.sql`).
- **`notifications` table:** **NOT in publication** — Flutter uses PostgREST `.stream()` instead.
- **`admin_notifications` / `provider_notifications`:** Not in publication.

### 4.2 Edge Functions
- **Existing:** 6 PawaPay functions (`pawapay-initiate-payment`, `pawapay-callback`, `pawapay-payment-status`, `pawapay-reconcile-pending`, `pawapay-refund`, `pawapay-configuration`).
- **Notification-related:** **None.** No Edge Function for FCM delivery, no webhook for notification events.

### 4.3 Admin Dashboard API (`services/api/src/index.ts`)
| Endpoint | Auth | Purpose |
|----------|------|---------|
| `GET /notifications/history` | ❌ None | Returns last 50 notifications grouped by hour (title+type+hour). Uses `supabaseAdmin` (service role). |
| `POST /notifications/send` | ❌ None | Creates one `notifications` row per target user. Audience: `all` / `active` (booked last 30d) / `inactive`. **No auth check — any caller can spam all users.** |

---

## 5. Security & Reliability Assessment

### 5.1 RLS & Recipient Isolation
| Table | Isolation | Gap |
|-------|-----------|-----|
| `notifications` | `user_id = auth.uid()` on SELECT/UPDATE | No INSERT/DELETE policies — service role bypasses RLS. Client cannot forge, but a compromised service role key would allow full access. |
| `admin_notifications` | `admin_id = auth.uid()` on ALL | Strong — admins only see their own. |
| `provider_notifications` | `provider_user_id = auth.uid()` via join | Strong — providers only see their own. |

### 5.2 Cross-User Access Risk
- **User notifications:** RLS prevents reading other users' notifications. ✅
- **Admin API:** `/notifications/send` uses `supabaseAdmin` (service role) — **bypasses RLS entirely**. If API is exposed publicly, anyone can insert notifications for any user. ❌

### 5.3 Device Token Protection (Future)
- No token column exists. When added: must be on a separate table (`user_devices`) with RLS `user_id = auth.uid()`, **not** on `users` table (exposes tokens in profile fetches).

### 5.4 Unauthorized Push Trigger Risk
- Current `/notifications/send` creates in-app notifications only.
- **Future FCM Edge Function:** Must require **admin JWT** (verify_jwt=true) or **service-to-service secret**. Must validate `audience` against real user IDs, not arbitrary tokens.

### 5.5 Webhook / Edge Function Auth
- **PawaPay callback:** `verify_jwt = false`, uses RFC 9421 signature verification — good pattern.
- **Future FCM delivery function:** Should use `verify_jwt = true` (admin caller) or dedicated secret header (server scheduler).

### 5.6 Duplicate Webhook Execution
- **PawaPay:** Idempotency via `payment_callbacks` audit table + `event_key` unique constraint + fulfillment idempotency keys.
- **Notifications:** Admin API has **no idempotency key** — duplicate POST = duplicate notifications. ❌
- **Provider notifications:** Unique index on `(source_table, source_record_id, event_type)` prevents duplicates at DB level. ✅

---

## 6. Required Output Summary

### 6.1 Existing Notification Architecture
- **Three independent notification systems:** User (`notifications`), Admin (`admin_notifications`), Provider (`provider_notifications`).
- **User system:** In-app only, PostgREST streaming, created via unauthenticated admin API.
- **Admin system:** Auto-populated by DB triggers on core tables, per-admin read state.
- **Provider system:** Schema ready, triggers missing.

### 6.2 Database Tables & Exact Schemas
Documented in Sections 1.2–1.4 above with all columns, constraints, indexes, RLS, triggers.

### 6.3 Relevant Flutter Files & Responsibilities
Documented in Section 2 table.

### 6.4 Supabase Edge Functions & DB Triggers
- **Edge Functions:** 6 PawaPay functions only. No notification functions.
- **DB Triggers:** 4 admin notification triggers (`admin_notify()`). No user/provider notification triggers.

### 6.5 Firebase/FCM Readiness
- **Completely absent.** No dependencies, config, code, or device token storage.

### 6.6 Existing Functionality to Preserve
| Feature | Location | Must Keep |
|---------|----------|-----------|
| In-app notification list | `NotificationsScreen` | ✅ |
| Real-time badge count | `HomeScreen` + `unreadNotificationsCountProvider` | ✅ |
| Mark-as-read on tap | `NotificationsScreen` + `markNotificationAsRead()` | ✅ |
| Navigation by `type` | `NotificationsScreen._handleNavigation()` | ✅ |
| Admin notification history | `admin_notifications` + triggers | ✅ |
| Admin compose/send UI | `NotificationsPage` (admin) | ✅ |
| Provider notification schema | `provider_notifications` table | ✅ |

### 6.7 Missing Functionality
| Category | Missing Items |
|----------|---------------|
| **Push (FCM)** | Firebase setup, token registration, foreground/background/terminated handlers, local notifications, topic support, image/media support, action buttons. |
| **Realtime (Supabase)** | Add `notifications` to `supabase_realtime` publication; migrate Flutter from PostgREST `.stream()` to Realtime `channel().on('postgres_changes', ...)`. |
| **Edge Functions** | FCM delivery function (HTTP v1), token management (register/refresh/delete), scheduled retry/dead-letter, expired-token cleanup. |
| **Device Tokens** | `user_devices` table (user_id, fcm_token, platform, app_version, last_used_at, revoked_at) + RLS + upsert RPC. |
| **Targeting** | Per-user, per-segment (active/inactive), global (topic), provider-specific. |
| **Rich Notifications** | Image URL, action route (deep link), action buttons, promo metadata. |
| **Deduplication** | Idempotency keys on admin API, unique constraints on provider notifications (already), FCM `collapse_key` / `message_id` tracking. |
| **Delivery Tracking** | `notification_deliveries` table (notification_id, device_id, fcm_message_id, status, sent_at, delivered_at, failed_at, error). |
| **Retry / Dead Letter** | Exponential backoff for FCM 4xx/5xx, max retries, move to DLQ after exhaustion. |
| **Expired Token Cleanup** | Scheduled function to mark tokens revoked after FCM `UNREGISTERED` / `NOT_FOUND` or TTL. |
| **Auth on Admin API** | JWT verification middleware on `/notifications/*` endpoints. |
| **Mark-All-as-Read** | Flutter + Admin + Provider. |
| **Notification Preferences** | Per-user opt-out per type (promotion, system, etc.). |

### 6.8 Security Vulnerabilities & Architectural Risks
| Severity | Issue | Impact |
|----------|-------|--------|
| **Critical** | `/notifications/send` & `/notifications/history` have **no authentication** | Any caller can spam all users, enumerate notification history. |
| **High** | `notifications` table not in Supabase Realtime publication | Flutter uses PostgREST SSE — less resilient, no presence, no broadcast. |
| **High** | No device token table / FCM infrastructure | Push notifications impossible today. |
| **Medium** | No idempotency on admin notification send | Duplicate notifications on network retry. |
| **Medium** | No mark-all-as-read for users | UX gap vs admin/providers. |
| **Medium** | Provider notifications table exists but **no triggers populate it** | Dead schema. |
| **Low** | Missing composite index on `notifications(user_id, created_at DESC)` | Slow pagination for users with many notifications. |
| **Low** | Missing index on `notifications(user_id, is_read, created_at DESC)` | Slow unread count. |

### 6.9 Recommended Implementation Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                         BMee Notification Platform                          │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                             │
│  ┌──────────────┐    ┌──────────────┐    ┌──────────────┐                 │
│  │  Admin UI    │    │  Flutter App │    │ Provider UI  │                 │
│  │ (Compose)    │    │ (Receive)    │    │ (Receive)    │                 │
│  └──────┬───────┘    └──────┬───────┘    └──────┬───────┘                 │
│         │                   │                   │                          │
│         ▼                   ▼                   ▼                          │
│  ┌──────────────────────────────────────────────────────────────────┐     │
│  │                    API Gateway (Auth Middleware)                 │     │
│  │  POST /notifications/send  →  Validate admin JWT  →  Queue Job  │     │
│  │  GET  /notifications/history                                     │     │
│  └────────────────────────────┬────────────────────────────────────┘     │
│                               │                                           │
│         ┌─────────────────────┼─────────────────────┐                    │
│         ▼                     ▼                     ▼                    │
│  ┌─────────────┐      ┌─────────────┐       ┌─────────────┐             │
│  │  In-App     │      │  FCM Push   │       │  Provider   │             │
│  │  (Realtime) │      │  (Edge Fn)  │       │  (Realtime) │             │
│  └──────┬──────┘      └──────┬──────┘       └──────┬──────┘             │
│         │                    │                     │                      │
│         ▼                    ▼                     ▼                      │
│  ┌──────────────────────────────────────────────────────────────────┐     │
│  │                    Supabase Database                             │     │
│  │  notifications          admin_notifications   provider_notifications│     │
│  │  user_devices (NEW)     notification_deliveries (NEW)             │     │
│  └──────────────────────────────────────────────────────────────────┘     │
│                                                                             │
└─────────────────────────────────────────────────────────────────────────────┘
```

**Key Design Decisions:**
1. **In-App Realtime:** Supabase Realtime on `notifications` table (filter `user_id=eq.<uid>`). Flutter holds persistent `RealtimeChannel` in a singleton service.
2. **FCM Delivery:** Supabase Edge Function (`send-push-notification`) called asynchronously after in-app insert. Uses Firebase Admin SDK (HTTP v1) with service account JSON stored as Supabase Secret.
3. **Device Tokens:** New table `user_devices` with RLS `user_id = auth.uid()`. Flutter registers token on login/foreground; Edge Function reads tokens for target users.
4. **Targeting:** Admin API accepts `audience: 'all' | 'active' | 'inactive' | 'user_ids' | 'topic'`. Topic = FCM topic (e.g., `global_announcements`).
5. **Deduplication:** Admin API requires `idempotency_key` (client-generated UUID). Edge Function tracks FCM `message_id` in `notification_deliveries`.
6. **Retry:** Edge Function implements exponential backoff (max 3 retries) for FCM 5xx / quota errors. 4xx `UNREGISTERED` → mark token revoked.
7. **Cleanup:** Daily scheduled Edge Function revokes tokens older than 90 days with no successful delivery.

### 6.10 Ordered Implementation Plan

| Phase | Step | Files / Migrations | Description |
|-------|------|-------------------|-------------|
| **0** | **Secure Admin API** | `services/api/src/index.ts` | Add JWT auth middleware (verify `Authorization: Bearer <admin_jwt>`). Validate admin role via `supabaseAdmin.auth.admin.getUserById()`. Return 401/403. |
| **0** | **Idempotency on Send** | `services/api/src/index.ts` | Require `idempotency_key` in request body. Check `notification_idempotency_keys` table (NEW) before insert. |
| **1** | **DB: Realtime Publication** | New migration `20261118_add_notifications_to_realtime.sql` | `ALTER PUBLICATION supabase_realtime ADD TABLE notifications;` |
| **1** | **DB: Indexes** | Same migration | `CREATE INDEX idx_notifications_user_created ON notifications(user_id, created_at DESC);`<br>`CREATE INDEX idx_notifications_user_unread ON notifications(user_id, is_read, created_at DESC);` |
| **1** | **DB: user_devices Table** | New migration `20261118_create_user_devices_table.sql` | `user_devices(id uuid PK, user_id uuid REFERENCES users, fcm_token text, platform text, app_version text, last_used_at timestamptz, revoked_at timestamptz, created_at timestamptz default now())`<br>RLS: `user_id = auth.uid()`<br>Unique index on `(user_id, fcm_token)` |
| **1** | **DB: notification_deliveries Table** | New migration `20261118_create_notification_deliveries_table.sql` | `notification_deliveries(id bigserial PK, notification_id uuid REFERENCES notifications, device_id uuid REFERENCES user_devices, fcm_message_id text, status text CHECK (status IN ('pending','sent','delivered','failed','revoked')), sent_at timestamptz, delivered_at timestamptz, error text)`<br>RLS: via join to `notifications.user_id = auth.uid()` |
| **2** | **Flutter: Firebase Setup** | `pubspec.yaml`, `android/app/build.gradle.kts`, `ios/Podfile`, `android/app/google-services.json`, `ios/Runner/GoogleService-Info.plist`, `lib/main.dart`, `lib/services/fcm_service.dart` (NEW) | Add `firebase_core`, `firebase_messaging`, `flutter_local_notifications`. Configure native projects. Initialize in `main.dart` before `runApp()`. Create `FcmService` singleton: request permission, get token, upload to `user_devices` via RPC, handle foreground/background/terminated messages, show local notification. |
| **2** | **Flutter: Realtime Migration** | `lib/shared/providers/providers.dart`, `lib/services/notification_realtime_service.dart` (NEW) | Replace `notificationsProvider` PostgREST `.stream()` with `SupabaseRealtimeChannel` subscription in a long-lived service. Keep same Riverpod API for UI. |
| **2** | **Flutter: Mark-All-as-Read** | `lib/shared/providers/providers.dart`, `lib/features/home/screens/notifications_screen.dart` | Add `markAllNotificationsAsRead(ref)` → `UPDATE notifications SET is_read=true WHERE user_id=... AND is_read=false` + invalidate. Add "Mark all read" button in UI. |
| **3** | **Edge Function: FCM Delivery** | `supabase/functions/send-push-notification/index.ts` (NEW), `supabase/config.toml` | `verify_jwt = true`. Input: `notification_id`, `target_user_ids[]` or `topic`. Lookup tokens from `user_devices` (non-revoked). Call FCM HTTP v1 (batch up to 500). Write `notification_deliveries` rows. Handle 4xx/5xx. |
| **3** | **Edge Function: Token Management** | `supabase/functions/register-device-token/index.ts` (NEW), `supabase/functions/revoke-device-token/index.ts` (NEW) | Upsert/soft-delete in `user_devices`. Called by Flutter on token refresh / logout. |
| **3** | **Admin API: Trigger Push** | `services/api/src/index.ts` | After successful `notifications` insert, POST to Edge Function `send-push-notification` (async, fire-and-forget or queue). |
| **4** | **Provider Notifications: Triggers** | New migration `20261118_provider_notifications_sync.sql` | Create `provider_notify()` trigger function + attach to `bookings`, `reviews`, `service_provider_services`, etc. Mirror admin pattern. |
| **4** | **Scheduled: Token Cleanup** | `supabase/functions/cleanup-expired-tokens/index.ts` (NEW), `supabase/config.toml`, cron job | Daily: find `user_devices` with `last_used_at < now() - 90 days` AND no successful delivery in 30 days → set `revoked_at = now()`. |
| **4** | **Scheduled: Delivery Retry** | `supabase/functions/retry-failed-deliveries/index.ts` (NEW) | Every 15 min: find `notification_deliveries` with `status='failed'` and `retry_count < 3` → re-send via FCM. |
| **5** | **Rich Notifications** | `supabase/functions/send-push-notification/index.ts`, Flutter `FcmService` | Add `image_url`, `action_route`, `action_buttons[]` to `notifications` table (NEW columns). FCM payload includes `data` for navigation. Flutter parses and routes. |
| **5** | **Preferences** | `user_notification_preferences` table (NEW), Flutter settings screen | Per-user opt-out per `type` (promotion, system, etc.). Admin API respects prefs. |

---

## 7. Verified vs. Assumed Findings

| Finding | Status | Evidence |
|---------|--------|----------|
| Three notification tables exist | ✅ Verified | Migrations + schema dump |
| `notifications` uses PostgREST `.stream()` | ✅ Verified | `providers.dart:1445–1449` |
| `notifications` NOT in Supabase Realtime | ✅ Verified | `config.toml` + migration `20260719b_payments_lifecycle.sql` |
| Admin API has no auth | ✅ Verified | `services/api/src/index.ts:301–420` |
| No Firebase dependencies | ✅ Verified | `pubspec.yaml`, `build.gradle.kts`, `Podfile` |
| No device token column | ✅ Verified | `users` table schema |
| Provider notifications triggers missing | ✅ Verified | No migration found |
| Admin notifications auto-populated | ✅ Verified | `20260912_admin_notifications_sync.sql` |
| Duplicate prevention on provider table | ✅ Verified | Unique index in `20261112000000_provider_notifications_table.sql` |
| No mark-all-as-read for users | ✅ Verified | No code in Flutter providers |
| FCM HTTP v1 required (legacy deprecated) | ⚠️ Assumed | Industry standard as of 2024 |
| Supabase Realtime preferred over PostgREST SSE | ⚠️ Assumed | Better reconnection, presence, broadcast |
| Admin JWT available for API auth | ⚠️ Assumed | Admin dashboard uses Supabase Auth |

---

## 8. Conclusion

The current notification system is **in-app only**, built on PostgREST streaming, with a separate admin notification system auto-populated by DB triggers. **No push notification (FCM) infrastructure exists.** The admin notification API is **critically unsecured** (no auth). The provider notification schema exists but is **unpopulated**.

**Immediate priorities:**
1. Secure `/notifications/*` API endpoints with admin JWT verification.
2. Add `notifications` to Supabase Realtime publication.
3. Add missing indexes for performance.

**Then proceed with FCM implementation** following the phased plan above, ensuring each phase is tested before the next. The existing in-app notification UI, badge count, and navigation logic can be preserved with minimal changes — only the underlying streaming mechanism and mark-read flow need updates to support the new architecture.

---

*End of Audit Report*