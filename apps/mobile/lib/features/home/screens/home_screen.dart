import 'package:beloli/core/theme/app_fonts.dart';
import 'package:country_flags/country_flags.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../../shared/providers/providers.dart';
import '../../../core/constants/countries.dart';
import '../../../shared/models/models.dart' as m;
import '../../../shared/widgets/search_bar_with_filter.dart';
import '../../../shared/widgets/cupertino_service_filter_sheet.dart';
import '../../../shared/widgets/promotion_carousel.dart';
import '../../../features/products/widgets/product_card.dart';
import '../widgets/home_service_card.dart';
import '../widgets/home_review_card.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
      ),
    );

    ref.watch(catalogRealtimeProvider);
    final categoriesAsync = ref.watch(categoriesProvider);
    final filteredServicesAsync = ref.watch(filteredServicesProvider);
    final providersAsync = ref.watch(providersProvider);
    final providerServicesAsync = ref.watch(providerServicesProvider);
    final reviewsAsync = ref.watch(homeScreenReviewsProvider);
    final countryCode = ref.watch(countryProvider);
    final countryName = countryByCode(countryCode)?.name ?? countryCode;
    final unreadAsync = ref.watch(unreadNotificationsCountProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      extendBodyBehindAppBar: true,
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildFullHeader(
              context,
              ref,
              countryName,
              countryCode,
              unreadAsync,
            ),
            SizedBox(height: 16.h),

            _buildSearchBarWithFilter(context, ref),
            SizedBox(height: 28.h),

            const PromotionCarousel(height: 220, showHeader: true),
            SizedBox(height: 40.h),

            categoriesAsync.when(
              data: (categories) => _buildCategoriesGrid(categories, context),
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: CircularProgressIndicator(),
                ),
              ),
              error: (error, stack) => Center(
                child: TextButton(
                  onPressed: () => ref.invalidate(categoriesProvider),
                  child: const Text('Categories could not be loaded. Retry'),
                ),
              ),
            ),
            SizedBox(height: 40.h),

            _buildFeaturedProducts(context, ref),

            SizedBox(height: 40.h),

            filteredServicesAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(40.0),
                  child: CircularProgressIndicator(),
                ),
              ),
              error: (error, stack) => Center(
                child: TextButton(
                  onPressed: () => ref.invalidate(filteredServicesProvider),
                  child: const Text('Services could not be loaded. Retry'),
                ),
              ),
              data: (filteredServices) => _buildSpecialForYou(
                filteredServices,
                context,
                ref,
                providersAsync,
                providerServicesAsync,
              ),
            ),
            SizedBox(height: 40.h),

            reviewsAsync.when(
              data: (reviews) {
                debugPrint(
                  'HOME_REVIEWS_WIDGET: rebuilding UI, total reviews=${reviews.length}',
                );
                return _buildReviewsSection(reviews, context);
              },
              loading: () {
                debugPrint('HOME_REVIEWS_WIDGET: loading callback');
                return const SizedBox.shrink();
              },
              error: (error, stack) {
                debugPrint('HOME_REVIEWS_WIDGET: error callback - $error');
                return Center(
                  child: TextButton(
                    onPressed: () => ref.invalidate(homeScreenReviewsProvider),
                    child: const Text('Reviews could not be loaded. Retry'),
                  ),
                );
              },
            ),
            SizedBox(height: 40.h),

            _buildSupportHelpline(context),
            SizedBox(height: 140.h),
          ],
        ),
      ),
    );
  }

  // ==================== FULL HEADER ====================
  Widget _buildFullHeader(
    BuildContext context,
    WidgetRef ref,
    String countryName,
    String countryCode,
    AsyncValue<int> unreadAsync,
  ) {
    final profileAsync = ref.watch(currentUserProfileProvider);
    final userName = profileAsync.value?['full_name'] as String? ?? 'User';

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF3B82F6), Color(0xFF60A5FA)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(40),
          bottomRight: Radius.circular(40),
        ),
      ),
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 20.h,
        left: 20.w,
        right: 20.w,
        bottom: 28.h,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Welcome back,",
                      style: AppFonts.poppins(
                        fontSize: 14.sp,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      userName,
                      style: AppFonts.poppins(
                        fontSize: 18.sp,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: () => _showCountrySelector(context, ref),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 12.w,
                    vertical: 6.h,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(30.r),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CountryFlag.fromCountryCode(
                        countryCode,
                        theme: const ImageTheme(width: 26, height: 18),
                      ),
                      SizedBox(width: 6.w),
                      Text(
                        countryName,
                        style: AppFonts.poppins(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF3B82F6),
                        ),
                      ),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: Color(0xFF3B82F6),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 16.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  "Discover top-rated services",
                  style: AppFonts.poppins(
                    fontSize: 13.sp,
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              GestureDetector(
                onTap: () => context.push('/notifications'),
                child: Stack(
                  children: [
                    Container(
                      padding: EdgeInsets.all(8.r),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.notifications_outlined,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    if (unreadAsync.hasValue && unreadAsync.value! > 0)
                      Positioned(
                        top: 0,
                        right: 0,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: Colors.redAccent,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.5),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==================== SEARCH BAR WITH FILTER ====================
  Widget _buildSearchBarWithFilter(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(serviceFilterProvider);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: SearchBarWithFilter(
        activeFilterCount: filter.activeFilterCount,
        onSubmitted: (value) {
          ref.read(serviceFilterProvider.notifier).updateSearchQuery(value);
          debugPrint('🔍 Home search submitted: "$value"');
        },
        onClear: () {
          ref.read(serviceFilterProvider.notifier).clearSearch();
          debugPrint('🔍 Home search cleared');
        },
        onFilterTap: () {
          showCupertinoModalPopup(
            context: context,
            builder: (context) => const CupertinoServiceFilterSheet(),
          );
        },
      ),
    );
  }

  // ==================== CATEGORIES GRID ====================
  Widget _buildCategoriesGrid(
    List<m.ServiceCategory> categories,
    BuildContext context,
  ) {
    final screenWidth = MediaQuery.of(context).size.width;
    final crossAxisCount = screenWidth > 600 ? 3 : 2;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Browse Categories",
            style: AppFonts.poppins(
              fontSize: 18.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 16.h),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: categories.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              childAspectRatio: 0.85,
              crossAxisSpacing: 16.w,
              mainAxisSpacing: 16.h,
            ),
            itemBuilder: (context, index) {
              final cat = categories[index];
              return GestureDetector(
                onTap: () => context.go('/services?categoryId=${cat.id}'),
                child: Container(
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
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(24.r),
                          ),
                          child: cat.imageUrl != null
                              ? CachedNetworkImage(
                                  imageUrl: cat.imageUrl!,
                                  fit: BoxFit.cover,
                                  width: double.infinity,
                                  placeholder: (context, url) => Container(
                                    color: Colors.grey[200],
                                    child: const Icon(
                                      Icons.category,
                                      color: Color(0xFF3B82F6),
                                      size: 40,
                                    ),
                                  ),
                                  errorWidget: (context, url, error) =>
                                      Container(
                                        color: Colors.grey[200],
                                        child: const Icon(
                                          Icons.category,
                                          color: Color(0xFF3B82F6),
                                          size: 40,
                                        ),
                                      ),
                                )
                              : Container(
                                  color: const Color(
                                    0xFF3B82F6,
                                  ).withValues(alpha: 0.1),
                                  child: const Icon(
                                    Icons.category,
                                    color: Color(0xFF3B82F6),
                                    size: 40,
                                  ),
                                ),
                        ),
                      ),
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 12.w,
                          vertical: 12.h,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.vertical(
                            bottom: Radius.circular(24.r),
                          ),
                        ),
                        child: Text(
                          cat.name,
                          style: AppFonts.poppins(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E293B),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ).animate().fadeIn(delay: (index * 50).ms).scale(),
              );
            },
          ),
        ],
      ),
    );
  }

  // ==================== FEATURED PRODUCTS ====================
  Widget _buildFeaturedProducts(BuildContext context, WidgetRef ref) {
    final productsAsync = ref.watch(featuredProductsProvider);

    return productsAsync.when(
      data: (products) {
        if (products.isEmpty) return const SizedBox.shrink();

        return Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    "Featured Products",
                    style: AppFonts.poppins(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  TextButton(
                    onPressed: () => context.go('/products'),
                    child: Text(
                      "See All",
                      style: AppFonts.poppins(color: const Color(0xFF3B82F6)),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 16.h),
              SizedBox(
                height: 340.h,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: products.take(5).length,
                  itemBuilder: (context, index) {
                    final product = products[index];
                    return Container(
                      width: 180.w,
                      margin: EdgeInsets.only(right: 14.w),
                      child: ProductCard(
                        product: product,
                        onTap: () => context.push(
                          '/product-detail?productId=${product.id}',
                        ),
                        onAddToCart: () {
                          ref.read(cartProvider.notifier).addItem(product);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('${product.name} added to cart'),
                              backgroundColor: const Color(0xFF3B82F6),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                      ),
                    ).animate().fadeIn(delay: (index * 80).ms).scale();
                  },
                ),
              ),
            ],
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (error, stack) => Padding(
        padding: EdgeInsets.symmetric(horizontal: 20.w),
        child: TextButton(
          onPressed: () => ref.invalidate(featuredProductsProvider),
          child: const Text('Featured products could not be loaded. Retry'),
        ),
      ),
    );
  }

  // ==================== SPECIAL FOR YOU ====================
  Widget _buildSpecialForYou(
    List<m.Service> services,
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<m.Provider>> providersAsync,
    AsyncValue<List<m.ProviderService>> providerServicesAsync,
  ) {
    if (providersAsync.hasError || providerServicesAsync.hasError) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: 20.w),
        child: TextButton(
          onPressed: () {
            ref.invalidate(providersProvider);
            ref.invalidate(providerServicesProvider);
          },
          child: const Text('Service availability could not be loaded. Retry'),
        ),
      );
    }
    final providers = providersAsync.when(
      data: (data) => data,
      loading: () => <m.Provider>[],
      error: (error, stack) => <m.Provider>[],
    );
    final providerServices = providerServicesAsync.when(
      data: (data) => data,
      loading: () => <m.ProviderService>[],
      error: (error, stack) => <m.ProviderService>[],
    );

    // Match services to in-country providers THROUGH the junction table.
    final inCountryIds = providers.map((p) => p.id).toSet();
    final matched = <String, int>{};
    for (final ps in providerServices) {
      if (inCountryIds.contains(ps.providerId) && ps.isAvailable) {
        matched[ps.serviceId] = (matched[ps.serviceId] ?? 0) + 1;
      }
    }

    final displayServices = services
        .where((s) => (matched[s.id] ?? 0) > 0)
        .take(5)
        .toList();

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "Special For You",
                style: AppFonts.poppins(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w600,
                ),
              ),
              TextButton(
                onPressed: () => context.go('/services'),
                child: Text(
                  "See All",
                  style: AppFonts.poppins(color: const Color(0xFF3B82F6)),
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          SizedBox(
            height: 300.h,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: displayServices.length,
              itemBuilder: (context, index) {
                final service = displayServices[index];
                return Container(
                  width: 200.w,
                  margin: EdgeInsets.only(right: 12.w),
                  child: HomeServiceCard(
                    service: service,
                    providers: providers,
                    providerServices: providerServices,
                    onTap: () =>
                        context.push('/service-detail?serviceId=${service.id}'),
                    onBookNow: () => context.push(
                      '/provider-selection?serviceId=${service.id}',
                    ),
                  ),
                ).animate().fadeIn(delay: (index * 80).ms).scale();
              },
            ),
          ),
        ],
      ),
    );
  }

  // ==================== REVIEWS SECTION ====================
  Widget _buildReviewsSection(
    List<Map<String, dynamic>> reviews,
    BuildContext context,
  ) {
    if (reviews.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "What Our Clients Say",
            style: AppFonts.poppins(
              fontSize: 18.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 12.h),
          SizedBox(
            height: 240.h,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: reviews.length,
              itemBuilder: (context, index) {
                final review = reviews[index];
                return HomeReviewCard(review: review);
              },
            ),
          ),
        ],
      ),
    );
  }

  // ==================== SUPPORT HELPLINE ====================
  Widget _buildSupportHelpline(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: Container(
        padding: EdgeInsets.all(24.w),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF3B82F6), Color(0xFF60A5FA)],
          ),
          borderRadius: BorderRadius.circular(28.r),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.support_agent_rounded,
              color: Colors.white,
              size: 48,
            ),
            SizedBox(width: 20.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Need Help?",
                    style: AppFonts.poppins(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(height: 4.h),
                  Text(
                    "Our beauty experts are available 24/7",
                    style: AppFonts.poppins(
                      color: Colors.white70,
                      fontSize: 14.sp,
                    ),
                  ),
                ],
              ),
            ),
            ElevatedButton(
              onPressed: () => context.go('/support'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF3B82F6),
              ),
              child: const Text("Contact Us"),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== COUNTRY SELECTOR ====================
  void _showCountrySelector(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(32.r)),
      ),
      backgroundColor: Colors.white,
      builder: (context) => Consumer(
        builder: (context, modalRef, _) {
          final configuration = modalRef.watch(
            pawaPayDepositConfigurationProvider,
          );
          final enabledCodes =
              configuration.asData?.value
                  .map((country) => country.code)
                  .toSet() ??
              <String>{};
          final showConfigWarning = configuration.hasError;
          final allowAllIfUnknown = enabledCodes.isEmpty || showConfigWarning;
          return Padding(
            padding: EdgeInsets.only(
              left: 24.w,
              right: 24.w,
              top: 24.w,
              bottom: MediaQuery.of(context).viewInsets.bottom + 24.w,
            ),
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Choose Location",
                    style: AppFonts.poppins(
                      fontSize: 22.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    configuration.hasError
                        ? 'Country selection is available. Some payment options may be limited.'
                        : allowAllIfUnknown
                        ? 'Select your country to continue browsing.'
                        : 'Only countries enabled for mobile-money deposits are selectable.',
                    style: AppFonts.poppins(
                      fontSize: 12.sp,
                      color: Colors.grey[600],
                    ),
                  ),
                  SizedBox(height: 16.h),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: supportedCountries.length,
                      separatorBuilder: (_, __) => SizedBox(height: 12.h),
                      itemBuilder: (context, i) {
                        final c = supportedCountries[i];
                        return _buildCountryOption(
                          context,
                          modalRef,
                          c.name,
                          c.code,
                          allowAllIfUnknown || enabledCodes.contains(c.code),
                        );
                      },
                    ),
                  ),
                  SizedBox(height: 8.h),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCountryOption(
    BuildContext context,
    WidgetRef ref,
    String name,
    String code,
    bool enabled,
  ) {
    final current = ref.watch(countryProvider);
    final isSelected = current == code;
    return GestureDetector(
      onTap: enabled
          ? () {
              ref.read(countryProvider.notifier).setCountry(code);
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text("Showing services in $name"),
                  backgroundColor: const Color(0xFF3B82F6),
                ),
              );
            }
          : null,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.45,
        child: Container(
          padding: EdgeInsets.all(16.w),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFF60A5FA).withValues(alpha: 0.1)
                : Colors.white,
            borderRadius: BorderRadius.circular(20.r),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF3B82F6)
                  : Colors.grey.shade200,
            ),
          ),
          child: Row(
            children: [
              CountryFlag.fromCountryCode(
                code,
                theme: const ImageTheme(width: 36, height: 24),
              ),
              SizedBox(width: 16.w),
              Expanded(
                child: Text(
                  name,
                  style: AppFonts.poppins(
                    fontSize: 16.sp,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: enabled ? null : Colors.grey,
                  ),
                ),
              ),
              if (!enabled)
                Text(
                  "Coming soon",
                  style: AppFonts.poppins(fontSize: 12.sp, color: Colors.grey),
                ),
              if (enabled && isSelected)
                const Icon(
                  Icons.check_circle_rounded,
                  color: Color(0xFF3B82F6),
                  size: 24,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
