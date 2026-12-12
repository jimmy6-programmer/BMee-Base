import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../shared/providers/providers.dart';

class ServiceDetailScreen extends ConsumerWidget {
  final String serviceId;

  const ServiceDetailScreen({super.key, required this.serviceId});

  Widget _buildHighlightItem(IconData icon, String text) {
    return Container(
      margin: EdgeInsets.only(bottom: 12.h),
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: EdgeInsets.all(10.r),
            decoration: BoxDecoration(
              color: const Color(0xFF3B82F6).withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: const Color(0xFF3B82F6), size: 24),
          ),
          SizedBox(width: 16.w),
          Expanded(
            child: Text(
              text,
              style: AppFonts.poppins(
                fontSize: 15.sp,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servicesAsync = ref.watch(servicesProvider);

    return servicesAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (error, stack) =>
          Scaffold(body: Center(child: Text('Error loading service: $error'))),
      data: (services) {
        final service = services.firstWhere(
          (s) => s.id == serviceId,
          orElse: () => throw Exception('Service not found'),
        );

        final wishlistIdsAsync = ref.watch(wishlistProvider);
        final isWishlisted = wishlistIdsAsync.value?.contains(service.id) ?? false;

        return Scaffold(
          backgroundColor: const Color(0xFFF8F9FA),
          body: CustomScrollView(
            slivers: [
              // Hero Image with gradient overlay
              SliverAppBar(
                expandedHeight: 320.h,
                pinned: true,
                backgroundColor: Colors.transparent,
                elevation: 0,
leading: IconButton(
                   icon: const Icon(
                     Icons.arrow_back_ios_rounded,
                     color: Colors.white,
                   ),
                   onPressed: () {
                     if (context.canPop()) {
                       context.pop();
                     } else {
                       context.go('/home');
                     }
                   },
                 ),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.share_rounded, color: Colors.white),
                    onPressed: () {},
                  ),
                  IconButton(
                    icon: Icon(
                      isWishlisted
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: Colors.white,
                    ),
                    onPressed: () async {
                      if (!context.mounted) return;
                      final wasInWishlist = (await ref.read(wishlistProvider.future)).contains(service.id);
                      await ref.read(wishlistNotifierProvider.notifier).toggleWishlist(service.id, ref);
                      ref.invalidate(wishlistProvider);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(wasInWishlist ? 'Removed from Wishlist' : 'Added to Wishlist'),
                          backgroundColor: wasInWishlist ? Colors.red : const Color(0xFF3B82F6),
                        ),
                      );
                    },
                  ),
                ],
                flexibleSpace: FlexibleSpaceBar(
                  background: Stack(
                    fit: StackFit.expand,
                    children: [
                      CachedNetworkImage(
                        imageUrl: service.imageUrl,
                        fit: BoxFit.cover,
                        memCacheHeight: 600,
                        memCacheWidth: 600,
                        placeholder: (context, url) =>
                            Container(color: Colors.grey[300]),
                        errorWidget: (context, url, error) => Container(
                          color: Colors.grey[300],
                          child: const Icon(
                            Icons.image_not_supported,
                            size: 80,
                          ),
                        ),
                      ),
                      // Beautiful gradient overlay
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.65),
                            ],
                            stops: const [0.6, 1.0],
                          ),
                        ),
                      ),
                      // Price floating on image
                      Positioned(
                        bottom: 20.h,
                        right: 20.w,
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 20.w,
                            vertical: 10.h,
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
                          child: Text(
                            "Prices vary by provider",
                            style: AppFonts.poppins(
                              fontSize: 20.sp,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(20.w),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
// Title & Rating
                       Row(
                         mainAxisAlignment: MainAxisAlignment.spaceBetween,
                         crossAxisAlignment: CrossAxisAlignment.start,
                         children: [
                           Expanded(
                             child: Text(
                               service.name,
                               style: AppFonts.poppins(
                                 fontSize: 24.sp,
                                 fontWeight: FontWeight.w700,
                                 color: const Color(0xFF1E293B),
                               ),
                             ),
                           ),
                           ref.watch(serviceReviewsProvider(serviceId)).when(
                             loading: () => const SizedBox(
                               width: 20,
                               height: 20,
                               child: CircularProgressIndicator(strokeWidth: 2),
                             ),
                             error: (error, stack) => Row(
                               children: [
                                 Icon(
                                   Icons.star_rounded,
                                   color: Colors.amber,
                                   size: 26.sp,
                                 ),
                                 SizedBox(width: 6.w),
                                 Text(
                                   "New",
                                   style: AppFonts.poppins(
                                     fontSize: 20.sp,
                                     fontWeight: FontWeight.w600,
                                   ),
                                 ),
                               ],
                             ),
                             data: (ratingSummary) {
                               final ratingText = ratingSummary.reviewCount > 0
                                   ? '${ratingSummary.averageRating}'
                                   : 'New';
                               final reviewText = ratingSummary.reviewCount > 0
                                   ? ' (${ratingSummary.reviewCount} Reviews)'
                                   : ' (0 Reviews)';
                               return Row(
                                 children: [
                                   Icon(
                                     Icons.star_rounded,
                                     color: Colors.amber,
                                     size: 26.sp,
                                   ),
                                   SizedBox(width: 6.w),
                                   Text(
                                     ratingText,
                                     style: AppFonts.poppins(
                                       fontSize: 20.sp,
                                       fontWeight: FontWeight.w600,
                                     ),
                                   ),
                                   Text(
                                     reviewText,
                                     style: AppFonts.poppins(
                                       fontSize: 15.sp,
                                       color: Colors.grey[600],
                                     ),
                                   ),
                                 ],
                               );
                             },
                           ),
                         ],
                       ),

                      SizedBox(height: 8.h),

                      // Duration
                      Row(
                        children: [
                          Icon(
                            Icons.access_time_rounded,
                            color: const Color(0xFF3B82F6),
                            size: 22.sp,
                          ),
                          SizedBox(width: 8.w),
                          Text(
                            "${service.duration.inHours}h ${service.duration.inMinutes % 60}m",
                            style: AppFonts.poppins(
                              fontSize: 16.sp,
                              color: Colors.grey[700],
                            ),
                          ),
                        ],
                      ),

                      SizedBox(height: 28.h),

                      // Description
                      Text(
                        "About this service",
                        style: AppFonts.poppins(
                          fontSize: 18.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 12.h),
                      Text(
                        service.description,
                        style: AppFonts.poppins(
                          fontSize: 15.5.sp,
                          height: 1.6,
                          color: const Color(0xFF475569),
                        ),
                      ),

                      SizedBox(height: 32.h),

                      // Service Highlights (Cupertino style cards)
                      Text(
                        "What's Included",
                        style: AppFonts.poppins(
                          fontSize: 18.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 16.h),

                      _buildHighlightItem(
                        Icons.check_circle_rounded,
                        "Professional certified expert",
                      ),
                      _buildHighlightItem(
                        Icons.check_circle_rounded,
                        "Premium quality products",
                      ),
                      _buildHighlightItem(
                        Icons.check_circle_rounded,
                        "Full setup & cleanup",
                      ),
                      _buildHighlightItem(
                        Icons.check_circle_rounded,
                        "60 days satisfaction guarantee",
                      ),

                      SizedBox(height: 40.h),

                      // Book Now Button
                      SizedBox(
                        width: double.infinity,
                        height: 58.h,
                        child: ElevatedButton(
                          onPressed: () {
                            context.go(
                              '/provider-selection?serviceId=$serviceId',
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF3B82F6),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(30.r),
                            ),
                            elevation: 0,
                          ),
                          child: Text(
                            "Book This Service",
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
              ),
            ],
          ),
        );
      },
    );
  }
}
