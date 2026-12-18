import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/providers/providers.dart';
import '../../../shared/models/models.dart' as models;

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notificationsAsync = ref.watch(notificationsProvider);
    final unreadCount = ref.watch(unreadNotificationsCountProvider).valueOrNull ?? 0;

    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
      ),
    );

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          "Notifications",
          style: AppFonts.poppins(fontWeight: FontWeight.w600),
        ),
        actions: [
          if (unreadCount > 0)
            TextButton(
              onPressed: () => markAllNotificationsAsRead(ref),
              child: Text(
                'Mark all read',
                style: AppFonts.poppins(
                  color: const Color(0xFF3B82F6),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_rounded),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/home');
            }
          },
        ),
      ),
      body: notificationsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => _buildErrorState(context, ref, error),
        data: (notifications) {
          if (notifications.isEmpty) {
            return _buildEmptyState();
          }

          return _buildNotificationsList(context, ref, notifications);
        },
      ),
    );
  }

  Widget _buildErrorState(BuildContext context, WidgetRef ref, Object error) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(24.w),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 64.sp,
              color: Colors.red[400],
            ),
            SizedBox(height: 16.h),
            Text(
              "Failed to load notifications",
              style: AppFonts.poppins(
                fontSize: 18.sp,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1E293B),
              ),
              textAlign: TextAlign.center,
            ),
            SizedBox(height: 8.h),
            Text(
              error.toString(),
              style: AppFonts.poppins(
                fontSize: 13.sp,
                color: Colors.grey[600],
              ),
              textAlign: TextAlign.center,
            ),
            SizedBox(height: 24.h),
            ElevatedButton.icon(
              onPressed: () {
                ref.invalidate(notificationsProvider);
                ref.invalidate(unreadNotificationsCountProvider);
              },
              icon: const Icon(Icons.refresh_rounded),
              label: Text(
                "Retry",
                style: AppFonts.poppins(fontWeight: FontWeight.w600),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF3B82F6),
                foregroundColor: Colors.white,
                padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 12.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12.r),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 120.w,
            height: 120.w,
            decoration: BoxDecoration(
              color: const Color(0xFF3B82F6).withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.notifications_none_rounded,
              size: 60,
              color: Color(0xFF3B82F6),
            ),
          ),
          SizedBox(height: 24.h),
          Text(
            "No notifications yet",
            style: AppFonts.poppins(
              fontSize: 20.sp,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1E293B),
            ),
          ),
          SizedBox(height: 8.h),
          Text(
            "We'll notify you when something arrives",
            style: AppFonts.poppins(
              fontSize: 14.sp,
              color: Colors.grey[600],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotificationsList(
    BuildContext context,
    WidgetRef ref,
    List<models.Notification> notifications,
  ) {
    // Group notifications by date
    final grouped = <String, List<models.Notification>>{};
    for (final notification in notifications) {
      final dateKey = DateFormat('yyyy-MM-dd').format(notification.createdAt);
      grouped.putIfAbsent(dateKey, () => []).add(notification);
    }

    final sortedDates = grouped.keys.toList()
      ..sort((a, b) => b.compareTo(a));

    return ListView.builder(
      itemCount: sortedDates.length,
      itemBuilder: (context, index) {
        final dateKey = sortedDates[index];
        final dateNotifications = grouped[dateKey]!;
        final date = DateTime.parse(dateKey);
        final dateLabel = _getDateLabel(date);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 12.h),
              child: Text(
                dateLabel,
                style: AppFonts.poppins(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey[600],
                ),
              ),
            ),
            ...dateNotifications.asMap().entries.map((entry) {
              final notification = entry.value;
              return _buildNotificationItem(context, ref, notification);
            }),
          ],
        );
      },
    );
  }

  String _getDateLabel(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final notificationDay = DateTime(date.year, date.month, date.day);

    if (notificationDay == today) {
      return 'Today';
    } else if (notificationDay == yesterday) {
      return 'Yesterday';
    } else {
      return DateFormat('MMM d, yyyy').format(date);
    }
  }

  Widget _buildNotificationItem(
    BuildContext context,
    WidgetRef ref,
    models.Notification notification,
  ) {
    final isRead = notification.isRead;
    final title = notification.title;
    final message = notification.message;
    final type = notification.type;
    final createdAt = notification.createdAt;

    return GestureDetector(
      onTap: () async {
        await markNotificationAsRead(notification.id, ref);
        
        // Track notification open for delivery analytics
        try {
          final user = Supabase.instance.client.auth.currentUser;
          if (user != null) {
            await Supabase.instance.client.rpc('track_notification_open', params: {
              'p_notification_id': notification.id,
              'p_user_id': user.id,
            });
          }
        } catch (e) {
          debugPrint('Failed to track notification open: $e');
        }
        
        if (context.mounted) {
          _handleNavigation(context, type, notification);
        }
      },
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 20.w, vertical: 4.h),
        padding: EdgeInsets.all(16.w),
        decoration: BoxDecoration(
          color: isRead
              ? Colors.white
              : const Color(0xFF3B82F6).withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(16.r),
          border: Border.all(
            color: isRead
                ? Colors.transparent
                : const Color(0xFF3B82F6).withValues(alpha: 0.2),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44.w,
              height: 44.w,
              decoration: BoxDecoration(
                color: _getNotificationColor(type).withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                _getNotificationIcon(type),
                color: _getNotificationColor(type),
                size: 22.sp,
              ),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: AppFonts.poppins(
                            fontSize: 15.sp,
                            fontWeight: isRead ? FontWeight.w500 : FontWeight.w600,
                            color: const Color(0xFF1E293B),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (!isRead) ...[
                        SizedBox(width: 8.w),
                        Container(
                          width: 8.w,
                          height: 8.w,
                          decoration: const BoxDecoration(
                            color: Color(0xFF3B82F6),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                  SizedBox(height: 4.h),
                  if (message.isNotEmpty)
                    Text(
                      message,
                      style: AppFonts.poppins(
                        fontSize: 13.sp,
                        color: Colors.grey[600],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  SizedBox(height: 8.h),
                  Text(
                    DateFormat('h:mm a').format(createdAt),
                    style: AppFonts.poppins(
                      fontSize: 12.sp,
                      color: Colors.grey[500],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _getNotificationIcon(String type) {
    switch (type) {
      case 'booking':
        return Icons.calendar_today_rounded;
      case 'payment':
        return Icons.payment_rounded;
      case 'review':
        return Icons.star_rounded;
      case 'promotion':
        return Icons.local_offer_rounded;
      default:
        return Icons.notifications_rounded;
    }
  }

  Color _getNotificationColor(String type) {
    switch (type) {
      case 'booking':
        return const Color(0xFF3B82F6);
      case 'payment':
        return const Color(0xFF10B981);
      case 'review':
        return const Color(0xFFFFC107);
      case 'promotion':
        return const Color(0xFFFF6B6B);
      default:
        return const Color(0xFF64748B);
    }
  }

  void _handleNavigation(
    BuildContext context,
    String type,
    models.Notification notification,
  ) {
    final orderId = notification.orderId;
    switch (type) {
      case 'booking':
        final bookingId = notification.bookingId;
        if (bookingId != null) {
          context.go('/bookings?bookingId=$bookingId');
        }
        break;
      case 'order':
      case 'product_order':
        if (orderId != null && orderId.isNotEmpty) {
          context.go('/product-confirmation?orderId=$orderId');
        } else {
          context.go('/product-orders');
        }
        break;
      case 'payment':
        context.go('/bookings');
        break;
      case 'review':
        final bookingId = notification.bookingId;
        if (bookingId != null) {
          context.go('/rating?bookingId=$bookingId');
        }
        break;
      case 'promotion':
        context.go('/services');
        break;
      case 'system':
        break;
      default:
        if (orderId != null && orderId.isNotEmpty) {
          context.go('/product-confirmation?orderId=$orderId');
        }
    }
  }
}