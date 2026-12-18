import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/models/models.dart' as models;
import '../../providers/auth_provider.dart' show authProvider;

const MethodChannel _appBadgeChannel =
    MethodChannel('com.bme.beloli/app_badge');

class NotificationRealtimeService {
  static final NotificationRealtimeService _instance = NotificationRealtimeService._internal();
  factory NotificationRealtimeService() => _instance;
  NotificationRealtimeService._internal();

  final SupabaseClient _supabase = Supabase.instance.client;
  RealtimeChannel? _channel;
  final StreamController<List<models.Notification>> _controller = StreamController.broadcast();
  String? _currentUserId;
  bool _isSubscribed = false;
  int _subscriptionGeneration = 0;

  Stream<List<models.Notification>> get stream => _controller.stream;

  Future<void> _syncAppBadgeCount(List<models.Notification> notifications) async {
    if (!Platform.isIOS) return;

    final unreadCount = notifications.where((notification) => !notification.isRead).length;
    try {
      await _appBadgeChannel.invokeMethod<void>(
        'setBadge',
        {'count': unreadCount},
      );
      debugPrint('iOS app badge synchronized: $unreadCount unread notifications');
    } catch (e) {
      debugPrint('Failed to synchronize iOS app badge: $e');
    }
  }

  void subscribe(String userId) {
    // If already subscribed for the same user, just trigger a fresh fetch
    // (e.g., after provider invalidation for retry). Do not create duplicate
    // Realtime channels.
    if (_isSubscribed && _currentUserId == userId) {
      debugPrint('Already subscribed for user: $userId, triggering refresh');
      _triggerRefresh(userId);
      return;
    }

    // Unsubscribe from previous user (if any) and increment generation
    // to invalidate any in-flight refresh operations for the old user.
    unsubscribe();
    _currentUserId = userId;
    _subscriptionGeneration++;
    final currentGeneration = _subscriptionGeneration;

    debugPrint('Subscribing to notifications for user: $userId (generation: $currentGeneration)');

    // Fetch initial notifications immediately, independent of Realtime.
    _fetchAndEmitInitialNotifications(userId, currentGeneration);

    // Set up Realtime subscription for subsequent changes.
    _setupRealtimeSubscription(userId, currentGeneration);
  }

  /// Triggers a fresh notifications fetch for the currently subscribed user.
  /// Used when the provider is invalidated (e.g., user taps Retry).
  /// Does NOT increment generation - generation only changes on account switch.
  void refresh() {
    if (_currentUserId == null) {
      debugPrint('Cannot refresh: no current user');
      return;
    }
    debugPrint('Manual refresh requested for user: $_currentUserId');
    _triggerRefresh(_currentUserId!);
  }

  void _triggerRefresh(String userId) {
    // Use the CURRENT generation, do not increment.
    // Generation only increments on unsubscribe (account switch).
    final currentGeneration = _subscriptionGeneration;
    _fetchAndEmitInitialNotifications(userId, currentGeneration);
  }

  Future<void> _fetchAndEmitInitialNotifications(String userId, int generation) async {
    try {
      final response = await _supabase
          .from('notifications')
          .select()
          .eq('user_id', userId)
          .order('created_at', ascending: false);

      // Check if this subscription is still current (user hasn't switched).
      if (generation != _subscriptionGeneration) {
        debugPrint('Discarding stale initial fetch for user: $userId (generation: $generation, current: $_subscriptionGeneration)');
        return;
      }

      final notifications = response
          .map((json) => models.Notification.fromJson(json))
          .toList();

      await _syncAppBadgeCount(notifications);

      if (!_controller.isClosed) {
        _controller.add(notifications);
        debugPrint('Emitted initial ${notifications.length} notifications for user: $userId');
      }
    } catch (e, stack) {
      debugPrint('Failed to fetch initial notifications for user $userId: $e\n$stack');
      // Propagate error through the stream so UI can show error state.
      if (!_controller.isClosed && generation == _subscriptionGeneration) {
        _controller.addError(e, stack);
      }
    }
  }

  void _setupRealtimeSubscription(String userId, int generation) {
    _channel = _supabase.channel('notifications:$userId');

    _channel!
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'notifications',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: userId,
          ),
          callback: (payload) {
            debugPrint('Realtime INSERT: ${payload.newRecord}');
            _refreshNotifications(userId);
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'notifications',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: userId,
          ),
          callback: (payload) {
            debugPrint('Realtime UPDATE: ${payload.newRecord}');
            _refreshNotifications(userId);
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: 'notifications',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: userId,
          ),
          callback: (payload) {
            debugPrint('Realtime DELETE: ${payload.oldRecord}');
            _refreshNotifications(userId);
          },
        )
        .subscribe((status, error) {
          if (error != null) {
            debugPrint('Realtime subscription error for user $userId: $error');
            // Do not block initial fetch on Realtime errors.
          } else {
            debugPrint('Realtime subscription status for user $userId: $status');
            if (status == RealtimeSubscribeStatus.subscribed) {
              _isSubscribed = true;
            }
          }
        });
  }

  Future<void> _refreshNotifications(String userId) async {
    // Read the current generation at call time, not capture time.
    // This ensures Realtime events are not discarded by concurrent refreshes.
    final currentGeneration = _subscriptionGeneration;

    try {
      final response = await _supabase
          .from('notifications')
          .select()
          .eq('user_id', userId)
          .order('created_at', ascending: false);

      // Discard stale results if the user has switched since this refresh started.
      if (currentGeneration != _subscriptionGeneration) {
        debugPrint('Discarding stale refresh for user: $userId (generation: $currentGeneration, current: $_subscriptionGeneration)');
        return;
      }

      final notifications = response
          .map((json) => models.Notification.fromJson(json))
          .toList();

      await _syncAppBadgeCount(notifications);

      if (!_controller.isClosed) {
        _controller.add(notifications);
      }
    } catch (e, stack) {
      debugPrint('Failed to refresh notifications for user $userId: $e\n$stack');
      // Propagate error only if this is still the current subscription.
      if (!_controller.isClosed && currentGeneration == _subscriptionGeneration) {
        _controller.addError(e, stack);
      }
    }
  }

  void unsubscribe() {
    // Clear the previous account's icon badge immediately on sign-out/account switch.
    if (Platform.isIOS) {
      unawaited(_appBadgeChannel.invokeMethod<void>('setBadge', {'count': 0}).catchError((error) {
        debugPrint('Failed to clear iOS app badge: $error');
      }));
    }
    if (_channel != null) {
      _supabase.removeChannel(_channel!);
      _channel = null;
    }
    _isSubscribed = false;
    _currentUserId = null;
    // Increment generation to invalidate any in-flight operations.
    _subscriptionGeneration++;
  }

  void dispose() {
    unsubscribe();
    _controller.close();
  }
}

final notificationRealtimeServiceProvider = Provider<NotificationRealtimeService>((ref) {
  return NotificationRealtimeService();
});

final notificationsProvider = StreamProvider<List<models.Notification>>((ref) {
  final realtimeService = ref.watch(notificationRealtimeServiceProvider);
  final authState = ref.watch(authProvider);

  if (authState.user == null) {
    realtimeService.unsubscribe();
    return const Stream.empty();
  }

  // Subscribe or refresh depending on whether we're already subscribed to this user.
  realtimeService.subscribe(authState.user!.id);
  return realtimeService.stream;
});

final unreadNotificationsCountProvider = StreamProvider<int>((ref) {
  final realtimeService = ref.watch(notificationRealtimeServiceProvider);
  final authState = ref.watch(authProvider);

  if (authState.user == null) {
    realtimeService.unsubscribe();
    return const Stream.empty();
  }

  // Subscribe for the current user. If already subscribed, this triggers a refresh.
  realtimeService.subscribe(authState.user!.id);
  return realtimeService.stream.map((notifications) {
    return notifications.where((n) => !n.isRead).length;
  });
});

Future<void> markNotificationAsRead(String notificationId, WidgetRef ref) async {
  try {
    await Supabase.instance.client
        .from('notifications')
        .update({'is_read': true})
        .eq('id', notificationId);
    // Trigger refresh on both providers to update UI.
    ref.invalidate(notificationsProvider);
    ref.invalidate(unreadNotificationsCountProvider);
  } catch (e) {
    debugPrint('Error marking notification as read: $e');
  }
}

Future<void> markAllNotificationsAsRead(WidgetRef ref) async {
  try {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return;

    await Supabase.instance.client
        .from('notifications')
        .update({'is_read': true})
        .eq('user_id', user.id)
        .eq('is_read', false);

    // Trigger refresh on both providers to update UI.
    ref.invalidate(notificationsProvider);
    ref.invalidate(unreadNotificationsCountProvider);
  } catch (e) {
    debugPrint('Error marking all notifications as read: $e');
  }
}