import 'dart:async';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../firebase_options.dart';
import '../main.dart' as main_app;

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(
  RemoteMessage message,
) async {
  // Use the same Firebase options as the foreground app.
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }

  debugPrint(
    'Background message received: ${message.messageId}',
  );
}

class NotificationService {
  static final NotificationService _instance =
      NotificationService._internal();

  factory NotificationService() => _instance;

  NotificationService._internal();

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final DeviceInfoPlugin _deviceInfo = DeviceInfoPlugin();
  final SupabaseClient _supabase = Supabase.instance.client;
  final Uuid _uuid = const Uuid();

  String? _deviceId;
  String? _fcmToken;

  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;
  StreamSubscription<AuthState>? _authSubscription;
  StreamSubscription<RemoteMessage>? _openedMessageSubscription;

  Future<void>? _initializationFuture;
  bool _isInitialized = false;
  bool _isForeground = true;
  bool _registrationInProgress = false;

  // Prevent duplicate presentation when FCM and Supabase Realtime deliver
  // the same notification.
  final Map<String, DateTime> _recentlyHandledNotifications = {};

  static const Duration _handledNotificationTtl =
      Duration(minutes: 5);

  static const int _apnsTokenAttempts = 15;
  static const Duration _apnsRetryDelay = Duration(seconds: 1);

  bool get isInitialized => _isInitialized;

  /// Initializes device information, notification handlers and local
  /// notifications. The app UI should not await this method before runApp().
  Future<void> initialize() {
    if (_isInitialized) {
      return Future<void>.value();
    }

    // Reuse an in-progress initialization if initialize() is called twice.
    return _initializationFuture ??= _initialize();
  }

  Future<void> _initialize() async {
    debugPrint('PUSH DEBUG: Notification initialization started');

    // Register auth listener FIRST, before any async operations.
    // This ensures we catch initialSession and any auth changes during init.
    _authSubscription ??= _supabase.auth.onAuthStateChange.listen((authState) {
      debugPrint(
        'PUSH DEBUG: Auth event=${authState.event}, '
        'session=${authState.session != null}, '
        'tokenAvailable=${_fcmToken != null}',
      );

      // Handle events where a valid session becomes available.
      if (authState.session != null &&
          (authState.event == AuthChangeEvent.signedIn ||
              authState.event == AuthChangeEvent.initialSession)) {
        debugPrint('PUSH DEBUG: Session available, attempting device registration');
        if (_fcmToken != null) {
          unawaited(_registerDevice());
        } else {
          debugPrint('PUSH DEBUG: FCM token not yet available, registration will occur when token arrives');
        }
      }

      // When user signs out, revoke the device for the previous user.
      if (authState.event == AuthChangeEvent.signedOut) {
        debugPrint('PUSH DEBUG: User signed out, revoking device');
        unawaited(revokeDevice());
      }
    });

    try {
      await _initializeDeviceId();
      await _initializeLocalNotifications();
      await _initializeFirebaseMessaging();

      // Register immediately if a session and token already exist.
      // The auth listener above handles initialSession, but we call this
      // as a fallback in case the listener hasn't fired yet.
      await _registerDevice();

      _isInitialized = true;
      debugPrint('NotificationService initialized successfully');
    } catch (e, stack) {
      debugPrint(
        'NotificationService initialization failed: $e\n$stack',
      );
    } finally {
      // Allow a later retry if initialization failed before completion.
      if (!_isInitialized) {
        _initializationFuture = null;
      }
    }
  }

  /// Check whether a notification was handled recently.
  bool wasRecentlyHandled(String notificationId) {
    final timestamp = _recentlyHandledNotifications[notificationId];

    if (timestamp == null) {
      return false;
    }

    if (DateTime.now().difference(timestamp) >
        _handledNotificationTtl) {
      _recentlyHandledNotifications.remove(notificationId);
      return false;
    }

    return true;
  }

  /// Mark a notification as handled and remove expired entries.
  void markAsHandled(String notificationId) {
    _recentlyHandledNotifications[notificationId] = DateTime.now();

    final cutoff =
        DateTime.now().subtract(_handledNotificationTtl);

    _recentlyHandledNotifications.removeWhere(
      (_, timestamp) => timestamp.isBefore(cutoff),
    );
  }

  Future<void> _initializeDeviceId() async {
    try {
      if (Platform.isAndroid) {
        final androidInfo = await _deviceInfo.androidInfo;
        _deviceId = androidInfo.id;
      } else if (Platform.isIOS) {
        final iosInfo = await _deviceInfo.iosInfo;
        _deviceId = iosInfo.identifierForVendor;
      } else {
        _deviceId = _uuid.v4();
      }

      // identifierForVendor can rarely be null.
      _deviceId ??= _uuid.v4();

      debugPrint('Device ID: $_deviceId');
    } catch (e) {
      debugPrint('Failed to get device ID: $e');
      _deviceId = _uuid.v4();
    }
  }

  Future<void> _initializeFirebaseMessaging() async {
    debugPrint('PUSH DEBUG: Starting Firebase Messaging initialization');

    // Register the background handler before using Firebase Messaging.
    FirebaseMessaging.onBackgroundMessage(
      _firebaseMessagingBackgroundHandler,
    );

    // Attach listeners before requesting permissions or retrieving tokens.
    _messageSubscription ??=
        FirebaseMessaging.onMessage.listen((message) {
      unawaited(_handleForegroundMessage(message));
    });

    _openedMessageSubscription ??=
        FirebaseMessaging.onMessageOpenedApp.listen(
      _handleBackgroundMessageTap,
    );

    debugPrint('PUSH DEBUG: Requesting notification permission');

    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
      announcement: false,
      carPlay: false,
      criticalAlert: false,
    );

    debugPrint(
      'Notification permission: ${settings.authorizationStatus}',
    );
    debugPrint('PUSH DEBUG: Permission request completed');

    if (Platform.isIOS) {
      final iosSettings = await _messaging.getNotificationSettings();
      debugPrint(
        'PUSH DEBUG: iOS runtime notification settings: '
        'authorizationStatus=${iosSettings.authorizationStatus}, '
        'sound=${iosSettings.sound}, alert=${iosSettings.alert}, '
        'badge=${iosSettings.badge}, lockScreen=${iosSettings.lockScreen}, '
        'notificationCenter=${iosSettings.notificationCenter}',
      );
    }

    if (settings.authorizationStatus ==
        AuthorizationStatus.denied) {
      debugPrint(
        'Notification permission denied; token retrieval skipped',
      );
      return;
    }

    // Configure foreground notification presentation for iOS.
    // This makes iOS display banner, badge, and sound when app is in foreground.
    if (Platform.isIOS) {
      debugPrint('PUSH DEBUG: Setting foreground notification presentation options');
      await _messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );
    }

    // On iOS, wait for APNs registration before asking Firebase for an FCM
    // token. This wait is bounded so it cannot hold up app startup forever.
    if (Platform.isIOS) {
      debugPrint('PUSH DEBUG: Starting APNs token retrieval');

      String? apnsToken;

      for (var attempt = 1;
          attempt <= _apnsTokenAttempts;
          attempt++) {
        try {
          apnsToken = await _messaging.getAPNSToken();
        } catch (e) {
          debugPrint(
            'PUSH DEBUG: APNs token check failed on attempt '
            '$attempt: $e',
          );
        }

        if (apnsToken != null && apnsToken.isNotEmpty) {
          break;
        }

        debugPrint(
          'Waiting for APNs registration '
          '($attempt/$_apnsTokenAttempts)',
        );

        if (attempt < _apnsTokenAttempts) {
          await Future.delayed(_apnsRetryDelay);
        }
      }

      if (apnsToken == null || apnsToken.isEmpty) {
        debugPrint(
          'APNs token unavailable after '
          '$_apnsTokenAttempts attempts. FCM token retrieval '
          'will be retried when retryPushRegistration() is called.',
        );
        return;
      }

      debugPrint('APNs registration completed');
    }

    await _retrieveFcmToken();

    debugPrint('PUSH DEBUG: Checking initial message');

    try {
      final initialMessage = await _messaging.getInitialMessage();

      debugPrint('PUSH DEBUG: Initial message check completed');

      if (initialMessage != null) {
        _handleTerminatedAppMessage(initialMessage);
      }
    } catch (e, stack) {
      debugPrint(
        'Failed to retrieve initial notification message: $e\n$stack',
      );
    }
  }

  Future<void> _retrieveFcmToken() async {
    debugPrint('PUSH DEBUG: Requesting FCM token');

    try {
      final token = await _messaging.getToken();

      if (token == null || token.isEmpty) {
        debugPrint('FCM token is unavailable');
        return;
      }

      _fcmToken = token;
      debugPrint('FCM token retrieved successfully');

      try {
        await _registerDevice();
      } catch (e) {
        // _registerDevice logs the error; we just avoid crashing here.
        debugPrint('Device registration failed after FCM token retrieval: $e');
      }
    } catch (e, stack) {
      debugPrint('FCM token retrieval failed: $e\n$stack');
    }

    // Listen for token rotation once. The new token must replace the old one
    // in the user's registered device record.
    _tokenSubscription ??=
        _messaging.onTokenRefresh.listen((newToken) {
      if (newToken.isEmpty) {
        return;
      }

      debugPrint('FCM token refreshed');
      _fcmToken = newToken;
      unawaited(_registerDevice().catchError((e) {
        debugPrint('Device registration failed after token refresh: $e');
      }));
    });
  }

  /// Can be called again if APNs was not ready during initial startup.
  /// It is also useful when testing on a simulator or physical iPhone.
  Future<void> retryPushRegistration() async {
    debugPrint('PUSH DEBUG: Retrying push registration');

    if (Platform.isIOS) {
      try {
        final apnsToken = await _messaging.getAPNSToken();

        if (apnsToken == null || apnsToken.isEmpty) {
          debugPrint('APNs token is still unavailable');
          return;
        }

        debugPrint('APNs token is now available');
      } catch (e) {
        debugPrint('APNs token retry failed: $e');
        return;
      }
    }

    await _retrieveFcmToken();
  }

  Future<void> _initializeLocalNotifications() async {
    debugPrint('PUSH DEBUG: Initializing local notifications');

    const androidInit =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const iosInit = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const initSettings = InitializationSettings(
      android: androidInit,
      iOS: iosInit,
    );

    await _localNotifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _onNotificationTap,
    );

    await _createNotificationChannels();

    debugPrint('PUSH DEBUG: Local notifications initialized');
  }

  Future<void> _createNotificationChannels() async {
    if (!Platform.isAndroid) {
      return;
    }

    const defaultChannel = AndroidNotificationChannel(
      'default_channel',
      'Default Notifications',
      description: 'General app notifications',
      importance: Importance.high,
      playSound: true,
      enableVibration: true,
    );

    await _localNotifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(defaultChannel);

    const promoChannel = AndroidNotificationChannel(
      'promo_channel',
      'Promotional Notifications',
      description: 'Promotional offers and announcements',
      importance: Importance.high,
      playSound: true,
      enableVibration: true,
    );

    await _localNotifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(promoChannel);
  }

  void _onNotificationTap(NotificationResponse response) {
    debugPrint('Notification tapped: ${response.payload}');

    final payload = response.payload;
    if (payload == null || payload.isEmpty) {
      return;
    }

    try {
      final data =
          Uri.parse('bmnotif://?$payload').queryParameters;

      final notificationId = data['notification_id'];
      if (notificationId != null) {
        unawaited(_trackNotificationOpen(notificationId));
      }

      _navigateFromData(data);
    } catch (e) {
      debugPrint('Failed to parse notification payload: $e');
    }
  }

  Future<void> _trackNotificationOpen(
    String notificationId,
  ) async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) {
        return;
      }

      await _supabase.rpc(
        'track_notification_open',
        params: {
          'p_notification_id': notificationId,
          'p_user_id': user.id,
        },
      );

      debugPrint('Tracked notification open: $notificationId');
    } catch (e) {
      debugPrint('Failed to track notification open: $e');
    }
  }

  void _navigateFromData(Map<String, dynamic> data) {
    final type = data['type'] as String?;
    final bookingId = data['booking_id'] as String?;
    final orderId =
        (data['order_id'] ?? data['orderId']) as String?;

    if (type == null) {
      return;
    }

    final context = main_app.navigatorKey.currentContext;
    if (context == null) {
      debugPrint(
        'Cannot navigate from notification: navigator context unavailable',
      );
      return;
    }

    switch (type) {
      case 'booking':
        if (bookingId != null) {
          context.go('/bookings?bookingId=$bookingId');
        }
        break;

      case 'order':
      case 'product_order':
        if (orderId != null && orderId.isNotEmpty) {
          context.go(
            '/product-confirmation?orderId=$orderId',
          );
        } else {
          context.go('/product-orders');
        }
        break;

      case 'payment':
        context.go('/bookings');
        break;

      case 'review':
        if (bookingId != null) {
          context.go('/rating?bookingId=$bookingId');
        }
        break;

      case 'promotion':
        context.go('/services');
        break;

      case 'system':
        context.go('/notifications');
        break;

      default:
        if (orderId != null && orderId.isNotEmpty) {
          context.go(
            '/product-confirmation?orderId=$orderId',
          );
        } else {
          context.go('/notifications');
        }
    }
  }

  Future<void> _handleForegroundMessage(
    RemoteMessage message,
  ) async {
    debugPrint(
      'Foreground message received: ${message.messageId}',
    );
    debugPrint('Data: ${message.data}');
    debugPrint(
      'Notification: ${message.notification?.title} - '
      '${message.notification?.body}',
    );

    final notificationId =
        message.data['notification_id'] as String?;

    if (notificationId != null &&
        wasRecentlyHandled(notificationId)) {
      debugPrint(
        'Suppressing duplicate FCM notification: $notificationId',
      );
      return;
    }

    if (!_shouldSuppressSystemNotification(message)) {
      await _showLocalNotification(message);
    }

    if (notificationId != null) {
      markAsHandled(notificationId);
    }
  }

  bool _shouldSuppressSystemNotification(
    RemoteMessage message,
  ) {
    // On iOS, suppress local notification to avoid duplicate with system banner.
    // iOS will present the notification via setForegroundNotificationPresentationOptions.
    // On Android, continue using flutter_local_notifications.
    return Platform.isIOS;
  }

  Future<void> _showLocalNotification(
    RemoteMessage message,
  ) async {
    final notification = message.notification;
    final data = message.data;

    final channel = data['type'] == 'promotion'
        ? 'promo_channel'
        : 'default_channel';

    final imageUrl = data['image_url'] as String?;

    ByteArrayAndroidBitmap? largeIcon;

    // Images are used only by Android notification styling.
    if (Platform.isAndroid &&
        imageUrl != null &&
        imageUrl.isNotEmpty) {
      largeIcon = await _downloadImage(imageUrl);
    }

    final BigPictureStyleInformation? styleInfo =
        largeIcon == null
            ? null
            : BigPictureStyleInformation(
                largeIcon,
                largeIcon: largeIcon,
                contentTitle: notification?.title ?? '',
                summaryText: notification?.body ?? '',
              );

    final androidDetails = AndroidNotificationDetails(
      channel,
      channel == 'promo_channel'
          ? 'Promotional Notifications'
          : 'Default Notifications',
      channelDescription: channel == 'promo_channel'
          ? 'Promotional offers and announcements'
          : 'General app notifications',
      importance: Importance.high,
      priority: Priority.high,
      showWhen: true,
      enableVibration: true,
      playSound: true,
      largeIcon: largeIcon,
      styleInformation: styleInfo,
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    final payload = _buildPayload(data);

    await _localNotifications.show(
      message.messageId?.hashCode ??
          DateTime.now().millisecondsSinceEpoch,
      notification?.title,
      notification?.body,
      details,
      payload: payload,
    );
  }

  Future<ByteArrayAndroidBitmap?> _downloadImage(
    String url,
  ) async {
    try {
      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        return ByteArrayAndroidBitmap(response.bodyBytes);
      }
    } catch (e) {
      debugPrint('Failed to download notification image: $e');
    }

    return null;
  }

  String _buildPayload(Map<String, dynamic> data) {
    return data.entries
        .map(
          (entry) =>
              '${Uri.encodeComponent(entry.key)}='
              '${Uri.encodeComponent(entry.value.toString())}',
        )
        .join('&');
  }

  Future<void> _registerDevice() async {
    // Guard against concurrent registration attempts.
    if (_registrationInProgress) {
      debugPrint('Device registration already in progress, skipping');
      return;
    }

    if (_deviceId == null || _fcmToken == null) {
      debugPrint(
        'Cannot register device: missing deviceId or FCM token',
      );
      return;
    }

    // Always use the CURRENT authenticated user, not a stale reference.
    final user = _supabase.auth.currentUser;

    if (user == null) {
      debugPrint(
        'No authenticated user; device registration will wait for sign-in',
      );
      return;
    }

    _registrationInProgress = true;
    try {
      final packageInfo = await PackageInfo.fromPlatform();

      String? deviceModel;
      String? osVersion;

      if (Platform.isAndroid) {
        final androidInfo = await _deviceInfo.androidInfo;
        deviceModel =
            '${androidInfo.brand} ${androidInfo.model}';
        osVersion =
            'Android ${androidInfo.version.release}';
      } else if (Platform.isIOS) {
        final iosInfo = await _deviceInfo.iosInfo;
        deviceModel = iosInfo.model;
        osVersion = 'iOS ${iosInfo.systemVersion}';
      }

      debugPrint('PUSH DEBUG: Calling upsert_user_device');
      debugPrint('PUSH DEBUG: Device ID=$_deviceId');
      debugPrint('PUSH DEBUG: Platform=${Platform.isAndroid ? 'android' : 'ios'}');

      await _supabase.rpc(
        'upsert_user_device',
        params: {
          'p_user_id': user.id,
          'p_device_id': _deviceId!,
          'p_fcm_token': _fcmToken!,
          'p_platform': Platform.isAndroid ? 'android' : 'ios',
          'p_app_version': packageInfo.version,
          'p_device_model': deviceModel,
          'p_os_version': osVersion,
        },
      );

      debugPrint('Device registered successfully');
    } catch (e, stack) {
      // Log the actual error and allow a later retry.
      // Do NOT silently mark registration as successful.
      debugPrint('Failed to register device: $e\n$stack');
      rethrow;
    } finally {
      _registrationInProgress = false;
    }
  }

  Future<void> revokeDevice() async {
    if (_deviceId == null) {
      return;
    }

    final user = _supabase.auth.currentUser;
    if (user == null) {
      return;
    }

    try {
      await _supabase.rpc(
        'revoke_user_device',
        params: {
          'p_user_id': user.id,
          'p_device_id': _deviceId!,
        },
      );

      debugPrint('Device revoked successfully');
    } catch (e) {
      debugPrint('Failed to revoke device: $e');
    }
  }

  void _handleTerminatedAppMessage(
    RemoteMessage message,
  ) {
    debugPrint(
      'Terminated app message: ${message.messageId}',
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final data = message.data.cast<String, dynamic>();

      final notificationId =
          data['notification_id'] as String?;

      if (notificationId != null) {
        unawaited(_trackNotificationOpen(notificationId));
      }

      _navigateFromData(data);
    });
  }

  void _handleBackgroundMessageTap(
    RemoteMessage message,
  ) {
    debugPrint(
      'Background message tapped: ${message.messageId}',
    );

    final data = message.data.cast<String, dynamic>();
    final notificationId =
        data['notification_id'] as String?;

    if (notificationId != null) {
      unawaited(_trackNotificationOpen(notificationId));
    }

    // Avoid duplicate navigation if the same notification was handled.
    if (notificationId != null &&
        wasRecentlyHandled(notificationId)) {
      return;
    }

    if (notificationId != null) {
      markAsHandled(notificationId);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _navigateFromData(data);
    });
  }

  void setForegroundState(bool isForeground) {
    _isForeground = isForeground;
  }

  void dispose() {
    _tokenSubscription?.cancel();
    _messageSubscription?.cancel();
    _openedMessageSubscription?.cancel();
    _authSubscription?.cancel();
    _localNotifications.cancelAll();

    _tokenSubscription = null;
    _messageSubscription = null;
    _openedMessageSubscription = null;
    _authSubscription = null;
    _isInitialized = false;
    _initializationFuture = null;
  }
}
