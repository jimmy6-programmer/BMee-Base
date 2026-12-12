import 'dart:async';
import 'dart:math' as math;

import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:lottie/lottie.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:beloli/core/utils/checkout_phone_selection.dart';
import 'package:beloli/core/utils/delivery_address.dart';
import 'package:beloli/core/utils/delivery_address_guard.dart';
import 'package:beloli/core/utils/phone_number_utils.dart';
import 'package:beloli/core/utils/payment_flow_helper.dart';
import 'package:beloli/core/utils/product_money.dart';
import 'package:beloli/core/constants/countries.dart';
import 'package:beloli/shared/providers/providers.dart';
import 'package:beloli/services/product_service.dart';
import 'package:beloli/services/payment_service.dart'
    show
        PaymentService,
        PaymentStatus,
        PaymentUiState,
        PaymentRecord,
        PendingPayment,
        PawaPayDepositOption;
import 'package:beloli/core/utils/navigation_utils.dart';
import 'package:beloli/shared/widgets/pawapay_operator_selector.dart';
import 'package:beloli/shared/widgets/checkout_phone_fields.dart';

typedef SavedProductPaymentsLoader = Future<List<PendingPayment>> Function();
typedef ProductPaymentWatcher =
    Stream<PaymentUiState> Function(String reference);
typedef ProductPaymentStatusChecker =
    Future<PaymentRecord> Function(String reference);
typedef ProductPendingPaymentClearer = Future<void> Function(String reference);

class ProductCheckoutScreen extends ConsumerStatefulWidget {
  final String productId;
  final String mode;
  final ProductPromoCodeValidator? promoCodeValidator;
  final SavedProductPaymentsLoader? loadPendingPayments;
  final ProductPaymentWatcher? watchPayment;
  final ProductPaymentStatusChecker? checkPaymentStatus;
  final ProductPendingPaymentClearer? clearPendingPayment;

  const ProductCheckoutScreen({
    super.key,
    required this.productId,
    this.mode = 'cart',
    this.promoCodeValidator,
    this.loadPendingPayments,
    this.watchPayment,
    this.checkPaymentStatus,
    this.clearPendingPayment,
  });

  @override
  ConsumerState<ProductCheckoutScreen> createState() =>
      _ProductCheckoutScreenState();
}

class _ProductCheckoutScreenState extends ConsumerState<ProductCheckoutScreen> {
  int _quantity = 1;
  String _selectedPaymentMethod = 'mobile_money';
  String? _selectedPawaPayOptionId;
  bool _isProcessing = false;
  String? _pendingOrderId;
  String? _pendingPaymentReference;
  String? _pendingProductId;
  bool _pendingHadCartItem = false;
  bool _isRestoringPendingPayment = true;
  bool _productCompletionInFlight = false;
  PaymentUiState _payState = PaymentUiState.idle;
  String? _paymentFailureMessage;
  StreamSubscription<PaymentUiState>? _paymentStateSubscription;
  final TextEditingController _contactPhoneController = TextEditingController();
  final TextEditingController _paymentPhoneController = TextEditingController();
  MobileMoneyPhoneMode _paymentPhoneMode = MobileMoneyPhoneMode.sameAsContact;
  String? _contactPhoneError;
  String? _paymentPhoneError;
  final TextEditingController _promoCodeController = TextEditingController();
  final TextEditingController _deliveryAddressController =
      TextEditingController();
  final TextEditingController _deliveryCityController = TextEditingController();
  final TextEditingController _deliveryNotesController =
      TextEditingController();
  final GlobalKey<FormState> _deliveryAddressFormKey = GlobalKey<FormState>();
  bool _deliveryAddressPrefilled = false;
  bool _promoCodeApplied = false;
  bool _isPromoValidationPending = false;
  String? _promoCodeError;
  double _discountAmount = 0;
  int _promoValidationGeneration = 0;
  final ScrollController _scrollController = ScrollController();

  int _quantityForProduct() {
    if (widget.mode == 'buy-now') return _quantity;
    return _cartQuantityForProduct(ref.read(cartProvider));
  }

  int _cartQuantityForProduct(List<CartItem> items) {
    for (final item in items) {
      if (item.product.id == widget.productId) return item.quantity;
    }
    return 1;
  }

  void _changeBuyNowQuantity(int quantity) {
    setState(() => _quantity = quantity);
    if (_promoCodeApplied || _isPromoValidationPending) {
      _validatePromoCode(quantity: quantity);
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_restorePendingProductPayment());
  }

  @override
  void didUpdateWidget(covariant ProductCheckoutScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.productId != widget.productId) {
      _promoValidationGeneration++;
      _promoCodeController.clear();
      _promoCodeApplied = false;
      _isPromoValidationPending = false;
      _promoCodeError = null;
      _discountAmount = 0;
    }
  }

  @override
  void dispose() {
    final paymentStateSubscription = _paymentStateSubscription;
    _paymentStateSubscription = null;
    if (paymentStateSubscription != null) {
      unawaited(paymentStateSubscription.cancel());
    }
    _contactPhoneController.dispose();
    _paymentPhoneController.dispose();
    _promoCodeController.dispose();
    _deliveryAddressController.dispose();
    _deliveryCityController.dispose();
    _deliveryNotesController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _validatePromoCode({int? quantity}) async {
    final code = _promoCodeController.text.trim();
    if (code.isEmpty) return;

    if (!mounted) return;
    final generation = ++_promoValidationGeneration;
    setState(() {
      _promoCodeError = null;
      _promoCodeApplied = false;
      _isPromoValidationPending = true;
      _discountAmount = 0;
    });

    final productAsync = ref.read(productDetailProvider(widget.productId));
    if (productAsync.value == null) {
      setState(() => _isPromoValidationPending = false);
      return;
    }

    final product = productAsync.value!;
    final validator = widget.promoCodeValidator ?? ProductService();
    final result = await validator.validateProductPromoCode(
      product.id,
      code,
      quantity: quantity ?? _quantityForProduct(),
    );

    if (!mounted || generation != _promoValidationGeneration) return;
    if (result == null || result['is_valid'] != true) {
      setState(() {
        _promoCodeError = 'Invalid or expired promo code';
        _promoCodeApplied = false;
        _isPromoValidationPending = false;
        _discountAmount = 0;
      });
      return;
    }

    final discountAmount = (result['discount_amount'] as num?)?.toDouble() ?? 0;
    if (!mounted) return;
    setState(() {
      _promoCodeApplied = true;
      _isPromoValidationPending = false;
      _promoCodeError = null;
      _discountAmount = discountAmount;
    });
  }

  void _removePromoCode() {
    _promoValidationGeneration++;
    setState(() {
      _promoCodeController.clear();
      _promoCodeApplied = false;
      _isPromoValidationPending = false;
      _promoCodeError = null;
      _discountAmount = 0;
    });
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
    if (widget.mode != 'buy-now') {
      ref.listen<List<CartItem>>(cartProvider, (previous, next) {
        final previousQuantity = _cartQuantityForProduct(previous ?? const []);
        final nextQuantity = _cartQuantityForProduct(next);
        if (previousQuantity != nextQuantity &&
            (_promoCodeApplied || _isPromoValidationPending)) {
          _validatePromoCode(quantity: nextQuantity);
        }
      });
    }
    if (_payState == PaymentUiState.failure ||
        _payState == PaymentUiState.cancelled) {
      return _buildPendingPaymentScreen(context);
    }
    if (_isRestoringPendingPayment || _pendingPaymentReference != null) {
      return _buildPendingPaymentScreen(context);
    }
    final productAsync = ref.watch(productDetailProvider(widget.productId));
    final currentCountry = ref.watch(countryProvider);
    final pawaPayConfiguration = ref.watch(pawaPayDepositConfigurationProvider);
    final profileAsync = ref.watch(currentUserProfileProvider);
    final cartItems = ref
        .watch(cartProvider)
        .where((item) => item.product.id == widget.productId)
        .toList();
    final cartItem = cartItems.isNotEmpty ? cartItems.first : null;
    profileAsync.whenOrNull(
      data: (profile) {
        if (!_deliveryAddressPrefilled) {
          final savedAddress = CustomerDeliveryAddress.fromProfile(profile);
          if (savedAddress != null) {
            _deliveryAddressController.text = savedAddress.address;
            _deliveryCityController.text = savedAddress.city ?? '';
            _deliveryNotesController.text = savedAddress.notes ?? '';
          }
          _deliveryAddressPrefilled = true;
        }

        if (profile != null) {
          final raw = (profile['phone'] ?? profile['phone_number'] ?? '')
              .toString()
              .trim();
          final formatted = raw.isEmpty
              ? ''
              : PhoneNumberUtils.formatToE164(
                      raw,
                      countryCode: currentCountry,
                    ) ??
                    raw;
          if (_contactPhoneController.text.isEmpty && formatted.isNotEmpty) {
            _contactPhoneController.text = formatted;
          }
        }
      },
    );

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          widget.mode == 'buy-now' ? 'Buy Now' : 'Checkout',
          style: AppFonts.poppins(fontWeight: FontWeight.w600),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_rounded),
          onPressed: () => safePop(context),
        ),
      ),
      body: Stack(
        children: [
          productAsync.when(
            data: (product) {
              if (product == null) {
                return const Center(child: Text('Product not found'));
              }

              final quantity = widget.mode == 'buy-now'
                  ? _quantity
                  : (cartItem?.quantity ?? 1);
              final currency = product.currency;
              final totalPrice = ProductMoney.subtotal(
                product.price,
                quantity,
                currency,
              );
              final payableTotal = ProductMoney.total(
                totalPrice,
                _discountAmount,
                currency,
              );
              final supportedCurrencies = countryByCode(
                currentCountry,
              )?.supportedCurrencies;
              final hasMarketCurrency =
                  supportedCurrencies?.contains(currency) ?? false;
              final depositOptions =
                  pawaPayConfiguration.asData?.value
                      .where(
                        (configuration) => configuration.code == currentCountry,
                      )
                      .expand((configuration) => configuration.options)
                      .where((option) => option.currency == currency)
                      .toList(growable: false) ??
                  const <PawaPayDepositOption>[];
              final paymentMethods = _getPaymentMethods(currentCountry);

              return SingleChildScrollView(
                controller: _scrollController,
                padding: EdgeInsets.only(
                  left: 20.w,
                  right: 20.w,
                  top: 20.h,
                  bottom: math.max(
                    120.h,
                    MediaQuery.of(context).viewInsets.bottom + 120.h,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Product summary
                    Container(
                      padding: EdgeInsets.all(16.w),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20.r),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12.r),
                            child: CachedNetworkImage(
                              imageUrl: product.imageUrl.isNotEmpty
                                  ? product.imageUrl
                                  : 'https://picsum.photos/id/1/100/100',
                              width: 80.w,
                              height: 80.h,
                              fit: BoxFit.cover,
                              placeholder: (context, url) => Container(
                                width: 80.w,
                                height: 80.h,
                                color: Colors.grey[200],
                                child: const Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ),
                              errorWidget: (context, url, error) => Container(
                                width: 80.w,
                                height: 80.h,
                                color: Colors.grey[200],
                                child: const Icon(
                                  Icons.inventory_2_rounded,
                                  color: Color(0xFF94A3B8),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: 14.w),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  product.name,
                                  style: AppFonts.poppins(
                                    fontSize: 15.sp,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF1E293B),
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                SizedBox(height: 4.h),
                                Text(
                                  '$currency ${_formatPrice(product.price, currency)}',
                                  style: AppFonts.poppins(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF3B82F6),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    SizedBox(height: 20.h),

                    _buildDeliveryAddressSection(),
                    SizedBox(height: 20.h),

                    CustomerContactPhoneField(
                      controller: _contactPhoneController,
                      countryCode: currentCountry,
                      onChanged: () => setState(() => _contactPhoneError = null),
                      errorText: _contactPhoneError,
                    ),
                    SizedBox(height: 20.h),

                    // Promo code
                    product.hasActivePromotion
                        ? Container(
                            padding: EdgeInsets.all(16.w),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16.r),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: _isPromoValidationPending
                                ? Row(
                                    children: [
                                      const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                      SizedBox(width: 8.w),
                                      const Expanded(
                                        child: Text('Applying promo code...'),
                                      ),
                                      TextButton(
                                        onPressed: _removePromoCode,
                                        child: const Text('Remove'),
                                      ),
                                    ],
                                  )
                                : _promoCodeApplied
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.check_circle,
                                            color: Colors.green,
                                            size: 20.sp,
                                          ),
                                          SizedBox(width: 8.w),
                                          Text(
                                            '${product.promoCode} applied',
                                            style: AppFonts.poppins(
                                              fontSize: 14.sp,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.green,
                                            ),
                                          ),
                                        ],
                                      ),
                                      SizedBox(height: 8.h),
                                      Text(
                                        'You save ${_formatPrice(_discountAmount, currency)}',
                                        style: AppFonts.poppins(
                                          fontSize: 13.sp,
                                          color: Colors.grey[600],
                                        ),
                                      ),
                                      SizedBox(height: 8.h),
                                      TextButton(
                                        onPressed: _removePromoCode,
                                        child: Text('Remove'),
                                      ),
                                    ],
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: TextField(
                                              controller: _promoCodeController,
                                              textCapitalization:
                                                  TextCapitalization.characters,
                                              decoration: InputDecoration(
                                                hintText: 'Enter promo code',
                                                border: OutlineInputBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        12.r,
                                                      ),
                                                ),
                                                contentPadding:
                                                    EdgeInsets.symmetric(
                                                      horizontal: 12.w,
                                                      vertical: 12.h,
                                                    ),
                                              ),
                                              style: AppFonts.poppins(
                                                fontSize: 14.sp,
                                              ),
                                            ),
                                          ),
                                          SizedBox(width: 8.w),
                                          ElevatedButton(
                                            onPressed: _isPromoValidationPending
                                                ? null
                                                : _validatePromoCode,
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(
                                                0xFF3B82F6,
                                              ),
                                              foregroundColor: Colors.white,
                                            ),
                                            child: Text('Apply'),
                                          ),
                                        ],
                                      ),
                                      if (_promoCodeError != null) ...[
                                        SizedBox(height: 8.h),
                                        Text(
                                          _promoCodeError!,
                                          style: TextStyle(
                                            color: Colors.red,
                                            fontSize: 12.sp,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                          )
                        : SizedBox(height: 20.h),

                    // Quantity selector
                    if (widget.mode == 'buy-now') ...[
                      Text(
                        'Quantity',
                        style: AppFonts.poppins(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 12.h),
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 16.w,
                          vertical: 4.h,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16.r),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _qtyBtn(Icons.remove, () {
                              if (_quantity > 1) {
                                final nextQuantity = _quantity - 1;
                                _changeBuyNowQuantity(nextQuantity);
                              }
                            }),
                            Text(
                              '$_quantity',
                              style: AppFonts.poppins(
                                fontSize: 18.sp,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            _qtyBtn(Icons.add, () {
                              if (_quantity < product.stockQuantity) {
                                final nextQuantity = _quantity + 1;
                                _changeBuyNowQuantity(nextQuantity);
                              } else {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Only ${product.stockQuantity} items available',
                                    ),
                                    backgroundColor: Colors.orange,
                                  ),
                                );
                              }
                            }),
                          ],
                        ),
                      ),
                      SizedBox(height: 20.h),
                    ],

                    // Payment method
                    Text(
                      'Payment Method',
                      style: AppFonts.poppins(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 12.h),
                    ...paymentMethods.map(
                      (method) => Padding(
                        padding: EdgeInsets.only(bottom: 10.h),
                        child: _buildPaymentOption(method),
                      ),
                    ),

                    if (_selectedPaymentMethod == 'mobile_money') ...[
                      if (!hasMarketCurrency)
                        Padding(
                          padding: EdgeInsets.only(bottom: 12.h),
                          child: Text(
                            'This product currency does not match the selected market. Mobile-money payment is unavailable.',
                            style: AppFonts.poppins(
                              fontSize: 13.sp,
                              color: Colors.red,
                            ),
                          ),
                        ),
                      SizedBox(height: 20.h),
                      MobileMoneySameNumberQuestion(
                        sameAsContact:
                            _paymentPhoneMode == MobileMoneyPhoneMode.sameAsContact,
                        onChanged: (same) => setState(() {
                          _paymentPhoneMode = same
                              ? MobileMoneyPhoneMode.sameAsContact
                              : MobileMoneyPhoneMode.different;
                          _paymentPhoneError = null;
                        }),
                      ),
                      if (_paymentPhoneMode ==
                          MobileMoneyPhoneMode.different) ...[
                        SizedBox(height: 12.h),
                        MobileMoneyPaymentPhoneField(
                          controller: _paymentPhoneController,
                          countryCode: currentCountry,
                          onChanged: () => setState(() =>
                              _paymentPhoneError = null),
                          errorText: _paymentPhoneError,
                        ),
                      ],
                      SizedBox(height: 12.h),
                      MobileMoneyPaymentNumberSummary(
                        paymentPhone: CheckoutPhoneSelection.resolvePaymentPhone(
                          contactPhone: _contactPhoneController.text.trim(),
                          mode: _paymentPhoneMode,
                          differentPaymentPhone:
                              _paymentPhoneController.text.trim(),
                        ),
                        sameAsContact:
                            _paymentPhoneMode == MobileMoneyPhoneMode.sameAsContact,
                      ),
                      SizedBox(height: 12.h),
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
                      SizedBox(height: 12.h),
                      Container(
                        padding: EdgeInsets.all(14.w),
                        decoration: BoxDecoration(
                          color: Colors.blue.shade50,
                          borderRadius: BorderRadius.circular(12.r),
                          border: Border.all(color: Colors.blue.shade200),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              color: Colors.blue.shade700,
                              size: 20.sp,
                            ),
                            SizedBox(width: 12.w),
                            Expanded(
                              child: Text(
                                'A payment prompt will be sent to your phone. Please confirm the payment to complete your order.',
                                style: AppFonts.poppins(
                                  fontSize: 13.sp,
                                  color: Colors.blue.shade700,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    SizedBox(height: 20.h),

                    // Order summary
                    Container(
                      padding: EdgeInsets.all(16.w),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16.r),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        children: [
                          _summaryRow(
                            'Subtotal',
                            '$currency ${_formatPrice(totalPrice, currency)}',
                          ),
                          if (_discountAmount > 0) ...[
                            SizedBox(height: 8.h),
                            _summaryRow(
                              'Promo Discount',
                              '-$currency ${_formatPrice(_discountAmount, currency)}',
                              valueColor: Colors.green,
                            ),
                          ],
                          SizedBox(height: 8.h),
                          _summaryRow(
                            'Delivery',
                            CustomerDeliveryAddress.hasRequiredFields(
                                  _deliveryAddressController.text,
                                  _deliveryCityController.text,
                                )
                                ? '${_deliveryAddressController.text.trim()}, ${_deliveryCityController.text.trim()}'
                                : 'Delivery address required',
                            valueColor:
                                CustomerDeliveryAddress.hasRequiredFields(
                                  _deliveryAddressController.text,
                                  _deliveryCityController.text,
                                )
                                ? Colors.green
                                : Colors.red,
                          ),
                          Divider(height: 24.h),
                          _summaryRow(
                            'Total',
                            '$currency ${_formatPrice(payableTotal, currency)}',
                            bold: true,
                            valueColor: const Color(0xFF3B82F6),
                          ),
                        ],
                      ),
                    ),

                    SizedBox(height: 24.h),

                    // Place order button
                    Container(
                      padding: EdgeInsets.fromLTRB(
                        20.w,
                        12.h,
                        20.w,
                        MediaQuery.of(context).viewPadding.bottom,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 20,
                            offset: const Offset(0, -4),
                          ),
                        ],
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        height: 56.h,
                        child: ElevatedButton(
                          onPressed:
                              _isProcessing ||
                                  _isPromoValidationPending ||
                                  _payState == PaymentUiState.pending ||
                                  _payState == PaymentUiState.timeout
                              ? null
                              : () async {
                                  final router = GoRouter.of(context);
                                  if (!_deliveryAddressFormKey.currentState!
                                      .validate()) {
                                    return;
                                  }
                                  setState(() => _isProcessing = true);
                                  try {
                                    final authUser = Supabase
                                        .instance
                                        .client
                                        .auth
                                        .currentUser;
                                    if (authUser == null) {
                                      throw Exception(
                                        'Please log in to place an order',
                                      );
                                    }

                                    final productService = ProductService();
                                    final qty = widget.mode == 'buy-now'
                                        ? _quantity
                                        : (cartItem?.quantity ?? 1);
                                    final currency = product.currency;
                                    final selectedPawaPayOption = depositOptions
                                        .where(
                                          (option) =>
                                              option.id ==
                                              _selectedPawaPayOptionId,
                                        );
                                    final pawaPayOption =
                                        selectedPawaPayOption.isNotEmpty
                                        ? selectedPawaPayOption.first
                                        : depositOptions.length == 1
                                        ? depositOptions.single
                                        : null;

                                    if (_selectedPaymentMethod == 'cash') {
                                      final contactPhone =
                                          _validatedContactPhone(
                                              country: currentCountry);
                                      if (contactPhone == null) {
                                        setState(() => _isProcessing = false);
                                        return;
                                      }
                                      final orderId = await productService
                                          .createValidatedProductOrder(
                                            userId: authUser.id,
                                            productId: product.id,
                                            quantity: qty,
                                            deliveryAddress:
                                                _deliveryAddressController.text
                                                    .trim(),
                                            deliveryCity:
                                                _deliveryCityController.text
                                                    .trim(),
                                            deliveryNotes:
                                                _deliveryNotesController.text
                                                    .trim(),
                                            promoCode: _promoCodeApplied
                                                ? _promoCodeController.text
                                                      .trim()
                                                : null,
                                            contactPhone: contactPhone,
                                            currency: currency,
                                            country: currentCountry,
                                            paymentMethod: 'cash',
                                          );
                                      _pendingOrderId = orderId;

                                      if (mounted) {
                                        router.go(
                                          '/product-confirmation?orderId=$orderId',
                                        );
                                      }
                                      return;
                                    }
                                    if (pawaPayOption == null) {
                                      throw Exception(
                                        pawaPayConfiguration.hasError
                                            ? 'Mobile-money availability could not be verified. Please try again.'
                                            : 'Select an enabled mobile-money operator before paying.',
                                      );
                                    }
                                    if (!hasMarketCurrency) {
                                      throw Exception(
                                        'This product currency does not match the selected market.',
                                      );
                                    }

                                    final contactPhone =
                                        _validatedContactPhone(
                                            country: currentCountry);
                                    if (contactPhone == null) {
                                      setState(() =>
                                          _isProcessing = false);
                                      throw Exception(
                                          'Invalid contact phone number.');
                                    }
                                    final paymentPhone =
                                        _validatedPaymentPhone(
                                            country: currentCountry);
                                    if (paymentPhone == null) {
                                      setState(() =>
                                          _isProcessing = false);
                                      throw Exception(
                                          'Invalid payment phone number.');
                                    }

                                    final flowResult =
                                        await MobileMoneyPaymentFlow.initiateProductPayment(
                                          createOrder: () async {
                                            if (_pendingOrderId != null) {
                                              return productService
                                                  .getProductOrderPaymentDetails(
                                                    _pendingOrderId!,
                                                  );
                                            }
                                            final createdOrder =
                                                await productService
                                                    .createValidatedProductOrder(
                                                  userId: authUser.id,
                                                  productId: product.id,
                                                  quantity: qty,
                                                  deliveryAddress:
                                                      _deliveryAddressController
                                                          .text
                                                          .trim(),
                                                  deliveryCity:
                                                      _deliveryCityController
                                                          .text
                                                          .trim(),
                                                  deliveryNotes:
                                                      _deliveryNotesController
                                                          .text
                                                          .trim(),
                                                  promoCode:
                                                      _promoCodeApplied
                                                          ? _promoCodeController
                                                                .text
                                                                .trim()
                                                          : null,
                                                  contactPhone: contactPhone,
                                                  currency: currency,
                                                  country: currentCountry,
                                                  paymentMethod:
                                                      _selectedPaymentMethod,
                                                );
                                            _pendingOrderId = createdOrder;
                                            return productService
                                                .getProductOrderPaymentDetails(
                                                  createdOrder,
                                                );
                                          },
                                          rawPhone: paymentPhone,
                                          country: currentCountry,
                                          provider: pawaPayOption.provider,
                                          currency: pawaPayOption.currency,
                                          expectedAmount: payableTotal,
                                          paymentMethod: _selectedPaymentMethod,
                                          onPaymentInitiated: (reference) {
                                            _pendingPaymentReference =
                                                reference;
                                            _pendingProductId = product.id;
                                            _pendingHadCartItem =
                                                cartItem != null;
                                          },
                                        );

                                    if (flowResult.pending) {
                                      if (!mounted) return;
                                      _pendingOrderId = flowResult.parentId;
                                      _pendingPaymentReference =
                                          flowResult.paymentReference;
                                      _pendingProductId = product.id;
                                      _pendingHadCartItem = cartItem != null;
                                      setState(
                                        () =>
                                            _payState = PaymentUiState.pending,
                                      );
                                      await _watchPendingProductPayment(
                                        flowResult.paymentReference!,
                                        flowResult.parentId,
                                      );
                                      return;
                                    }
                                    if (!flowResult.success) {
                                      throw Exception(
                                        'Payment did not complete successfully',
                                      );
                                    }

                                    setState(
                                      () => _payState = PaymentUiState.success,
                                    );

                                    final orderId = flowResult.parentId;
                                    final paymentReference =
                                        flowResult.paymentReference;
                                    if (paymentReference == null) {
                                      throw StateError(
                                        'Completed product payment omitted its reference.',
                                      );
                                    }
                                    _pendingOrderId = orderId;
                                    _pendingPaymentReference = paymentReference;
                                    _pendingProductId = product.id;
                                    _pendingHadCartItem = cartItem != null;
                                    await _completePaidProductOrder(
                                      orderId: orderId,
                                      paymentReference: paymentReference,
                                      productId: product.id,
                                      hadCartItem: cartItem != null,
                                    );
                                  } catch (e) {
                                    if (context.mounted) {
                                      setState(
                                        () => _payState = PaymentUiState.idle,
                                      );
                                      final isMissingAddress =
                                          CustomerDeliveryAddress.isMissingAddressError(
                                            e,
                                          );
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            isMissingAddress
                                                ? deliveryAddressRequiredMessage
                                                : 'Order failed: ${e.toString()}',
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
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF3B82F6),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16.r),
                            ),
                          ),
                          child: _isProcessing
                              ? SizedBox(
                                  width: 22.w,
                                  height: 22.h,
                                  child: const CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  'Place Order',
                                  style: AppFonts.poppins(
                                    fontSize: 16.sp,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
            loading: () => const Center(
              child: CircularProgressIndicator(color: Color(0xFF3B82F6)),
            ),
            error: (error, stack) => Center(child: Text('Error: $error')),
          ),
          if (_payState == PaymentUiState.pending)
            Container(
              color: Colors.black.withValues(alpha: 0.45),
              child: const Center(
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text('Waiting for payment...'),
                        SizedBox(height: 6),
                        Text(
                          'Approve the prompt on your phone to complete the order.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (_payState == PaymentUiState.timeout)
            Container(
              color: Colors.black.withValues(alpha: 0.45),
              child: Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Payment status is still being confirmed',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _isProcessing
                              ? null
                              : _checkPendingProductPayment,
                          child: _isProcessing
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Check status'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDeliveryAddressSection() {
    InputDecoration decoration(String label) => InputDecoration(
      labelText: label,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12.r)),
      contentPadding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
    );

    String? requiredField(String? value, String label) =>
        CustomerDeliveryAddress.isUsable(value) ? null : '$label is required';

    return Form(
      key: _deliveryAddressFormKey,
      child: Container(
        padding: EdgeInsets.all(16.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16.r),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Delivery Address',
              style: AppFonts.poppins(
                fontSize: 16.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 12.h),
            TextFormField(
              key: const Key('product_delivery_address'),
              controller: _deliveryAddressController,
              textInputAction: TextInputAction.next,
              decoration: decoration('Address'),
              validator: (value) => requiredField(value, 'Address'),
              onChanged: (_) => setState(() {}),
            ),
            SizedBox(height: 12.h),
            TextFormField(
              key: const Key('product_delivery_city'),
              controller: _deliveryCityController,
              textInputAction: TextInputAction.next,
              decoration: decoration('City'),
              validator: (value) => requiredField(value, 'City'),
              onChanged: (_) => setState(() {}),
            ),
            SizedBox(height: 12.h),
            TextFormField(
              key: const Key('product_delivery_notes'),
              controller: _deliveryNotesController,
              textInputAction: TextInputAction.done,
              decoration: decoration('Delivery Notes (optional)'),
              maxLines: 2,
            ),
          ],
        ),
      ),
    );
  }

  Widget _qtyBtn(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36.w,
        height: 36.h,
        decoration: BoxDecoration(
          color: const Color(0xFF3B82F6).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10.r),
        ),
        child: Icon(icon, size: 18, color: const Color(0xFF3B82F6)),
      ),
    );
  }

  Widget _buildPaymentOption(_PaymentMethod method) {
    final isSelected = _selectedPaymentMethod == method.id;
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
          : () => setState(() => _selectedPaymentMethod = method.id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: EdgeInsets.all(16.w),
        decoration: BoxDecoration(
          color: isDisabled ? Colors.grey.shade100 : Colors.white,
          borderRadius: BorderRadius.circular(16.r),
          border: Border.all(
            color: isDisabled
                ? Colors.grey.shade300
                : isSelected
                ? const Color(0xFF3B82F6)
                : const Color(0xFFE2E8F0),
            width: isSelected && !isDisabled ? 2.5 : 1,
          ),
          boxShadow: isDisabled
              ? []
              : isSelected
              ? [
                  BoxShadow(
                    color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 8,
                  ),
                ],
        ),
        child: Row(
          children: [
            Container(
              width: 44.w,
              height: 44.w,
              decoration: BoxDecoration(
                color: isDisabled
                    ? Colors.grey.shade200
                    : method.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12.r),
              ),
              child: Center(
                child: Text(
                  method.icon,
                  style: TextStyle(
                    fontSize: 22.sp,
                    color: isDisabled ? Colors.grey.shade400 : null,
                  ),
                ),
              ),
            ),
            SizedBox(width: 14.w),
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
                            fontSize: 15.sp,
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
                            horizontal: 8.w,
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
                      fontSize: 12.sp,
                      color: isDisabled
                          ? Colors.grey.shade400
                          : Colors.grey[500],
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected && !isDisabled)
              Container(
                padding: EdgeInsets.all(6.r),
                decoration: const BoxDecoration(
                  color: Color(0xFF3B82F6),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check, color: Colors.white, size: 16),
              ),
          ],
        ),
      ),
    );
  }

  Widget _summaryRow(
    String label,
    String value, {
    bool bold = false,
    Color? valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: AppFonts.poppins(
            fontSize: 14.sp,
            fontWeight: FontWeight.w500,
            color: Colors.grey[600],
          ),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            softWrap: true,
            maxLines: null,
            style: AppFonts.poppins(
              fontSize: 14.sp,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              color: valueColor ?? const Color(0xFF1E293B),
            ),
          ),
        ),
      ],
    );
  }

  List<_PaymentMethod> _getPaymentMethods(String country) {
    final methods = [
      _PaymentMethod(
        id: 'mobile_money',
        title: 'Mobile Money',
        subtitle: 'Choose an enabled operator for $country',
        icon: '📱',
        color: const Color(0xFFFFC107),
      ),
      _PaymentMethod(
        id: 'card',
        title: 'Credit / Debit Card',
        subtitle: 'Visa, Mastercard',
        icon: '💳',
        color: const Color(0xFF3B82F6),
        enabled: false,
      ),
      _PaymentMethod(
        id: 'cash',
        title: 'Cash on Delivery',
        subtitle: 'Pay when you receive',
        icon: '💵',
        color: const Color(0xFF10B501),
      ),
    ];
    return methods;
  }

  String _formatPrice(double price, String currency) {
    return ProductMoney.format(price, currency);
  }

  Widget _buildPendingPaymentScreen(BuildContext context) {
    final timedOut = _payState == PaymentUiState.timeout;
    final failed =
        _payState == PaymentUiState.failure ||
        _payState == PaymentUiState.cancelled;
    final succeeded = _payState == PaymentUiState.success;
    final accent = failed || timedOut
        ? const Color(0xFFDC2626)
        : succeeded
        ? const Color(0xFF22C55E)
        : const Color(0xFF3B82F6);
    final title = _isRestoringPendingPayment
        ? 'Checking your payment…'
        : failed
        ? _paymentFailureMessage?.startsWith('Your payment was received') ==
                  true
              ? 'Payment received'
              : 'Payment not completed'
        : timedOut
        ? 'Still confirming your payment'
        : succeeded
        ? 'Payment received'
        : 'Processing your payment…';
    final subtitle = _isRestoringPendingPayment
        ? 'We’re securely checking whether you already have a payment in progress.'
        : failed
        ? _paymentFailureMessage ??
              (_payState == PaymentUiState.cancelled
                  ? 'The payment was cancelled. Return to checkout to try again.'
                  : 'The payment could not be completed. Return to checkout to try again.')
        : timedOut
        ? 'We haven’t received confirmation yet. Your payment may still be processing—please check before trying again.'
        : succeeded
        ? 'Your payment is confirmed. We’re finishing up your order.'
        : 'Please wait while we confirm your payment with the mobile money provider.';

    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(color: Color(0xFFF8F9FA)),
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
                            color: const Color(
                              0xFF3B82F6,
                            ).withValues(alpha: 0.12),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.shield_outlined,
                              color: Color(0xFF3B82F6),
                              size: 16,
                            ),
                            const SizedBox(width: 7),
                            Text(
                              'SECURE PAYMENT',
                              style: AppFonts.poppins(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF1E3A8A),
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
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(
                            color: const Color(
                              0xFF3B82F6,
                            ).withValues(alpha: 0.25),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(
                                0xFF3B82F6,
                              ).withValues(alpha: 0.10),
                              blurRadius: 28,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                        child: Column(
                          children: [
                            SizedBox(
                              width: animationSize,
                              height: animationSize,
                              child: failed || timedOut || succeeded
                                  ? Center(
                                      child: Container(
                                        width: 112,
                                        height: 112,
                                        decoration: BoxDecoration(
                                          color: accent.withValues(alpha: 0.1),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          succeeded
                                              ? Icons.check_rounded
                                              : failed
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
                                color: const Color(0xFF302A2A),
                                height: 1.3,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              subtitle,
                              textAlign: TextAlign.center,
                              style: AppFonts.poppins(
                                fontSize: 13,
                                color: const Color(0xFF777071),
                                height: 1.65,
                              ),
                            ),
                            if (!_isRestoringPendingPayment &&
                                !failed &&
                                !timedOut &&
                                !succeeded) ...[
                              const SizedBox(height: 20),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 11,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.info_outline_rounded,
                                      size: 18,
                                      color: Color(0xFF3B82F6),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Approve the payment prompt on your phone if it appears.',
                                        style: AppFonts.poppins(
                                          fontSize: 11,
                                          color: const Color(0xFF1E3A8A),
                                          height: 1.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (!_isRestoringPendingPayment && !failed) ...[
                              const SizedBox(height: 22),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton(
                                  onPressed: _isProcessing || succeeded
                                      ? null
                                      : _checkPendingProductPayment,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF3B82F6),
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
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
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
                            if (!_isRestoringPendingPayment) ...[
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: failed
                                    ? () {
                                        setState(() {
                                          _payState = PaymentUiState.idle;
                                          _paymentFailureMessage = null;
                                        });
                                      }
                                    : () => context.go('/product-orders'),
                                child: Text(
                                  failed ? 'Back to checkout' : 'Leave safely',
                                  style: AppFonts.poppins(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: failed
                                        ? const Color(0xFFDC2626)
                                        : const Color(0xFF1E3A8A),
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
                          color: const Color(0xFF958A89),
                        ),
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

  Future<void> _restorePendingProductPayment() async {
    try {
      final pending =
          await (widget.loadPendingPayments?.call() ??
              PaymentService().getSavedPendingPayments(
                parentType: 'product_order',
              ));
      if (!mounted) return;
      if (pending.isEmpty) {
        setState(() => _isRestoringPendingPayment = false);
        return;
      }

      final saved = pending.last;
      _pendingOrderId = saved.parentId;
      _pendingPaymentReference = saved.paymentReference;
      _pendingProductId = widget.productId;
      _pendingHadCartItem = false;
      setState(() {
        _isRestoringPendingPayment = false;
        _payState = PaymentUiState.pending;
      });
      await _watchPendingProductPayment(saved.paymentReference, saved.parentId);
    } catch (error) {
      debugPrint(
        'PRODUCT_CHECKOUT: pending payment restore failed (${error.runtimeType})',
      );
      if (mounted) setState(() => _isRestoringPendingPayment = false);
    }
  }

  Future<void> _watchPendingProductPayment(
    String reference,
    String orderId,
  ) async {
    debugPrint(
      'PRODUCT_CHECKOUT: starting payment watch reference=$reference orderId=$orderId',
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
      'PRODUCT_CHECKOUT: payment watch stream obtained reference=$reference',
    );
    late final StreamSubscription<PaymentUiState> subscription;
    subscription = stream.listen(
      (state) {
        debugPrint(
          'PRODUCT_CHECKOUT: payment state received state=$state reference=$reference orderId=$orderId',
        );
        unawaited(
          _handlePendingProductPaymentState(
            state,
            reference,
            orderId,
            subscription,
          ),
        );
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint(
          'PRODUCT_CHECKOUT: payment status stream failed (${error.runtimeType})',
        );
        // Realtime transport failure is not proof that the payment timed out.
        // Independent polling inside watchPayment may still deliver the
        // authoritative terminal status, so keep the listener active.
      },
      onDone: () {
        debugPrint(
          'PRODUCT_CHECKOUT: payment watch stream done state=$_payState reference=$reference',
        );
        if (identical(_paymentStateSubscription, subscription)) {
          _paymentStateSubscription = null;
          if (mounted &&
              (_payState == PaymentUiState.pending ||
                  _payState == PaymentUiState.loading)) {
            setState(() => _payState = PaymentUiState.timeout);
          }
        }
      },
    );
    _paymentStateSubscription = subscription;
    debugPrint(
      'PRODUCT_CHECKOUT: payment watch subscription active reference=$reference',
    );
  }

  Future<void> _handlePendingProductPaymentState(
    PaymentUiState state,
    String reference,
    String orderId,
    StreamSubscription<PaymentUiState> subscription,
  ) async {
    if (!mounted) return;
    setState(() => _payState = state);
    try {
      switch (state) {
        case PaymentUiState.success:
          await _completePaidProductOrder(
            orderId: orderId,
            paymentReference: reference,
            productId: _pendingProductId ?? widget.productId,
            hadCartItem: _pendingHadCartItem,
          );
          await _cancelProductPaymentSubscription(subscription);
          return;
        case PaymentUiState.failure:
        case PaymentUiState.cancelled:
          await _clearPendingProductPayment(reference);
          if (!mounted) return;
          _pendingPaymentReference = null;
          _pendingOrderId = null;
          setState(() {
            _payState = state == PaymentUiState.cancelled
                ? PaymentUiState.cancelled
                : PaymentUiState.failure;
            _paymentFailureMessage = state == PaymentUiState.cancelled
                ? 'The payment was cancelled. Return to checkout to try again.'
                : 'The payment could not be completed. Return to checkout to try again.';
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'The provider confirmed that the payment was not completed. You may try again.',
              ),
              backgroundColor: Colors.red,
            ),
          );
          await _cancelProductPaymentSubscription(subscription);
          return;
        case PaymentUiState.timeout:
          await _cancelProductPaymentSubscription(subscription);
          return;
        case PaymentUiState.pending:
        case PaymentUiState.loading:
        case PaymentUiState.idle:
          return;
      }
    } catch (error) {
      debugPrint(
        'PRODUCT_CHECKOUT: payment completion is not yet confirmed: $error',
      );
      if (mounted) setState(() => _payState = PaymentUiState.timeout);
      await _cancelProductPaymentSubscription(subscription);
    }
  }

  Future<void> _cancelProductPaymentSubscription(
    StreamSubscription<PaymentUiState> subscription,
  ) async {
    if (!identical(_paymentStateSubscription, subscription)) return;
    _paymentStateSubscription = null;
    await subscription.cancel();
  }

  Future<void> _clearPendingProductPayment(String reference) async {
    await (widget.clearPendingPayment?.call(reference) ??
        PaymentService().clearPendingPayment(reference));
  }

  Future<void> _checkPendingProductPayment() async {
    final reference = _pendingPaymentReference;
    final orderId = _pendingOrderId;
    if (reference == null || orderId == null || _isProcessing) return;

    setState(() => _isProcessing = true);
    try {
      final record =
          await (widget.checkPaymentStatus?.call(reference) ??
              PaymentService().getStatus(reference: reference, refresh: true));
      if (!mounted) return;

      switch (record.status) {
        case PaymentStatus.completed:
          setState(() => _payState = PaymentUiState.success);
          await _completePaidProductOrder(
            orderId: orderId,
            paymentReference: reference,
            productId: _pendingProductId ?? widget.productId,
            hadCartItem: _pendingHadCartItem,
          );
          break;
        case PaymentStatus.failed:
        case PaymentStatus.cancelled:
        case PaymentStatus.expired:
          await _clearPendingProductPayment(reference);
          if (!mounted) return;
          _pendingPaymentReference = null;
          _pendingOrderId = null;
          setState(() {
            _payState = record.status == PaymentStatus.cancelled
                ? PaymentUiState.cancelled
                : PaymentUiState.failure;
            _paymentFailureMessage = record.status == PaymentStatus.cancelled
                ? 'The payment was cancelled. Return to checkout to try again.'
                : 'The payment could not be completed. Return to checkout to try again.';
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'The payment was not completed. You may try again.',
              ),
              backgroundColor: Colors.red,
            ),
          );
          break;
        case PaymentStatus.pending:
        case PaymentStatus.unknown:
          setState(() => _payState = PaymentUiState.timeout);
          break;
      }
    } catch (error) {
      if (mounted) {
        setState(() => _payState = PaymentUiState.timeout);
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

  Future<void> _completePaidProductOrder({
    required String orderId,
    required String paymentReference,
    required String productId,
    required bool hadCartItem,
  }) async {
    if (_productCompletionInFlight) return;
    _productCompletionInFlight = true;
    try {
      late PaymentRecord payment;
      for (var attempt = 0; ; attempt++) {
        payment =
            await (widget.checkPaymentStatus?.call(paymentReference) ??
                PaymentService().getStatus(
                  reference: paymentReference,
                  refresh: true,
                ));
        if (payment.status != PaymentStatus.completed) {
          throw StateError(
            'Payment $paymentReference is ${payment.status.name}, not completed.',
          );
        }
        if (payment.fulfillmentStatus != null || attempt >= 3) break;
        await Future<void>.delayed(const Duration(seconds: 1));
      }

      if (payment.fulfillmentStatus == 'out_of_stock' ||
          payment.fulfillmentStatus == 'cancelled') {
        if (!mounted) return;
        final reference = _pendingPaymentReference;
        _pendingPaymentReference = null;
        _pendingOrderId = null;
        if (reference != null) {
          await _clearPendingProductPayment(reference);
        }
        if (!mounted) return;
        setState(() {
          _payState = PaymentUiState.failure;
          _paymentFailureMessage =
              'Your payment was received, but the item is no longer available. A refund is being processed.';
        });
        final refundMessage = switch (payment.refundStatus) {
          'completed' =>
            'The order could not be fulfilled, and the payment has been refunded.',
          'failed' =>
            'The order could not be fulfilled. Please contact support about your refund.',
          _ => 'The order could not be fulfilled. A refund is being processed.',
        };
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(refundMessage),
            backgroundColor: Colors.orange,
          ),
        );
        ref.invalidate(userProductOrdersProvider);
        return;
      }
      if (payment.status != PaymentStatus.completed) {
        throw StateError(
          'Payment $paymentReference is ${payment.status.name}, not completed.',
        );
      }
      // Fulfillment may be updated asynchronously by the PawaPay callback /
      // Edge Function. Do not block navigation on it being 'fulfilled' yet.
      if (payment.fulfillmentStatus != null &&
          payment.fulfillmentStatus != 'fulfilled') {
        debugPrint(
          'PRODUCT_CHECKOUT: payment completed but fulfillment is '
          '${payment.fulfillmentStatus}; proceeding anyway.',
        );
      }

      try {
        final productService = ProductService();
        await productService.updateOrderStatus(orderId, 'paid');
      } catch (error) {
        debugPrint(
          'PRODUCT_CHECKOUT: failed to update order status to paid: $error',
        );
      }

      if (hadCartItem) {
        if (widget.mode == 'cart') {
          ref.read(cartProvider.notifier).clearCart();
        } else if (widget.mode == 'buy-now') {
          ref.read(cartProvider.notifier).removeItem(productId);
        }
      }
      if (!mounted) return;
      final reference = _pendingPaymentReference;
      _pendingPaymentReference = null;
      _pendingOrderId = null;
      if (reference != null) {
        await _clearPendingProductPayment(reference);
      }
      if (!mounted) return;
      ref.invalidate(userProductOrdersProvider);
      context.go('/product-confirmation?orderId=$orderId');
    } finally {
      _productCompletionInFlight = false;
    }
  }
}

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
