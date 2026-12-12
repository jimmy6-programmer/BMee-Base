import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../shared/providers/providers.dart';
import '../../../shared/models/models.dart' as m;
import '../../../shared/widgets/promotion_carousel.dart';
import '../../../shared/widgets/artistic_product_card.dart';
import '../../../shared/widgets/search_bar_with_filter.dart';
import '../../../shared/widgets/cupertino_service_filter_sheet.dart';

class ServicesScreen extends ConsumerStatefulWidget {
  const ServicesScreen({super.key});

  @override
  ConsumerState<ServicesScreen> createState() => _ServicesScreenState();
}

class _ServicesScreenState extends ConsumerState<ServicesScreen> {
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final categoryId = GoRouterState.of(context).uri.queryParameters['categoryId'];
      if (categoryId != null && categoryId.isNotEmpty) {
        ref.read(serviceFilterProvider.notifier).updateFilters(categoryId: categoryId);
      }
      setState(() => _initialized = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    // Wait for post-frame initialization to avoid "modify provider during build" error
    if (!_initialized) {
      return const SizedBox.shrink();
    }

    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
      ),
    );

    final categoriesAsync = ref.watch(categoriesProvider);
    final providersAsync = ref.watch(providersProvider);
    final providerServicesAsync = ref.watch(providerServicesProvider);
    final filteredServicesAsync = ref.watch(filteredServicesProvider);
    ref.watch(activePromotionsProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF8F7FB),
      extendBodyBehindAppBar: true,
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildFullHeader(context, ref),
            SizedBox(height: 16.h),
            _buildSearchBarWithFilter(),
            SizedBox(height: 24.h),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 20.w),
              child: categoriesAsync.when(
                data: (categories) => _buildCategoryChips(categories, ref.watch(serviceFilterProvider).categoryId, ref),
                loading: () => const SizedBox.shrink(),
                error: (error, stack) => const SizedBox.shrink(),
              ),
            ),
            SizedBox(height: 16.h),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 20.w),
              child: _buildSortDropdown(ref.watch(serviceFilterProvider).sortBy, ref),
            ),
            SizedBox(height: 24.h),
            const PromotionCarousel(height: 220),
            SizedBox(height: 32.h),
            filteredServicesAsync.when(
              loading: () => const Center(child: Padding(
                padding: EdgeInsets.all(40.0),
                child: CircularProgressIndicator(),
              )),
              error: (error, stack) => Center(child: Text('Error: $error')),
              data: (filteredServices) {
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

                // Match services to in-country providers THROUGH the junction
                // table (service_provider_services), not via Provider.services.
                final inCountryIds = providers.map((p) => p.id).toSet();
                final matched = <String, int>{};
                for (final ps in providerServices) {
                  if (inCountryIds.contains(ps.providerId) && ps.isAvailable) {
                    matched[ps.serviceId] = (matched[ps.serviceId] ?? 0) + 1;
                  }
                }

                // Only show services that have at least one provider in the
                // selected country (single source of truth: providersProvider).
                final availableServices = filteredServices
                    .where((s) => (matched[s.id] ?? 0) > 0)
                    .toList();

                return Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 20.w),
                      child: Text(
                        "${availableServices.length} services found",
                        style: AppFonts.poppins(
                          fontSize: 15.sp,
                          color: Colors.grey[700],
                        ),
                      ),
                    ),
                    SizedBox(height: 20.h),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 20.w),
                      child: GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: availableServices.length,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          childAspectRatio:
                              MediaQuery.of(context).size.height > 800
                                  ? 0.48
                                  : 0.55,
                          crossAxisSpacing: 14.w,
                          mainAxisSpacing: 18.h,
                        ),
                        itemBuilder: (context, index) {
                          final service = availableServices[index];
                          return ArtisticProductCard(
                            service: service,
                            providers: providers,
                            providerServices: providerServices,
                            onTap: () => context.push(
                                '/service-detail?serviceId=${service.id}'),
                            onBookNow: () => context.push(
                              '/provider-selection?serviceId=${service.id}',
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
            SizedBox(height: 140.h),
          ],
        ),
      ),
    );
  }

  // ==================== FULL HEADER ====================
  Widget _buildFullHeader(BuildContext context, WidgetRef ref) {
    return Container(
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 20.h,
        left: 20.w,
        right: 20.w,
        bottom: 20.h,
      ),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "Services",
                style: AppFonts.poppins(
                  fontSize: 28.sp,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.notifications_none_rounded, color: Colors.white),
                onPressed: () {},
              ),
            ],
          ),
          SizedBox(height: 20.h),
          Text(
            "Find the perfect service for you",
            style: AppFonts.poppins(
              fontSize: 16.sp,
              color: Colors.white.withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }

  // ==================== SEARCH BAR WITH FILTER ICON INSIDE ====================
  Widget _buildSearchBarWithFilter() {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: SearchBarWithFilter(
        activeFilterCount: ref.watch(serviceFilterProvider).activeFilterCount,
        onSubmitted: (value) {
          ref.read(serviceFilterProvider.notifier).updateSearchQuery(value);
          debugPrint('🔍 Services search submitted: "$value"');
        },
        onClear: () {
          ref.read(serviceFilterProvider.notifier).clearSearch();
          debugPrint('🔍 Services search cleared');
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

// ==================== CATEGORY CHIPS ====================
   Widget _buildCategoryChips(List<m.ServiceCategory> categories,
       String? selectedCategory, WidgetRef ref) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          CupertinoButton(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
            color: (selectedCategory ?? 'all') == 'all'
                ? const Color(0xFF3B82F6)
                : Colors.white,
            borderRadius: BorderRadius.circular(20.r),
            onPressed: () => ref.read(serviceFilterProvider.notifier).updateFilters(categoryId: 'all'),
            child: DefaultTextStyle(
              style: AppFonts.poppins(
                fontSize: 14.sp,
                color: (selectedCategory ?? 'all') == 'all'
                    ? Colors.white
                    : Colors.black87,
                fontWeight: (selectedCategory ?? 'all') == 'all'
                    ? FontWeight.w600
                    : FontWeight.w500,
                decoration: TextDecoration.none,
              ),
              child: const Text("All"),
            ),
          ),
          SizedBox(width: 10.w),
          ...categories.map((category) {
            final isSelected = (selectedCategory ?? 'all') == category.id;
            return Padding(
              padding: EdgeInsets.only(right: 10.w),
              child: CupertinoButton(
                padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
                color: isSelected ? const Color(0xFF3B82F6) : Colors.white,
                borderRadius: BorderRadius.circular(20.r),
                onPressed: () => ref
                    .read(serviceFilterProvider.notifier)
                    .updateFilters(categoryId: isSelected ? 'all' : category.id),
                child: DefaultTextStyle(
                  style: AppFonts.poppins(
                    fontSize: 14.sp,
                    color: isSelected ? Colors.white : Colors.black87,
                    fontWeight:
                        isSelected ? FontWeight.w600 : FontWeight.w500,
                    decoration: TextDecoration.none,
                  ),
                  child: Text(category.name),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

// ==================== SORT DROPDOWN ====================
   Widget _buildSortDropdown(String? selectedSort, WidgetRef ref) {
    return CupertinoButton(
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
      color: Colors.white,
      borderRadius: BorderRadius.circular(30.r),
      onPressed: () => _showSortActionSheet(context, ref),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          DefaultTextStyle(
            style: AppFonts.poppins(
              fontSize: 14.sp,
              color: const Color(0xFF3B82F6),
              fontWeight: FontWeight.w500,
              decoration: TextDecoration.none,
            ),
            child: Text(_getSortDisplayText(selectedSort ?? 'default')),
          ),
          SizedBox(width: 8.w),
          const Icon(
            CupertinoIcons.chevron_down,
            color: Color(0xFF3B82F6),
            size: 16,
          ),
        ],
      ),
    );
  }

  void _showSortActionSheet(BuildContext context, WidgetRef ref) {
    final selectedSort = ref.watch(serviceFilterProvider).sortBy;
    showCupertinoModalPopup(
      context: context,
      builder: (BuildContext context) => CupertinoActionSheet(
        title: DefaultTextStyle(
          style: AppFonts.poppins(
            fontSize: 18.sp,
            fontWeight: FontWeight.w600,
            decoration: TextDecoration.none,
          ),
          child: const Text('Sort Services'),
        ),
        actions: <CupertinoActionSheetAction>[
          CupertinoActionSheetAction(
            onPressed: () {
              ref.read(serviceFilterProvider.notifier).updateFilters(sortBy: 'rating');
              Navigator.pop(context);
            },
            child: DefaultTextStyle(
              style: AppFonts.poppins(
                color: selectedSort == 'rating'
                    ? const Color(0xFF3B82F6)
                    : Colors.black,
                fontWeight: selectedSort == 'rating'
                    ? FontWeight.w600
                    : FontWeight.w400,
                decoration: TextDecoration.none,
              ),
              child: const Text('Highest Rated'),
            ),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: DefaultTextStyle(
            style: AppFonts.poppins(
              color: Colors.red,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.none,
            ),
            child: const Text('Cancel'),
          ),
        ),
      ),
    );
  }

  String _getSortDisplayText(String sortBy) {
    switch (sortBy) {
      case 'rating':
        return 'Highest Rated';
      default:
        return 'Sort';
    }
  }

  @override
  void dispose() {
    super.dispose();
  }
}