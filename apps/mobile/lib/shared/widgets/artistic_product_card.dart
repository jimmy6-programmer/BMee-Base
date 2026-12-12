import 'package:beloli/core/theme/app_fonts.dart';
import 'package:beloli/core/utils/product_money.dart';
import 'dart:ui';

import 'package:beloli/shared/models/models.dart' as models;
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../shared/providers/providers.dart';

class ArtisticProductCard extends ConsumerWidget {
  final models.Service service;
  final VoidCallback? onTap;
  final VoidCallback? onBookNow;

  // In-country providers (country-filtered source of truth).
  final List<models.Provider> providers;
  // ALL service_provider_services junction rows (used ONLY to match a
  // service to its in-country providers via provider_id).
  final List<models.ProviderService> providerServices;

  const ArtisticProductCard({
    super.key,
    required this.service,
    this.onTap,
    this.onBookNow,
    required this.providers,
    required this.providerServices,
  });

  // Set of in-country provider IDs (from providersProvider).
  Set<String> get _inCountryProviderIds => providers.map((p) => p.id).toSet();

  // Junction rows linking THIS service to an in-country provider.
  List<models.ProviderService> get _serviceProviderServices => providerServices
      .where(
        (ps) =>
            ps.serviceId == service.id &&
            _inCountryProviderIds.contains(ps.providerId) &&
            ps.isAvailable,
      )
      .toList();

  // Distinct in-country providers offering this service (via junction table).
  int get _inCountryProviderCount =>
      _serviceProviderServices.map((ps) => ps.providerId).toSet().length;

  // Check if any in-country provider offers this service with a valid discount.
  // ONLY uses service_provider_services discounts, NOT promotions table.
  bool get _hasProviderDiscount {
    for (final ps in _serviceProviderServices) {
      if (ps.hasValidDiscount &&
          ps.discountType != null &&
          ps.discountValue != null &&
          ps.discountValue! > 0) {
        return true;
      }
    }
    return false;
  }

  // Get the best discount percentage among in-country providers for display.
  double get _bestDiscountPercentage {
    double best = 0;
    for (final ps in _serviceProviderServices) {
      if (ps.hasValidDiscount &&
          ps.discountType == 'percentage' &&
          ps.discountValue != null &&
          ps.discountValue! > 0) {
        best = ps.discountValue! > best ? ps.discountValue! : best;
      }
    }
    return best;
  }

  // Get the best fixed discount among in-country providers.
  models.ProviderService? get _fixedDiscountOffering {
    for (final ps in _serviceProviderServices) {
      if (ps.hasValidDiscount &&
          ps.discountType == 'fixed_amount' &&
          ps.discountValue != null &&
          ps.discountValue! > 0) {
        return ps;
      }
    }
    return null;
  }

  // Get the best discount text for display (percentage takes priority)
  String get _discountText {
    final pctDiscount = _bestDiscountPercentage;
    final fixedDiscount = _fixedDiscountOffering;

    if (pctDiscount > 0 && fixedDiscount != null) {
      // Show the better one (percentage is usually more attractive)
      return "${pctDiscount.toInt()}% OFF";
    } else if (pctDiscount > 0) {
      return "${pctDiscount.toInt()}% OFF";
    } else if (fixedDiscount != null) {
      return "${fixedDiscount.currency} ${ProductMoney.format(fixedDiscount.discountValue!, fixedDiscount.currency)} OFF";
    }
    return "";
  }

  // Get discount type label
  String get _discountBadgeText {
    final text = _discountText;
    if (text.isEmpty) return "";
    return text;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasDiscount = _hasProviderDiscount && _discountBadgeText.isNotEmpty;
    final wishlistAsync = ref.watch(wishlistProvider);
    final isInWishlist = wishlistAsync.when(
      data: (wishlist) => wishlist.contains(service.id),
      loading: () => false,
      error: (error, stack) => false,
    );

    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28.r),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
              blurRadius: 25,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28.r),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: 0.65),
                    Colors.white.withValues(alpha: 0.85),
                  ],
                ),
                borderRadius: BorderRadius.circular(28.r),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.5),
                  width: 1.2,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Image with wave effect
                  Stack(
                    children: [
                      ClipPath(
                        clipper: _WaveClipper(),
                        child: CachedNetworkImage(
                          imageUrl: service.imageUrl,
                          height: MediaQuery.of(context).size.height > 800
                              ? 180.h
                              : 160.h,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          memCacheHeight: 370,
                          memCacheWidth: 370,
                          placeholder: (context, url) => Container(
                            height: MediaQuery.of(context).size.height > 800
                                ? 180.h
                                : 160.h,
                            color: Colors.grey[200],
                          ),
                          errorWidget: (context, url, error) => Container(
                            height: MediaQuery.of(context).size.height > 800
                                ? 180.h
                                : 160.h,
                            color: Colors.grey[200],
                            child: const Icon(
                              Icons.image_not_supported,
                              color: Colors.grey,
                            ),
                          ),
                        ),
                      ),
                      // Gradient overlay
                      ClipPath(
                        clipper: _WaveClipper(),
                        child: Container(
                          height: MediaQuery.of(context).size.height > 800
                              ? 180.h
                              : 160.h,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.45),
                              ],
                              stops: const [0.6, 1.0],
                            ),
                          ),
                        ),
                      ),
                      // Service Discount Badge
                      if (hasDiscount)
                        Positioned(
                          top: 12.h,
                          left: -2.w,
                          child: Transform.rotate(
                            angle: -0.1,
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 14.w,
                                vertical: 5.h,
                              ),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    Color(0xFFFF6B6B),
                                    Color(0xFFFF8E53),
                                  ],
                                ),
                                borderRadius: BorderRadius.horizontal(
                                  right: Radius.circular(30.r),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.2),
                                    blurRadius: 8,
                                    offset: const Offset(2, 4),
                                  ),
                                ],
                              ),
                              child: Text(
                                _discountBadgeText,
                                style: AppFonts.poppins(
                                  color: Colors.white,
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ),
                          ),
                        ),
                      // Heart icon (Wishlist toggle)
                      Positioned(
                        top: 12.h,
                        right: 8.w,
                        child: GestureDetector(
                          onTap: () async {
                            final wasInWishlist = isInWishlist;
                            await ref
                                .read(wishlistNotifierProvider.notifier)
                                .toggleWishlist(service.id, ref);
                            ref.invalidate(wishlistProvider);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    wasInWishlist
                                        ? 'Removed from Wishlist'
                                        : 'Added to Wishlist',
                                  ),
                                  backgroundColor: wasInWishlist
                                      ? Colors.red
                                      : const Color(0xFF3B82F6),
                                ),
                              );
                            }
                          },
                          child: Container(
                            padding: EdgeInsets.all(7.r),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.3),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.1),
                                  blurRadius: 8,
                                ),
                              ],
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.6),
                                width: 1,
                              ),
                            ),
                            child: Icon(
                              isInWishlist
                                  ? Icons.favorite
                                  : Icons.favorite_border_rounded,
                              size: 20.sp,
                              color: isInWishlist
                                  ? const Color(0xFFEF4444)
                                  : Colors.white,
                            ),
                          ),
                        ),
                      ),
                      // Provider count badge
                      Positioned(
                        bottom: -10.h,
                        right: 8.w,
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12.w,
                            vertical: 8.h,
                          ),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF3B82F6), Color(0xFF2563EB)],
                            ),
                            borderRadius: BorderRadius.circular(40.r),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(
                                  0xFF3B82F6,
                                ).withValues(alpha: 0.5),
                                blurRadius: 15,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                "$_inCountryProviderCount ${_inCountryProviderCount == 1 ? 'provider' : 'providers'}",
                                style: AppFonts.poppins(
                                  fontSize: 12.sp,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                  height: 1,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),

                  // Details
                  Padding(
                    padding: EdgeInsets.fromLTRB(12.w, 16.h, 12.w, 16.w),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 4.w,
                              height: 20.h,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    Color(0xFF3B82F6),
                                    Color(0xFF60A5FA),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(10.r),
                              ),
                            ),
                            SizedBox(width: 10.w),
                            Expanded(
                              child: Text(
                                service.name,
                                style: AppFonts.poppins(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16.sp,
                                  color: const Color(0xFF1E293B),
                                  letterSpacing: -0.3,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 8.h),
                        Text(
                          service.description,
                          style: AppFonts.poppins(
                            fontSize: 12.sp,
                            color: const Color(0xFF64748B),
                            height: 1.3,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        SizedBox(height: 12.h),
                        Align(
                          alignment: Alignment.center,
                          child: GestureDetector(
                            onTap:
                                onBookNow ??
                                () {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text("Booking ${service.name}"),
                                    ),
                                  );
                                },
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 10.w,
                                vertical: 8.h,
                              ),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    Color(0xFF3B82F6),
                                    Color(0xFF2563EB),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(40.r),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(
                                      0xFF3B82F6,
                                    ).withValues(alpha: 0.4),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    "Book Now",
                                    style: AppFonts.poppins(
                                      color: Colors.white,
                                      fontSize: 13.sp,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                  SizedBox(width: 6.w),
                                  Icon(
                                    Icons.arrow_forward_rounded,
                                    color: Colors.white,
                                    size: 14.sp,
                                  ),
                                ],
                              ),
                            ),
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
      ),
    );
  }
}

// Wave clipper for artistic image bottom
class _WaveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path();
    path.lineTo(0, size.height - 20.h);
    path.quadraticBezierTo(
      size.width * 0.25,
      size.height + 10.h,
      size.width * 0.5,
      size.height - 10.h,
    );
    path.quadraticBezierTo(
      size.width * 0.75,
      size.height - 30.h,
      size.width,
      size.height - 20.h,
    );
    path.lineTo(size.width, 0);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(CustomClipper<Path> oldClipper) => true;
}
