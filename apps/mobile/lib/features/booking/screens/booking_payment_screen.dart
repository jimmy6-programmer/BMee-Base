import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../core/theme/payment_colors.dart';
import '../../../core/utils/checkout_phone_selection.dart';
import '../../../core/utils/delivery_address.dart';
import '../../../core/utils/product_money.dart';
import '../../../shared/providers/providers.dart';
import '../../../shared/services/best_discount.dart';
import '../../../shared/services/service_location_pricing.dart';
import '../../../shared/widgets/checkout_phone_fields.dart';
import '../../../services/booking_service.dart';
import 'package:intl/intl.dart';

class BookingPaymentScreen extends ConsumerStatefulWidget {
  const BookingPaymentScreen({super.key});

  @override
  ConsumerState<BookingPaymentScreen> createState() =>
      _BookingPaymentScreenState();
}

class _BookingPaymentScreenState extends ConsumerState<BookingPaymentScreen> {
  final TextEditingController _contactPhoneController = TextEditingController();
  final TextEditingController _paymentPhoneController = TextEditingController();
  String _selectedMethod = '';
  MobileMoneyPhoneMode _paymentPhoneMode = MobileMoneyPhoneMode.sameAsContact;
  String? _contactPhoneError;
  String? _paymentPhoneError;
  bool _isProcessing = false;
  BookingCreationResult? _pendingCashBooking;

  @override
  void dispose() {
    _contactPhoneController.dispose();
    _paymentPhoneController.dispose();
    super.dispose();
  }

  /// Validate the contact phone and return its E.164 form, or `null` while
  /// surfacing a friendly error under the field.
  String? _validatedContactPhone({required String country}) {
    final (phone, error) = CheckoutPhoneSelection.normalizeContactPhone(
      _contactPhoneController.text,
      countryCode: country,
    );
    setState(() => _contactPhoneError = error);
    return phone;
  }

  /// Validate the Mobile Money payment number for the selected option and
  /// return its E.164 form, or `null` while surfacing a friendly error.
  String? _validatedPaymentPhone({required String country}) {
    if (_paymentPhoneMode == MobileMoneyPhoneMode.sameAsContact) {
      final (phone, error) = CheckoutPhoneSelection.normalizePaymentPhone(
        _contactPhoneController.text,
        countryCode: country,
      );
      setState(() {
        _contactPhoneError = error;
        _paymentPhoneError = null;
      });
      return phone;
    }
    final (phone, error) = CheckoutPhoneSelection.normalizePaymentPhone(
      _paymentPhoneController.text,
      countryCode: country,
    );
    setState(() => _paymentPhoneError = error);
    return phone;
  }

  @override
  Widget build(BuildContext context) {
    final currentBooking = ref.watch(currentBookingProvider);
    final currentCountry = ref.watch(countryProvider);
    final pawaPayConfiguration = ref.watch(pawaPayDepositConfigurationProvider);
    final profileAsync = ref.watch(currentUserProfileProvider);

    if (currentBooking == null || currentBooking.dateTime == null) {
      return const Scaffold(
        body: Center(child: Text('No booking data available')),
      );
    }

    profileAsync.whenOrNull(
      data: (profile) {
        if (_contactPhoneController.text.isNotEmpty) return;
        final saved = (profile?['phone'] ?? '').toString().trim();
        if (saved.isNotEmpty) {
          _contactPhoneController.text = saved;
        }
      },
    );

    final service = currentBooking.service;
    final provider = currentBooking.provider;
    final selectedDateTime = currentBooking.dateTime!;
    final addons = currentBooking.addons
        .where((addon) => addon.isSelected)
        .toList();

    // ── Centralised pricing — one discount only ─────────────────────────
    final providerService = currentBooking.provider.servicesPrices.firstWhere(
      (ps) => ps.serviceId == currentBooking.service.id,
      orElse: () => currentBooking.provider.servicesPrices.first,
    );

    final addonsTotal = addons.fold<double>(0.0, (s, a) => s + a.totalPrice);

    final bestResult = BestDiscountResolver.resolveBestDiscountFromStub(
      originalPrice: providerService.price,
      providerService: providerService,
      promoStub: currentBooking.promoDiscount,
      addonTotal: 0.0, // added separately below
    );

    // Base = service after best discount
    final basePrice = bestResult.finalPrice;
    final isIndoor = currentBooking.serviceLocation == 'indoor';
    final locationSurcharge = calculateServiceLocationSurcharge(
      serviceLocation: currentBooking.serviceLocation,
      basePrice: providerService.price,
    );
    // Total = base + location surcharge + add-ons
    final currency = providerService.currency;
    final finalPrice = ProductMoney.round(
      basePrice + locationSurcharge + addonsTotal,
      currency,
    );

    final mobileMoneyAvailable =
        pawaPayConfiguration.asData?.value.any(
          (configuration) =>
              configuration.code == currentCountry &&
              configuration.options.any(
                (option) => option.currency == currency,
              ),
        ) ??
        false;

    final paymentMethods = [
      _PaymentMethod(
        id: 'mobile_money',
        title: "Mobile Money",
        subtitle: pawaPayConfiguration.hasError
            ? "Availability could not be verified"
            : mobileMoneyAvailable
            ? "Choose an enabled operator at payment"
            : "Not enabled for this country and currency",
        icon: "📱",
        color: const Color(0xFFFFC107),
        enabled: mobileMoneyAvailable,
      ),
      _PaymentMethod(
        id: 'card',
        title: "Credit / Debit Card",
        subtitle: "Visa, Mastercard, Amex",
        icon: "💳",
        color: const Color(0xFF3B82F6),
        enabled: false,
      ),
      _PaymentMethod(
        id: 'cash',
        title: "Cash on Delivery",
        subtitle: "Pay when service is completed",
        icon: "💵",
        color: const Color(0xFF10B501),
      ),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          "Secure Payment",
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
            // Amount Card
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(24.w),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF3B82F6), Color(0xFF60A5FA)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(28.r),
              ),
              child: Column(
                children: [
                  Text(
                    "Estimated total",
                    style: AppFonts.poppins(
                      fontSize: 15.sp,
                      color: Colors.white70,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    "$currency ${ProductMoney.format(finalPrice, currency)}",
                    style: AppFonts.poppins(
                      fontSize: 42.sp,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    "${service.name}${addons.isNotEmpty ? ' + Add-ons' : ''}",
                    style: AppFonts.poppins(
                      fontSize: 14.sp,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),

            SizedBox(height: 32.h),

            // Booking Summary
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
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Booking Summary",
                    style: AppFonts.poppins(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  SizedBox(height: 16.h),

                  // Service & Provider
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Service",
                              style: AppFonts.poppins(
                                fontSize: 14.sp,
                                color: Colors.grey[600],
                              ),
                            ),
                            Text(
                              service.name,
                              style: AppFonts.poppins(
                                fontSize: 16.sp,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Provider",
                              style: AppFonts.poppins(
                                fontSize: 14.sp,
                                color: Colors.grey[600],
                              ),
                            ),
                            Text(
                              provider.name,
                              style: AppFonts.poppins(
                                fontSize: 16.sp,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  SizedBox(height: 16.h),
                  Divider(),

                  // Location
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Location",
                              style: AppFonts.poppins(
                                fontSize: 14.sp,
                                color: Colors.grey[600],
                              ),
                            ),
                            Text(
                              isIndoor ? "Indoor" : "Outdoor",
                              style: AppFonts.poppins(
                                fontSize: 16.sp,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  // Date & Time
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Date",
                              style: AppFonts.poppins(
                                fontSize: 14.sp,
                                color: Colors.grey[600],
                              ),
                            ),
                            Text(
                              DateFormat(
                                'dd MMM yyyy',
                              ).format(selectedDateTime),
                              style: AppFonts.poppins(
                                fontSize: 16.sp,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Time",
                              style: AppFonts.poppins(
                                fontSize: 14.sp,
                                color: Colors.grey[600],
                              ),
                            ),
                            Text(
                              DateFormat('h:mm a').format(selectedDateTime),
                              style: AppFonts.poppins(
                                fontSize: 16.sp,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  if (addons.isNotEmpty) ...[
                    SizedBox(height: 16.h),
                    Divider(),
                    Text(
                      "Add-ons",
                      style: AppFonts.poppins(
                        fontSize: 14.sp,
                        color: Colors.grey[600],
                      ),
                    ),
                    ...addons.map(
                      (addon) => Padding(
                        padding: EdgeInsets.only(top: 4.h),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              addon.addon.title,
                              style: AppFonts.poppins(fontSize: 14.sp),
                            ),
                            Text(
                              "$currency ${ProductMoney.format(addon.totalPrice, currency)}",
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
                ],
              ),
            ),

            SizedBox(height: 32.h),

            // Contact phone — required for every booking, regardless of the
            // payment method. Prefilled from the customer's profile.
            CustomerContactPhoneField(
              controller: _contactPhoneController,
              countryCode: currentCountry,
              errorText: _contactPhoneError,
              onChanged: () {
                if (_contactPhoneError == null) return;
                setState(() => _contactPhoneError = null);
              },
            ),

            SizedBox(height: 32.h),

            // Payment Methods
            Text(
              "Choose Payment Method",
              style: AppFonts.poppins(
                fontSize: 18.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 16.h),

            ...paymentMethods.map(
              (method) => Padding(
                padding: EdgeInsets.only(bottom: 12.h),
                child: _buildPaymentOption(method),
              ),
            ),

            if (_selectedMethod == 'mobile_money') ...[
              SizedBox(height: 20.h),
              MobileMoneySameNumberQuestion(
                sameAsContact:
                    _paymentPhoneMode == MobileMoneyPhoneMode.sameAsContact,
                onChanged: (sameAsContact) => setState(() {
                  _paymentPhoneMode = sameAsContact
                      ? MobileMoneyPhoneMode.sameAsContact
                      : MobileMoneyPhoneMode.different;
                  _contactPhoneError = null;
                  _paymentPhoneError = null;
                }),
              ),
              if (_paymentPhoneMode == MobileMoneyPhoneMode.different) ...[
                SizedBox(height: 12.h),
                MobileMoneyPaymentPhoneField(
                  controller: _paymentPhoneController,
                  countryCode: currentCountry,
                  errorText: _paymentPhoneError,
                  onChanged: () {
                    if (_paymentPhoneError == null) return;
                    setState(() => _paymentPhoneError = null);
                  },
                ),
              ],
            ],

            SizedBox(height: 40.h),

            // Security Note
            Row(
              children: [
                Icon(Icons.lock_rounded, color: Colors.green, size: 20.sp),
                SizedBox(width: 8.w),
                Expanded(
                  child: Text(
                    "Your payment is secured with 256-bit SSL encryption",
                    style: AppFonts.poppins(
                      fontSize: 13.sp,
                      color: Colors.grey[600],
                    ),
                  ),
                ),
              ],
            ),

            SizedBox(height: 40.h),

            // Continue Button
            SizedBox(
              width: double.infinity,
              height: 58.h,
              child: ElevatedButton(
                onPressed: _selectedMethod.isNotEmpty && !_isProcessing
                    ? () => _navigateToPaymentMethod(_selectedMethod)
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF3B82F6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(30.r),
                  ),
                ),
                child: Text(
                  _selectedMethod.isNotEmpty
                      ? "Continue to Payment"
                      : "Select a Payment Method",
                  style: AppFonts.poppins(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),

            SizedBox(height: 20.h),
          ],
        ),
      ),
    );
  }

  void _navigateToPaymentMethod(String paymentMethod) {
    final country = ref.read(countryProvider);
    final contactPhone = _validatedContactPhone(country: country);
    if (contactPhone == null) return;

    final notifier = ref.read(currentBookingProvider.notifier);
    notifier.setContactPhone(contactPhone);

    switch (paymentMethod) {
      case 'cash':
        // COD has no Mobile Money number: clear any Mobile Money selection so
        // hidden form state can never reach the cash booking path.
        notifier.setPaymentPhone(
          mode: MobileMoneyPhoneMode.sameAsContact,
          differentPaymentPhone: '',
        );
        _processCashPayment();
        break;
      case 'mobile_money':
        final paymentPhone = _validatedPaymentPhone(country: country);
        if (paymentPhone == null) return;
        notifier.setPaymentPhone(
          mode: _paymentPhoneMode,
          differentPaymentPhone:
              _paymentPhoneMode == MobileMoneyPhoneMode.different
              ? paymentPhone
              : '',
        );
        context.push('/booking/payment/mobile-money');
        break;
      case 'card':
        context.push('/booking/payment/card');
        break;
    }
  }

  Future<void> _processCashPayment() async {
    if (_isProcessing) return;

    final currentBooking = ref.read(currentBookingProvider);
    if (currentBooking == null || currentBooking.dateTime == null) return;

    if (!CustomerDeliveryAddress.hasRequiredFields(
      currentBooking.deliveryAddress,
      currentBooking.deliveryCity,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a service address and city before continuing.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final providerService = currentBooking.provider.servicesPrices.firstWhere(
      (ps) => ps.serviceId == currentBooking.service.id,
      orElse: () => currentBooking.provider.servicesPrices.first,
    );

    final currency = providerService.currency;
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);

    try {
      setState(() => _isProcessing = true);
      final bookingService = BookingService();
      final result = _pendingCashBooking ??= await bookingService
          .processCompleteBooking(
            booking: currentBooking,
            providerService: providerService,
            country: ref.read(countryProvider),
            currency: currency,
            paymentMethod: 'cash',
            paymentProvider: 'cod',
            contactPhone: currentBooking.contactPhone,
            createPaymentRecord: false,
          );

      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          insetPadding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 24.h),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22.r),
          ),
          titlePadding: EdgeInsets.fromLTRB(24.w, 24.h, 24.w, 0),
          contentPadding: EdgeInsets.fromLTRB(24.w, 8.h, 24.w, 8.h),
          actionsPadding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 16.h),
          title: Row(
            children: [
              Container(
                width: 42.w,
                height: 42.w,
                decoration: BoxDecoration(
                  color: PaymentColors.infoBackground,
                  borderRadius: BorderRadius.circular(13.r),
                ),
                child: Icon(
                  Icons.payments_outlined,
                  color: PaymentColors.primary,
                  size: 21.sp,
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Text(
                  'Booking total confirmed',
                  style: AppFonts.poppins(
                    fontSize: 17.sp,
                    fontWeight: FontWeight.w600,
                    color: PaymentColors.text,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Amount due when service is complete',
                style: AppFonts.poppins(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w500,
                  color: PaymentColors.mutedText,
                ),
              ),
              SizedBox(height: 8.h),
              Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 15.h),
                decoration: BoxDecoration(
                  color: PaymentColors.infoBackground,
                  borderRadius: BorderRadius.circular(14.r),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${result.currency} '
                    '${ProductMoney.format(result.totalAmount, result.currency)}',
                    style: AppFonts.poppins(
                      fontSize: 25.sp,
                      fontWeight: FontWeight.w700,
                      color: PaymentColors.primary,
                    ),
                  ),
                ),
              ),
              SizedBox(height: 14.h),
              Text(
                'You’ll pay in cash when the service is complete. Continue with this booking?',
                style: AppFonts.poppins(
                  fontSize: 13.sp,
                  color: PaymentColors.mutedText,
                  height: 1.5,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              style: TextButton.styleFrom(
                foregroundColor: PaymentColors.mutedText,
                padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
              ),
              child: Text(
                'Not now',
                style: AppFonts.poppins(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: PaymentColors.primary,
                foregroundColor: Colors.white,
                padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 12.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12.r),
                ),
              ),
              child: Text(
                'Continue',
                style: AppFonts.poppins(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      await bookingService.createPayment(
        bookingId: result.bookingId,
        amount: result.totalAmount,
        currency: result.currency,
        country: result.country,
        paymentMethod: 'cash',
        provider: 'cod',
        status: 'pending',
      );

      // Success - navigate to confirmation
      ref.read(currentBookingProvider.notifier).completeBooking();
      if (mounted) {
        router.go('/booking/confirmation?bookingId=${result.bookingId}');
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              CustomerDeliveryAddress.isMissingAddressError(e)
                  ? 'The booking service requires a saved profile address. Update it in your profile and try again.'
                  : 'Booking failed: ${e.toString()}',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Widget _buildPaymentOption(_PaymentMethod method) {
    final isSelected = _selectedMethod == method.id;
    final isDisabled = !method.enabled;

    return GestureDetector(
      onTap: isDisabled
          ? () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Card payment is coming soon.'),
                  backgroundColor: Colors.grey,
                ),
              );
            }
          : () => setState(() => _selectedMethod = method.id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: EdgeInsets.all(20.w),
        decoration: BoxDecoration(
          color: isDisabled ? Colors.grey.shade100 : Colors.white,
          borderRadius: BorderRadius.circular(24.r),
          border: Border.all(
            color: isDisabled
                ? Colors.grey.shade300
                : isSelected
                ? const Color(0xFF3B82F6)
                : Colors.transparent,
            width: isSelected && !isDisabled ? 2.5 : 1,
          ),
          boxShadow: isDisabled
              ? []
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 12,
                  ),
                ],
        ),
        child: Row(
          children: [
            Container(
              width: 52.w,
              height: 52.w,
              decoration: BoxDecoration(
                color: isDisabled
                    ? Colors.grey.shade200
                    : method.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14.r),
              ),
              child: Center(
                child: Text(
                  method.icon,
                  style: TextStyle(
                    fontSize: 28.sp,
                    color: isDisabled ? Colors.grey.shade400 : null,
                  ),
                ),
              ),
            ),
            SizedBox(width: 16.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          method.title,
                          style: AppFonts.poppins(
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w600,
                            color: isDisabled
                                ? Colors.grey.shade500
                                : const Color(0xFF1E293B),
                          ),
                        ),
                      ),
                      if (isDisabled)
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 10.w,
                            vertical: 4.h,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade200,
                            borderRadius: BorderRadius.circular(20.r),
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          child: Text(
                            "Coming Soon",
                            style: AppFonts.poppins(
                              fontSize: 11.sp,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ),
                    ],
                  ),
                  Text(
                    method.subtitle,
                    style: AppFonts.poppins(
                      fontSize: 13.5.sp,
                      color: isDisabled
                          ? Colors.grey.shade400
                          : Colors.grey[600],
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected && !isDisabled)
              Container(
                padding: EdgeInsets.all(8.r),
                decoration: const BoxDecoration(
                  color: Color(0xFF3B82F6),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check, color: Colors.white, size: 20),
              ),
          ],
        ),
      ),
    );
  }
}

// Helper class
class _PaymentMethod {
  final String id;
  final String title;
  final String subtitle;
  final String icon;
  final Color color;
  final bool enabled;

  _PaymentMethod({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    this.enabled = true,
  });
}
