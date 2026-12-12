import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/providers/providers.dart';
import '../../../core/utils/product_money.dart';

class BookingConfirmationScreen extends ConsumerWidget {
  final String bookingId;

  const BookingConfirmationScreen({super.key, required this.bookingId});

  Future<Map<String, dynamic>?> _loadBookingData(String bookingId) async {
    try {
      // Fetch booking with related data
      final bookingResponse = await Supabase.instance.client
          .from('bookings')
          .select('''
            *,
            services:service_id (
              id,
              title,
              category
            ),
            service_providers:provider_service_id (
              provider_id,
              service_providers:provider_id (
                id,
                business_name
              )
            )
          ''')
          .eq('id', bookingId)
          .single();

      // Fetch payment information
      final paymentResponse = await Supabase.instance.client
          .from('payments')
          .select('*')
          .eq('booking_id', bookingId)
          .single()
          .catchError((_) => null); // Payment might not exist yet

      // Fetch booking add-ons
      final addonsResponse = await Supabase.instance.client
          .from('booking_addons')
          .select('''
            *,
            service_addons:addon_id (
              id,
              title,
              price,
              currency
            )
          ''')
          .eq('booking_id', bookingId)
          .catchError((_) => []);

      return {
        'booking': bookingResponse,
        'payment': paymentResponse,
        'addons': addonsResponse ?? [],
      };
    } catch (e) {
      debugPrint('Error loading booking data: $e');
      return null;
    }
  }

  List<Widget> _buildAddonsSection(List<dynamic> addons, String currency) {
    if (addons.isEmpty) {
      return [];
    }

    final widgets = <Widget>[];
    widgets.add(Divider(height: 28.h));
    widgets.add(
      _buildDetailRow(
        "Add-ons",
        "${addons.length} item${addons.length > 1 ? 's' : ''}",
      ),
    );

    for (final addon in addons) {
      widgets.add(
        Padding(
          padding: EdgeInsets.only(left: 20.w, top: 8.h),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                addon['service_addons']?['title'] ?? 'Add-on',
                style: AppFonts.poppins(
                  fontSize: 13.sp,
                  color: Colors.grey[600],
                ),
              ),
              Text(
                "$currency ${ProductMoney.format((addon['addon_price'] as num?)?.toDouble() ?? 0, currency)}",
                style: AppFonts.poppins(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return widgets;
  }

  String _formatPaymentMethod(String method) {
    switch (method.toLowerCase()) {
      case 'mtn':
      case 'mobile_money':
        return 'MTN Mobile Money';
      case 'card':
        return 'Credit/Debit Card';
      case 'cash':
        return 'Cash on Delivery';
      default:
        return method;
    }
  }

  Widget _buildDetailRow(String label, String value, {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 1,
          child: Text(
            label,
            style: AppFonts.poppins(fontSize: 15.sp, color: Colors.grey[600]),
          ),
        ),
        SizedBox(width: 16.w),
        Expanded(
          flex: 2,
          child: Text(
            value,
            style: AppFonts.poppins(
              fontSize: 16.sp,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w600,
              color: isBold ? const Color(0xFF3B82F6) : Colors.black87,
            ),
            textAlign: TextAlign.right,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder(
      future: _loadBookingData(bookingId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Text('Error loading booking: ${snapshot.error}'),
            ),
          );
        }

        final bookingData = snapshot.data;
        if (bookingData == null) {
          return const Scaffold(body: Center(child: Text('Booking not found')));
        }

        // Extract data from nested structure
        final booking = bookingData['booking'];
        final payment = bookingData['payment'];
        final addons = bookingData['addons'] as List<dynamic>? ?? [];

        final serviceName = booking['service_name_snapshot'] ?? 'Service';
        final providerName = booking['provider_name_snapshot'] ?? 'Provider';
        final bookingDate = booking['booking_date'];
        final bookingTime = booking['booking_time'];
        final serviceLocation = booking['service_location'] ?? 'outdoor';
        final locationSurcharge =
            (booking['indoor_surcharge'] as num?)?.toDouble() ?? 0.0;
        final finalPrice = booking['final_price'] ?? 0.0;
        final currency = payment?['currency'] ?? booking['currency'] ?? 'RWF';
        final paymentMethod = payment?['payment_method'] ?? 'Not specified';

        // Calculate add-ons total
        double addonsTotal = 0.0;
        for (final addon in addons) {
          addonsTotal += (addon['addon_price'] as num?)?.toDouble() ?? 0.0;
        }

        // Parse date and time
        DateTime? parsedDateTime;
        if (bookingDate != null && bookingTime != null) {
          try {
            final dateStr = '$bookingDate $bookingTime';
            parsedDateTime = DateTime.parse(dateStr.replaceFirst(' ', 'T'));
          } catch (e) {
            debugPrint('Error parsing date/time: $e');
          }
        }

        return Scaffold(
          backgroundColor: const Color(0xFFF8F9FA),
          body: SafeArea(
            child: SingleChildScrollView(
              child: Padding(
                padding: EdgeInsets.all(24.w),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: MediaQuery.of(context).size.height - 50.h,
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Success Animation / Icon
                        Container(
                          width: 120.w,
                          height: 120.w,
                          decoration: BoxDecoration(
                            color: const Color(0xFF3B82F6).withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.check_circle_rounded,
                            color: Color(0xFF3B82F6),
                            size: 80,
                          ),
                        ),

                        SizedBox(height: 32.h),

                        Text(
                          "Booking Confirmed!",
                          style: AppFonts.poppins(
                            fontSize: 28.sp,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF1E293B),
                          ),
                          textAlign: TextAlign.center,
                        ),

                        SizedBox(height: 12.h),

                        Text(
                          "Your beauty service has been successfully booked",
                          style: AppFonts.poppins(
                            fontSize: 16.sp,
                            color: Colors.grey[600],
                            height: 1.5,
                          ),
                          textAlign: TextAlign.center,
                        ),

                        SizedBox(height: 40.h),

                        // Booking Details Card
                        Container(
                          padding: EdgeInsets.all(24.w),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(28.r),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.06),
                                blurRadius: 20,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              _buildDetailRow(
                                "Booking ID",
                                bookingId.substring(0, 8).toUpperCase(),
                              ),
                              Divider(height: 28.h),
                              _buildDetailRow("Service", serviceName),
                              Divider(height: 28.h),
                              _buildDetailRow("Expert", providerName),
                              Divider(height: 28.h),
                              _buildDetailRow(
                                "Location",
                                serviceLocation == 'indoor'
                                    ? "Indoor"
                                    : "Outdoor",
                              ),
                              Divider(height: 28.h),
                              _buildDetailRow(
                                "Date & Time",
                                parsedDateTime != null
                                    ? "${parsedDateTime.day}/${parsedDateTime.month}/${parsedDateTime.year}   •   ${parsedDateTime.hour}:${parsedDateTime.minute.toString().padLeft(2, '0')} ${parsedDateTime.hour >= 12 ? 'PM' : 'AM'}"
                                    : "Date & Time",
                              ),
                              Divider(height: 28.h),
                              _buildDetailRow(
                                "Payment Method",
                                _formatPaymentMethod(paymentMethod),
                              ),
                              ..._buildAddonsSection(addons, currency),
                              if (locationSurcharge > 0) ...[
                                Divider(height: 28.h),
                                _buildDetailRow(
                                  serviceLocation == 'outdoor'
                                      ? "Outdoor service fee (25%)"
                                      : "Indoor service fee",
                                  "$currency ${ProductMoney.format(locationSurcharge, currency)}",
                                ),
                              ],
                              Divider(height: 28.h),
                              _buildDetailRow(
                                paymentMethod.toLowerCase() == 'cash'
                                    ? "Total Due"
                                    : "Total Paid",
                                "$currency ${ProductMoney.format((finalPrice as num).toDouble(), currency)}",
                                isBold: true,
                              ),
                            ],
                          ),
                        ),

                        SizedBox(height: 40.h),

                        // Action Buttons
                        Column(
                          children: [
                            OutlinedButton(
                              onPressed: () {
                                ref
                                    .read(currentBookingProvider.notifier)
                                    .completeBooking();
                                context.go('/home');
                              },
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(
                                  color: Color(0xFF3B82F6),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                  vertical: 18,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(30.r),
                                ),
                                minimumSize: Size.zero,
                              ),
                              child: Text(
                                "Back to Home",
                                style: AppFonts.poppins(
                                  fontSize: 16.sp,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF3B82F6),
                                ),
                              ),
                            ),
                            SizedBox(height: 12.h),
                            ElevatedButton(
                              onPressed: () {
                                ref
                                    .read(currentBookingProvider.notifier)
                                    .completeBooking();
                                context.go('/bookings');
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF3B82F6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                  vertical: 18,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(30.r),
                                ),
                                minimumSize: Size.zero,
                              ),
                              child: Text(
                                "My Bookings",
                                style: AppFonts.poppins(
                                  fontSize: 16.sp,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),

                        SizedBox(height: 24.h),

                        // Support text
                        TextButton.icon(
                          onPressed: () => context.go('/support'),
                          icon: const Icon(
                            Icons.support_agent_rounded,
                            size: 20,
                          ),
                          label: Text(
                            "Need help? Contact support",
                            style: AppFonts.poppins(
                              fontSize: 14.sp,
                              color: Colors.grey[600],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
