import 'package:beloli/core/theme/app_fonts.dart';
import 'package:beloli/core/utils/responsive.dart';
import 'package:beloli/shared/models/models.dart' as models;
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

class HomeServiceCard extends StatelessWidget {
  final models.Service service;
  final VoidCallback? onTap;
  final VoidCallback? onBookNow;

  final List<models.Provider> providers;
  final List<models.ProviderService> providerServices;

  const HomeServiceCard({
    super.key,
    required this.service,
    this.onTap,
    this.onBookNow,
    required this.providers,
    required this.providerServices,
  });

  Set<String> get _inCountryProviderIds => providers.map((p) => p.id).toSet();

  List<models.ProviderService> get _serviceProviderServices => providerServices
      .where(
        (ps) =>
            ps.serviceId == service.id &&
            _inCountryProviderIds.contains(ps.providerId) &&
            ps.isAvailable,
      )
      .toList();

  int get _inCountryProviderCount =>
      _serviceProviderServices.map((ps) => ps.providerId).toSet().length;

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

  double get _bestFixedDiscount {
    double best = 0;
    for (final ps in _serviceProviderServices) {
      if (ps.hasValidDiscount &&
          ps.discountType == 'fixed_amount' &&
          ps.discountValue != null &&
          ps.discountValue! > 0) {
        best = ps.discountValue! > best ? ps.discountValue! : best;
      }
    }
    return best;
  }

  String get _discountText {
    final pctDiscount = _bestDiscountPercentage;
    final fixedDiscount = _bestFixedDiscount;

    if (pctDiscount > 0 && fixedDiscount > 0) {
      return "${pctDiscount.toInt()}% OFF";
    } else if (pctDiscount > 0) {
      return "${pctDiscount.toInt()}% OFF";
    } else if (fixedDiscount > 0) {
      return "RWF ${fixedDiscount.toInt()} OFF";
    }
    return "";
  }

  String get _discountBadgeText => _discountText;

  @override
  Widget build(BuildContext context) {
    final hasDiscount = _hasProviderDiscount && _discountBadgeText.isNotEmpty;
    final isTablet = ResponsiveHelper.isTablet(context);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 220.w,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24.r),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF3B82F6).withValues(alpha: 0.12),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24.r),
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
              borderRadius: BorderRadius.circular(24.r),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.5),
                width: 1.2,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    ClipPath(
                      clipper: _HomeWaveClipper(),
                      child: CachedNetworkImage(
                        imageUrl: service.imageUrl,
                        height: isTablet ? 155.h : 180.h,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        memCacheHeight: 280,
                        memCacheWidth: 280,
                        placeholder: (context, url) =>
                            Container(height: isTablet ? 115.h : 140.h, color: Colors.grey[200]),
                        errorWidget: (context, url, error) => Container(
                          height: isTablet ? 115.h : 140.h,
                          color: Colors.grey[200],
                          child: const Icon(
                            Icons.image_not_supported,
                            color: Colors.grey,
                          ),
                        ),
                      ),
                    ),
                    ClipPath(
                      clipper: _HomeWaveClipper(),
                      child: Container(
                        height: isTablet ? 155.h : 180.h,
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
                    if (hasDiscount)
                      Positioned(
                        top: 10.h,
                        left: -2.w,
                        child: Transform.rotate(
                          angle: -0.1,
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 10.w,
                              vertical: 4.h,
                            ),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFFFF6B6B), Color(0xFFFF8E53)],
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
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      bottom: -8.h,
                      right: 6.w,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 10.w,
                          vertical: 6.h,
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
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Text(
                          "$_inCountryProviderCount ${_inCountryProviderCount == 1 ? 'provider' : 'providers'}",
                          style: AppFonts.poppins(
                            fontSize: 11.sp,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(10.w, 8.h, 10.w, 8.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 3.w,
                            height: 14.h,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF3B82F6), Color(0xFF60A5FA)],
                              ),
                              borderRadius: BorderRadius.circular(10.r),
                            ),
                          ),
                          SizedBox(width: 8.w),
                          Expanded(
                            child: Text(
                              service.name,
                              style: AppFonts.poppins(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.sp,
                                color: const Color(0xFF1E293B),
                                letterSpacing: -0.3,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 4.h),
                      Text(
                        service.description,
                        style: AppFonts.poppins(
                          fontSize: 11.sp,
                          color: const Color(0xFF64748B),
                          height: 1.3,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      SizedBox(height: 6.h),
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
                              vertical: 5.h,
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
                                  ).withValues(alpha: 0.4),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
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
                                    fontSize: 12.sp,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                                SizedBox(width: 4.w),
                                Icon(
                                  Icons.arrow_forward_rounded,
                                  color: Colors.white,
                                  size: 12.sp,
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
    );
  }
}

class _HomeWaveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path();
    path.lineTo(0, size.height - 16.h);
    path.quadraticBezierTo(
      size.width * 0.25,
      size.height + 8.h,
      size.width * 0.5,
      size.height - 8.h,
    );
    path.quadraticBezierTo(
      size.width * 0.75,
      size.height - 24.h,
      size.width,
      size.height - 16.h,
    );
    path.lineTo(size.width, 0);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(CustomClipper<Path> oldClipper) => true;
}
