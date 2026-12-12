import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:beloli/core/utils/product_money.dart';

import '../../../shared/providers/providers.dart';
import '../../../shared/models/models.dart' as models;
import '../../../shared/services/discount_service.dart';
import '../../../shared/services/best_discount.dart';
import '../../../shared/services/service_location_pricing.dart';

class BookingMaterialsScreen extends ConsumerStatefulWidget {
  final String serviceId;
  final String providerId;

  const BookingMaterialsScreen({
    super.key,
    required this.serviceId,
    required this.providerId,
  });

  @override
  ConsumerState<BookingMaterialsScreen> createState() =>
      _BookingMaterialsScreenState();
}

class _BookingMaterialsScreenState
    extends ConsumerState<BookingMaterialsScreen> {
  final TextEditingController _promoCodeController = TextEditingController();
  bool _promoCodeApplied = false;
  String? _promoCodeError;

  // Provider service for the pricing build (found in data{} callback)
  models.ProviderService? _providerService;

  // The promo promotion resolved by the last successful validate call
  models.Promotion? _matchedPromotion;

  // Add-on selections
  List<models.BookingAddonSelection> _addonSelections = [];

  // Service location selection
  String _serviceLocation = 'outdoor';

  // Price baseline
  double _originalPrice = 0;
  String? _currency;

  double get totalPrice {
    // Providers not loaded yet — return original price
    final ps = _providerService;
    if (ps == null) {
      final addonsTotal = _addonSelections
          .where((a) => a.isSelected)
          .fold(0.0, (sum, a) => sum + a.totalPrice);
      return _originalPrice + addonsTotal;
    }

    final addonsTotal = _addonSelections
        .where((a) => a.isSelected)
        .fold(0.0, (sum, a) => sum + a.totalPrice);

    // Centralised resolver — exactly ONE discount applied
    final result = BestDiscountResolver.resolveBestDiscount(
      originalPrice: _originalPrice,
      providerService: ps,
      promoPromotion: _matchedPromotion,
    );

    // Pricing order (Option A — discount first, then surcharge):
    //   1. Base service price
    //   2. Apply best discount → discounted service price
    //   3. Add the 25% outdoor surcharge if outdoor is selected
    //   4. Add add-ons
    double total = result.finalPrice;
    total += calculateServiceLocationSurcharge(
      serviceLocation: _serviceLocation,
      basePrice: _originalPrice,
    );
    total += addonsTotal;

    return total;
  }

  double get serviceLocationSurcharge {
    if (_providerService == null) return 0.0;
    return calculateServiceLocationSurcharge(
      serviceLocation: _serviceLocation,
      basePrice: _originalPrice,
    );
  }

  Future<void> _validatePromoCode() async {
    final promoCode = _promoCodeController.text.trim();
    if (promoCode.isEmpty) return;

    _promoCodeError = null;
    setState(() {});

    try {
      final promotions = await ref.read(promotionsProvider.future);
      final activePromotions = promotions
          .where(
            (p) => p.isValid && p.promoCode != null && p.promoCode!.isNotEmpty,
          )
          .toList();

      final matchedPromotion = PromoCodeService.validatePromoCode(
        promoCode: promoCode,
        activePromotions: activePromotions,
        serviceId: widget.serviceId,
      );

      if (matchedPromotion != null) {
        _promoCodeApplied = true;
        _matchedPromotion = matchedPromotion;

        // Build helper text describing why the promo is being applied
        final promoSavings = matchedPromotion.getDiscountAmount(_originalPrice);
        final providerSavings = _providerService?.hasValidDiscount == true
            ? (_providerService!.price - _providerService!.finalPrice).abs()
            : 0.0;

        final message = promoSavings > providerSavings
            ? 'Promo "${matchedPromotion.promoCode}" applied — saved ${_currency ?? 'RWF'} ${ProductMoney.format(promoSavings, _currency ?? 'RWF')}'
            : 'Provider discount is better. Promo not applied.';

        _promoCodeError = null;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message), backgroundColor: Colors.green),
          );
        }
      } else {
        _promoCodeApplied = false;
        _matchedPromotion = null;
        _promoCodeError = 'Invalid or expired promo code';
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(_promoCodeError!),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      _promoCodeError = 'Failed to validate promo code';
    }
    if (mounted) setState(() {});
  }

  void _toggleAddon(String addonId) {
    setState(() {
      final index = _addonSelections.indexWhere(
        (addon) => addon.addon.id == addonId,
      );
      if (index != -1) {
        final addon = _addonSelections[index];
        // Don't allow deselection of required add-ons
        if (addon.addon.isRequired && addon.isSelected) return;

        _addonSelections[index] = addon.copyWith(isSelected: !addon.isSelected);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentBooking = ref.watch(currentBookingProvider);
    final servicesAsync = ref.watch(servicesProvider);
    final providersAsync = ref.watch(providersProvider);
    final addonsAsync = ref.watch(
      serviceAddonsForServiceProvider(widget.serviceId),
    );

    return servicesAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (error, stack) =>
          Scaffold(body: Center(child: Text('Error loading service: $error'))),
      data: (services) {
        final service = services.firstWhere(
          (s) => s.id == widget.serviceId,
          orElse: () => throw StateError('not found'),
        );

        return providersAsync.when(
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (error, stack) => Scaffold(
            body: Center(child: Text('Error loading provider: $error')),
          ),
          data: (providers) {
            models.Provider provider;
            try {
              provider = providers.firstWhere((p) => p.id == widget.providerId);
            } catch (_) {
              return _buildNoBookingScreen(context);
            }

            // The booking flow may have been interrupted (e.g. a guest was
            // sent to login). If the in-progress booking is missing but
            // we have the service + provider for this route, rebuild it so
            // the user resumes exactly where they left off — never a blank page.
            if (currentBooking == null) {
              try {
                ref
                    .read(currentBookingProvider.notifier)
                    .startBooking(service, provider);
              } catch (_) {
                // Service/provider not found — show a proper screen.
                return _buildNoBookingScreen(context);
              }
            }

            final booking = ref.watch(currentBookingProvider);
            if (booking == null) {
              return _buildNoBookingScreen(context);
            }

            if (booking.service.id != widget.serviceId ||
                booking.provider.id != widget.providerId) {
              return _buildNoBookingScreen(context);
            }

            // Build a local ProviderService stub — we only need its discount fields
            // so callers don't depend on the raw `providerService` object.
            final ps = provider.getProviderServiceForService(widget.serviceId);
            _originalPrice = ps?.price ?? 0;
            _currency = ps?.currency ?? 'RWF';
            _providerService = ps;

            return addonsAsync.when(
              loading: () => const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              ),
              error: (error, stack) => Scaffold(
                body: Center(child: Text('Error loading add-ons: $error')),
              ),
              data: (addons) {
                // Initialize addon selections if not already done
                if (_addonSelections.isEmpty && addons.isNotEmpty) {
                  _addonSelections = addons
                      .map(
                        (addon) => models.BookingAddonSelection(
                          addon: addon,
                          quantity: 1,
                          isSelected: addon
                              .isRequired, // Required add-ons are selected by default
                        ),
                      )
                      .toList();
                }

                return Scaffold(
                  backgroundColor: const Color(0xFFF8F9FA),
                  appBar: AppBar(
                    backgroundColor: Colors.transparent,
                    elevation: 0,
                    title: Text(
                      "Add Materials",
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
                        // Summary Card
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
                              Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(16.r),
                                    child: CachedNetworkImage(
                                      imageUrl: service.imageUrl,
                                      width: 65.w,
                                      height: 65.w,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                  SizedBox(width: 16.w),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          service.name,
                                          style: AppFonts.poppins(
                                            fontSize: 18.sp,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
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
                              SizedBox(height: 20.h),
                              Divider(),
                              SizedBox(height: 12.h),
                              _buildPriceRow(
                                "Original Price",
                                _originalPrice,
                                currency: _currency,
                              ),
                              ..._buildDiscountRows(),
                              // ── Add-ons ──────────────────────────────────────────
                              ..._addonSelections
                                  .where((addon) => addon.isSelected)
                                  .map(
                                    (addonSelection) => _buildPriceRow(
                                      addonSelection.addon.title,
                                      addonSelection.totalPrice,
                                      currency: _currency,
                                    ),
                                  ),
                              // ── Service Location ─────────────────────────────────
                              SizedBox(height: 12.h),
                              const Divider(),
                              SizedBox(height: 12.h),
                              Row(
                                children: [
                                  Text(
                                    "Service Location",
                                    style: AppFonts.poppins(
                                      fontSize: 14.sp,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 8.h),
                              Row(
                                children: [
                                  Expanded(
                                    child: _buildLocationOption(
                                      'outdoor',
                                      'Outdoor',
                                      '+25% surcharge',
                                    ),
                                  ),
                                  SizedBox(width: 12.w),
                                  Expanded(
                                    child: _buildLocationOption(
                                      'indoor',
                                      'Indoor',
                                      'No extra charge',
                                    ),
                                  ),
                                ],
                              ),
                              if (_serviceLocation == 'outdoor') ...[
                                SizedBox(height: 8.h),
                                _buildPriceRow(
                                  "Outdoor service fee (25%)",
                                  serviceLocationSurcharge,
                                  currency: _currency,
                                ),
                              ],
                            ],
                          ),
                        ),
                        SizedBox(height: 32.h),
                        // Service Add-ons Section
                        if (_addonSelections.isNotEmpty) ...[
                          Text(
                            "Service Add-ons",
                            style: AppFonts.poppins(
                              fontSize: 18.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(height: 8.h),
                          Text(
                            "Optional add-ons for your service",
                            style: AppFonts.poppins(
                              fontSize: 14.sp,
                              color: Colors.grey[600],
                            ),
                          ),
                          SizedBox(height: 20.h),
                          ..._addonSelections.map((addonSelection) {
                            final addon = addonSelection.addon;
                            return Container(
                              margin: EdgeInsets.only(bottom: 12.h),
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
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              addon.title,
                                              style: AppFonts.poppins(
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                            if (addon.isRequired) ...[
                                              SizedBox(width: 8.w),
                                              Container(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: 8.w,
                                                  vertical: 2.h,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: Colors.red.withValues(
                                                    alpha: 0.1,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        8.r,
                                                      ),
                                                ),
                                                child: Text(
                                                  'Required',
                                                  style: AppFonts.poppins(
                                                    fontSize: 12.sp,
                                                    color: Colors.red,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        if (addon.description != null) ...[
                                          SizedBox(height: 4.h),
                                          Text(
                                            addon.description!,
                                            style: AppFonts.poppins(
                                              fontSize: 13.sp,
                                              color: Colors.grey[600],
                                            ),
                                          ),
                                        ],
                                        SizedBox(height: 8.h),
                                        Text(
                                          "+${addon.currency} ${ProductMoney.format(addon.price, addon.currency)}",
                                          style: AppFonts.poppins(
                                            fontSize: 16.sp,
                                            color: const Color(0xFF3B82F6),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Checkbox(
                                    value: addonSelection.isSelected,
                                    onChanged: addon.isRequired
                                        ? null
                                        : (value) {
                                            if (value != null) {
                                              _toggleAddon(addon.id);
                                            }
                                          },
                                    activeColor: const Color(0xFF3B82F6),
                                  ),
                                ],
                              ),
                            );
                          }),
                          SizedBox(height: 32.h),
                        ],
                        // Total & Continue
                        Container(
                          padding: EdgeInsets.all(20.w),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(28.r),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 20,
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    "Total Amount",
                                    style: AppFonts.poppins(
                                      fontSize: 17.sp,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    "$_currency ${ProductMoney.format(totalPrice, _currency ?? 'RWF')}",
                                    style: AppFonts.poppins(
                                      fontSize: 20.sp,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF3B82F6),
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 24.h),
                              // Promo Code Section
                              Container(
                                padding: EdgeInsets.all(16.w),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16.r),
                                  border: Border.all(color: Colors.grey[200]!),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      "Have a promo code?",
                                      style: AppFonts.poppins(
                                        fontSize: 16.sp,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    SizedBox(height: 12.h),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: TextField(
                                            controller: _promoCodeController,
                                            decoration: InputDecoration(
                                              hintText: "Enter promo code",
                                              border: OutlineInputBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12.r),
                                              ),
                                              contentPadding:
                                                  EdgeInsets.symmetric(
                                                    horizontal: 12.w,
                                                    vertical: 12.h,
                                                  ),
                                            ),
                                            textCapitalization:
                                                TextCapitalization.characters,
                                          ),
                                        ),
                                        SizedBox(width: 12.w),
                                        ElevatedButton(
                                          onPressed: _validatePromoCode,
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(
                                              0xFFFF6B6B,
                                            ),
                                            padding: EdgeInsets.symmetric(
                                              horizontal: 20.w,
                                              vertical: 12.h,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12.r),
                                            ),
                                          ),
                                          child: Text(
                                            "Apply",
                                            style: AppFonts.poppins(
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (_promoCodeError != null ||
                                        _promoCodeApplied) ...[
                                      SizedBox(height: 8.h),
                                      Text(
                                        _promoCodeError ??
                                            'Promo code applied!',
                                        style: AppFonts.poppins(
                                          fontSize: 14.sp,
                                          color: _promoCodeError != null
                                              ? Colors.red
                                              : Colors.green,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              SizedBox(height: 24.h),
                              SizedBox(
                                width: double.infinity,
                                height: 58.h,
                                child: ElevatedButton(
                                  onPressed: () {
                                    // Update current booking state with add-ons and location
                                    final booking = ref.read(
                                      currentBookingProvider,
                                    );
                                    if (booking == null) return;

                                    final updated = booking.copyWith(
                                      addons: _addonSelections,
                                      serviceLocation: _serviceLocation,
                                    );

                                    ref
                                            .read(
                                              currentBookingProvider.notifier,
                                            )
                                            .state =
                                        updated;

                                    // Store the redeem promo code in booking state if validated
                                    if (_promoCodeApplied &&
                                        _matchedPromotion != null) {
                                      ref
                                          .read(currentBookingProvider.notifier)
                                          .applyPromoCode(
                                            _promoCodeController.text.trim(),
                                            models.ProviderDiscount(
                                              id: '',
                                              serviceId: '',
                                              providerId: '',
                                              promoCode: _promoCodeController
                                                  .text
                                                  .trim(),
                                              discountType: _matchedPromotion!
                                                  .discountType,
                                              // For percentage: e.g. 15 means 15 % off
                                              // For fixed_amount: saved-dollar amount passed
                                              discountValue: _matchedPromotion!
                                                  .getDiscountAmount(
                                                    _originalPrice,
                                                  ),
                                              isActive: true,
                                            ),
                                          );
                                    }

                                    context.push(
                                      '/booking/date-time?serviceId=${widget.serviceId}&providerId=${widget.providerId}',
                                    );
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF3B82F6),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(30.r),
                                    ),
                                  ),
                                  child: Text(
                                    "Continue to Date & Time",
                                    style: AppFonts.poppins(
                                      fontSize: 18.sp,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(height: 40.h),
                            ],
                          ),
                        ),
                        SizedBox(height: 40.h),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  /// Proper fallback when no booking can be resumed (e.g. the
  /// in-progress booking expired or the service/provider was not
  /// found). Never a blank white page.
  Widget _buildNoBookingScreen(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_rounded),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            }
          },
        ),
        title: Text(
          'Booking',
          style: AppFonts.poppins(fontWeight: FontWeight.w600),
        ),
      ),
      body: Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 32.w),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 90.w,
                height: 90.w,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF3B82F6).withValues(alpha: 0.1),
                ),
                child: Icon(
                  Icons.calendar_today_rounded,
                  size: 44.w,
                  color: const Color(0xFF3B82F6),
                ),
              ),
              SizedBox(height: 24.h),
              Text(
                'No booking in progress',
                style: AppFonts.poppins(
                  fontSize: 20.sp,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E293B),
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 12.h),
              Text(
                'Your previous booking session ended. Choose a service to start a new one.',
                style: AppFonts.poppins(
                  fontSize: 14.sp,
                  color: Colors.grey[600],
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 32.h),
              SizedBox(
                width: double.infinity,
                height: 54.h,
                child: ElevatedButton(
                  onPressed: () => context.go('/services'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF3B82F6),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(30.r),
                    ),
                    elevation: 0,
                  ),
                  child: Text(
                    'Browse Services',
                    style: AppFonts.poppins(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              SizedBox(height: 12.h),
              TextButton(
                onPressed: () => context.go('/home'),
                child: Text(
                  'Back to Home',
                  style: AppFonts.poppins(
                    color: const Color(0xFF3B82F6),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Builds the discount break-down rows — exactly ONE row or none at all.
  /// Never shows both provider discount AND promo discount side by side.
  List<Widget> _buildDiscountRows() {
    if (_providerService == null) return [];

    final result = BestDiscountResolver.resolveBestDiscount(
      originalPrice: _originalPrice,
      providerService: _providerService!,
      promoPromotion: _matchedPromotion,
    );

    if (!result.hasDiscount) return [];

    // Label for the winning discount row
    final String label;
    switch (result.appliedSource) {
      case 'promo':
        label = 'Promo Code (${result.promoCodeUsed})';
        break;
      case 'provider':
        label = 'Provider Discount';
        break;
      default:
        return [];
    }

    // Build the discount amount based on discountType
    final formattedDiscount = switch (result.discountType) {
      'percentage' => '-${result.discountValue!.toInt()}%',
      'fixed_amount' =>
        '-$_currency ${ProductMoney.format(result.discountValue!, _currency ?? 'RWF')}',
      _ =>
        '-$_currency ${ProductMoney.format(result.savings, _currency ?? 'RWF')}',
    };

    return [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppFonts.poppins(
                fontSize: 13.sp,
                color: const Color(0xFFFF6B6B),
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                formattedDiscount,
                style: AppFonts.poppins(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFFF6B6B),
                ),
              ),
              SizedBox(width: 6.w),
              Text(
                'Saved $_currency ${ProductMoney.format(result.savings, _currency ?? 'RWF')}',
                style: AppFonts.poppins(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF10B981),
                ),
              ),
            ],
          ),
        ],
      ),
      SizedBox(height: 4.h),
      Container(
        padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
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
                result.helperMessage,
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
      SizedBox(height: 8.h),
    ];
  }

  Widget _buildPriceRow(
    String label,
    double amount, {
    bool isDiscount = false,
    String? currency,
  }) {
    final currencySymbol = currency ?? 'RWF';
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: AppFonts.poppins(
            fontSize: 13.sp,
            color: isDiscount ? const Color(0xFFFF6B6B) : null,
          ),
        ),
        Text(
          "${isDiscount && amount < 0 ? '-' : ''}$currencySymbol ${ProductMoney.format(amount.abs(), currencySymbol)}",
          style: AppFonts.poppins(
            fontSize: 14.sp,
            fontWeight: FontWeight.w600,
            color: isDiscount ? const Color(0xFFFF6B6B) : null,
          ),
        ),
      ],
    );
  }

  Widget _buildLocationOption(String value, String title, String subtitle) {
    final isSelected = _serviceLocation == value;
    return GestureDetector(
      onTap: () {
        setState(() => _serviceLocation = value);
      },
      child: Container(
        padding: EdgeInsets.all(14.w),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF3B82F6).withValues(alpha: 0.08)
              : Colors.grey.shade50,
          borderRadius: BorderRadius.circular(16.r),
          border: Border.all(
            color: isSelected ? const Color(0xFF3B82F6) : Colors.grey.shade200,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isSelected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: isSelected
                      ? const Color(0xFF3B82F6)
                      : Colors.grey.shade400,
                  size: 20.sp,
                ),
                SizedBox(width: 8.w),
                Text(
                  title,
                  style: AppFonts.poppins(
                    fontSize: 15.sp,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: isSelected
                        ? const Color(0xFF3B82F6)
                        : Colors.black87,
                  ),
                ),
              ],
            ),
            SizedBox(height: 4.h),
            Text(
              subtitle,
              style: AppFonts.poppins(fontSize: 12.sp, color: Colors.grey[600]),
            ),
          ],
        ),
      ),
    );
  }
}
