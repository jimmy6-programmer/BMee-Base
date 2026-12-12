import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:lottie/lottie.dart';

import 'dart:async';
import '../../../core/theme/payment_colors.dart';
import '../../../core/utils/checkout_phone_selection.dart';
import '../../../core/utils/delivery_address.dart';
import '../../../core/utils/product_money.dart';
import '../../../core/utils/phone_number_utils.dart';
import '../../../shared/providers/providers.dart';
import '../../../shared/services/best_discount.dart';
import '../../../shared/services/service_location_pricing.dart';
import '../../../shared/widgets/checkout_phone_fields.dart';
import '../../../services/booking_service.dart';
import '../../../services/payment_service.dart'
    show
        PaymentService,
        PaymentStatus,
        PaymentRecord,
        PaymentUiState,
        PendingPayment,
        PawaPayDepositOption;
import '../../../shared/widgets/pawapay_operator_selector.dart';

typedef SavedPendingPaymentsLoader = Future<List<PendingPayment>> Function();
typedef BookingPaymentWatcher =
    Stream<PaymentUiState> Function(String reference);
typedef BookingPaymentStatusChecker =
    Future<PaymentRecord> Function(String reference);
typedef PendingPaymentClearer = Future<void> Function(String reference);

class BookingMobileMoneyScreen extends ConsumerStatefulWidget {
  const BookingMobileMoneyScreen({
    super.key,
    this.loadPendingPayments,
    this.watchPayment,
    this.checkPaymentStatus,
    this.clearPendingPayment,
  });

  final SavedPendingPaymentsLoader? loadPendingPayments;
  final BookingPaymentWatcher? watchPayment;
  final BookingPaymentStatusChecker? checkPaymentStatus;
  final PendingPaymentClearer? clearPendingPayment;

  @override
  ConsumerState<BookingMobileMoneyScreen> createState() =>
      _BookingMobileMoneyScreenState();
}

class _BookingMobileMoneyScreenState
    extends ConsumerState<BookingMobileMoneyScreen> {
  bool _isProcessing = false;
  PaymentUiState _uiState = PaymentUiState.idle;
  String? _selectedPawaPayOptionId;
  BookingCreationResult? _pendingBooking;
  String? _pendingBookingId;
  String? _activePaymentReference;
  bool _confirmationNavigated = false;
  bool _isRestoringPendingPayment = true;
  StreamSubscription<PaymentUiState>? _paymentStateSubscription;

  Widget _buildMobileWinnerDiscountRow(
    BestDiscountResult result, {
    String? currency,
  }) {
    final cur = currency ?? 'RWF';
    final savings = result.savings.clamp(0.0, double.infinity);

    String savingsText;
    if (result.discountType == 'percentage' && result.discountValue != null) {
      savingsText =
          '-${result.discountValue!.toInt()}%  (Saved $cur ${ProductMoney.format(savings, cur)})';
    } else {
      savingsText = '-$cur ${ProductMoney.format(savings, cur)}';
    }

    return Row(
      children: [
        Expanded(
          child: Text(
            result.discountRowLabel,
            style: AppFonts.poppins(
              fontSize: 14.sp,
              color: PaymentColors.success,
            ),
          ),
        ),
        Text(
          savingsText,
          style: AppFonts.poppins(
            fontSize: 14.sp,
            fontWeight: FontWeight.w600,
            color: PaymentColors.success,
          ),
        ),
      ],
    );
  }

  Widget _buildMobilePriceRow(
    String label,
    double amount, {
    bool isTotal = false,
    String? currency,
  }) {
    final cur = currency ?? 'RWF';
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            label,
            style: AppFonts.poppins(
              fontSize: isTotal ? 18.sp : 15.sp,
              fontWeight: isTotal ? FontWeight.w700 : FontWeight.w500,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(
          "$cur ${ProductMoney.format(amount, cur)}",
          style: AppFonts.poppins(
            fontSize: isTotal ? 22.sp : 16.sp,
            fontWeight: isTotal ? FontWeight.w700 : FontWeight.w600,
            color: isTotal ? PaymentColors.primary : Colors.black87,
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    final paymentStateSubscription = _paymentStateSubscription;
    _paymentStateSubscription = null;
    if (paymentStateSubscription != null) {
      unawaited(paymentStateSubscription.cancel());
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    debugPrint('*** MOBILE MONEY SCREEN LOADED ***');
    unawaited(_restorePendingBookingPayment());
  }

  Widget _buildPaymentStatusScreen({
    required PaymentUiState state,
    required bool canCheckStatus,
    required bool canReturnToPayment,
    String? bookingId,
    bool restoring = false,
  }) {
    final isTimeout = state == PaymentUiState.timeout;
    final isFailure =
        state == PaymentUiState.failure || state == PaymentUiState.cancelled;
    final isSuccess = state == PaymentUiState.success;
    final accent = isSuccess
        ? PaymentColors.success
        : isFailure || isTimeout
        ? PaymentColors.error
        : PaymentColors.primary;
    final title = restoring
        ? 'Checking your payment…'
        : isSuccess
        ? 'Payment confirmed'
        : isFailure
        ? 'Payment not completed'
        : isTimeout
        ? 'Still confirming your payment'
        : 'Processing your payment…';
    final subtitle = restoring
        ? 'We’re securely checking whether you already have a payment in progress.'
        : isSuccess
        ? 'Your payment is confirmed. Your booking is ready.'
        : state == PaymentUiState.cancelled
        ? 'The payment was cancelled. You can return to payment and try again.'
        : isFailure
        ? 'The payment could not be completed. You can safely try again.'
        : isTimeout
        ? 'We haven’t received confirmation yet. Your payment may still be processing—please check before trying again.'
        : 'Please wait while we confirm your payment with the mobile money provider.';

    return Scaffold(
      backgroundColor: PaymentColors.background,
      body: DecoratedBox(
        decoration: const BoxDecoration(color: PaymentColors.background),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final animationSize = constraints.maxWidth.clamp(144.0, 196.0);
              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 20,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(30),
                          border: Border.all(
                            color: PaymentColors.primary.withValues(
                              alpha: 0.16,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.shield_outlined,
                              color: PaymentColors.primary,
                              size: 16,
                            ),
                            const SizedBox(width: 7),
                            Text(
                              'SECURE PAYMENT',
                              style: AppFonts.poppins(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: PaymentColors.primaryDark,
                                letterSpacing: 1.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
                        decoration: BoxDecoration(
                          color: PaymentColors.surface,
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(color: PaymentColors.border),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.06),
                              blurRadius: 18,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Column(
                          children: [
                            SizedBox(
                              width: animationSize,
                              height: animationSize,
                              child: isFailure || isTimeout || isSuccess
                                  ? Center(
                                      child: Container(
                                        width: 112,
                                        height: 112,
                                        decoration: BoxDecoration(
                                          color: accent.withValues(alpha: 0.1),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          isSuccess
                                              ? Icons.check_rounded
                                              : isFailure
                                              ? Icons.close_rounded
                                              : Icons.schedule_rounded,
                                          color: accent,
                                          size: 58,
                                        ),
                                      ),
                                    )
                                  : Lottie.asset(
                                      'assets/animations/payment_processing.json',
                                      fit: BoxFit.contain,
                                      repeat: true,
                                    ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              title,
                              textAlign: TextAlign.center,
                              style: AppFonts.poppins(
                                fontSize: 21,
                                fontWeight: FontWeight.w600,
                                color: PaymentColors.text,
                                height: 1.3,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              subtitle,
                              textAlign: TextAlign.center,
                              style: AppFonts.poppins(
                                fontSize: 13,
                                color: PaymentColors.mutedText,
                                height: 1.65,
                              ),
                            ),
                            if (!isFailure && !isTimeout && !isSuccess) ...[
                              const SizedBox(height: 20),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 11,
                                ),
                                decoration: BoxDecoration(
                                  color: PaymentColors.infoBackground,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.info_outline_rounded,
                                      size: 18,
                                      color: PaymentColors.primary,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Approve the payment prompt on your phone if it appears.',
                                        style: AppFonts.poppins(
                                          fontSize: 11,
                                          color: PaymentColors.primaryDark,
                                          height: 1.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (canCheckStatus) ...[
                              const SizedBox(height: 22),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton(
                                  onPressed: _isProcessing
                                      ? null
                                      : _checkPaymentStatus,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: PaymentColors.primary,
                                    foregroundColor: Colors.white,
                                    disabledBackgroundColor: const Color(
                                      0xFF93C5FD,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(15),
                                    ),
                                  ),
                                  child: _isProcessing
                                      ? SizedBox(
                                          width: 18,
                                          height: 18,
                                          child:
                                              const CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white,
                                              ),
                                        )
                                      : Text(
                                          'Check payment status',
                                          style: AppFonts.poppins(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                ),
                              ),
                            ],
                            if (canReturnToPayment) ...[
                              const SizedBox(height: 12),
                              TextButton(
                                onPressed: () {
                                  setState(
                                    () => _uiState = PaymentUiState.idle,
                                  );
                                },
                                child: Text(
                                  'Back to payment',
                                  style: AppFonts.poppins(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: PaymentColors.primary,
                                  ),
                                ),
                              ),
                            ] else if (!restoring) ...[
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: () => context.go('/bookings'),
                                child: Text(
                                  'Leave safely',
                                  style: AppFonts.poppins(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: PaymentColors.mutedText,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Your payment details are protected.',
                        textAlign: TextAlign.center,
                        style: AppFonts.poppins(
                          fontSize: 11,
                          color: PaymentColors.mutedText,
                        ),
                      ),
                      if (isSuccess && bookingId != null)
                        TextButton(
                          onPressed: () => context.go(
                            '/booking/confirmation?bookingId=$bookingId',
                          ),
                          child: const Text('Continue to booking'),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentBooking = ref.watch(currentBookingProvider);
    final currentCountry = ref.watch(countryProvider);
    final pawaPayConfiguration = ref.watch(pawaPayDepositConfigurationProvider);

    if (_isRestoringPendingPayment) {
      return _buildPaymentStatusScreen(
        state: PaymentUiState.loading,
        canCheckStatus: false,
        canReturnToPayment: false,
        restoring: true,
      );
    }

    if (_uiState == PaymentUiState.failure ||
        _uiState == PaymentUiState.cancelled) {
      return _buildPaymentStatusScreen(
        state: _uiState,
        canCheckStatus: false,
        canReturnToPayment:
            currentBooking != null && currentBooking.dateTime != null,
      );
    }

    if (currentBooking == null || currentBooking.dateTime == null) {
      if (_activePaymentReference != null && _pendingBookingId != null) {
        return _buildPaymentStatusScreen(
          state: _uiState,
          canCheckStatus: _uiState != PaymentUiState.success,
          canReturnToPayment: false,
          bookingId: _pendingBookingId,
        );
      }
      return const Scaffold(
        body: Center(child: Text('No booking data available')),
      );
    }

    if (_activePaymentReference != null && _pendingBookingId != null) {
      return _buildPaymentStatusScreen(
        state: _uiState,
        canCheckStatus: _uiState != PaymentUiState.success,
        canReturnToPayment: false,
        bookingId: _pendingBookingId,
      );
    }

    final service = currentBooking.service;
    final provider = currentBooking.provider;
    final addons = currentBooking.addons
        .where((addon) => addon.isSelected)
        .toList();

    final providerService = provider.servicesPrices.firstWhere(
      (ps) => ps.serviceId == service.id,
      orElse: () => provider.servicesPrices.first,
    );

    final addonsTotal = addons.fold<double>(
      0.0,
      (sum, addon) => sum + addon.totalPrice,
    );

    final bestResult = BestDiscountResolver.resolveBestDiscountFromStub(
      originalPrice: providerService.price,
      providerService: providerService,
      promoStub: currentBooking.promoDiscount,
      addonTotal: 0.0,
    );

    final basePrice = bestResult.finalPrice;
    final locationSurcharge = calculateServiceLocationSurcharge(
      serviceLocation: currentBooking.serviceLocation,
      basePrice: providerService.price,
    );
    final currency = providerService.currency;
    final finalPrice = ProductMoney.round(
      basePrice + locationSurcharge + addonsTotal,
      currency,
    );
    final depositOptions =
        pawaPayConfiguration.asData?.value
            .where((configuration) => configuration.code == currentCountry)
            .expand((configuration) => configuration.options)
            .where((option) => option.currency == currency)
            .toList(growable: false) ??
        const <PawaPayDepositOption>[];
    final selectedOptions = depositOptions.where(
      (option) => option.id == _selectedPawaPayOptionId,
    );
    final selectedPawaPayOption = selectedOptions.isNotEmpty
        ? selectedOptions.first
        : depositOptions.length == 1
        ? depositOptions.single
        : null;

    // The payment number comes from the checkout selection: the contact phone
    // when the customer chose the same number, otherwise the separate
    // Mobile Money number. It is never read from hidden form state here.
    final paymentPhone = currentBooking.paymentPhone.trim();
    final paymentPhoneError = paymentPhone.isEmpty
        ? 'Enter the Mobile Money number to pay with.'
        : CheckoutPhoneSelection.normalizePaymentPhone(
            paymentPhone,
            countryCode: currentCountry,
          ).$2;
    final isPhoneValid = paymentPhoneError == null;
    final canPay =
        !_isProcessing &&
        !_isRestoringPendingPayment &&
        _activePaymentReference == null &&
        _uiState != PaymentUiState.pending &&
        _uiState != PaymentUiState.timeout &&
        isPhoneValid &&
        selectedPawaPayOption != null;
    final hasDeliveryAddress = CustomerDeliveryAddress.hasRequiredFields(
      currentBooking.deliveryAddress,
      currentBooking.deliveryCity,
    );
    final deliveryAddress = hasDeliveryAddress
        ? '${currentBooking.deliveryAddress}, ${currentBooking.deliveryCity}'
        : 'Enter a service address and city before continuing.';

    return Scaffold(
      backgroundColor: PaymentColors.background,
      appBar: AppBar(
        backgroundColor: PaymentColors.background,
        elevation: 0,
        title: Text(
          "Mobile Money Payment",
          style: AppFonts.poppins(
            fontWeight: FontWeight.w600,
            color: PaymentColors.text,
          ),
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
            // Delivery address — required for every service booking.
            Container(
              padding: EdgeInsets.all(14.w),
              decoration: BoxDecoration(
                color: hasDeliveryAddress
                    ? Colors.green.shade50
                    : Colors.red.shade50,
                borderRadius: BorderRadius.circular(12.r),
                border: Border.all(
                  color: hasDeliveryAddress
                      ? Colors.green.shade200
                      : Colors.red.shade200,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.location_on_outlined,
                    color: hasDeliveryAddress
                        ? Colors.green.shade700
                        : Colors.red.shade700,
                    size: 20.sp,
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Delivery address',
                          style: AppFonts.poppins(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey[700],
                          ),
                        ),
                        SizedBox(height: 2.h),
                        Text(
                          deliveryAddress,
                          softWrap: true,
                          maxLines: null,
                          style: AppFonts.poppins(
                            fontSize: 13.sp,
                            color: Colors.grey[700],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: 20.h),
            Container(
              padding: EdgeInsets.all(20.w),
              decoration: BoxDecoration(
                color: PaymentColors.surface,
                borderRadius: BorderRadius.circular(20.r),
                border: Border.all(color: PaymentColors.border),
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
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              service.name,
                              style: AppFonts.poppins(
                                fontSize: 18.sp,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(height: 4.h),
                            Text(
                              provider.name,
                              style: AppFonts.poppins(
                                fontSize: 14.sp,
                                color: PaymentColors.mutedText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 20.h),
                  const Divider(),
                  SizedBox(height: 12.h),
                  _buildMobilePriceRow(
                    "Original Price",
                    providerService.price,
                    currency: currency,
                  ),
                  if (bestResult.hasDiscount) ...[
                    SizedBox(height: 8.h),
                    _buildMobileWinnerDiscountRow(
                      bestResult,
                      currency: currency,
                    ),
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
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (addons.isNotEmpty) ...[
                    SizedBox(height: 12.h),
                    const Divider(),
                    SizedBox(height: 12.h),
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
                  if (locationSurcharge > 0) ...[
                    SizedBox(height: 12.h),
                    const Divider(),
                    SizedBox(height: 12.h),
                    _buildMobilePriceRow(
                      "Outdoor service fee (25%)",
                      locationSurcharge,
                      currency: currency,
                    ),
                  ],
                  SizedBox(height: 16.h),
                  const Divider(),
                  SizedBox(height: 12.h),
                  _buildMobilePriceRow(
                    "Estimated total",
                    finalPrice,
                    isTotal: true,
                    currency: currency,
                  ),
                ],
              ),
            ),

            SizedBox(height: 32.h),

            Text(
              "Payment Number",
              style: AppFonts.poppins(
                fontSize: 18.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 16.h),

            MobileMoneyPaymentNumberSummary(
              paymentPhone: paymentPhone.isEmpty
                  ? 'No payment number selected'
                  : paymentPhone,
              sameAsContact:
                  currentBooking.paymentPhoneMode ==
                  MobileMoneyPhoneMode.sameAsContact,
            ),
            if (!isPhoneValid) ...[
              SizedBox(height: 8.h),
              Text(
                paymentPhoneError ?? 'Enter a valid phone number.',
                style: AppFonts.poppins(
                  fontSize: 12.sp,
                  color: PaymentColors.error,
                ),
              ),
            ],

            SizedBox(height: 16.h),
            PawaPayOperatorSelector(
              options: depositOptions,
              selectedId: _selectedPawaPayOptionId,
              isLoading: pawaPayConfiguration.isLoading,
              error: pawaPayConfiguration.hasError
                  ? pawaPayConfiguration.error
                  : null,
              onRetry: () =>
                  ref.invalidate(pawaPayDepositConfigurationProvider),
              onChanged: (option) => setState(() {
                _selectedPawaPayOptionId = option?.id;
              }),
            ),
            SizedBox(height: 16.h),

            Container(
              padding: EdgeInsets.all(16.w),
              decoration: BoxDecoration(
                color: PaymentColors.infoBackground,
                borderRadius: BorderRadius.circular(12.r),
                border: Border.all(color: PaymentColors.border),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    color: PaymentColors.primary,
                    size: 20.sp,
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Text(
                      "A payment prompt will be sent to your phone. Please confirm the payment to complete your booking.",
                      style: AppFonts.poppins(
                        fontSize: 14.sp,
                        color: PaymentColors.primaryDark,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            SizedBox(height: 40.h),

            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _isProcessing
                        ? null
                        : () {
                            if (context.canPop()) {
                              context.pop();
                            }
                          },
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: PaymentColors.primary),
                      padding: EdgeInsets.symmetric(vertical: 16.h),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(30.r),
                      ),
                    ),
                    child: Text(
                      "Cancel",
                      style: AppFonts.poppins(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w600,
                        color: PaymentColors.primary,
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 16.w),
                Expanded(
                  child: ElevatedButton(
                    onPressed: canPay
                        ? () => _processMobileMoneyPayment(
                            currentBooking,
                            providerService,
                            selectedPawaPayOption,
                          )
                        : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: canPay
                          ? PaymentColors.primary
                          : Colors.grey.shade300,
                      padding: EdgeInsets.symmetric(vertical: 16.h),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(30.r),
                      ),
                    ),
                    child: _isProcessing
                        ? Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 20.w,
                                height: 20.w,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor:
                                      const AlwaysStoppedAnimation<Color>(
                                        Colors.white,
                                      ),
                                ),
                              ),
                              SizedBox(width: 12.w),
                              Text(
                                "Sending...",
                                style: AppFonts.poppins(
                                  fontSize: 16.sp,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          )
                        : Text(
                            "Confirm",
                            style: AppFonts.poppins(
                              fontSize: 16.sp,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 20.h),
          ],
        ),
      ),
    );
  }

  Future<void> _processMobileMoneyPayment(
    BookingState booking,
    dynamic providerService,
    PawaPayDepositOption paymentOption,
  ) async {
    if (_isProcessing) return;

    final country = ref.read(countryProvider);
    final paymentPhone = booking.paymentPhone.trim();
    final (
      formattedPhone,
      phoneError,
    ) = CheckoutPhoneSelection.normalizePaymentPhone(
      paymentPhone,
      countryCode: country,
    );
    if (phoneError != null || formattedPhone == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(phoneError ?? 'Invalid phone number.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (booking.contactPhone.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter the phone number we can reach you at.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (!CustomerDeliveryAddress.hasRequiredFields(
      booking.deliveryAddress,
      booking.deliveryCity,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a service address and city before continuing.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    debugPrint(
      'BOOKING_MM_PAY: payment=${PhoneNumberUtils.mask(formattedPhone)} '
      'sameAsContact=${booking.paymentPhoneMode == MobileMoneyPhoneMode.sameAsContact} '
      'country=$country',
    );

    setState(() {
      _isProcessing = true;
      _uiState = PaymentUiState.loading;
    });

    try {
      // 1) Create the booking first so we have a booking_id to link the payment.
      //    Skip the local payment record because PawaPay's Edge Function
      //    creates it server-side. If we inserted a 'completed' payment here
      //    the sync_payment_to_order trigger would flip the booking out of
      //    'pending' before the Edge Function checks it.
      final bookingResult = _pendingBooking ??= await BookingService()
          .processCompleteBooking(
            booking: booking,
            providerService: providerService,
            country: country,
            currency: paymentOption.currency,
            paymentMethod: 'mobile_money',
            paymentProvider: 'pawapay',
            contactPhone: booking.contactPhone,
            createPaymentRecord: false,
          );
      _pendingBookingId = bookingResult.bookingId;

      if (bookingResult.country != country ||
          bookingResult.currency != paymentOption.currency) {
        throw StateError(
          'The selected wallet does not match the saved booking market and currency.',
        );
      }
      if (!mounted) return;
      final shouldContinue = await showDialog<bool>(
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
                  Icons.receipt_long_rounded,
                  color: PaymentColors.primary,
                  size: 21.sp,
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Text(
                  'Confirm booking total',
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
                'Your confirmed total',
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
                    '${bookingResult.currency} '
                    '${ProductMoney.format(bookingResult.totalAmount, bookingResult.currency)}',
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
                'Continue to send a payment request to your mobile money number?',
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
      if (!mounted) return;
      if (shouldContinue != true) {
        setState(() => _uiState = PaymentUiState.idle);
        return;
      }

      // 2) Initiate the PawaPay deposit through the Edge Function (no API key here).
      final initiation = await PaymentService().initiateDeposit(
        bookingId: bookingResult.bookingId,
        phoneNumber: formattedPhone,
        amount: bookingResult.totalAmount,
        country: bookingResult.country,
        provider: paymentOption.provider,
        currency: bookingResult.currency,
        paymentMethod: 'mobile_money',
      );
      _activePaymentReference = initiation.paymentReference;
      _pendingBookingId = bookingResult.bookingId;
      try {
        await PaymentService().savePendingPayment(
          paymentReference: initiation.paymentReference,
          parentId: bookingResult.bookingId,
          parentType: 'booking',
        );
      } catch (error) {
        debugPrint(
          'BOOKING_MM_PAY: pending payment persistence failed (${error.runtimeType})',
        );
      }

      // Realtime is only a fast path; PaymentService also polls the
      // authenticated status endpoint and times out to the manual check UI.
      await _watchPendingPayment(
        initiation.paymentReference,
        bookingResult.bookingId,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _uiState = PaymentUiState.idle);
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              CustomerDeliveryAddress.isMissingAddressError(e)
                  ? 'The booking service requires a saved profile address. Update it in your profile and try again.'
                  : 'Payment failed: ${e.toString()}',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _restorePendingBookingPayment() async {
    try {
      final pending =
          await (widget.loadPendingPayments?.call() ??
              PaymentService().getSavedPendingPayments(parentType: 'booking'));
      if (!mounted) return;
      if (pending.isEmpty || _activePaymentReference != null) {
        setState(() => _isRestoringPendingPayment = false);
        return;
      }
      final saved = pending.last;
      _activePaymentReference = saved.paymentReference;
      _pendingBookingId = saved.parentId;
      setState(() {
        _uiState = PaymentUiState.pending;
        _isRestoringPendingPayment = false;
      });
      await _watchPendingPayment(saved.paymentReference, saved.parentId);
    } catch (error) {
      debugPrint(
        'BOOKING_MM: could not restore pending payment (${error.runtimeType})',
      );
      if (mounted) {
        setState(() {
          _uiState = PaymentUiState.timeout;
          _isRestoringPendingPayment = false;
        });
      }
    }
  }

  Future<void> _watchPendingPayment(String reference, String bookingId) async {
    debugPrint(
      'BOOKING_MM: starting payment watch reference=$reference bookingId=$bookingId',
    );
    final previousSubscription = _paymentStateSubscription;
    _paymentStateSubscription = null;
    await previousSubscription?.cancel();
    if (!mounted) return;

    final stream =
        widget.watchPayment?.call(reference) ??
        PaymentService().watchPayment(
          reference: reference,
          timeout: const Duration(minutes: 5),
        );
    debugPrint(
      'BOOKING_MM: payment watch stream obtained reference=$reference',
    );
    late final StreamSubscription<PaymentUiState> subscription;
    subscription = stream.listen(
      (state) {
        debugPrint(
          'BOOKING_MM: payment state received state=$state reference=$reference bookingId=$bookingId',
        );
        unawaited(
          _handlePaymentState(state, reference, bookingId, subscription),
        );
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint(
          'BOOKING_MM: payment status stream failed (${error.runtimeType})',
        );
        if (mounted) {
          setState(() => _uiState = PaymentUiState.timeout);
        }
        unawaited(_cancelPaymentSubscription(subscription));
      },
      onDone: () {
        debugPrint(
          'BOOKING_MM: payment watch stream done state=$_uiState reference=$reference',
        );
        if (identical(_paymentStateSubscription, subscription)) {
          _paymentStateSubscription = null;
          if (mounted &&
              (_uiState == PaymentUiState.pending ||
                  _uiState == PaymentUiState.loading)) {
            setState(() => _uiState = PaymentUiState.timeout);
          }
        }
      },
    );
    _paymentStateSubscription = subscription;
    debugPrint(
      'BOOKING_MM: payment watch subscription active reference=$reference',
    );
  }

  Future<void> _handlePaymentState(
    PaymentUiState state,
    String reference,
    String bookingId,
    StreamSubscription<PaymentUiState> subscription,
  ) async {
    if (!mounted) return;
    setState(() => _uiState = state);
    try {
      switch (state) {
        case PaymentUiState.success:
          await _completeBookingPayment(reference, bookingId);
          await _cancelPaymentSubscription(subscription);
          return;
        case PaymentUiState.failure:
        case PaymentUiState.cancelled:
          await _clearPendingPayment(reference);
          if (!mounted) return;
          _activePaymentReference = null;
          _pendingBookingId = null;
          setState(() => _uiState = state);
          await _cancelPaymentSubscription(subscription);
          return;
        case PaymentUiState.timeout:
          await _cancelPaymentSubscription(subscription);
          return;
        case PaymentUiState.pending:
        case PaymentUiState.loading:
        case PaymentUiState.idle:
          return;
      }
    } catch (error) {
      debugPrint(
        'BOOKING_MM: payment status handling failed (${error.runtimeType})',
      );
      if (mounted) {
        setState(() => _uiState = PaymentUiState.timeout);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not confirm the payment status. Please check again.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _cancelPaymentSubscription(
    StreamSubscription<PaymentUiState> subscription,
  ) async {
    if (!identical(_paymentStateSubscription, subscription)) return;
    _paymentStateSubscription = null;
    await subscription.cancel();
  }

  Future<void> _completeBookingPayment(
    String reference,
    String bookingId,
  ) async {
    await _clearPendingPayment(reference);
    if (!mounted || _confirmationNavigated) return;
    _confirmationNavigated = true;
    _activePaymentReference = null;
    ref.invalidate(userBookingsProvider);
    ref.read(currentBookingProvider.notifier).completeBooking();
    context.go('/booking/confirmation?bookingId=$bookingId');
  }

  Future<void> _checkPaymentStatus() async {
    final reference = _activePaymentReference;
    final bookingId = _pendingBookingId;
    if (reference == null || bookingId == null || _isProcessing) return;

    setState(() => _isProcessing = true);
    try {
      final payment =
          await (widget.checkPaymentStatus?.call(reference) ??
              PaymentService().getStatus(reference: reference, refresh: true));
      if (!mounted) return;
      switch (payment.status) {
        case PaymentStatus.completed:
          await _completeBookingPayment(reference, bookingId);
          break;
        case PaymentStatus.failed:
        case PaymentStatus.cancelled:
        case PaymentStatus.expired:
          await _clearPendingPayment(reference);
          if (!mounted) return;
          _activePaymentReference = null;
          _pendingBookingId = null;
          setState(
            () => _uiState = payment.status == PaymentStatus.cancelled
                ? PaymentUiState.cancelled
                : PaymentUiState.failure,
          );
          break;
        case PaymentStatus.pending:
        case PaymentStatus.unknown:
          setState(() => _uiState = PaymentUiState.timeout);
          break;
      }
    } catch (error) {
      if (mounted) {
        setState(() => _uiState = PaymentUiState.timeout);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not confirm the payment status. Please check again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _clearPendingPayment(String reference) async {
    await (widget.clearPendingPayment?.call(reference) ??
        PaymentService().clearPendingPayment(reference));
  }
}
