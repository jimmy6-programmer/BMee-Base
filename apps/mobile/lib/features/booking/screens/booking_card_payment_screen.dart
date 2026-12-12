import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/payment_colors.dart';
import '../../../core/utils/delivery_address.dart';
import '../../../core/utils/product_money.dart';
import '../../../shared/providers/providers.dart';
import '../../../shared/models/models.dart';
import '../../../shared/services/best_discount.dart';
import '../../../shared/services/service_location_pricing.dart';
import '../../../services/booking_service.dart';

class BookingCardPaymentScreen extends ConsumerStatefulWidget {
  const BookingCardPaymentScreen({super.key});

  @override
  ConsumerState<BookingCardPaymentScreen> createState() =>
      _BookingCardPaymentScreenState();
}

class _BookingCardPaymentScreenState
    extends ConsumerState<BookingCardPaymentScreen> {
  final TextEditingController _cardHolderController = TextEditingController();
  final TextEditingController _cardNumberController = TextEditingController();
  final TextEditingController _expiryController = TextEditingController();
  final TextEditingController _cvvController = TextEditingController();

  bool _isFormValid = false;
  bool _isProcessing = false;
  BookingCreationResult? _pendingBooking;

  // ── ONE winning discount row ────────────────────────────────────────────
  Widget _buildCardWinnerDiscountRow(
    BestDiscountResult result, {
    String? currency,
  }) {
    final cur = currency ?? 'RWF';
    final savings = result.savings.clamp(0.0, double.infinity);

    String savingsText;
    if (result.discountType == 'percentage' && result.discountValue != null) {
      savingsText =
          '-${result.discountValue!.toInt()}%  '
          '(Saved $cur ${ProductMoney.format(savings, cur)})';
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

  Widget _buildCardPriceRow(String label, double amount, {String? currency}) {
    final cur = currency ?? 'RWF';
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            label,
            style: AppFonts.poppins(
              fontSize: 15.sp,
              fontWeight: FontWeight.w500,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(
          "$cur ${ProductMoney.format(amount, cur)}",
          style: AppFonts.poppins(
            fontSize: 16.sp,
            fontWeight: FontWeight.w600,
            color: PaymentColors.text,
          ),
        ),
      ],
    );
  }

  InputDecoration _cardFieldDecoration({
    required String hint,
    required IconData icon,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14.r),
      borderSide: const BorderSide(color: PaymentColors.border),
    );
    return InputDecoration(
      hintText: hint,
      prefixIcon: Icon(icon, color: PaymentColors.mutedText, size: 20.sp),
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      contentPadding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 14.h),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: const BorderSide(color: PaymentColors.primary, width: 1.5),
      ),
      hintStyle: AppFonts.poppins(
        fontSize: 13.sp,
        color: PaymentColors.mutedText,
      ),
    );
  }

  Widget _buildExpiryField() {
    return TextField(
      controller: _expiryController,
      keyboardType: TextInputType.number,
      maxLength: 5,
      decoration: _cardFieldDecoration(
        hint: "MM/YY",
        icon: Icons.event_outlined,
      ).copyWith(counterText: ''),
      style: AppFonts.poppins(fontSize: 15.sp, color: PaymentColors.text),
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        TextInputFormatter.withFunction((oldValue, newValue) {
          return TextEditingValue(
            text: _formatExpiryDate(newValue.text),
            selection: TextSelection.collapsed(
              offset: _formatExpiryDate(newValue.text).length,
            ),
          );
        }),
      ],
    );
  }

  Widget _buildSecurityCodeField() {
    return TextField(
      controller: _cvvController,
      keyboardType: TextInputType.number,
      maxLength: 4,
      decoration: _cardFieldDecoration(
        hint: "CVV",
        icon: Icons.lock_outline_rounded,
      ).copyWith(counterText: ''),
      style: AppFonts.poppins(fontSize: 15.sp, color: PaymentColors.text),
      obscureText: true,
    );
  }

  @override
  void dispose() {
    _cardHolderController.removeListener(_validateForm);
    _cardHolderController.dispose();
    _cardNumberController.removeListener(_validateForm);
    _cardNumberController.dispose();
    _expiryController.removeListener(_validateForm);
    _expiryController.dispose();
    _cvvController.removeListener(_validateForm);
    _cvvController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    debugPrint('*** CARD PAYMENT SCREEN LOADED ***');
    _cardHolderController.addListener(_validateForm);
    _cardNumberController.addListener(_validateForm);
    _expiryController.addListener(_validateForm);
    _cvvController.addListener(_validateForm);
  }

  void _validateForm() {
    debugPrint(
      'CARD_VALIDATE => '
      'holder=${_cardHolderController.text.trim().isNotEmpty} '
      'cardDigits=${_cardNumberController.text.replaceAll(" ", "").length} '
      'expiry=${_expiryController.text} '
      'cvvLen=${_cvvController.text.length} '
      'isProcessing=$_isProcessing',
    );
    setState(() {
      _isFormValid =
          _cardHolderController.text.trim().isNotEmpty &&
          _cardNumberController.text.replaceAll(' ', '').length == 16 &&
          RegExp(r'^\d{2}/\d{2}$').hasMatch(_expiryController.text) &&
          _cvvController.text.length >= 3 &&
          _cvvController.text.length <= 4;
    });
    debugPrint(
      'CARD_VALIDATE_RESULT => '
      'holder=${_cardHolderController.text.trim().isNotEmpty} '
      'cardDigits=${_cardNumberController.text.replaceAll(" ", "").length} '
      'expiry=${_expiryController.text} '
      'cvvLen=${_cvvController.text.length} '
      '_isFormValid=$_isFormValid',
    );
  }

  String _formatCardNumber(String value) {
    // Remove all spaces and limit to 16 digits
    String digitsOnly = value.replaceAll(RegExp(r'\D'), '');
    if (digitsOnly.length > 16) {
      digitsOnly = digitsOnly.substring(0, 16);
    }

    // Add spaces every 4 digits
    String formatted = '';
    for (int i = 0; i < digitsOnly.length; i++) {
      if (i > 0 && i % 4 == 0) {
        formatted += ' ';
      }
      formatted += digitsOnly[i];
    }

    return formatted;
  }

  String _formatExpiryDate(String value) {
    // Remove all non-digits
    String digitsOnly = value.replaceAll(RegExp(r'\D'), '');

    // Add slash after 2 digits
    if (digitsOnly.length >= 2) {
      digitsOnly =
          '${digitsOnly.substring(0, 2)}/'
          '${digitsOnly.substring(2, digitsOnly.length > 4 ? 4 : digitsOnly.length)}';
    }

    return digitsOnly;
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
    final addons = currentBooking.addons
        .where((addon) => addon.isSelected)
        .toList();

    // ── Centralised pricing — one discount only via resolver ─────────────────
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
      addonTotal: 0.0, // added separately below
    );

    // Base = service after best discount
    final basePrice = bestResult.finalPrice;
    final locationSurcharge = calculateServiceLocationSurcharge(
      serviceLocation: currentBooking.serviceLocation,
      basePrice: providerService.price,
    );
    final originalPrice = providerService.price;
    final currency = providerService.currency;
    // Total = base + location surcharge + add-ons
    final finalPrice = ProductMoney.round(
      basePrice + locationSurcharge + addonsTotal,
      currency,
    );

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: PaymentColors.background,
      appBar: AppBar(
        backgroundColor: PaymentColors.background,
        elevation: 0,
        title: Text(
          "Card payment",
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
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 28.h),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 11.w,
                        vertical: 7.h,
                      ),
                      decoration: BoxDecoration(
                        color: PaymentColors.infoBackground,
                        borderRadius: BorderRadius.circular(20.r),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 14.sp,
                            color: PaymentColors.primary,
                          ),
                          SizedBox(width: 6.w),
                          Text(
                            'SECURE CHECKOUT',
                            style: AppFonts.poppins(
                              fontSize: 10.sp,
                              fontWeight: FontWeight.w600,
                              color: PaymentColors.primaryDark,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 14.h),
                // Booking summary and payment amount
                Container(
                  padding: EdgeInsets.all(18.w),
                  decoration: BoxDecoration(
                    color: PaymentColors.surface,
                    borderRadius: BorderRadius.circular(18.r),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.035),
                        blurRadius: 14,
                        offset: const Offset(0, 3),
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
                                    color: PaymentColors.text,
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
                                SizedBox(height: 10.h),
                                Row(
                                  children: [
                                    Icon(
                                      Icons.calendar_today_outlined,
                                      size: 15.sp,
                                      color: PaymentColors.mutedText,
                                    ),
                                    SizedBox(width: 7.w),
                                    Expanded(
                                      child: Text(
                                        '${MaterialLocalizations.of(context).formatMediumDate(selectedDateTime)} · '
                                        '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(selectedDateTime))}',
                                        style: AppFonts.poppins(
                                          fontSize: 12.sp,
                                          color: PaymentColors.mutedText,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 18.h),
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.symmetric(
                          horizontal: 16.w,
                          vertical: 14.h,
                        ),
                        decoration: BoxDecoration(
                          color: PaymentColors.infoBackground,
                          borderRadius: BorderRadius.circular(14.r),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Estimated total',
                              style: AppFonts.poppins(
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w500,
                                color: PaymentColors.primaryDark,
                              ),
                            ),
                            SizedBox(height: 3.h),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                '$currency ${ProductMoney.format(finalPrice, currency)}',
                                style: AppFonts.poppins(
                                  fontSize: 25.sp,
                                  fontWeight: FontWeight.w700,
                                  color: PaymentColors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: 16.h),
                      const Divider(),
                      SizedBox(height: 12.h),

                      // Original Price
                      _buildCardPriceRow(
                        "Original Price",
                        originalPrice,
                        currency: currency,
                      ),
                      // ── BEST discount row — exactly ONE, never both ────────────
                      if (bestResult.hasDiscount) ...[
                        SizedBox(height: 8.h),
                        _buildCardWinnerDiscountRow(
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
                            color: const Color(
                              0xFF10B981,
                            ).withValues(alpha: 0.08),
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
                        _buildCardPriceRow(
                          "Outdoor service fee (25%)",
                          locationSurcharge,
                          currency: currency,
                        ),
                      ],
                    ],
                  ),
                ),

                SizedBox(height: 18.h),

                Container(
                  padding: EdgeInsets.all(18.w),
                  decoration: BoxDecoration(
                    color: PaymentColors.surface,
                    borderRadius: BorderRadius.circular(18.r),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.035),
                        blurRadius: 14,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 42.w,
                            height: 42.w,
                            decoration: BoxDecoration(
                              color: PaymentColors.infoBackground,
                              borderRadius: BorderRadius.circular(12.r),
                            ),
                            child: Icon(
                              Icons.credit_card_rounded,
                              color: PaymentColors.primary,
                              size: 22.sp,
                            ),
                          ),
                          SizedBox(width: 12.w),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Card details",
                                  style: AppFonts.poppins(
                                    fontSize: 17.sp,
                                    fontWeight: FontWeight.w600,
                                    color: PaymentColors.text,
                                  ),
                                ),
                                Text(
                                  'Credit or debit card',
                                  style: AppFonts.poppins(
                                    fontSize: 12.sp,
                                    color: PaymentColors.mutedText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 18.h),
                      Text(
                        'NAME ON CARD',
                        style: AppFonts.poppins(
                          fontSize: 10.sp,
                          fontWeight: FontWeight.w600,
                          color: PaymentColors.mutedText,
                          letterSpacing: 0.6,
                        ),
                      ),
                      SizedBox(height: 6.h),
                      TextField(
                        controller: _cardHolderController,
                        decoration: _cardFieldDecoration(
                          hint: "Name as shown on card",
                          icon: Icons.person_outline_rounded,
                        ),
                        style: AppFonts.poppins(
                          fontSize: 15.sp,
                          color: PaymentColors.text,
                        ),
                        textCapitalization: TextCapitalization.words,
                      ),
                      SizedBox(height: 14.h),
                      Text(
                        'CARD NUMBER',
                        style: AppFonts.poppins(
                          fontSize: 10.sp,
                          fontWeight: FontWeight.w600,
                          color: PaymentColors.mutedText,
                          letterSpacing: 0.6,
                        ),
                      ),
                      SizedBox(height: 6.h),
                      TextField(
                        controller: _cardNumberController,
                        keyboardType: TextInputType.number,
                        maxLength: 19,
                        decoration: _cardFieldDecoration(
                          hint: "1234 5678 9012 3456",
                          icon: Icons.credit_card_outlined,
                        ).copyWith(counterText: ''),
                        style: AppFonts.poppins(
                          fontSize: 15.sp,
                          color: PaymentColors.text,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          TextInputFormatter.withFunction((oldValue, newValue) {
                            return TextEditingValue(
                              text: _formatCardNumber(newValue.text),
                              selection: TextSelection.collapsed(
                                offset: _formatCardNumber(newValue.text).length,
                              ),
                            );
                          }),
                        ],
                      ),
                      SizedBox(height: 14.h),
                      if (MediaQuery.sizeOf(context).width < 360) ...[
                        Text(
                          'EXPIRY DATE',
                          style: AppFonts.poppins(
                            fontSize: 10.sp,
                            fontWeight: FontWeight.w600,
                            color: PaymentColors.mutedText,
                            letterSpacing: 0.6,
                          ),
                        ),
                        SizedBox(height: 6.h),
                        _buildExpiryField(),
                        SizedBox(height: 12.h),
                        Text(
                          'SECURITY CODE',
                          style: AppFonts.poppins(
                            fontSize: 10.sp,
                            fontWeight: FontWeight.w600,
                            color: PaymentColors.mutedText,
                            letterSpacing: 0.6,
                          ),
                        ),
                        SizedBox(height: 6.h),
                        _buildSecurityCodeField(),
                      ] else
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'EXPIRY DATE',
                                    style: AppFonts.poppins(
                                      fontSize: 10.sp,
                                      fontWeight: FontWeight.w600,
                                      color: PaymentColors.mutedText,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                  SizedBox(height: 6.h),
                                  _buildExpiryField(),
                                ],
                              ),
                            ),
                            SizedBox(width: 12.w),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'SECURITY CODE',
                                    style: AppFonts.poppins(
                                      fontSize: 10.sp,
                                      fontWeight: FontWeight.w600,
                                      color: PaymentColors.mutedText,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                  SizedBox(height: 6.h),
                                  _buildSecurityCodeField(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      SizedBox(height: 16.h),
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 12.w,
                          vertical: 10.h,
                        ),
                        decoration: BoxDecoration(
                          color: PaymentColors.infoBackground,
                          borderRadius: BorderRadius.circular(10.r),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.shield_outlined,
                              color: PaymentColors.primary,
                              size: 19.sp,
                            ),
                            SizedBox(width: 10.w),
                            Expanded(
                              child: Text(
                                "Your details are encrypted. We never store your CVV or full card number.",
                                style: AppFonts.poppins(
                                  fontSize: 11.sp,
                                  color: PaymentColors.primaryDark,
                                  height: 1.45,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 12.h),
          decoration: BoxDecoration(
            color: PaymentColors.surface,
            border: const Border(
              top: BorderSide(color: PaymentColors.border, width: 0.7),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 12,
                offset: const Offset(0, -3),
              ),
            ],
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: SizedBox(
                width: double.infinity,
                height: 52.h,
                child: ElevatedButton(
                  onPressed: _isFormValid && !_isProcessing
                      ? () => _processCardPayment(
                          currentBooking,
                          providerService,
                          currency,
                        )
                      : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: PaymentColors.primary,
                    disabledBackgroundColor: const Color(0xFFCBD5E1),
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14.r),
                    ),
                  ),
                  child: _isProcessing
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 19.w,
                              height: 19.w,
                              child: const CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            ),
                            SizedBox(width: 10.w),
                            Text(
                              "Processing payment...",
                              style: AppFonts.poppins(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        )
                      : Text(
                          _isFormValid
                              ? "Confirm card payment"
                              : "Enter your card details",
                          style: AppFonts.poppins(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _processCardPayment(
    BookingState booking,
    ProviderService providerService,
    String currency,
  ) async {
    if (_isProcessing) return;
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

    setState(() => _isProcessing = true);

    try {
      // Simulate card processing (3 second delay)
      await Future.delayed(const Duration(seconds: 3));

      // Process booking using shared service
      final result = _pendingBooking ??= await BookingService()
          .processCompleteBooking(
            booking: booking,
            providerService: providerService,
            country: ref.read(countryProvider),
            currency: currency,
            paymentMethod: 'card',
            paymentProvider:
                'card', // Could be visa, mastercard, etc. in real implementation
            createPaymentRecord: false,
          );

      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Confirm booking total'),
          content: Text(
            'The server-calculated total is ${result.currency} '
            '${ProductMoney.format(result.totalAmount, result.currency)}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      await BookingService().createPayment(
        bookingId: result.bookingId,
        amount: result.totalAmount,
        currency: result.currency,
        country: result.country,
        paymentMethod: 'card',
        provider: 'card',
        status: 'completed',
      );

      // Success - navigate to confirmation
      if (mounted) {
        ref.read(currentBookingProvider.notifier).completeBooking();
        context.go('/booking/confirmation?bookingId=${result.bookingId}');
      }
    } catch (e) {
      if (mounted) {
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
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }
}
