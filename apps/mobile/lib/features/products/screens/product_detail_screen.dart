import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:beloli/core/utils/product_money.dart';

import 'package:beloli/shared/providers/providers.dart';
import 'package:beloli/shared/models/models.dart';
import 'package:beloli/core/utils/navigation_utils.dart';
import 'package:beloli/core/utils/auth_guard.dart';

class ProductDetailScreen extends ConsumerStatefulWidget {
  final String productId;

  const ProductDetailScreen({super.key, required this.productId});

  @override
  ConsumerState<ProductDetailScreen> createState() =>
      _ProductDetailScreenState();
}

class _ProductDetailScreenState extends ConsumerState<ProductDetailScreen> {
  int _currentImageIndex = 0;

  @override
  Widget build(BuildContext context) {
    final productAsync = ref.watch(productDetailProvider(widget.productId));

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      body: productAsync.when(
        data: (product) {
          if (product == null || !product.isActive) {
            return const Center(child: Text('Product unavailable'));
          }

          final images = _getProductImages(product);
          final hasDiscount = product.originalPrice > product.price;

          return CustomScrollView(
            slivers: [
              // Header with back button
              SliverAppBar(
                expandedHeight: 380.h,
                floating: false,
                pinned: true,
                backgroundColor: Colors.white,
                leading: Container(
                  margin: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.3),
                    shape: BoxShape.circle,
                  ),
                  child: IconButton(
                    onPressed: () => safePop(context),
                    icon: const Icon(
                      Icons.arrow_back_ios_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ),
                actions: [
                  Container(
                    margin: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.3),
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      onPressed: () => context.go('/cart'),
                      icon: const Icon(
                        Icons.shopping_cart_outlined,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ],
                flexibleSpace: FlexibleSpaceBar(
                  background: _buildImageGallery(images, product),
                ),
              ),

              // Details
              SliverToBoxAdapter(
                child: Container(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(40),
                      bottom: Radius.circular(0),
                    ),
                  ),
                  padding: EdgeInsets.fromLTRB(20.w, 24.h, 20.w, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              product.name,
                              style: AppFonts.poppins(
                                fontSize: 20.sp,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1E293B),
                              ),
                            ),
                          ),
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 12.w,
                              vertical: 6.h,
                            ),
                            decoration: BoxDecoration(
                              color: product.isInStock
                                  ? const Color(
                                      0xFF10B981,
                                    ).withValues(alpha: 0.1)
                                  : const Color(
                                      0xFFEF4444,
                                    ).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(20.r),
                            ),
                            child: Text(
                              product.isInStock ? 'In Stock' : 'Out of Stock',
                              style: AppFonts.poppins(
                                fontSize: 12.sp,
                                fontWeight: FontWeight.w600,
                                color: product.isInStock
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFEF4444),
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 12.h),

                      // Price
                      Row(
                        children: [
                          Text(
                            '${product.currency.isNotEmpty ? product.currency : 'RWF'} ${ProductMoney.format(product.price, product.currency)}',
                            style: AppFonts.poppins(
                              fontSize: 22.sp,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF3B82F6),
                            ),
                          ),
                          if (hasDiscount) ...[
                            SizedBox(width: 10.w),
                            Text(
                              '${product.currency.isNotEmpty ? product.currency : 'RWF'} ${ProductMoney.format(product.originalPrice, product.currency)}',
                              style: AppFonts.poppins(
                                fontSize: 16.sp,
                                fontWeight: FontWeight.w400,
                                color: Colors.grey[400],
                                decoration: TextDecoration.lineThrough,
                              ),
                            ),
                            SizedBox(width: 10.w),
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 8.w,
                                vertical: 3.h,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFFEF4444,
                                ).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8.r),
                              ),
                              child: Text(
                                'Save ${product.discountPercentage}%',
                                style: AppFonts.poppins(
                                  fontSize: 12.sp,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFFEF4444),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      SizedBox(height: 20.h),

                      // Description
                      if (product.description.isNotEmpty) ...[
                        _buildSectionTitle('Description'),
                        SizedBox(height: 8.h),
                        Text(
                          product.description,
                          style: AppFonts.poppins(
                            fontSize: 14.sp,
                            color: const Color(0xFF64748B),
                            height: 1.6,
                          ),
                        ),
                        SizedBox(height: 16.h),
                      ],

                      // Ingredients
                      if (product.ingredients.isNotEmpty) ...[
                        _buildExpandableSection(
                          context,
                          'Ingredients',
                          product.ingredients,
                        ),
                        SizedBox(height: 16.h),
                      ],

                      // Usage Instructions
                      if (product.usageInstructions.isNotEmpty) ...[
                        _buildExpandableSection(
                          context,
                          'How to Use',
                          product.usageInstructions,
                        ),
                        SizedBox(height: 16.h),
                      ],

                      SizedBox(height: 100.h),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
        loading: () => const Center(
          child: CircularProgressIndicator(color: Color(0xFF3B82F6)),
        ),
        error: (error, stack) => Center(child: Text('Error: $error')),
      ),

      // Bottom buttons
      bottomNavigationBar: productAsync.when(
        data: (product) {
          if (product == null || !product.isActive) {
            return const SizedBox.shrink();
          }

          final inCart = ref
              .watch(cartProvider)
              .any((item) => item.product.id == product.id);

          return Container(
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
            child: SafeArea(
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: !inCart && product.isInStock
                          ? () {
                              ref.read(cartProvider.notifier).addItem(product);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    '${product.name} added to cart',
                                  ),
                                  backgroundColor: const Color(0xFF3B82F6),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                              setState(() {});
                            }
                          : null,
                      icon: Icon(
                        inCart
                            ? Icons.check_circle_rounded
                            : Icons.shopping_cart_rounded,
                        size: 20,
                      ),
                      label: Text(
                        inCart ? 'In Cart' : 'Add to Cart',
                        style: AppFonts.poppins(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF3B82F6),
                        side: const BorderSide(color: Color(0xFF3B82F6)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16.r),
                        ),
                        padding: EdgeInsets.symmetric(vertical: 14.h),
                      ),
                    ),
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: product.isInStock
                          ? () {
                              if (!requireAuth(
                                context,
                                '/product-checkout?productId=${product.id}&mode=buy-now',
                              )) {
                                return;
                              }
                              context.push(
                                '/product-checkout?productId=${product.id}&mode=buy-now',
                              );
                            }
                          : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF3B82F6),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16.r),
                        ),
                        padding: EdgeInsets.symmetric(vertical: 14.h),
                      ),
                      child: Text(
                        'Buy Now',
                        style: AppFonts.poppins(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
        loading: () => const SizedBox.shrink(),
        error: (_, __) => const SizedBox.shrink(),
      ),
    );
  }

  Widget _buildImageGallery(List<String> images, Product product) {
    return Stack(
      children: [
        PageView.builder(
          itemCount: images.length,
          onPageChanged: (index) => setState(() => _currentImageIndex = index),
          itemBuilder: (context, index) {
            return CachedNetworkImage(
              imageUrl: images[index],
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              placeholder: (context, url) => Container(
                color: const Color(0xFFF1F5F9),
                child: const Center(
                  child: CircularProgressIndicator(color: Color(0xFF3B82F6)),
                ),
              ),
              errorWidget: (context, url, error) => Container(
                color: const Color(0xFFF1F5F9),
                child: const Icon(
                  Icons.inventory_2_rounded,
                  size: 60,
                  color: Color(0xFF94A3B8),
                ),
              ),
            );
          },
        ),
        // Gradient overlay
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Container(
            height: 80.h,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.5),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        // Dots indicator
        if (images.length > 1)
          Positioned(
            bottom: 16.h,
            left: 0,
            right: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(images.length, (index) {
                return Container(
                  margin: EdgeInsets.symmetric(horizontal: 4.w),
                  width: _currentImageIndex == index ? 24.w : 8.w,
                  height: 8.h,
                  decoration: BoxDecoration(
                    color: _currentImageIndex == index
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(4.r),
                  ),
                );
              }),
            ),
          ),
      ],
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: AppFonts.poppins(
        fontSize: 16.sp,
        fontWeight: FontWeight.w600,
        color: const Color(0xFF1E293B),
      ),
    );
  }

  Widget _buildExpandableSection(
    BuildContext context,
    String title,
    String content,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16.r),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          title: Text(
            title,
            style: AppFonts.poppins(
              fontSize: 14.sp,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1E293B),
            ),
          ),
          childrenPadding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 16.h),
          tilePadding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 4.h),
          children: [
            Text(
              content,
              style: AppFonts.poppins(
                fontSize: 13.sp,
                color: const Color(0xFF64748B),
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<String> _getProductImages(Product product) {
    final images = <String>[];
    if (product.imageUrls.isNotEmpty) {
      for (final url in product.imageUrls) {
        if (url.trim().isNotEmpty) {
          images.add(url.trim());
        }
      }
    }
    if (images.isEmpty && product.imageUrl.trim().isNotEmpty) {
      images.add(product.imageUrl.trim());
    }
    if (images.isEmpty) return [''];
    return images;
  }
}
