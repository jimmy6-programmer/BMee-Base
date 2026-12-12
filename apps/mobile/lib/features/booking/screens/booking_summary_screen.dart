import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../../core/utils/delivery_address.dart';
import '../../../core/utils/product_money.dart';
import '../../../shared/providers/providers.dart';
import '../../../shared/services/best_discount.dart';
import '../../../shared/services/service_location_pricing.dart';

class BookingSummaryScreen extends ConsumerStatefulWidget {
  const BookingSummaryScreen({super.key});

  @override
  ConsumerState<BookingSummaryScreen> createState() =>
      _BookingSummaryScreenState();
}

class _BookingSummaryScreenState extends ConsumerState<BookingSummaryScreen> {
  final TextEditingController _deliveryAddressController =
      TextEditingController();
  final TextEditingController _deliveryCityController = TextEditingController();
  final TextEditingController _deliveryNotesController =
      TextEditingController();
  final GlobalKey<FormState> _deliveryAddressFormKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _loadAddress();
  }

  @override
  void dispose() {
    _deliveryAddressController.dispose();
    _deliveryCityController.dispose();
    _deliveryNotesController.dispose();
    super.dispose();
  }

  Future<void> _loadAddress() async {
    final profile = await ref.read(currentUserProfileProvider.future);
    if (!mounted) return;
    final savedAddress = CustomerDeliveryAddress.fromProfile(profile);
    final booking = ref.read(currentBookingProvider);
    setState(() {
      _deliveryAddressController.text =
          booking?.deliveryAddress.isNotEmpty == true
          ? booking!.deliveryAddress
          : savedAddress?.address ?? '';
      _deliveryCityController.text = booking?.deliveryCity.isNotEmpty == true
          ? booking!.deliveryCity
          : savedAddress?.city ?? '';
      _deliveryNotesController.text = booking?.deliveryNotes.isNotEmpty == true
          ? booking!.deliveryNotes
          : savedAddress?.notes ?? '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentBooking = ref.watch(currentBookingProvider);
    if (currentBooking == null || currentBooking.dateTime == null) {
      return const Scaffold(
        body: Center(child: Text('No booking data available')),
      );
    }

    final service = currentBooking.service;
    final provider = currentBooking.provider;
    final selectedDateTime = currentBooking.dateTime!;
    final addons = currentBooking.addons.where((a) => a.isSelected).toList();

    // ── Centralised pricing — one discount only ─────────────────────────
    final providerService = provider.servicesPrices.firstWhere(
      (ps) => ps.serviceId == service.id,
      orElse: () => provider.servicesPrices.first,
    );

    // Split add-ons out so the resolver only sees the base price;
    // add-ons are added back on top of whichever finalPrice it returns.
    final addonsTotal = addons.fold<double>(
      0.0,
      (sum, a) => sum + a.totalPrice,
    );

    final bestResult = BestDiscountResolver.resolveBestDiscountFromStub(
      originalPrice: providerService.price,
      providerService: providerService,
      promoStub: currentBooking.promoDiscount,
      addonTotal: 0.0, // add-ons added separately below
    );

    final currency = providerService.currency;
    // Base service total (discount already baked in, add-ons excluded)
    final baseTotal = bestResult.finalPrice;

    // Outdoor surcharge = 25% of base service price when outdoor selected
    final isIndoor = currentBooking.serviceLocation == 'indoor';
    final locationSurcharge = calculateServiceLocationSurcharge(
      serviceLocation: currentBooking.serviceLocation,
      basePrice: providerService.price,
    );

    // Full payable total = service + location surcharge + add-ons
    final totalPrice = ProductMoney.round(
      baseTotal + locationSurcharge + addonsTotal,
      currency,
    );

    // Format date and time
    final monthNames = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final selectedDate =
        "${selectedDateTime.day} ${monthNames[selectedDateTime.month - 1]} ${selectedDateTime.year}";
    final selectedTime =
        "${selectedDateTime.hour.toString().padLeft(2, '0')}:${selectedDateTime.minute.toString().padLeft(2, '0')}";

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          "Booking Summary",
          style: AppFonts.poppins(fontWeight: FontWeight.w600),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_rounded),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            }
          },
        ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(20.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Service & Provider Header
            Container(
              padding: EdgeInsets.all(20.w),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(28.r),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 15,
                  ),
                ],
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16.r),
                    child: CachedNetworkImage(
                      imageUrl: service.imageUrl,
                      width: 80.w,
                      height: 80.w,
                      fit: BoxFit.cover,
                      placeholder: (context, url) => Container(
                        width: 80.w,
                        height: 80.w,
                        color: Colors.grey[200],
                      ),
                      errorWidget: (context, url, error) => Container(
                        width: 80.w,
                        height: 80.w,
                        color: Colors.grey[200],
                        child: const Icon(Icons.image_not_supported),
                      ),
                    ),
                  ),
                  SizedBox(width: 16.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          service.name,
                          style: AppFonts.poppins(
                            fontSize: 20.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 4.h),
                        Text(
                          provider.name,
                          style: AppFonts.poppins(
                            fontSize: 15.sp,
                            color: Colors.grey[600],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            SizedBox(height: 28.h),

            // Appointment Details
            Text(
              "Appointment Details",
              style: AppFonts.poppins(
                fontSize: 18.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 12.h),
            Container(
              padding: EdgeInsets.all(20.w),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24.r),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 12,
                  ),
                ],
              ),
              child: Column(
                children: [
                  _buildAddressFields(),
                  Divider(height: 24.h),
                  _buildDetailRow(
                    Icons.calendar_today_rounded,
                    "Date",
                    selectedDate,
                  ),
                  Divider(height: 24.h),
                  _buildDetailRow(
                    Icons.access_time_rounded,
                    "Time",
                    selectedTime,
                  ),
                  Divider(height: 24.h),
                  _buildDetailRow(
                    isIndoor ? Icons.home_rounded : Icons.location_on_rounded,
                    "Location",
                    isIndoor ? "Indoor" : "Outdoor",
                  ),
                ],
              ),
            ),

            SizedBox(height: 28.h),

            // Price Breakdown
            Text(
              "Price Breakdown",
              style: AppFonts.poppins(
                fontSize: 18.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 12.h),
            Container(
              padding: EdgeInsets.all(20.w),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24.r),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 12,
                  ),
                ],
              ),
              child: Column(
                children: [
                  // Original service price
                  _buildPriceRow(
                    "Original Price",
                    bestResult.originalPrice,
                    currency: currency,
                  ),

                  // ── BEST discount row — exactly ONE, never both ───────────────
                  if (bestResult.hasDiscount) ...[
                    SizedBox(height: 8.h),
                    _buildWinnerDiscountRow(bestResult, currency: currency),
                    SizedBox(height: 8.h),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 10.w,
                        vertical: 4.h,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8.r),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_circle_rounded,
                            size: 12.sp,
                            color: const Color(0xFF10B981),
                          ),
                          SizedBox(width: 4.w),
                          Expanded(
                            child: Text(
                              bestResult.helperMessage,
                              style: AppFonts.poppins(
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF10B981),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  SizedBox(height: 12.h),
                  const Divider(),
                  SizedBox(height: 12.h),

                  // Outdoor surcharge
                  if (locationSurcharge > 0) ...[
                    _buildPriceRow(
                      "Outdoor service fee (25%)",
                      locationSurcharge,
                      currency: currency,
                    ),
                    SizedBox(height: 12.h),
                    const Divider(),
                    SizedBox(height: 12.h),
                  ],

                  // Add-ons
                  if (addons.isNotEmpty) ...[
                    SizedBox(height: 12.h),
                    const Divider(),
                    SizedBox(height: 12.h),
                    _buildPriceRow("Add-ons", addonsTotal, currency: currency),
                    ...addons.map(
                      (addon) => Padding(
                        padding: EdgeInsets.only(top: 6.h),
                        child: Row(
                          children: [
                            const Text(
                              "   • ",
                              style: TextStyle(color: Colors.grey),
                            ),
                            Expanded(
                              child: Text(
                                addon.addon.title,
                                style: AppFonts.poppins(fontSize: 14.sp),
                              ),
                            ),
                            Text(
                              "${addon.addon.currency} ${ProductMoney.format(addon.totalPrice, addon.addon.currency)}",
                              style: AppFonts.poppins(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],

                  SizedBox(height: 16.h),
                  const Divider(),
                  SizedBox(height: 12.h),
                  _buildPriceRow(
                    "Total",
                    totalPrice,
                    isTotal: true,
                    currency: currency,
                  ),
                ],
              ),
            ),

            SizedBox(height: 40.h),

            // Confirm Booking Button
            SizedBox(
              width: double.infinity,
              height: 58.h,
              child: ElevatedButton(
                onPressed: () async {
                  if (!_deliveryAddressFormKey.currentState!.validate()) {
                    return;
                  }

                  final booking = ref.read(currentBookingProvider);
                  if (booking == null) return;
                  ref
                      .read(currentBookingProvider.notifier)
                      .setDeliveryAddress(
                        address: _deliveryAddressController.text.trim(),
                        city: _deliveryCityController.text.trim(),
                        notes: _deliveryNotesController.text.trim(),
                      );

                  if (!mounted) return;

                  // Navigate to payment or confirmation
                  context.push('/booking/payment');
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF3B82F6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(30.r),
                  ),
                ),
                child: Text(
                  "Confirm Booking",
                  style: AppFonts.poppins(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),

            SizedBox(height: 20.h),

            // Note
            Center(
              child: Text(
                "You can cancel up to 24 hours before the appointment",
                style: AppFonts.poppins(
                  fontSize: 12.sp,
                  color: Colors.grey[600],
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── ONE winning discount row ────────────────────────────────────────────
  // Never both — the resolver guarantees at most one source.
  Widget _buildWinnerDiscountRow(
    BestDiscountResult result, {
    String? currency,
  }) {
    final code = currency ?? 'RWF';
    final savings = result.savings.clamp(0.0, double.infinity);

    // Format the savings figure: "-RWF XX,XXX" or "-XX %"
    String savingsText;
    if (result.discountType == 'percentage' && result.discountValue != null) {
      savingsText =
          '-${result.discountValue!.toInt()}%  '
          '(Saved $code ${ProductMoney.format(savings, code)})';
    } else {
      savingsText = '-$code ${ProductMoney.format(savings, code)}';
    }

    return Row(
      children: [
        Expanded(
          child: Text(
            result.discountRowLabel,
            style: AppFonts.poppins(
              fontSize: 14.sp,
              color: const Color(0xFFFF6B6B),
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(
          savingsText,
          style: AppFonts.poppins(
            fontSize: 14.sp,
            fontWeight: FontWeight.w600,
            color: const Color(0xFFFF6B6B),
          ),
        ),
      ],
    );
  }

  Widget _buildDetailRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, color: const Color(0xFF3B82F6), size: 22),
        SizedBox(width: 12.w),
        Text(label, style: AppFonts.poppins(fontSize: 15.sp)),
        const Spacer(),
        Text(
          value,
          style: AppFonts.poppins(fontSize: 15.sp, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  Widget _buildAddressFields() {
    String? requiredField(String? value, String label) =>
        CustomerDeliveryAddress.isUsable(value) ? null : '$label is required';

    InputDecoration decoration(String label) => InputDecoration(
      labelText: label,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12.r)),
      contentPadding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
    );

    return Form(
      key: _deliveryAddressFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Service Address', style: AppFonts.poppins(fontSize: 15.sp)),
          SizedBox(height: 12.h),
          TextFormField(
            key: const Key('booking_delivery_address'),
            controller: _deliveryAddressController,
            textInputAction: TextInputAction.next,
            decoration: decoration('Address'),
            validator: (value) => requiredField(value, 'Address'),
          ),
          SizedBox(height: 12.h),
          TextFormField(
            key: const Key('booking_delivery_city'),
            controller: _deliveryCityController,
            textInputAction: TextInputAction.next,
            decoration: decoration('City'),
            validator: (value) => requiredField(value, 'City'),
          ),
          SizedBox(height: 12.h),
          TextFormField(
            key: const Key('booking_delivery_notes'),
            controller: _deliveryNotesController,
            textInputAction: TextInputAction.done,
            decoration: decoration('Service Notes (optional)'),
            maxLines: 2,
          ),
        ],
      ),
    );
  }

  Widget _buildPriceRow(
    String label,
    double amount, {
    bool isTotal = false,
    String? currency,
    bool isDiscount = false,
  }) {
    final currencySymbol = currency ?? 'RWF';
    final displayAmount = amount < 0
        ? amount
        : amount; // Keep negative for discounts
    final isNegative = amount < 0;

    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            softWrap: true,
            maxLines: null,
            style: AppFonts.poppins(
              fontSize: isTotal ? 18.sp : 15.sp,
              fontWeight: isTotal ? FontWeight.w700 : FontWeight.w500,
              color: isDiscount
                  ? const Color(0xFF10B981)
                  : Colors.black87, // Green for discounts
            ),
          ),
        ),
        SizedBox(width: 8.w),
        Text(
          "${isNegative && !isDiscount ? '-' : ''}$currencySymbol ${ProductMoney.format(displayAmount.abs(), currencySymbol)}",
          textAlign: TextAlign.end,
          style: AppFonts.poppins(
            fontSize: isTotal ? 22.sp : 16.sp,
            fontWeight: isTotal ? FontWeight.w700 : FontWeight.w600,
            color: isTotal
                ? const Color(0xFF3B82F6)
                : (isDiscount ? const Color(0xFF10B981) : Colors.black87),
          ),
        ),
      ],
    );
  }
}
