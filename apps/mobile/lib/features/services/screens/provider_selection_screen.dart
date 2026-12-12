import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

// Import models with alias to avoid conflict with Riverpod's Provider
import '../../../shared/models/models.dart' as models;

import '../../../shared/providers/providers.dart';
import '../../../core/utils/auth_guard.dart';

class ProviderSelectionScreen extends ConsumerWidget {
  final String serviceId;

  const ProviderSelectionScreen({super.key, required this.serviceId});

  Widget _buildEmptyState(BuildContext context, [String? customMessage]) {
    return Container(
      padding: EdgeInsets.symmetric(vertical: 60.h),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 80.w,
            height: 80.w,
            decoration: BoxDecoration(
              color: Colors.grey[100],
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.business_center_outlined,
              color: Colors.grey[400],
              size: 40.sp,
            ),
          ),
          SizedBox(height: 20.h),
          Text(
            "No providers available",
            style: AppFonts.poppins(
              fontSize: 18.sp,
              fontWeight: FontWeight.w600,
              color: Colors.grey[700],
            ),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: 8.h),
          Text(
            customMessage ?? "This service is not currently offered by any providers in your area.",
            style: AppFonts.poppins(
              fontSize: 14.sp,
              color: Colors.grey[500],
              height: 1.5,
            ),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: 24.h),
          ElevatedButton(
            onPressed: () => context.pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF3B82F6),
              foregroundColor: Colors.white,
              padding: EdgeInsets.symmetric(horizontal: 32.w, vertical: 12.h),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(25.r),
              ),
            ),
            child: Text(
              "Browse Other Services",
              style: AppFonts.poppins(
                fontSize: 14.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProviderCard(BuildContext context, WidgetRef ref, models.Provider provider, String serviceId) {
    final providerService = provider.getProviderServiceForService(serviceId);
    final hasDiscount = providerService?.hasValidDiscount ?? false;
    final originalPrice = providerService?.price ?? 0.0;
    final finalPrice = hasDiscount ? providerService!.finalPrice : (providerService?.price ?? 0.0);
    final currency = providerService?.currency ?? 'RWF';

    // Build discount badge text from service_provider_services only
    String discountBadge = '';
    if (hasDiscount && providerService != null) {
      if (providerService.discountType == 'percentage') {
        discountBadge = '${providerService.discountValue?.toInt()}% OFF';
      } else if (providerService.discountType == 'fixed_amount') {
        discountBadge = '$currency ${providerService.discountValue?.toInt()} OFF';
      }
    }
    // Check for additional provider-level promo code discount
    if (providerService?.promoCode != null && providerService?.promoCode!.isNotEmpty == true) {
      if (discountBadge.isNotEmpty) {
        discountBadge += ' (Code: ${providerService!.promoCode})';
      } else {
        discountBadge = 'Promo: ${providerService!.promoCode}';
      }
    }

    return GestureDetector(
      onTap: () {
        // Booking is an account action — require auth, then return here.
        final target =
            '/booking/materials?serviceId=$serviceId&providerId=${provider.id}';
        if (!requireAuth(context, target)) return;

        // Get the service data
        final servicesAsync = ref.watch(servicesProvider);
        final services = servicesAsync.when(
          data: (data) => data,
          loading: () => <models.Service>[],
          error: (error, stack) => <models.Service>[],
        );

        final selectedService = services.firstWhere(
          (s) => s.id == serviceId,
          orElse: () => throw Exception('Service not found'),
        );

        // Initialize booking state
        ref.read(currentBookingProvider.notifier).startBooking(selectedService, provider);

        debugPrint('BOOKING STATE INITIALIZED: service=${selectedService.name}, provider=${provider.name}');

        context.push(target);
      },
      child: Container(
        margin: EdgeInsets.only(bottom: 16.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24.r),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.07), blurRadius: 15, offset: const Offset(0, 6))],
          border: hasDiscount ? Border.all(color: const Color(0xFFFF6B6B).withValues(alpha: 0.3), width: 2) : null,
        ),
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.all(16.w),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 34.r,
                    backgroundImage: CachedNetworkImageProvider(provider.imageUrl),
                  ),
                  SizedBox(width: 16.w),

                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          provider.name,
                          style: AppFonts.poppins(fontSize: 17.sp, fontWeight: FontWeight.w600),
                        ),
                        SizedBox(height: 4.h),
                        Row(
                          children: [
                            Icon(Icons.star_rounded, color: Colors.amber, size: 18.sp),
                            SizedBox(width: 4.w),
                            Text(
                              "${provider.rating} (${provider.reviewCount})",
                              style: AppFonts.poppins(fontSize: 14.sp, color: Colors.grey[700]),
                            ),
                          ],
                        ),
                        SizedBox(height: 6.h),
                        Text(
                          "${provider.experience} • ${provider.distance.toStringAsFixed(1)} km away",
                          style: AppFonts.poppins(fontSize: 13.5.sp, color: Colors.grey[600]),
                        ),
                        if (hasDiscount && providerService!.promoCode != null) ...[
                          SizedBox(height: 4.h),
                          Container(
                            padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 2.h),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFF6B6B).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(12.r),
                            ),
                            child: Text(
                              "Promo: ${providerService.promoCode} (${providerService.currency} ${providerService.discountValue} OFF)",
                              style: AppFonts.poppins(
                                fontSize: 12.sp,
                                color: const Color(0xFFFF6B6B),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (hasDiscount) ...[
                        Text(
                          "${providerService!.currency} ${originalPrice.toStringAsFixed(0)}",
                          style: AppFonts.poppins(
                            fontSize: 14.sp,
                            color: Colors.grey[500],
                            decoration: TextDecoration.lineThrough,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          softWrap: false,
                        ),
                        SizedBox(height: 2.h),
                        Text(
                          "${providerService.currency} ${finalPrice.toStringAsFixed(0)}",
                          style: AppFonts.poppins(
                            fontSize: 18.sp,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFFFF6B6B),
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ] else ...[
                        Text(
                          "${providerService!.currency} ${finalPrice.toStringAsFixed(0)}",
                          style: AppFonts.poppins(
                            fontSize: 18.sp,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF3B82F6),
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ],
                      SizedBox(height: 8.h),
                      const Icon(Icons.arrow_forward_ios_rounded, color: Color(0xFF3B82F6), size: 20),
                    ],
                  ),
                ],
              ),
            ),
            // Discount badge
            if (hasDiscount)
              Positioned(
                top: 12.h,
                right: 12.w,
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFF6B6B), Color(0xFFFF8E53)],
                    ),
                    borderRadius: BorderRadius.circular(20.r),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.2),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Text(
                    providerService.discountType == 'percentage'
                        ? "${providerService.discountValue}% OFF"
                        : "${providerService.currency} ${providerService.discountValue} OFF",
                    style: AppFonts.poppins(
                      color: Colors.white,
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servicesAsync = ref.watch(servicesProvider);
    final providersAsync = ref.watch(providersProvider);

    return servicesAsync.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (error, stack) => Scaffold(
        body: Center(child: Text('Error loading services: $error')),
      ),
      data: (allServices) {
        final service = allServices.firstWhere(
          (s) => s.id == serviceId,
          orElse: () => throw Exception('Service not found'),
        );



        return providersAsync.when(
          loading: () => const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
          error: (error, stack) => Scaffold(
            body: Center(child: Text('Error loading providers: $error')),
          ),
          data: (allProviders) {
            // Check if providers are loaded
            if (allProviders.isEmpty) {
              return _buildEmptyState(context, 'No providers found in database. Check seed data and connection.');
            }

            // Filter providers that offer this service.
            // Match via the junction-derived servicesPrices (built from
            // service_provider_services inside providersProvider) so we never
            // depend on the Provider.services array.
            final availableProviders = allProviders.where((provider) {
              final hasProviderService = provider.servicesPrices.any((ps) => ps.serviceId == serviceId);
              return hasProviderService;
            }).toList();

            debugPrint('✅ Final filtered providers: ${availableProviders.length}');

            return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      body: CustomScrollView(
        slivers: [
          // Premium AppBar
          SliverAppBar(
            expandedHeight: 90.h,
            pinned: true,
            backgroundColor: Colors.transparent,
            elevation: 0,
            flexibleSpace: FlexibleSpaceBar(
              background: Container(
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
              ),
            ),
            title: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  "Choose Your Expert",
                  style: AppFonts.poppins(
                    fontSize: 20.sp,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                // You can add country selector here later if needed
              ],
            ),
leading: IconButton(
               icon: const Icon(Icons.arrow_back_ios_rounded, color: Colors.white),
               onPressed: () {
                 if (context.canPop()) {
                   context.pop();
                 } else {
                   context.go('/home');
                 }
               },
             ),
          ),

          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(20.w),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Service Summary
                  Container(
                    padding: EdgeInsets.all(16.w),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24.r),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha:0.06), blurRadius: 12)],
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(16.r),
                          child: CachedNetworkImage(
                            imageUrl: service.imageUrl,
                            width: 70.w,
                            height: 70.w,
                            fit: BoxFit.cover,
                          ),
                        ),
                        SizedBox(width: 16.w),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(service.name, style: AppFonts.poppins(fontSize: 18.sp, fontWeight: FontWeight.w600)),
                              Text(
                                "${service.duration.inHours}h ${service.duration.inMinutes % 60}m",
                                style: AppFonts.poppins(fontSize: 14.sp, color: Colors.grey[600]),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 28.h),

                  Text(
                    "Available Experts",
                    style: AppFonts.poppins(fontSize: 18.sp, fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 12.h),

                   // Providers List or Empty State
                   availableProviders.isEmpty
                     ? _buildEmptyState(context, '''
No providers found for this service.
Debug info:
- Service ID: $serviceId
- Total providers loaded: ${allProviders.length}
- Check database seed data and service-provider relationships.
                     ''')
                     : Column(
                         children: availableProviders.map((provider) {
                            return _buildProviderCard(context, ref, provider, serviceId);
                         }).toList(),
                       ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
          },
        );
      },
    );
  }
}
