import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/providers/providers.dart';

class MyBookingsScreen extends ConsumerWidget {
  const MyBookingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookingsAsync = ref.watch(userBookingsProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      extendBodyBehindAppBar: true,
      body: Column(
        children: [
          _buildHeader(context),
          Expanded(
            child: bookingsAsync.when(
              loading: () {
                debugPrint('MyBookingsScreen: loading...');
                return const Center(child: CircularProgressIndicator());
              },
              error: (error, stack) {
                debugPrint('MyBookingsScreen: error: $error');
                return Center(
                  child: Text('Error loading bookings: $error'),
                );
              },
              data: (bookings) {
                debugPrint('MyBookingsScreen: data received, bookings length: ${bookings.length}');
                if (bookings.isEmpty) {
                  debugPrint('MyBookingsScreen: bookings is empty');
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.calendar_today_outlined,
                          size: 64.w,
                          color: Colors.grey[400],
                        ),
                        SizedBox(height: 16.h),
                        Text(
                          'No bookings found',
                          style: AppFonts.poppins(
                            fontSize: 18.sp,
                            color: Colors.grey[600],
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        SizedBox(height: 8.h),
                        Text(
                          'Your upcoming and past bookings will appear here',
                          style: AppFonts.poppins(
                            fontSize: 14.sp,
                            color: Colors.grey[500],
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  );
                }

                debugPrint('MyBookingsScreen: building list with ${bookings.length} bookings');
                return Padding(
                  padding: EdgeInsets.all(16.w),
                  child: ListView.builder(
                    itemCount: bookings.length,
                    itemBuilder: (context, index) {
                      debugPrint('MyBookingsScreen: building card for index $index');
                      return _bookingCard(context, ref, bookings[index]);
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ================= HEADER =================
  Widget _buildHeader(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 20,
        bottom: 30,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF3B82F6), Color(0xFF60A5FA)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(36),
          bottomRight: Radius.circular(36),
        ),
      ),
      child: Column(
        children: [
          Text(
            "My Bookings",
            style: AppFonts.poppins(
              fontSize: 24.sp,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 6.h),
          Text(
            "Track and manage your appointments",
            style: AppFonts.poppins(
              fontSize: 13.sp,
              color: Colors.white.withValues(alpha:0.9),
            ),
          ),
        ],
      ),
    );
  }

  // ================= CARD =================
  Widget _bookingCard(BuildContext context, WidgetRef ref, Map<String, dynamic> booking) {
    final service = booking['services'];
    final providerService = booking['service_provider_services'];
    final provider = providerService?['service_providers'];
    final payment = booking['payments']?.firstWhere(
      (p) => p != null,
      orElse: () => null,
    );

    debugPrint('BOOKING CURRENCY: ${booking['service_provider_services']?['currency']}');

    final bookingDate = booking['booking_date'] != null
        ? DateTime.parse(booking['booking_date'])
        : null;
    final bookingTime = booking['booking_time'];

    // Normalize status: handle legacy 'confirmed' values as 'pending'
    final rawStatus = (booking['status'] as String?)?.toLowerCase() ?? 'pending';
    final status = rawStatus == 'confirmed' ? 'pending' : rawStatus;
    debugPrint('BOOKING_STATUS: ${booking['id']} -> $rawStatus (normalized: $status)');
    final statusBadge = _statusBadge(status);

    // Format date and time
    final dateFormatter = DateFormat('dd MMM');
    final timeFormatter = DateFormat('h:mm a');
    final formattedDate = bookingDate != null ? dateFormatter.format(bookingDate) : 'TBD';
    final formattedTime = bookingTime != null ? timeFormatter.format(DateTime.parse('2024-01-01 $bookingTime')) : '';

    final displayDateTime = formattedTime.isNotEmpty ? '$formattedDate • $formattedTime' : formattedDate;

    // Format price - use final_price (actual paid), fall back to total_price, then booked_price
    final amount = payment?['amount'] ?? booking['final_price'] ?? booking['total_price'] ?? booking['booked_price'] ?? 0;
    final currencyFromService = booking['service_provider_services']?['currency'] as String?;
    final currency = payment?['currency'] ?? currencyFromService ?? 'RWF';
    if (currencyFromService == null && payment == null) {
      debugPrint('WARNING: No currency found for booking ${booking['id']}');
    }
    final formattedPrice = '$currency ${amount.toString()}';

    return Container(
      margin: EdgeInsets.only(bottom: 16.h),
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(color: Colors.blue.withValues(alpha:0.05)),
        boxShadow: [
          BoxShadow(
            color: Colors.blue.withValues(alpha:0.08),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              // ICON
              Container(
                width: 60.w,
                height: 60.w,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      const Color(0xFF3B82F6).withValues(alpha:0.15),
                      const Color(0xFF60A5FA).withValues(alpha:0.1),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(14.r),
                ),
                child: const Icon(
                  Icons.spa,
                  color: Color(0xFF3B82F6),
                  size: 28,
                ),
              ),

              SizedBox(width: 14.w),

              // INFO
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      service?['title'] ?? 'Service',
                      style: AppFonts.poppins(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      'By ${provider?['business_name'] ?? 'Provider'}',
                      style: AppFonts.poppins(
                        fontSize: 13.sp,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      displayDateTime,
                      style: AppFonts.poppins(
                        fontSize: 12.sp,
                        color: Colors.grey.shade500,
                      ),
                    ),
                  ],
                ),
              ),

              // STATUS + PRICE
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  statusBadge,
                  SizedBox(height: 8.h),
                  Text(
                    formattedPrice,
                    style: AppFonts.poppins(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF3B82F6),
                    ),
                  ),
                ],
              ),
            ],
          ),

          SizedBox(height: 14.h),

          Divider(color: Colors.grey.withValues(alpha:0.1)),

          SizedBox(height: 10.h),

          // ACTION BUTTONS
          Row(
            children: [
              if (status == 'pending') ...[
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _cancelBooking(context, ref, booking['id']),
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                      side: BorderSide(color: Colors.red.withValues(alpha:0.3)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10.r),
                      ),
                    ),
                    child: Text(
                      "Cancel",
                      style: AppFonts.poppins(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600,
                        color: Colors.redAccent,
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => _confirmBooking(context, ref, booking['id']),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                      elevation: 0,
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10.r),
                      ),
                    ),
                    child: Text(
                      "Confirm",
                      style: AppFonts.poppins(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ] else if (status == 'completed') ...[
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => context.go('/rating?bookingId=${booking['id']}'),
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                      side: const BorderSide(color: Color(0xFF3B82F6)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10.r),
                      ),
                    ),
                    child: Text(
                      "Leave Review",
                      style: AppFonts.poppins(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF3B82F6),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => _reorderService(context, booking),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF3B82F6),
                      elevation: 0,
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10.r),
                      ),
                    ),
                    child: Text(
                      "Reorder",
                      style: AppFonts.poppins(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ] else if (status == 'cancelled') ...[
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => _reorderService(context, booking),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF3B82F6),
                      elevation: 0,
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10.r),
                      ),
                    ),
                    child: Text(
                      "Reorder",
                      style: AppFonts.poppins(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  // ================= STATUS BADGE =================
  Widget _statusBadge(String status) {
    final upperStatus = status.toUpperCase();
    late final Color badgeColor;
    late final String badgeText;

    switch (upperStatus) {
      case "CANCELLED":
        badgeColor = Colors.redAccent;
        badgeText = "?? Cancelled";
        break;
      case "COMPLETED":
        badgeColor = Colors.green;
        badgeText = "?? Completed";
        break;
      default:
        badgeColor = Colors.orange;
        badgeText = "?? Pending";
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: 10.w,
        vertical: 5.h,
      ),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha:0.1),
        borderRadius: BorderRadius.circular(20.r),
      ),
      child: Text(
        badgeText,
        style: AppFonts.poppins(
          fontSize: 11.sp,
          color: badgeColor,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  // ================= CANCEL BOOKING =================
  Future<void> _cancelBooking(BuildContext context, WidgetRef ref, String bookingId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Cancel Booking',
          style: AppFonts.poppins(fontWeight: FontWeight.w600),
        ),
        content: Text(
          'Are you sure you want to cancel this booking?',
          style: AppFonts.poppins(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(
              'Keep',
              style: AppFonts.poppins(color: Colors.grey),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(
              'Cancel Booking',
              style: AppFonts.poppins(color: Colors.red),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await Supabase.instance.client
            .from('bookings')
            .update({
              'status': 'cancelled',
              'updated_at': DateTime.now().toIso8601String(),
            })
            .eq('id', bookingId);

        ref.invalidate(userBookingsProvider);

        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Booking cancelled successfully'),
            backgroundColor: Colors.green,
          ),
        );
      } catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to cancel booking: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // ================= CONFIRM BOOKING =================
  Future<void> _confirmBooking(BuildContext context, WidgetRef ref, String bookingId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Confirm Service',
          style: AppFonts.poppins(fontWeight: FontWeight.w600),
        ),
        content: Text(
          'Mark this booking as completed after receiving the service?',
          style: AppFonts.poppins(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(
              'Not Yet',
              style: AppFonts.poppins(color: Colors.grey),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.green),
            child: Text(
              'Confirm',
              style: AppFonts.poppins(color: Colors.green),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await Supabase.instance.client
            .from('bookings')
            .update({
              'status': 'completed',
              'updated_at': DateTime.now().toIso8601String(),
            })
            .eq('id', bookingId);

        ref.invalidate(userBookingsProvider);

        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Service confirmed! Thank you.'),
            backgroundColor: Colors.green,
          ),
        );
      } catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to confirm booking: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // ================= REORDER SERVICE =================
  void _reorderService(BuildContext context, Map<String, dynamic> booking) {
    final serviceId = booking['service_id'];
    // Navigate to provider selection with the same service
    context.go('/provider-selection?serviceId=$serviceId');
  }
}