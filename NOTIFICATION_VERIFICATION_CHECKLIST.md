# iOS and Android Notification Verification Checklist

## Prerequisites (User Must Provide)

### Android
- [ ] Place `google-services.json` in `apps/mobile/android/app/`
- [ ] Ensure package name matches: `com.example.beloli` (check `android/app/build.gradle.kts`)

### iOS
- [ ] Place `GoogleService-Info.plist` in `apps/mobile/ios/Runner/`
- [ ] Ensure bundle identifier matches: `com.example.beloli` (check `ios/Runner.xcodeproj/project.pbxproj`)

## Setup Steps

### 1. Install Dependencies
```bash
cd apps/mobile
flutter pub get
```

### 2. Configure Firebase (Generates real firebase_options.dart)
```bash
# Install flutterfire CLI if not installed
dart pub global activate flutterfire_cli

# Configure (select project, platforms)
flutterfire configure
```

### 3. iOS Pod Install
```bash
cd apps/mobile/ios
pod install
# Or use Flutter's built-in:
cd apps/mobile
flutter build ios --config-only
```

### 4. Set Supabase Edge Function Secrets
```bash
supabase secrets set FCM_PROJECT_ID=<your-project-id>
supabase secrets set FCM_CLIENT_EMAIL=<service-account-email>
supabase secrets set FCM_PRIVATE_KEY="<private-key-with-newlines>"
supabase secrets set CRON_SECRET=<secure-random-string>
```

### 5. Apply Database Migrations
```bash
supabase db push
```

### 6. Deploy Edge Functions
```bash
supabase functions deploy register-device-token
supabase functions deploy revoke-device-token
supabase functions deploy send-push-notification
supabase functions deploy retry-failed-deliveries
supabase functions deploy cleanup-expired-tokens
```

### 7. Create Supabase Cron Jobs
```bash
# Retry failed deliveries every 15 minutes
supabase cron create "retry-failed-deliveries" "*/15 * * * *" \
  --command "functions invoke retry-failed-deliveries --header 'Authorization: Bearer \$CRON_SECRET'"

# Cleanup expired tokens daily at 03:00 UTC
supabase cron create "cleanup-expired-tokens" "0 3 * * *" \
  --command "functions invoke cleanup-expired-tokens --header 'Authorization: Bearer \$CRON_SECRET'"
```

## Testing Checklist

### Android Testing
- [ ] Debug build: `flutter run --debug`
- [ ] Release build: `flutter run --release`
- [ ] Test foreground notification (app open)
- [ ] Test background notification (app in background)
- [ ] Test terminated notification (app killed)
- [ ] Test notification tap navigation
- [ ] Test notification deduplication (send same notification twice)
- [ ] Verify FCM token registration in Supabase `user_devices` table
- [ ] Verify delivery records in `notification_deliveries` table
- [ ] Test logout revokes device token

### iOS Testing
- [ ] Debug build: `flutter run --debug`
- [ ] Release build: `flutter run --release`
- [ ] Test foreground notification (app open)
- [ ] Test background notification (app in background)
- [ ] Test terminated notification (app killed)
- [ ] Test notification tap navigation
- [ ] Test notification deduplication
- [ ] Verify APNs token registration
- [ ] Verify delivery records
- [ ] Test logout revokes device token

### Cross-Platform
- [ ] Send test notification from Admin panel
- [ ] Verify notification appears in Notifications screen
- [ ] Verify real-time updates (Realtime subscription)
- [ ] Test notification read/unread status
- [ ] Test mark all as read
- [ ] Test notification grouping by date

## Expected Behavior

### Notification Flow
1. Admin creates notification via `/notifications/send` with idempotency key
2. API creates notification records in `notifications` table
3. API creates delivery records in `notification_deliveries` (status: pending)
4. `send-push-notification` worker (cron) claims pending deliveries
5. Worker sends via FCM, marks as `sent` with `fcm_message_id`
6. FCM delivers to device
7. App receives (foreground: local notification, background/terminated: system notification)
8. User taps → `_trackNotificationOpen` called → delivery marked `delivered`
9. Notification appears in Notifications screen via Realtime

### Deduplication
- FCM + Realtime can cause duplicate presentation
- App tracks recent `notification_id` (5 min TTL)
- If FCM notification arrives and was recently handled via Realtime, suppress local notification

### Delivery Tracking
- `notification_deliveries` table tracks: pending → claimed → sent → delivered/failed/revoked
- Exponential backoff retry (1min, 2min, 4min, 8min...)
- Max 3 attempts by default
- Invalid tokens (UNREGISTERED) → device revoked, delivery marked `revoked`

## Troubleshooting

### Android: FCM Token Not Registering
- Check `google-services.json` is in correct location
- Verify `applicationId` in `build.gradle.kts` matches Firebase project
- Check logcat for `FirebaseMessaging` errors

### iOS: APNs Not Working
- Verify `GoogleService-Info.plist` in `Runner/`
- Check `aps-environment` entitlement in Xcode
- Verify push notifications capability enabled
- Check `FirebaseApp.configure()` in `AppDelegate.swift`

### Notifications Not Appearing
- Check Supabase `notification_deliveries` table for status
- Check Edge Function logs: `supabase functions logs send-push-notification`
- Verify FCM credentials in Supabase secrets
- Check device token in `user_devices` table

### Duplicate Notifications
- Verify deduplication logic in `NotificationService._handleForegroundMessage`
- Check `_recentlyHandledNotifications` map TTL (5 min)
- Ensure `notification_id` is in FCM data payload

## Security Verification
- [ ] Admin API requires valid JWT with admin role
- [ ] Idempotency keys prevent duplicate sends
- [ ] Device registration requires user JWT
- [ ] Device revocation requires user JWT or FCM token
- [ ] Cron jobs require CRON_SECRET
- [ ] Service role key only used server-side
- [ ] RLS policies on `user_devices`, `notification_deliveries`, `notifications`