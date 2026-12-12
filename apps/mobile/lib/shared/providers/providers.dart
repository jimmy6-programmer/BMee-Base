export 'country_provider.dart';
export 'product_categories_provider.dart';

import 'country_provider.dart';
import 'product_categories_provider.dart';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/models/models.dart' as models;
import '../../shared/models/service_filter.dart';
import '../../shared/services/best_discount.dart';
import '../../shared/services/service_location_pricing.dart';
import '../../services/payment_service.dart'
    show PaymentService, PaymentRecord, PaymentUiState;
import '../../services/admin_payment_service.dart' show AdminPaymentService;
// Re-export notification providers
export '../../services/notification_realtime_service.dart'
    show notificationRealtimeServiceProvider, notificationsProvider, unreadNotificationsCountProvider, markNotificationAsRead, markAllNotificationsAsRead;
import '../../providers/auth_provider.dart' show authProvider;
import '../../core/utils/phone_number_utils.dart' as phone_utils;
import '../../core/utils/checkout_phone_selection.dart';

// Auth providers
final authStateProvider = NotifierProvider<AuthNotifier, models.User?>(() {
  return AuthNotifier();
});

class AuthNotifier extends Notifier<models.User?> {
  @override
  models.User? build() => null;

  void login(models.User user) {
    state = user;
  }

  // Fully sign the user out: terminate the persisted Supabase session
  // (local storage) AND drop all cached auth-dependent data.
  // Without the Supabase signOut the session is restored on next
  // launch and the previous user reappears.
  Future<void> logout() async {
    try {
      await Supabase.instance.client.auth.signOut();
    } catch (_) {
      // Ignore local/network errors — we still clear local state below.
    }

    ref.invalidate(currentUserProfileProvider);
    ref.invalidate(userBookingsProvider);
    ref.invalidate(wishlistProvider);
    ref.invalidate(wishlistNotifierProvider);
    ref.invalidate(currentBookingProvider);

    state = null;
  }

  void updateUser(models.User user) {
    state = user;
  }
}

// User provider - now uses current authenticated user profile
final userProvider = Provider<models.User>((ref) {
  final userProfileAsync = ref.watch(currentUserProfileProvider);

  return userProfileAsync.when(
    data: (userProfile) {
      if (userProfile != null) {
        final rawPhone = (userProfile['phone'] ?? '').toString();
        final country = ref.read(countryProvider);
        final normalizedPhone =
            phone_utils.PhoneNumberUtils.formatToE164(
              rawPhone,
              countryCode: country,
            ) ??
            rawPhone;
        return models.User(
          id: userProfile['id'] ?? '',
          name: userProfile['full_name'] ?? 'User',
          email: userProfile['email'] ?? '',
          phone: normalizedPhone,
          avatarUrl: userProfile['avatar_url'],
        );
      }
      return models.User(
        id: '',
        name: 'Guest User',
        email: '',
        phone: '',
        avatarUrl: null,
      ); // Fallback for when not authenticated
    },
    loading: () => models.User(
      id: '',
      name: 'Loading...',
      email: '',
      phone: '',
      avatarUrl: null,
    ),
    error: (error, stack) => models.User(
      id: '',
      name: 'Error loading user',
      email: '',
      phone: '',
      avatarUrl: null,
    ),
  );
});

// Categories provider - fetches active categories from Supabase
final categoriesProvider = FutureProvider<List<models.ServiceCategory>>((
  ref,
) async {
  try {
    final response = await Supabase.instance.client
        .from('categories')
        .select(
          'id, name, image_url, description, is_active, created_at, updated_at',
        )
        .eq('is_active', true)
        .order('name');

    return response.map<models.ServiceCategory>((cat) {
      try {
        return models.ServiceCategory(
          id: cat['id'] as String,
          name: cat['name'] as String,
          imageUrl: cat['image_url'] as String?,
          description: cat['description'] as String?,
          isActive: cat['is_active'] as bool? ?? true,
          createdAt: cat['created_at'] != null
              ? DateTime.parse(cat['created_at'] as String)
              : null,
          updatedAt: cat['updated_at'] != null
              ? DateTime.parse(cat['updated_at'] as String)
              : null,
        );
      } catch (e) {
        debugPrint('Error parsing category: $e');
        return models.ServiceCategory(id: '', name: 'Unknown');
      }
    }).toList();
  } catch (e) {
    debugPrint('Error fetching categories from Supabase: $e');
    return [];
  }
});

// Services provider - fetches generic services from database with category join
final servicesProvider = FutureProvider<List<models.Service>>((ref) async {
  debugPrint('=== servicesProvider: query starting ===');
  try {
    debugPrint('=== servicesProvider: fetching services table ===');
    final response = await Supabase.instance.client
        .from('services')
        .select('*, categories(id, name, description)')
        .eq('is_active', true)
        .eq('approval_status', 'approved')
        .order('created_at', ascending: false);
    debugPrint(
      '=== servicesProvider: services query success, rows=${response.length} ===',
    );

    // Also fetch active promotions to check for global promotions
    debugPrint('=== servicesProvider: fetching promotions table ===');
    final promotionsResponse = await Supabase.instance.client
        .from('promotions')
        .select('*')
        .eq('is_active', true)
        .not('promo_code', 'is', null)
        .lte('start_date', DateTime.now().toUtc().toIso8601String())
        .gte('end_date', DateTime.now().toUtc().toIso8601String());
    debugPrint(
      '=== servicesProvider: promotions query success, rows=${promotionsResponse.length} ===',
    );

    final activePromoServiceIds = <String>{};
    for (final promo in promotionsResponse) {
      debugPrint(
        '🔍 servicesProvider promo: id=${promo['id']} applicable_to=${promo['applicable_to']}',
      );
      if (promo['applicable_to'] == 'all') {
        // Global promotion applies to all services - no need to add specific IDs
      } else if (promo['applicable_to'] == 'services' &&
          promo['applicable_ids'] != null) {
        final ids = List<dynamic>.from(promo['applicable_ids'] as List);
        activePromoServiceIds.addAll(ids.cast<String>());
      }
    }
    debugPrint(
      '🔍 servicesProvider: globalPromos=${promotionsResponse.any((p) => p['applicable_to'] == 'all')} serviceIds=$activePromoServiceIds',
    );
    final hasAnyGlobalPromo = promotionsResponse.any(
      (p) => p['applicable_to'] == 'all',
    );

    // Fetch reviews for all services to calculate ratings
    final serviceIds = response.map((s) => s['id'] as String).toList();
    debugPrint(
      '=== servicesProvider: fetching reviews for ${serviceIds.length} services ===',
    );
    final reviewsResponse = serviceIds.isNotEmpty
        ? await Supabase.instance.client
              .from('reviews')
              .select('service_id,rating')
              .inFilter('service_id', serviceIds)
        : <Map<String, dynamic>>[];
    debugPrint(
      '=== servicesProvider: reviews query success, rows=${reviewsResponse.length} ===',
    );

    // Group reviews by service_id
    final Map<String, List<double>> serviceRatings = {};
    for (final review in reviewsResponse) {
      final sid = review['service_id'] as String;
      final rating = (review['rating'] as num).toDouble();
      serviceRatings.putIfAbsent(sid, () => []).add(rating);
    }

    final result = response.map<models.Service>((service) {
      try {
        final serviceId = service['id'] as String;
        final hasGlobalPromo =
            hasAnyGlobalPromo || activePromoServiceIds.contains(serviceId);

        final ratings = serviceRatings[serviceId] ?? <double>[];
        final averageRating = ratings.isNotEmpty
            ? double.parse(
                (ratings.reduce((a, b) => a + b) / ratings.length)
                    .toStringAsFixed(1),
              )
            : 0.0;

        final categoryData = service['categories'] as Map<String, dynamic>?;
        final categoryName = categoryData?['name'] as String? ?? 'Unknown';

        return models.Service(
          id: serviceId,
          categoryId: categoryData?['id'] as String? ?? '',
          category: categoryName,
          name: service['title'] as String,
          description: service['description'] as String? ?? '',
          imageUrl:
              service['image_url'] as String? ??
              'https://picsum.photos/id/1015/400/300',
          rating: averageRating,
          reviewCount: ratings.length,
          duration: Duration(minutes: service['duration_minutes'] as int),
          hasGlobalPromotion: hasGlobalPromo,
        );
      } catch (e) {
        debugPrint('Error parsing service ${service['id']}: $e');
        rethrow;
      }
    }).toList();
    debugPrint(
      '=== servicesProvider: query success, returning ${result.length} services ===',
    );
    return result;
  } catch (e) {
    debugPrint('=== servicesProvider: query failure ===');
    debugPrint('Exception: $e');
    debugPrint('Stack trace: ${StackTrace.current}');
    return [];
  }
});

// Provider services - fetches from junction table
final providerServicesProvider = FutureProvider<List<models.ProviderService>>((
  ref,
) async {
  debugPrint('=== providerServicesProvider: query starting ===');
  try {
    debugPrint(
      '=== providerServicesProvider: fetching service_provider_services table ===',
    );
    final response = await Supabase.instance.client
        .from('service_provider_services')
        .select('*, services(approval_status)')
        .eq('is_available', true)
        .eq('services.approval_status', 'approved');
    debugPrint(
      '=== providerServicesProvider: query success, rows=${response.length} ===',
    );
    debugPrint('=== providerServicesProvider: RAW RESPONSE ===');
    for (final ps in response) {
      debugPrint(
        '  ps id=${ps['id']} serviceId=${ps['service_id']} providerId=${ps['provider_id']} is_available=${ps['is_available']} service_approval=${ps['services']?['approval_status']}',
      );
    }

    final result = response.map<models.ProviderService>((ps) {
      try {
        return models.ProviderService(
          id: ps['id'] as String,
          providerId: ps['provider_id'] as String,
          serviceId: ps['service_id'] as String,
          price: (ps['price'] as num).toDouble(),
          currency: ps['currency'] as String? ?? 'RWF',
          isAvailable: ps['is_available'] as bool,
          discountType: ps['discount_type'] as String?,
          discountValue: ps['discount_value'] != null
              ? (ps['discount_value'] as num).toDouble()
              : null,
          promoCode: ps['promo_code'] as String?,
          startDate: ps['start_date'] != null
              ? DateTime.parse(ps['start_date'] as String)
              : null,
          endDate: ps['end_date'] != null
              ? DateTime.parse(ps['end_date'] as String)
              : null,
          isDiscountActive: ps['is_discount_active'] as bool? ?? true,
        );
      } catch (e) {
        debugPrint('Error parsing provider service ${ps['id']}: $e');
        rethrow;
      }
    }).toList();
    debugPrint(
      '=== providerServicesProvider: returning ${result.length} provider services ===',
    );
    return result;
  } catch (e) {
    debugPrint('=== providerServicesProvider: query failure ===');
    debugPrint('Exception: $e');
    debugPrint('Stack trace: ${StackTrace.current}');
    return [];
  }
});

// Combined providers and provider services - fetches from database with joins
// Filtered at the query level by the user's selected country so that only
// providers belonging to that country are returned. Watching countryProvider
// makes this provider re-run automatically whenever the country changes.
final providersProvider = FutureProvider<List<models.Provider>>((ref) async {
  final selectedCountry = ref.watch(countryProvider);
  debugPrint(
    '=== providersProvider: query starting, country=$selectedCountry ===',
  );
  try {
    // First, fetch all providers for the selected country
    debugPrint('=== providersProvider: fetching service_providers table ===');
    final providersResponse = await Supabase.instance.client
        .from('service_providers')
        .select('*')
        .eq('country', selectedCountry)
        .eq('approval_status', 'approved')
        .order('business_name');
    debugPrint(
      '=== providersProvider: service_providers query success, rows=${providersResponse.length} ===',
    );

    // Then, fetch all service_provider_services relationships with service and category joins
    debugPrint(
      '=== providersProvider: fetching service_provider_services table ===',
    );
    final servicesResponse = await Supabase.instance.client
        .from('service_provider_services')
        .select('''
          *,
          services(
            id,
            title,
            description,
            category_id,
            duration_minutes,
            is_active,
            approval_status,
            categories(id, name)
          )
        ''')
        .eq('is_available', true)
        .eq('services.approval_status', 'approved');
    debugPrint(
      '=== providersProvider: service_provider_services query success, rows=${servicesResponse.length} ===',
    );

    debugPrint('🔍 RAW SUPABASE DATA:');
    debugPrint('Providers count: ${providersResponse.length}');
    debugPrint('Service relationships count: ${servicesResponse.length}');

    return providersResponse.map<models.Provider>((provider) {
      // Find all service relationships for this provider
      final providerServicesData = servicesResponse
          .where((ps) => ps['provider_id'] == provider['id'])
          .toList();

      // Map the provider services
      final providerServices = providerServicesData.map<models.ProviderService>(
        (ps) {
          return models.ProviderService(
            id: ps['id'] as String,
            providerId: ps['provider_id'] as String,
            serviceId: ps['service_id'] as String,
            price: (ps['price'] as num).toDouble(),
            currency: ps['currency'] as String? ?? 'RWF',
            isAvailable: ps['is_available'] as bool,
            discountType: ps['discount_type'] as String?,
            discountValue: ps['discount_value'] != null
                ? (ps['discount_value'] as num).toDouble()
                : null,
            promoCode: ps['promo_code'] as String?,
            startDate: ps['start_date'] != null
                ? DateTime.parse(ps['start_date'] as String)
                : null,
            endDate: ps['end_date'] != null
                ? DateTime.parse(ps['end_date'] as String)
                : null,
            isDiscountActive: ps['is_discount_active'] as bool? ?? true,
          );
        },
      ).toList();

      // Extract service IDs from available services only
      final providerServiceIds = providerServices
          .map((ps) => ps.serviceId)
          .toSet()
          .toList();

      return models.Provider(
        id: provider['id'] as String,
        name: provider['business_name'] as String,
        imageUrl:
            provider['image_url'] as String? ??
            'https://picsum.photos/id/64/200/200',
        rating: (provider['rating'] as num?)?.toDouble() ?? 4.5,
        reviewCount: provider['total_reviews'] as int? ?? 0,
        distance: 2.5, // TODO: Calculate based on user location
        experience: '5 years', // TODO: Add to database schema
        country: provider['country'] as String?,
        services: providerServiceIds,
        servicesPrices: providerServices,
        materials: [], // TODO: Fetch materials data
        discounts: providerServices
            .where(
              (ps) =>
                  ps.discountType != null &&
                  ps.discountValue != null &&
                  ps.discountValue! > 0 &&
                  ps.isDiscountActive,
            )
            .map((ps) {
              return models.ProviderDiscount(
                id: ps.id,
                serviceId: ps.serviceId,
                providerId: ps.providerId,
                promoCode: ps.promoCode,
                discountType: ps.discountType!,
                discountValue: ps.discountValue!,
                startDate: ps.startDate,
                endDate: ps.endDate,
                isActive: ps.isDiscountActive,
              );
            })
            .toList(),
      );
    }).toList();
  } catch (e) {
    print('Error fetching providers: $e');
    return [];
  }
});

// Bookings provider
final bookingsProvider =
    StateNotifierProvider<BookingsNotifier, List<models.Booking>>((ref) {
      return BookingsNotifier();
    });

class BookingsNotifier extends StateNotifier<List<models.Booking>> {
  BookingsNotifier()
    : super([]); // Start with empty list, will be populated from Supabase

  void addBooking(models.Booking booking) {
    state = [...state, booking];
  }

  void updateBooking(String id, models.Booking updatedBooking) {
    state = state
        .map((booking) => booking.id == id ? updatedBooking : booking)
        .toList();
  }

  void cancelBooking(String id) {
    final booking = state.firstWhere((b) => b.id == id);
    final cancelledBooking = booking.copyWith(
      status: models.BookingStatus.cancelled,
    );
    updateBooking(id, cancelledBooking);
  }
}

// Current booking state for booking flow
final currentBookingProvider =
    StateNotifierProvider<CurrentBookingNotifier, BookingState?>((ref) {
      return CurrentBookingNotifier();
    });

class CurrentBookingNotifier extends StateNotifier<BookingState?> {
  CurrentBookingNotifier() : super(null);

  void startBooking(models.Service service, models.Provider provider) {
    debugPrint('STARTING BOOKING: ${service.name} with ${provider.name}');
    // Note: Add-ons will be loaded dynamically based on the selected service
    state = BookingState(
      service: service,
      provider: provider,
      materials:
          [], // No default materials since we removed materials functionality
      addons: [], // Will be populated when service add-ons are loaded
      dateTime: null,
    );
    debugPrint(
      'BOOKING STATE CREATED: ${state?.service.name} -> ${state?.provider.name}',
    );
  }

  void updateDateTime(DateTime dateTime) {
    debugPrint('UPDATING DATE TIME: $dateTime');
    if (state != null) {
      state = state!.copyWith(dateTime: dateTime);
      debugPrint('DATE TIME UPDATED: ${state?.dateTime}');
    } else {
      debugPrint('ERROR: Cannot update date time - no booking state');
    }
  }

  void toggleMaterial(String materialId) {
    if (state != null) {
      final materials = state!.materials.map((m) {
        if (m.id == materialId) {
          return m.copyWith(isSelected: !m.isSelected);
        }
        return m;
      }).toList();
      state = state!.copyWith(materials: materials);
    }
  }

  void applyPromoCode(String promoCode, models.ProviderDiscount discount) {
    debugPrint(
      'APPLYING PROMO CODE: $promoCode with discount ${discount.discountValue}',
    );
    if (state != null) {
      state = state!.copyWith(
        appliedPromoCode: promoCode,
        promoDiscount: discount,
      );
      debugPrint('PROMO CODE APPLIED: ${state?.appliedPromoCode}');
    } else {
      debugPrint('ERROR: Cannot apply promo code - no booking state');
    }
  }

  void removePromoCode() {
    debugPrint('REMOVING PROMO CODE');
    if (state != null) {
      state = state!.copyWith(appliedPromoCode: null, promoDiscount: null);
      debugPrint('PROMO CODE REMOVED');
    }
  }

  void setServiceLocation(String location) {
    debugPrint('SETTING SERVICE LOCATION: $location');
    if (state != null) {
      state = state!.copyWith(serviceLocation: location);
      debugPrint('SERVICE LOCATION SET: ${state?.serviceLocation}');
    }
  }

  void setDeliveryAddress({
    required String address,
    required String city,
    required String notes,
  }) {
    if (state == null) return;
    state = state!.copyWith(
      deliveryAddress: address,
      deliveryCity: city,
      deliveryNotes: notes,
    );
  }

  void setContactPhone(String contactPhone) {
    if (state == null) return;
    state = state!.copyWith(contactPhone: contactPhone);
  }

  void setPaymentPhone({
    required MobileMoneyPhoneMode mode,
    required String differentPaymentPhone,
  }) {
    if (state == null) return;
    state = state!.copyWith(
      paymentPhoneMode: mode,
      differentPaymentPhone: differentPaymentPhone,
    );
  }

  void completeBooking() {
    state = null;
  }
}

class BookingState {
  final models.Service service;
  final models.Provider provider;
  final List<models.BookingMaterial> materials;
  final List<models.BookingAddonSelection> addons;
  final DateTime? dateTime;
  final String? appliedPromoCode;
  final models.ProviderDiscount? promoDiscount;
  final String serviceLocation;
  final String deliveryAddress;
  final String deliveryCity;
  final String deliveryNotes;

  /// E.164 number BMee, the provider, or the delivery team may use to reach
  /// the customer about this booking. Independent of [paymentPhone].
  final String contactPhone;

  /// How the Mobile Money payment number is chosen.
  final MobileMoneyPhoneMode paymentPhoneMode;

  /// Separate Mobile Money number entered when [paymentPhoneMode] is
  /// [MobileMoneyPhoneMode.different]. Ignored while the contact phone is
  /// reused, so stale values can never be sent to payment initiation.
  final String differentPaymentPhone;

  BookingState({
    required this.service,
    required this.provider,
    this.materials = const [],
    this.addons = const [],
    this.dateTime,
    this.appliedPromoCode,
    this.promoDiscount,
    this.serviceLocation = 'outdoor',
    this.deliveryAddress = '',
    this.deliveryCity = '',
    this.deliveryNotes = '',
    this.contactPhone = '',
    this.paymentPhoneMode = MobileMoneyPhoneMode.sameAsContact,
    this.differentPaymentPhone = '',
  });

  /// Number the Mobile Money deposit must be requested on.
  String get paymentPhone => CheckoutPhoneSelection.resolvePaymentPhone(
    contactPhone: contactPhone,
    mode: paymentPhoneMode,
    differentPaymentPhone: differentPaymentPhone,
  );

  /// Final price the customer pays — applies BEST single discount only.
  ///
  /// Either the provider/service discount OR the promo code discount,
  /// whichever saves more.  NEVER both (no stacking).
  ///
  /// Stacking formula removed:
  ///   BEFORE: price - provider_discount - promo_discount  ← WRONG
  ///   AFTER:  provider_discount OR promo_code, whichever wins  ← CORRECT
  ///
  /// Pricing order for indoor/outdoor (Option A — discount first, then surcharge):
  ///   1. Base service price = providerService.price
  ///   2. Apply best discount → discounted service price
  ///   3. Add the outdoor service surcharge when outdoor is selected
  ///   4. Add add-ons
  ///   5. = final total
  double get totalPrice {
    // Find the provider service to price this booking against.
    final ps = provider.servicesPrices.firstWhere(
      (ps) => ps.serviceId == service.id,
      orElse: () => models.ProviderService(
        id: '',
        providerId: provider.id,
        serviceId: service.id,
        price: 0.0,
        currency: 'RWF',
        isAvailable: true,
      ),
    );

    // Centralised resolver — provider discount OR promo, whichever wins.
    final result = BestDiscountResolver.resolveBestDiscountFromStub(
      originalPrice: ps.price,
      providerService: ps,
      promoStub: promoDiscount,
      addonTotal: 0.0, // add-ons computed separately below
    );

    // Base = discounted service price
    double total = result.finalPrice;

    total += calculateServiceLocationSurcharge(
      serviceLocation: serviceLocation,
      basePrice: ps.price,
    );

    // Add selected add-ons on top
    for (final addon in addons) {
      if (addon.isSelected) total += addon.totalPrice;
    }

    return total.clamp(0.0, double.infinity);
  }

  BookingState copyWith({
    models.Service? service,
    models.Provider? provider,
    List<models.BookingMaterial>? materials,
    List<models.BookingAddonSelection>? addons,
    DateTime? dateTime,
    String? appliedPromoCode,
    models.ProviderDiscount? promoDiscount,
    String? serviceLocation,
    String? deliveryAddress,
    String? deliveryCity,
    String? deliveryNotes,
    String? contactPhone,
    MobileMoneyPhoneMode? paymentPhoneMode,
    String? differentPaymentPhone,
  }) {
    return BookingState(
      service: service ?? this.service,
      provider: provider ?? this.provider,
      materials: materials ?? this.materials,
      addons: addons ?? this.addons,
      dateTime: dateTime ?? this.dateTime,
      appliedPromoCode: appliedPromoCode ?? this.appliedPromoCode,
      promoDiscount: promoDiscount ?? this.promoDiscount,
      serviceLocation: serviceLocation ?? this.serviceLocation,
      deliveryAddress: deliveryAddress ?? this.deliveryAddress,
      deliveryCity: deliveryCity ?? this.deliveryCity,
      deliveryNotes: deliveryNotes ?? this.deliveryNotes,
      contactPhone: contactPhone ?? this.contactPhone,
      paymentPhoneMode: paymentPhoneMode ?? this.paymentPhoneMode,
      differentPaymentPhone:
          differentPaymentPhone ?? this.differentPaymentPhone,
    );
  }
}

// Provider to get add-ons for a specific service
final serviceAddonsForServiceProvider =
    FutureProvider.family<List<models.ServiceAddon>, String>((
      ref,
      serviceId,
    ) async {
      try {
        final response = await Supabase.instance.client
            .from('service_addons')
            .select('*')
            .eq('service_id', serviceId)
            .eq('is_active', true)
            .order('title');

        return response.map<models.ServiceAddon>((addon) {
          try {
            return models.ServiceAddon(
              id: addon['id'] as String,
              serviceId: addon['service_id'] as String,
              title: addon['title'] as String,
              description: addon['description'] as String?,
              price: (addon['price'] as num).toDouble(),
              currency: addon['currency'] as String? ?? 'RWF',
              isRequired: addon['is_required'] as bool? ?? false,
              isActive: addon['is_active'] as bool? ?? true,
              imageUrl: addon['image_url'] as String?,
            );
          } catch (e) {
            print('Error parsing service addon ${addon['id']}: $e');
            rethrow;
          }
        }).toList();
      } catch (e) {
        print('Error fetching service addons for service $serviceId: $e');
        return [];
      }
    });

// Search and filter state providers
final searchQueryProvider = StateProvider<String>((ref) => '');
final selectedCategoryProvider = StateProvider<String>((ref) => 'all');
final selectedSortProvider = StateProvider<String>((ref) => 'rating');

// Filtered services with Supabase queries - integrated with serviceFilterProvider
// Mirrors servicesProvider logic (real ratings from reviews) so Home and Services
// screens share identical search/filter behavior.
final filteredServicesProvider = FutureProvider<List<models.Service>>((
  ref,
) async {
  final filter = ref.watch(serviceFilterProvider);
  final searchQuery = filter.searchQuery;
  final categoryId = filter.categoryId;
  final sortBy = filter.sortBy;
  final minRating = filter.minRating;
  final showAllServices = filter.showAllServices;

  debugPrint(
    '🔍 filteredServicesProvider: query="$searchQuery" category=$categoryId sort=$sortBy minRating=$minRating',
  );

  try {
    var queryBuilder = Supabase.instance.client
        .from('services')
        .select('*, categories(id, name)')
        .eq('is_active', true)
        .eq('approval_status', 'approved');

    if (searchQuery.isNotEmpty) {
      queryBuilder = queryBuilder.or(
        'title.ilike.%$searchQuery%,description.ilike.%$searchQuery%',
      );
    }

    if (categoryId != 'all') {
      queryBuilder = queryBuilder.eq('category_id', categoryId);
    }

    final sortedQuery = sortBy == 'price_low'
        ? queryBuilder.order('created_at', ascending: true)
        : sortBy == 'price_high'
        ? queryBuilder.order('created_at', ascending: false)
        : queryBuilder.order('created_at', ascending: false);

    final response = await sortedQuery;

    final providerServicesAsync = await ref.read(
      providerServicesProvider.future,
    );

    final promotionsResponse = await Supabase.instance.client
        .from('promotions')
        .select('*')
        .eq('is_active', true)
        .not('promo_code', 'is', null)
        .lte('start_date', DateTime.now().toUtc().toIso8601String())
        .gte('end_date', DateTime.now().toUtc().toIso8601String());

    final activePromoServiceIds = <String>{};
    for (final promo in promotionsResponse) {
      if (promo['applicable_to'] == 'services' &&
          promo['applicable_ids'] != null) {
        final ids = List<dynamic>.from(promo['applicable_ids'] as List);
        activePromoServiceIds.addAll(ids.cast<String>());
      }
    }
    final hasAnyGlobalPromo = promotionsResponse.any(
      (p) => p['applicable_to'] == 'all',
    );

    final serviceIds = response.map((s) => s['id'] as String).toList();
    final reviewsResponse = serviceIds.isNotEmpty
        ? await Supabase.instance.client
              .from('reviews')
              .select('service_id,rating')
              .inFilter('service_id', serviceIds)
        : <Map<String, dynamic>>[];

    final Map<String, List<double>> serviceRatings = {};
    for (final review in reviewsResponse) {
      final sid = review['service_id'] as String;
      final rating = (review['rating'] as num).toDouble();
      serviceRatings.putIfAbsent(sid, () => []).add(rating);
    }

    final discountedServiceIds = showAllServices
        ? <String>{}
        : providerServicesAsync
              .where((ps) => ps.hasValidDiscount)
              .map((ps) => ps.serviceId)
              .toSet();

    final services = <models.Service>[];
    for (final service in response) {
      try {
        final serviceId = service['id'] as String;
        final hasGlobalPromo =
            hasAnyGlobalPromo || activePromoServiceIds.contains(serviceId);
        final ratings = serviceRatings[serviceId] ?? <double>[];
        final averageRating = ratings.isNotEmpty
            ? double.parse(
                (ratings.reduce((a, b) => a + b) / ratings.length)
                    .toStringAsFixed(1),
              )
            : 0.0;
        final categoryData = service['categories'] as Map<String, dynamic>?;
        final categoryName = categoryData?['name'] as String? ?? 'Unknown';

        services.add(
          models.Service(
            id: serviceId,
            categoryId: categoryData?['id'] as String? ?? '',
            category: categoryName,
            name: service['title'] as String,
            description: service['description'] as String? ?? '',
            imageUrl:
                service['image_url'] as String? ??
                'https://picsum.photos/id/1015/400/300',
            rating: averageRating,
            reviewCount: ratings.length,
            duration: Duration(minutes: service['duration_minutes'] as int),
            hasGlobalPromotion: hasGlobalPromo,
          ),
        );
      } catch (e) {
        debugPrint('Error parsing service ${service['id']}: $e');
      }
    }

    final result = services.where((service) {
      if (minRating == '4' && service.rating < 4.0) return false;
      if (minRating == '3' && service.rating < 3.0) return false;
      if (!showAllServices && !discountedServiceIds.contains(service.id)) {
        return false;
      }
      return true;
    }).toList();

    debugPrint('🔍 filteredServicesProvider: result=${result.length} services');
    return result;
  } catch (e) {
    debugPrint('Error fetching filtered services: $e');
    return [];
  }
});

// Promotions provider - fetches active promotions from database with proper filtering
final promotionsProvider = FutureProvider<List<models.Promotion>>((ref) async {
  try {
    final now = DateTime.now().toUtc().toIso8601String();
    debugPrint('🔍 PROMOTIONS: Querying with UTC now=$now');

    final response = await Supabase.instance.client
        .from('promotions')
        .select('*')
        .eq('is_active', true)
        .not('promo_code', 'is', null)
        .lte('start_date', now)
        .gte('end_date', now)
        .order('created_at', ascending: false);

    debugPrint('🔍 PROMOTIONS: Raw response count=${response.length}');

    final result = response.map<models.Promotion>((promotion) {
      try {
        final rawStart = promotion['start_date'] as String?;
        final rawEnd = promotion['end_date'] as String?;
        final startDate = rawStart != null
            ? (rawStart.contains('Z')
                  ? DateTime.parse(rawStart)
                  : DateTime.parse(rawStart).toUtc())
            : null;
        final endDate = rawEnd != null
            ? (rawEnd.contains('Z')
                  ? DateTime.parse(rawEnd)
                  : DateTime.parse(rawEnd).toUtc())
            : null;

        final p = models.Promotion(
          id: promotion['id'] as String,
          title: promotion['title'] as String,
          description: promotion['description'] as String?,
          promoCode: promotion['promo_code'] as String?,
          discountType: promotion['discount_type'] as String,
          discountValue: (promotion['discount_value'] as num).toDouble(),
          startDate: startDate,
          endDate: endDate,
          isActive: promotion['is_active'] as bool,
          applicableTo: promotion['applicable_to'] as String? ?? 'all',
          applicableIds: (promotion['applicable_ids'] as List<dynamic>?)
              ?.cast<String>(),
          currency: promotion['currency'] as String?,
        );
        debugPrint(
          '🔍 PROMOTIONS: id=${p.id} title=${p.title} isValid=${p.isValid} promoCode=${p.promoCode} start=$startDate end=$endDate',
        );
        return p;
      } catch (e) {
        debugPrint(
          '❌ PROMOTIONS: Error parsing promotion ${promotion['id']}: $e',
        );
        rethrow;
      }
    }).toList();

    debugPrint('🔍 PROMOTIONS: Total parsed=${result.length}');
    return result;
  } catch (e) {
    debugPrint('❌ PROMOTIONS: Error fetching promotions: $e');
    return [];
  }
});

// Active promotions for promo code cards (only those with promo codes)
final activePromotionsProvider = FutureProvider<List<models.Promotion>>((
  ref,
) async {
  try {
    final now = DateTime.now().toUtc().toIso8601String();
    debugPrint('🔍 ACTIVE_PROMOS: Querying with UTC now=$now');

    final response = await Supabase.instance.client
        .from('promotions')
        .select('*')
        .eq('is_active', true)
        .not('promo_code', 'is', null)
        .lte('start_date', now)
        .gte('end_date', now)
        .order('created_at', ascending: false);

    debugPrint('🔍 ACTIVE_PROMOS: Raw response count=${response.length}');

    final result = <models.Promotion>[];
    for (final promotion in response) {
      final promoCode = promotion['promo_code'] as String?;
      // Explicitly filter out empty-string promo codes (DB query only handles NULL)
      if (promoCode == null || promoCode.trim().isEmpty) continue;

      final rawStart = promotion['start_date'] as String?;
      final rawEnd = promotion['end_date'] as String?;
      final startDate = rawStart != null
          ? (rawStart.contains('Z')
                ? DateTime.parse(rawStart)
                : DateTime.parse(rawStart).toUtc())
          : null;
      final endDate = rawEnd != null
          ? (rawEnd.contains('Z')
                ? DateTime.parse(rawEnd)
                : DateTime.parse(rawEnd).toUtc())
          : null;

      final p = models.Promotion(
        id: promotion['id'] as String,
        title: promotion['title'] as String,
        description: promotion['description'] as String?,
        promoCode: promoCode,
        discountType: promotion['discount_type'] as String,
        discountValue: (promotion['discount_value'] as num).toDouble(),
        startDate: startDate,
        endDate: endDate,
        isActive: promotion['is_active'] as bool,
        applicableTo: promotion['applicable_to'] as String? ?? 'all',
        applicableIds: (promotion['applicable_ids'] as List<dynamic>?)
            ?.cast<String>(),
        currency: promotion['currency'] as String?,
      );
      debugPrint(
        '🔍 ACTIVE_PROMOS: id=${p.id} title=${p.title} isValid=${p.isValid} promoCode=${p.promoCode}',
      );
      result.add(p);
    }

    debugPrint('🔍 ACTIVE_PROMOS: Total non-empty promoCode=${result.length}');
    return result;
  } catch (e) {
    debugPrint('❌ ACTIVE_PROMOS: Error fetching promotions: $e');
    return [];
  }
});

// Support messages provider for current user
final userSupportMessagesProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  try {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return [];

    final response = await Supabase.instance.client
        .from('support_messages')
        .select('*')
        .eq('user_id', user.id)
        .order('created_at', ascending: false);

    return response;
  } catch (e) {
    print('Error fetching support messages: $e');
    return [];
  }
});

// User bookings provider - fetches user's bookings with service and provider details
final userBookingsProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  debugPrint('BOOKING_LIST: provider starting');
  try {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) {
      debugPrint('BOOKING_LIST: user is null');
      return [];
    }
    debugPrint('BOOKING_LIST: current user id = ${user.id}');
    final response = await Supabase.instance.client
        .from('bookings')
        .select('''
          *,
          services(title),
          service_provider_services(
            currency,
            service_providers(
              business_name,
              image_url
            )
          ),
          payments(amount, currency, payment_method)
        ''')
        .eq('user_id', user.id)
        .order('booking_date', ascending: false);
    debugPrint(
      'BOOKING_LIST: query executed, received ${response.length} bookings',
    );
    if (response.isNotEmpty) {
      debugPrint(
        'BOOKING_LIST: first booking id=${response.first['id']} status=${response.first['status']}',
      );
    }
    return response;
  } catch (e) {
    debugPrint('BOOKING_LIST: Error fetching user bookings: $e');
    return [];
  }
});

// Reviews provider - realtime stream of latest reviews for home screen.
// Reviewer info comes from public.users (reviews.user_id -> users.id),
// provider info from service_providers, service info from services.
final homeScreenReviewsProvider = StreamProvider<List<Map<String, dynamic>>>((
  ref,
) async* {
  debugPrint('HOME_REVIEWS: listening...');
  ref.watch(authProvider);

  Future<List<Map<String, dynamic>>> fetchReviews() async {
    final response = await Supabase.instance.client
        .from('reviews')
        .select('''
          id,
          user_id,
          service_id,
          provider_id,
          rating,
          review_text,
          created_at,
          services(title),
          service_providers(business_name)
        ''')
        .gt('rating', 0)
        .not('review_text', 'is', null)
        .order('created_at', ascending: false)
        .limit(10);

    final userIds = response
        .map((r) => r['user_id'] as String)
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    final Map<String, Map<String, dynamic>> usersMap = {};
    if (userIds.isNotEmpty) {
      final usersResponse = await Supabase.instance.client
          .from('users')
          .select('id, full_name, avatar_url')
          .inFilter('id', userIds);

      for (final u in usersResponse) {
        usersMap[u['id'] as String] = u;
      }
    }

    return response.map<Map<String, dynamic>>((review) {
      final userId = review['user_id'] as String? ?? '';
      final user = usersMap[userId];
      final mergedReview = Map<String, dynamic>.from(review);
      mergedReview['reviewer_name'] =
          user?['full_name'] as String? ?? 'Customer';
      mergedReview['reviewer_avatar_url'] = user?['avatar_url'] as String?;
      return mergedReview;
    }).toList();
  }

  try {
    final initial = await fetchReviews();
    debugPrint('HOME_REVIEWS: initial load total=${initial.length}');
    yield initial;
  } catch (e) {
    debugPrint('HOME_REVIEWS: initial load FAILED - $e');
    yield [];
    return;
  }

  try {
    await for (final _
        in Supabase.instance.client
            .from('reviews')
            .stream(primaryKey: ['id'])
            .order('created_at', ascending: false)
            .limit(10)) {
      debugPrint('HOME_REVIEWS: review changed, refreshing list');
      final refreshed = await fetchReviews();
      debugPrint(
        'HOME_REVIEWS: rebuilding UI, total reviews=${refreshed.length}',
      );
      yield refreshed;
    }
  } catch (e) {
    debugPrint('HOME_REVIEWS: stream FAILED - $e');
  }
});

// Current authenticated user profile provider
final currentUserProfileProvider = FutureProvider<Map<String, dynamic>?>((
  ref,
) async {
  // Re-run whenever the auth state changes (login / logout / app
  // restart) so the Profile screen and every auth-dependent UI
  // rebuild immediately — without an app restart.
  ref.watch(authProvider);

  try {
    final authUser = Supabase.instance.client.auth.currentUser;
    if (authUser == null) return null;

    final record = await Supabase.instance.client
        .from('users')
        .select()
        .eq('id', authUser.id)
        .maybeSingle();

    if (record == null) {
      debugPrint('[auth] stage=profile_fetch status=missing_profile');
    } else {
      debugPrint('[auth] stage=profile_fetch status=success');
    }

    final profile = record ?? <String, dynamic>{};
    final rawPhone = (profile['phone'] ?? authUser.phone ?? '').toString();
    final selectedCountry = ref.read(countryProvider);
    final normalizedPhone =
        phone_utils.PhoneNumberUtils.formatToE164(
          rawPhone,
          countryCode: selectedCountry,
        ) ??
        rawPhone;

    return <String, dynamic>{
      'id': authUser.id,
      'email': authUser.email,
      'phone': normalizedPhone,
      'full_name':
          profile['full_name'] ??
          authUser.userMetadata?['full_name'] ??
          authUser.userMetadata?['name'] ??
          'User',
      'avatar_url':
          profile['avatar_url'] ?? authUser.userMetadata?['avatar_url'],
      'delivery_address': profile['delivery_address'],
      'city': profile['city'],
      'address_notes': profile['address_notes'],
      'created_at': profile['created_at'] ?? authUser.createdAt,
    };
  } on PostgrestException catch (error) {
    debugPrint(
      '[auth] stage=profile_fetch status=failed category=supabase_database code=${error.code ?? 'unknown'}',
    );
    rethrow;
  } catch (error) {
    final category = error.runtimeType.toString().contains('SocketException')
        ? 'network'
        : 'unexpected';
    debugPrint(
      '[auth] stage=profile_fetch status=failed category=$category type=${error.runtimeType}',
    );
    rethrow;
  }
});

// Loading state
final isLoadingProvider = StateProvider<bool>((ref) => false);

// Filter state notifier
class ServiceFilterNotifier extends StateNotifier<ServiceFilter> {
  ServiceFilterNotifier() : super(const ServiceFilter());

  void updateSearchQuery(String query) {
    state = state.copyWith(searchQuery: query.trim());
  }

  void updateFilters({
    String? categoryId,
    String? minRating,
    String? sortBy,
    bool? showAllServices,
  }) {
    state = state.copyWith(
      categoryId: categoryId,
      minRating: minRating,
      sortBy: sortBy,
      showAllServices: showAllServices,
    );
  }

  void clearFilters() {
    state = const ServiceFilter();
  }

  void clearSearch() {
    state = state.copyWith(searchQuery: '');
  }
}

// Service filter provider
final serviceFilterProvider =
    StateNotifierProvider<ServiceFilterNotifier, ServiceFilter>((ref) {
      return ServiceFilterNotifier();
    });

// Service reviews provider - fetches reviews for a specific service
final serviceReviewsProvider =
    FutureProvider.family<models.ServiceRatingSummary, String>((
      ref,
      serviceId,
    ) async {
      try {
        final response = await Supabase.instance.client
            .from('reviews')
            .select('rating')
            .eq('service_id', serviceId);

        if (response.isEmpty) {
          return const models.ServiceRatingSummary();
        }

        final ratings = response
            .map((review) => (review['rating'] as num).toDouble())
            .toList();
        final averageRating = ratings.reduce((a, b) => a + b) / ratings.length;

        return models.ServiceRatingSummary(
          averageRating: double.parse(averageRating.toStringAsFixed(1)),
          reviewCount: ratings.length,
        );
      } catch (e) {
        debugPrint('Error fetching service reviews: $e');
        return const models.ServiceRatingSummary();
      }
    });

// Wishlist providers
final wishlistProvider = FutureProvider<List<String>>((ref) async {
  try {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return [];

    final response = await Supabase.instance.client
        .from('wishlist')
        .select('service_id')
        .eq('user_id', user.id);

    return response.map((item) => item['service_id'] as String).toList();
  } catch (e) {
    debugPrint('Error fetching wishlist: $e');
    return [];
  }
});

class WishlistNotifier extends StateNotifier<AsyncValue<List<String>>> {
  WishlistNotifier() : super(const AsyncData([]));

  Future<void> addToWishlist(String serviceId, WidgetRef ref) async {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) return;

      await Supabase.instance.client.from('wishlist').insert({
        'user_id': user.id,
        'service_id': serviceId,
      });

      // Refresh wishlist
      ref.invalidate(wishlistProvider);
    } catch (e) {
      debugPrint('Error adding to wishlist: $e');
    }
  }

  Future<void> removeFromWishlist(String serviceId, WidgetRef ref) async {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) return;

      await Supabase.instance.client
          .from('wishlist')
          .delete()
          .eq('user_id', user.id)
          .eq('service_id', serviceId);

      // Refresh wishlist
      ref.invalidate(wishlistProvider);
    } catch (e) {
      debugPrint('Error removing from wishlist: $e');
    }
  }

  Future<void> toggleWishlist(String serviceId, WidgetRef ref) async {
    final currentWishlist = await ref.read(wishlistProvider.future);
    if (currentWishlist.contains(serviceId)) {
      await removeFromWishlist(serviceId, ref);
    } else {
      await addToWishlist(serviceId, ref);
    }
  }
}

final wishlistNotifierProvider =
    StateNotifierProvider<WishlistNotifier, AsyncValue<List<String>>>((ref) {
      return WishlistNotifier();
    });

// Wishlist services with full service data
final wishlistServicesProvider = FutureProvider<List<models.Service>>((
  ref,
) async {
  try {
    final wishlistIds = await ref.watch(wishlistProvider.future);
    if (wishlistIds.isEmpty) return [];

    final servicesResponse = await Supabase.instance.client
        .from('services')
        .select('*, categories(id, name)')
        .eq('is_active', true)
        .eq('approval_status', 'approved')
        .inFilter('id', wishlistIds);

    // Fetch reviews for rating calculation
    final reviewsResponse = wishlistIds.isNotEmpty
        ? await Supabase.instance.client
              .from('reviews')
              .select('service_id,rating')
              .inFilter('service_id', wishlistIds)
        : <Map<String, dynamic>>[];

    // Group reviews by service_id
    final Map<String, List<double>> serviceRatings = {};
    for (final review in reviewsResponse) {
      final sid = review['service_id'] as String;
      final rating = (review['rating'] as num).toDouble();
      serviceRatings.putIfAbsent(sid, () => []).add(rating);
    }

    return servicesResponse.map<models.Service>((service) {
      final serviceId = service['id'] as String;
      final ratings = serviceRatings[serviceId] ?? <double>[];
      final averageRating = ratings.isNotEmpty
          ? double.parse(
              (ratings.reduce((a, b) => a + b) / ratings.length)
                  .toStringAsFixed(1),
            )
          : 0.0;

      final categoryData = service['categories'] as Map<String, dynamic>?;

      return models.Service(
        id: serviceId,
        categoryId: categoryData?['id'] as String? ?? '',
        category: categoryData?['name'] as String? ?? 'Unknown',
        name: service['title'] as String,
        description: service['description'] as String? ?? '',
        imageUrl:
            service['image_url'] as String? ??
            'https://picsum.photos/id/1015/400/300',
        rating: averageRating,
        reviewCount: ratings.length,
        duration: Duration(minutes: service['duration_minutes'] as int),
        hasGlobalPromotion: false,
      );
    }).toList();
  } catch (e) {
    debugPrint('Error fetching wishlist services: $e');
    return [];
  }
});

// ==================== PRODUCTS PROVIDERS ====================

// Featured products for home screen (first 5 active products)
final featuredProductsProvider = FutureProvider<List<models.Product>>((
  ref,
) async {
  debugPrint('=== featuredProductsProvider: query starting ===');
  try {
    final currentCountry = ref.watch(countryProvider);
    debugPrint('PRODUCTS: selectedCountry=$currentCountry');
    debugPrint(
      '=== featuredProductsProvider: fetching products table (limit 5) country=$currentCountry ===',
    );
    final response = await Supabase.instance.client
        .from('products')
        .select()
        .eq('is_active', true)
        .eq('country', currentCountry)
        .order('created_at', ascending: false)
        .limit(5);
    debugPrint(
      'PRODUCTS: query country=$currentCountry returned ${response.length} products',
    );
    debugPrint(
      '=== featuredProductsProvider: query success, rows=${response.length} ===',
    );

    final result = response.map<models.Product>((p) {
      try {
        // Parse image_urls with fallback to legacy image_url
        final parsedImageUrls = <String>[];
        final rawImageUrls = p['image_urls'];
        if (rawImageUrls is List) {
          for (final item in rawImageUrls) {
            if (item is String && item.trim().isNotEmpty) {
              parsedImageUrls.add(item.trim());
            }
          }
        }
        final fallbackImage = p['image_url'] as String?;
        if (parsedImageUrls.isEmpty &&
            fallbackImage != null &&
            fallbackImage.trim().isNotEmpty) {
          parsedImageUrls.add(fallbackImage.trim());
        }

        return models.Product(
          id: p['id'] as String,
          name: p['name'] as String,
          description: p['description'] as String? ?? '',
          ingredients: p['ingredients'] as String? ?? '',
          usageInstructions: p['usage_instructions'] as String? ?? '',
          imageUrl: fallbackImage?.trim().isNotEmpty == true
              ? fallbackImage!.trim()
              : (parsedImageUrls.isNotEmpty ? parsedImageUrls.first : ''),
          imageUrls: parsedImageUrls,
          price: (p['price'] as num).toDouble(),
          originalPrice: p['original_price'] != null
              ? (p['original_price'] as num).toDouble()
              : 0,
          stockQuantity: p['stock_quantity'] as int? ?? 0,
          isActive: p['is_active'] as bool? ?? true,
          country: p['country'] as String? ?? 'RW',
          currency: p['currency'] as String? ?? 'RWF',
          createdAt: p['created_at'] != null
              ? DateTime.parse(p['created_at'] as String)
              : null,
          updatedAt: p['updated_at'] != null
              ? DateTime.parse(p['updated_at'] as String)
              : null,
          isDiscountActive: p['is_discount_active'] as bool? ?? false,
          discountType: p['discount_type'] as String?,
          discountValue: p['discount_value'] != null
              ? (p['discount_value'] as num).toDouble()
              : null,
          promoCode: p['promo_code'] as String?,
          startDate: p['start_date'] != null
              ? DateTime.parse(p['start_date'] as String)
              : null,
          endDate: p['end_date'] != null
              ? DateTime.parse(p['end_date'] as String)
              : null,
        );
      } catch (e) {
        debugPrint('Error parsing product ${p['id']}: $e');
        rethrow;
      }
    }).toList();
    debugPrint(
      '=== featuredProductsProvider: returning ${result.length} products ===',
    );
    return result;
  } catch (e) {
    debugPrint('=== featuredProductsProvider: query failure ===');
    debugPrint('Exception: $e');
    debugPrint('Stack trace: ${StackTrace.current}');
    return [];
  }
});

// All products for products screen
final productsProvider = FutureProvider.family<List<models.Product>, String?>((
  ref,
  searchQuery,
) async {
  debugPrint(
    '=== productsProvider: query starting, searchQuery=$searchQuery ===',
  );
  try {
    final currentCountry = ref.watch(countryProvider);
    final categoryId = ref.watch(selectedProductCategoryIdProvider);
    debugPrint('PRODUCTS: selectedCountry=$currentCountry');
    debugPrint(
      '=== productsProvider: fetching products table country=$currentCountry ===',
    );
    var productQuery = Supabase.instance.client
        .from('products')
        .select()
        .eq('is_active', true)
        .eq('country', currentCountry);
    if (categoryId != null) {
      productQuery = productQuery.eq('category_id', categoryId);
    }
    final response = await productQuery.order('created_at', ascending: false);
    debugPrint(
      'PRODUCTS: query country=$currentCountry returned ${response.length} products',
    );
    debugPrint(
      '=== productsProvider: query success, rows=${response.length} ===',
    );

    var products = response.map<models.Product>((p) {
      try {
        // Parse image_urls with fallback to legacy image_url
        final parsedImageUrls = <String>[];
        final rawImageUrls = p['image_urls'];
        if (rawImageUrls is List) {
          for (final item in rawImageUrls) {
            if (item is String && item.trim().isNotEmpty) {
              parsedImageUrls.add(item.trim());
            }
          }
        }
        final fallbackImage = p['image_url'] as String?;
        if (parsedImageUrls.isEmpty &&
            fallbackImage != null &&
            fallbackImage.trim().isNotEmpty) {
          parsedImageUrls.add(fallbackImage.trim());
        }

        return models.Product(
          id: p['id'] as String,
          name: p['name'] as String,
          categoryId: p['category_id'] as String?,
          description: p['description'] as String? ?? '',
          ingredients: p['ingredients'] as String? ?? '',
          usageInstructions: p['usage_instructions'] as String? ?? '',
          imageUrl: fallbackImage?.trim().isNotEmpty == true
              ? fallbackImage!.trim()
              : (parsedImageUrls.isNotEmpty ? parsedImageUrls.first : ''),
          imageUrls: parsedImageUrls,
          price: (p['price'] as num).toDouble(),
          originalPrice: p['original_price'] != null
              ? (p['original_price'] as num).toDouble()
              : 0,
          stockQuantity: p['stock_quantity'] as int? ?? 0,
          isActive: p['is_active'] as bool? ?? true,
          country: p['country'] as String? ?? 'RW',
          currency: p['currency'] as String? ?? 'RWF',
          createdAt: p['created_at'] != null
              ? DateTime.parse(p['created_at'] as String)
              : null,
          updatedAt: p['updated_at'] != null
              ? DateTime.parse(p['updated_at'] as String)
              : null,
          isDiscountActive: p['is_discount_active'] as bool? ?? false,
          discountType: p['discount_type'] as String?,
          discountValue: p['discount_value'] != null
              ? (p['discount_value'] as num).toDouble()
              : null,
          promoCode: p['promo_code'] as String?,
          startDate: p['start_date'] != null
              ? DateTime.parse(p['start_date'] as String)
              : null,
          endDate: p['end_date'] != null
              ? DateTime.parse(p['end_date'] as String)
              : null,
        );
      } catch (e) {
        debugPrint('Error parsing product ${p['id']}: $e');
        rethrow;
      }
    }).toList();

    if (searchQuery != null && searchQuery.isNotEmpty) {
      final q = searchQuery.toLowerCase();
      products = products.where((p) {
        return p.name.toLowerCase().contains(q) ||
            p.description.toLowerCase().contains(q);
      }).toList();
    }

    return products;
  } catch (e) {
    debugPrint('Error fetching products: $e');
    return [];
  }
});

// Single product by ID
final productDetailProvider = FutureProvider.family<models.Product?, String>((
  ref,
  productId,
) async {
  try {
    final currentCountry = ref.watch(countryProvider);
    final response = await Supabase.instance.client
        .from('products')
        .select()
        .eq('id', productId)
        .eq('country', currentCountry)
        .maybeSingle();

    if (response == null) return null;

    // Parse image_urls with fallback to legacy image_url, mirroring ProductService.
    final parsedImageUrls = <String>[];
    final rawImageUrls = response['image_urls'];
    if (rawImageUrls is List) {
      for (final item in rawImageUrls) {
        if (item is String && item.trim().isNotEmpty) {
          parsedImageUrls.add(item.trim());
        }
      }
    }
    final legacyImageUrl = response['image_url'] as String?;
    if (parsedImageUrls.isEmpty &&
        legacyImageUrl != null &&
        legacyImageUrl.trim().isNotEmpty) {
      parsedImageUrls.add(legacyImageUrl.trim());
    }
    final resolvedImageUrl = parsedImageUrls.isNotEmpty
        ? parsedImageUrls.first
        : (legacyImageUrl?.trim().isNotEmpty == true
              ? legacyImageUrl!.trim()
              : '');

    return models.Product(
      id: response['id'] as String,
      name: response['name'] as String,
      description: response['description'] as String? ?? '',
      ingredients: response['ingredients'] as String? ?? '',
      usageInstructions: response['usage_instructions'] as String? ?? '',
      imageUrl: resolvedImageUrl,
      imageUrls: parsedImageUrls,
      price: (response['price'] as num).toDouble(),
      originalPrice: response['original_price'] != null
          ? (response['original_price'] as num).toDouble()
          : 0,
      stockQuantity: response['stock_quantity'] as int? ?? 0,
      isActive: response['is_active'] as bool? ?? true,
      country: response['country'] as String? ?? 'RW',
      currency: response['currency'] as String? ?? 'RWF',
      createdAt: response['created_at'] != null
          ? DateTime.parse(response['created_at'] as String)
          : null,
      updatedAt: response['updated_at'] != null
          ? DateTime.parse(response['updated_at'] as String)
          : null,
      isDiscountActive: response['is_discount_active'] as bool? ?? false,
      discountType: response['discount_type'] as String?,
      discountValue: response['discount_value'] != null
          ? (response['discount_value'] as num).toDouble()
          : null,
      promoCode: response['promo_code'] as String?,
      startDate: response['start_date'] != null
          ? DateTime.parse(response['start_date'] as String)
          : null,
      endDate: response['end_date'] != null
          ? DateTime.parse(response['end_date'] as String)
          : null,
    );
  } catch (e) {
    debugPrint('Error fetching product detail: $e');
    return null;
  }
});

// Product orders for current user profile
final userProductOrdersProvider = FutureProvider<List<models.ProductOrder>>((
  ref,
) async {
  try {
    final authUser = Supabase.instance.client.auth.currentUser;
    if (authUser == null) return [];

    final response = await Supabase.instance.client
        .from('product_orders')
        .select('*, product_order_items(*, products(name, image_url))')
        .eq('user_id', authUser.id)
        .order('created_at', ascending: false);

    return response.map<models.ProductOrder>((order) {
      final itemsData = order['product_order_items'] as List<dynamic>? ?? [];
      final items = itemsData.map<models.ProductOrderItem>((item) {
        return models.ProductOrderItem(
          id: item['id'] as String,
          orderId: item['order_id'] as String,
          productId: item['product_id'] as String,
          productName: item['products']?['name'] as String? ?? '',
          productImageUrl: item['products']?['image_url'] as String? ?? '',
          quantity: item['quantity'] as int,
          unitPrice: (item['unit_price'] as num).toDouble(),
          subtotal: (item['subtotal'] as num).toDouble(),
        );
      }).toList();

      return models.ProductOrder(
        id: order['id'] as String,
        userId: order['user_id'] as String,
        orderNumber:
            'PO-${order['id'].toString().substring(0, 8).toUpperCase()}',
        totalAmount: (order['total_amount'] as num).toDouble(),
        currency: order['currency'] as String? ?? 'RWF',
        country: order['country'] as String? ?? 'RW',
        paymentMethod: order['payment_method'] as String? ?? 'mobile_money',
        paymentStatus: order['payment_status'] as String? ?? 'pending',
        status: order['status'] as String? ?? 'pending',
        items: items,
        createdAt: DateTime.parse(order['created_at'] as String),
        updatedAt: DateTime.parse(order['updated_at'] as String),
        appliedPromoCode: order['applied_promo_code'] as String?,
        discountAmount: (order['discount_amount'] as num?)?.toDouble() ?? 0,
        subtotal: (order['subtotal'] as num?)?.toDouble() ?? 0,
      );
    }).toList();
  } catch (e) {
    debugPrint('Error fetching user product orders: $e');
    return [];
  }
});

// Cart state provider
final cartProvider = StateNotifierProvider<CartNotifier, List<CartItem>>((ref) {
  return CartNotifier();
});

class CartItem {
  final models.Product product;
  final int quantity;

  CartItem({required this.product, required this.quantity});

  CartItem copyWith({models.Product? product, int? quantity}) {
    return CartItem(
      product: product ?? this.product,
      quantity: quantity ?? this.quantity,
    );
  }

  double get subtotal => product.price * quantity;
}

class CartNotifier extends StateNotifier<List<CartItem>> {
  CartNotifier() : super([]);

  void addItem(models.Product product, {int quantity = 1}) {
    final existing = state.indexWhere((item) => item.product.id == product.id);
    if (existing >= 0) {
      final updated = state[existing].copyWith(
        quantity: state[existing].quantity + quantity,
      );
      state = [
        ...state.sublist(0, existing),
        updated,
        ...state.sublist(existing + 1),
      ];
    } else {
      state = [...state, CartItem(product: product, quantity: quantity)];
    }
  }

  void removeItem(String productId) {
    state = state.where((item) => item.product.id != productId).toList();
  }

  void updateQuantity(String productId, int quantity) {
    if (quantity <= 0) {
      removeItem(productId);
      return;
    }
    state = state.map((item) {
      if (item.product.id == productId) {
        return item.copyWith(quantity: quantity);
      }
      return item;
    }).toList();
  }

  void clearCart() {
    state = [];
  }

  double get total => state.fold<double>(0, (sum, item) => sum + item.subtotal);
  int get totalItems => state.fold<int>(0, (sum, item) => sum + item.quantity);

  bool contains(String productId) {
    return state.any((item) => item.product.id == productId);
  }
}

// ==================== PAYMENTS PROVIDERS (PawaPay via Edge Functions) ====================

// Singleton payment service (calls only Supabase Edge Functions).
final paymentServiceProvider = Provider<PaymentService>(
  (ref) => PaymentService(),
);

// Live payment status for a given PawaPay reference or payment id.
// Polls the Edge Function every [interval] until a terminal state is reached.
final paymentStatusProvider =
    StreamProvider.family<PaymentUiState, PaymentStatusParams>((ref, params) {
      final service = ref.watch(paymentServiceProvider);
      return service.pollUntilFinal(
        reference: params.reference,
        timeout: params.timeout,
        interval: params.interval,
      );
    });

class PaymentStatusParams {
  final String reference;
  final Duration timeout;
  final Duration interval;

  const PaymentStatusParams({
    required this.reference,
    this.timeout = const Duration(minutes: 5),
    this.interval = const Duration(seconds: 5),
  });
}

// One-shot latest payment record (for refresh buttons / detail screens).
final paymentRecordProvider =
    FutureProvider.family<PaymentRecord?, PaymentStatusParams>((
      ref,
      params,
    ) async {
      try {
        final service = ref.watch(paymentServiceProvider);
        return await service.getStatus(
          reference: params.reference,
          refresh: true,
        );
      } catch (_) {
        return null;
      }
    });

// Admin payment service (dashboard: history, callbacks, refunds).
final adminPaymentServiceProvider = Provider<AdminPaymentService>(
  (ref) => AdminPaymentService(),
);

final catalogRealtimeProvider = Provider<void>((ref) {
  final client = Supabase.instance.client;
  final channel = client.channel('catalog');
  channel.onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'products', callback: (_) { ref.invalidate(productsProvider); ref.invalidate(featuredProductsProvider); }).onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'services', callback: (_) { ref.invalidate(servicesProvider); ref.invalidate(filteredServicesProvider); }).subscribe();
  ref.onDispose(() => client.removeChannel(channel));
});

