import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/product_money.dart';
import '../../../shared/providers/providers.dart';
import '../../../services/booking_service.dart';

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
                return Center(child: Text('Error loading bookings: $error'));
              },
              data: (bookings) {
                debugPrint(
                  'MyBookingsScreen: data received, bookings length: ${bookings.length}',
                );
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

                debugPrint(
                  'MyBookingsScreen: building list with ${bookings.length} bookings',
                );
                return Padding(
                  padding: EdgeInsets.all(16.w),
                  child: ListView.builder(
                    itemCount: bookings.length,
                    itemBuilder: (context, index) {
                      debugPrint(
                        'MyBookingsScreen: building card for index $index',
                      );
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
              color: Colors.white.withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }

  // ================= CARD =================
  Widget _bookingCard(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking,
  ) {
    final service = booking['services'];
    final providerService = booking['service_provider_services'];
    final provider = providerService?['service_providers'];
    final payment = booking['payments']?.firstWhere(
      (p) => p != null,
      orElse: () => null,
    );

    debugPrint(
      'BOOKING CURRENCY: ${booking['service_provider_services']?['currency']}',
    );

    final bookingDate = booking['booking_date'] != null
        ? DateTime.parse(booking['booking_date'])
        : null;
    final bookingTime = booking['booking_time'];

    final rawStatus =
        (booking['status'] as String?)?.toLowerCase() ?? 'pending';
    final status = rawStatus == 'confirmed' ? 'pending' : rawStatus;
    final paymentMethod = (payment?['payment_method'] as String?)
        ?.toLowerCase();
    debugPrint(
      'BOOKING_CARD_STATUS: ${booking['id']} -> $status payment=$paymentMethod',
    );
    final statusBadge = _statusBadge(
      status,
      isCash: paymentMethod == 'cash' && rawStatus == 'confirmed',
    );

    // Format date and time
    final dateFormatter = DateFormat('dd MMM');
    final timeFormatter = DateFormat('h:mm a');
    final formattedDate = bookingDate != null
        ? dateFormatter.format(bookingDate)
        : 'TBD';
    final formattedTime = bookingTime != null
        ? timeFormatter.format(DateTime.parse('2024-01-01 $bookingTime'))
        : '';

    final displayDateTime = formattedTime.isNotEmpty
        ? '$formattedDate • $formattedTime'
        : formattedDate;

    // Format price - use final_price (actual paid), fall back to total_price, then booked_price
    final amount =
        payment?['amount'] ??
        booking['final_price'] ??
        booking['total_price'] ??
        booking['booked_price'];
    final currencyFromService =
        booking['service_provider_services']?['currency'] as String?;
    final currency = payment?['currency'] ?? currencyFromService ?? 'RWF';
    if (currencyFromService == null && payment == null) {
      debugPrint('WARNING: No currency found for booking ${booking['id']}');
    }
    final amountValue = amount is num
        ? amount.toDouble()
        : amount == null
        ? null
        : double.tryParse(amount.toString());
    final formattedPrice = amountValue == null
        ? '$currency unavailable'
        : '$currency ${ProductMoney.format(amountValue, currency)}';

    return Container(
      margin: EdgeInsets.only(bottom: 16.h),
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(color: Colors.blue.withValues(alpha: 0.05)),
        boxShadow: [
          BoxShadow(
            color: Colors.blue.withValues(alpha: 0.08),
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
                      const Color(0xFF3B82F6).withValues(alpha: 0.15),
                      const Color(0xFF60A5FA).withValues(alpha: 0.1),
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
                      'Location: ${booking['service_location'] == 'indoor' ? 'Indoor' : 'Outdoor'}',
                      style: AppFonts.poppins(
                        fontSize: 12.sp,
                        color: Colors.grey.shade500,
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

          Divider(color: Colors.grey.withValues(alpha: 0.1)),

          SizedBox(height: 10.h),

          // ACTION BUTTONS
          Row(
            children: [
              if (status == 'in_progress') ...[
                Expanded(
                  child: Text(
                    'In progress',
                    style: AppFonts.poppins(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
              ] else if (status == 'completed') ...[
                Expanded(
                  child: FutureBuilder<bool>(
                    future: BookingService().reviewExists(
                      booking['id'],
                      Supabase.instance.client.auth.currentUser?.id ?? '',
                    ),
                    builder: (context, snapshot) {
                      final hasReview = snapshot.data ?? false;
                      debugPrint(
                        'REVIEW_EXISTS: booking=${booking['id']} user=${Supabase.instance.client.auth.currentUser?.id} hasReview=$hasReview',
                      );
                      if (hasReview) {
                        return OutlinedButton(
                          onPressed: null,
                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.symmetric(vertical: 12.h),
                            side: const BorderSide(color: Color(0xFF10B981)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10.r),
                            ),
                          ),
                          child: Text(
                            "Review Submitted",
                            style: AppFonts.poppins(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF10B981),
                            ),
                          ),
                        );
                      }
                      return OutlinedButton(
                        onPressed: () =>
                            _leaveReview(context, ref, booking['id']),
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
                      );
                    },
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
  Widget _statusBadge(String status, {bool isCash = false}) {
    final upperStatus = status.toUpperCase();
    late final Color badgeColor;
    late final String badgeText;

    if (isCash) {
      badgeColor = const Color(0xFFF59E0B);
      badgeText = "Cash on Delivery";
    } else {
      switch (upperStatus) {
        case "CANCELLED":
          badgeColor = Colors.redAccent;
          badgeText = "Cancelled";
          break;
        case "COMPLETED":
          badgeColor = Colors.green;
          badgeText = "Completed";
          break;
        case "PAID":
          badgeColor = const Color(0xFF3B82F6);
          badgeText = "Paid";
          break;
        default:
          badgeColor = Colors.orange;
          badgeText = "Pending";
      }
    }

    debugPrint(
      'BOOKING_STATUS_AFTER_PAYMENT: booking status badge rendered as $badgeText',
    );

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.1),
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

  // ================= LEAVE REVIEW =================
  void _leaveReview(BuildContext context, WidgetRef ref, String bookingId) {
    debugPrint(
      'REVIEW_EXISTS: navigating to rating screen for booking $bookingId',
    );
    context.go('/rating?bookingId=$bookingId');
  }

  // ================= REORDER SERVICE =================
  void _reorderService(BuildContext context, Map<String, dynamic> booking) {
    final serviceId = booking['service_id'];
    context.go('/provider-selection?serviceId=$serviceId');
  }
}
