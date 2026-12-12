import 'package:beloli/core/theme/app_fonts.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../core/utils/responsive.dart';
import '../models/models.dart';
import '../providers/providers.dart';

class PromotionCarousel extends ConsumerStatefulWidget {
  final double height;
  final bool showHeader;

  const PromotionCarousel({
    super.key,
    this.height = 200,
    this.showHeader = true,
  });

  @override
  ConsumerState<PromotionCarousel> createState() => _PromotionCarouselState();
}

class _PromotionCarouselState extends ConsumerState<PromotionCarousel> {
  int _currentPage = 0;
  Timer? _autoScrollTimer;
  PageController? _pageController;
  List<Promotion>? _promotions;   // set in build before auto-scroll decision

  @override
  void initState() {
    super.initState();

    // Create the controller immediately so the PageView can attach
    // to it on its very first paint — no race with hasClients.
    _pageController = PageController(
      viewportFraction: 0.92,
    );

    debugPrint("🃏 PROMOTION_CAROUSEL: initState complete, controller created");
  }

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    _pageController?.dispose();
    super.dispose();
  }

  void _startAutoScroll() {
    _autoScrollTimer?.cancel();

    if (_promotions == null || _promotions!.length <= 1) {
      debugPrint("🃏 PROMOTION_CAROUSEL: Only one or no promotions — skipping timer");
      return;
    }

    debugPrint(
      "🃏 PROMOTION_CAROUSEL: Starting auto-scroll with ${_promotions!.length} promotions",
    );

    _autoScrollTimer = Timer.periodic(
      const Duration(seconds: 5),
      (timer) {
        if (!mounted) return;

        // The controller may not be attached if the PageView was temporarily
        // removed from the tree — skip this tick and try again next interval.
        if (!_pageController!.hasClients) {
          debugPrint("🃏 PROMOTION_CAROUSEL: No clients — skipping this tick");
          return;
        }

        final nextPage = (_currentPage + 1) % _promotions!.length;

        debugPrint("🃏 PROMOTION_CAROUSEL: Auto-scrolling to page $nextPage");
        try {
          _pageController!.animateToPage(
            nextPage,
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeInOut,
          );
        } catch (e) {
          debugPrint("🃏 PROMOTION_CAROUSEL: animateToPage error: $e");
        }
      },
    );
  }

  List<Color> _getCardColors(int index) {
    final colorSets = [
      [const Color(0xFF3B82F6), const Color(0xFF60A5FA)], // Blue
      [const Color(0xFF8B5CF6), const Color(0xFFA78BFA)], // Purple
      [const Color(0xFFFF6B6B), const Color(0xFFFF8E53)], // Orange/Red
      [const Color(0xFF10B981), const Color(0xFF34D399)], // Green
      [const Color(0xFFF59E0B), const Color(0xFFFBBF24)], // Amber
    ];
    return colorSets[index % colorSets.length];
  }

  @override
  Widget build(BuildContext context) {
    final promotionsAsync = ref.watch(activePromotionsProvider);

    return promotionsAsync.when(
      loading: () => SizedBox(
        height: widget.height.h,
        child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      ),
      error: (error, stack) {
        debugPrint('❌ PROMOTION_CAROUSEL: Error loading promotions: $error');
        return SizedBox(
          height: widget.height.h,
          child: Center(
            child: Text(
              'Unable to load promotions',
              style: AppFonts.poppins(fontSize: 13.sp, color: Colors.grey[600]),
            ),
          ),
        );
      },
      data: (promotions) {
        debugPrint('🃏 PROMOTION_CAROUSEL: Provider returned ${promotions.length} promotions');

        final validPromotions = promotions.where((p) => p.isValid).toList();
        debugPrint('🃏 PROMOTION_CAROUSEL: Valid after filter: ${validPromotions.length}');
        if (validPromotions.isEmpty) {
          _promotions = null;
          _autoScrollTimer?.cancel();
          return SizedBox.shrink();
        }

        // ── Store promotions in state BEFORE scheduling any callbacks ──
        // This ensures _startAutoScroll() reads fresh data on its next run,
        // even if ref.watch triggers a rebuild between scheduling and execution.
        _promotions = validPromotions;

        // Schedule auto-scroll to start AFTER the PageView has been painted
        // and clients are attached — hasClients can't be true before the
        // first paint of the PageView widget in the tree below.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          debugPrint(
            '🃏 PROMOTION_CAROUSEL: Post-frame callback — hasClients=${_pageController?.hasClients ?? false} promotions=${_promotions?.length}',
          );
          _startAutoScroll();
        });

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.showHeader) ...[
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 20.w),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      "Special Offers",
                      style: AppFonts.poppins(
                        fontSize: 18.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (validPromotions.length > 1)
                      SizedBox(
                        height: 24.h,
                        child: Row(
                          children: List.generate(
                            validPromotions.length,
                            (index) => Container(
                              width: 6.w,
                              height: 6.w,
                              margin: EdgeInsets.symmetric(horizontal: 2.w),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _currentPage == index
                                    ? const Color(0xFF3B82F6)
                                    : Colors.grey[300],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(height: 12.h),
            ],
            SizedBox(
              height: widget.height.h,
              child: PageView.builder(
                controller: _pageController,
                itemCount: validPromotions.length,
                onPageChanged: (index) {
                  setState(() {
                    _currentPage = index;
                  });
                },
                itemBuilder: (context, index) {
                  final promotion = validPromotions[index];
                  final colors = _getCardColors(index);
                  return Container(
                      margin: EdgeInsets.symmetric(horizontal: 4.w),
                      child: _PromotionCard(
                        promotion: promotion,
                        colors: colors,
                      ),
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PromotionCard extends StatelessWidget {
  final Promotion promotion;
  final List<Color> colors;

  const _PromotionCard({
    required this.promotion,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24.r),
        boxShadow: [
          BoxShadow(
            color: colors[0].withValues(alpha: 0.25),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(18.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (ResponsiveHelper.isTablet(context))
              Expanded(
                child: SingleChildScrollView(
                  child: _buildTopSection(),
                ),
              )
            else
              _buildTopSection(),
            if (ResponsiveHelper.isTablet(context))
              Expanded(
                child: SingleChildScrollView(
                  child: _buildBottomSection(),
                ),
              )
            else
              _buildBottomSection(),
          ],
        ),
      ),
    );
  }

  Widget _buildTopSection() {
    final currency = promotion.currency ?? 'RWF';
    final discountDisplay = promotion.discountType == 'percentage'
        ? '${promotion.discountValue.toInt()}% OFF'
        : '$currency ${promotion.discountValue.toInt()} OFF';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Discount badge
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: 12.w,
            vertical: 6.h,
          ),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.25),
            borderRadius: BorderRadius.circular(20.r),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.4),
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                promotion.discountType == 'percentage'
                    ? Icons.percent_rounded
                    : Icons.attach_money_rounded,
                color: Colors.white,
                size: 16.sp,
              ),
              SizedBox(width: 6.w),
              Text(
                discountDisplay,
                style: AppFonts.poppins(
                  color: Colors.white,
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 10.h),
        // Title
        Text(
          promotion.title,
          style: AppFonts.poppins(
            fontSize: 17.sp,
            fontWeight: FontWeight.w700,
            color: Colors.white,
            height: 1.2,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        SizedBox(height: 6.h),
        // Description
        Text(
          promotion.description ?? 'Limited time offer!',
          style: AppFonts.poppins(
            fontSize: 12.sp,
            color: Colors.white.withValues(alpha: 0.85),
            height: 1.3,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _buildBottomSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (promotion.promoCode != null && promotion.promoCode!.isNotEmpty)
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: 14.w,
              vertical: 8.h,
            ),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(16.r),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.3),
                width: 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.local_offer_rounded,
                  color: Colors.white,
                  size: 16.sp,
                ),
                SizedBox(width: 8.w),
                Text(
                  'CODE: ${promotion.promoCode}',
                  style: AppFonts.poppins(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
          ),
        SizedBox(height: 8.h),
        if (promotion.endDate != null)
          Row(
            children: [
              Icon(
                Icons.access_time_rounded,
                color: Colors.white.withValues(alpha: 0.7),
                size: 14.sp,
              ),
              SizedBox(width: 6.w),
              Flexible(
                child: Text(
                  'Expires ${_formatExpiryDate(promotion.endDate!)}',
                  style: AppFonts.poppins(
                    fontSize: 11.sp,
                    color: Colors.white.withValues(alpha: 0.7),
                    fontWeight: FontWeight.w500,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
      ],
    );
  }

  String _formatExpiryDate(DateTime date) {
    final monthNames = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return "${monthNames[date.month - 1]} ${date.day}, ${date.year}";
  }
}