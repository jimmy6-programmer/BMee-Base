import 'package:beloli/shared/providers/providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:beloli/core/constants/countries.dart';

import '../shared/models/models.dart' as models;

class BookingCreationResult {
  final String bookingId;
  final double basePrice;
  final double discountAmount;
  final String? discountSource;
  final double locationSurcharge;
  final double addonsTotal;
  final double totalAmount;
  final String country;
  final String currency;
  final String status;

  const BookingCreationResult({
    required this.bookingId,
    required this.basePrice,
    required this.discountAmount,
    required this.discountSource,
    required this.locationSurcharge,
    required this.addonsTotal,
    required this.totalAmount,
    required this.country,
    required this.currency,
    required this.status,
  });

  factory BookingCreationResult.fromJson(Map<String, dynamic> json) {
    double number(String key) {
      final value = json[key];
      if (value is num) return value.toDouble();
      throw FormatException('Booking RPC response is missing $key');
    }

    final id = json['booking_id'];
    final country = json['country'];
    final currency = json['currency'];
    final status = json['status'];
    if (id is! String ||
        country is! String ||
        currency is! String ||
        status is! String) {
      throw const FormatException('Booking RPC response is incomplete');
    }

    return BookingCreationResult(
      bookingId: id,
      basePrice: number('booked_price'),
      discountAmount: number('applied_discount'),
      discountSource: json['applied_discount_source'] as String?,
      locationSurcharge: number('location_surcharge'),
      addonsTotal: number('addons_total'),
      totalAmount: number('final_price'),
      country: country,
      currency: currency,
      status: status,
    );
  }
}

Map<String, dynamic> buildAuthoritativeBookingParams({
  required String serviceId,
  required String providerId,
  required String providerServiceId,
  required DateTime bookingDateTime,
  required String country,
  required String currency,
  required String serviceLocation,
  required String deliveryAddress,
  required String deliveryCity,
  required String contactPhone,
  String? deliveryNotes,
  String? promoCode,
  required List<Map<String, dynamic>> addons,
}) {
  return {
    'p_service_id': serviceId,
    'p_provider_id': providerId,
    'p_provider_service_id': providerServiceId,
    'p_booking_date': DateFormat('yyyy-MM-dd').format(bookingDateTime),
    'p_booking_time': DateFormat('HH:mm:ss').format(bookingDateTime),
    'p_country': country,
    'p_currency': currency,
    'p_service_location': serviceLocation,
    'p_delivery_address': deliveryAddress.trim(),
    'p_delivery_city': deliveryCity.trim(),
    'p_delivery_notes': deliveryNotes?.trim(),
    'p_promo_code': promoCode,
    'p_contact_phone': contactPhone.trim(),
    'p_addons': addons,
  };
}

class BookingService {
  static final BookingService _instance = BookingService._internal();
  factory BookingService() => _instance;
  BookingService._internal();

  final _supabase = Supabase.instance.client;

  /// Create a payment record in the database (reusable payments table).
  ///
  /// Used by cash / non-PawaPay flows. PawaPay deposits are instead created
  /// server-side by the Edge Function so the API key never reaches the client.
  Future<void> createPayment({
    required String bookingId,
    required double amount,
    required String currency,
    required String paymentMethod,
    required String provider, // canonical: maps to `payments.provider`
    String? country,
    String status = 'completed',
  }) async {
    final paymentData = {
      'booking_id': bookingId,
      'provider': provider,
      'amount': amount,
      'currency': currency,
      'country': country ?? 'RW',
      'payment_method': paymentMethod,
      'operation_type': 'deposit',
      'status': status,
    };

    await _supabase.from('payments').insert(paymentData);
  }

  /// Create a review record
  Future<void> createReview({
    required String bookingId,
    required String userId,
    required String providerId,
    required String serviceId,
    required int rating,
    String? reviewText,
  }) async {
    final reviewData = {
      'booking_id': bookingId,
      'user_id': userId,
      'provider_id': providerId,
      'service_id': serviceId,
      'rating': rating,
      'review_text': reviewText,
    };

    await _supabase.from('reviews').insert(reviewData);
  }

  /// Check if a review already exists for a given booking + user.
  Future<bool> reviewExists(String bookingId, String userId) async {
    final response = await _supabase
        .from('reviews')
        .select('id')
        .eq('booking_id', bookingId)
        .eq('user_id', userId)
        .maybeSingle();

    return response != null;
  }

  /// Process complete booking with payment and addons.
  ///
  /// For PawaPay (mobile_money) set [createPaymentRecord] to false —
  /// the PawaPay Edge Function creates the payment row server-side so
  /// the API key never reaches the client. For cash / card flows the
  /// local payment record is created here so the legacy trigger can
  /// advance the booking status.
  Future<BookingCreationResult> processCompleteBooking({
    required BookingState booking,
    required models.ProviderService providerService,
    required String country,
    required String currency,
    required String paymentMethod,
    required String paymentProvider,
    String? contactPhone,
    bool createPaymentRecord = true,
  }) async {
    final market = countryByCode(country);
    if (market == null || !market.supportedCurrencies.contains(currency)) {
      throw ArgumentError(
        'Currency $currency is not supported for market $country.',
      );
    }
    if (booking.provider.country != null &&
        booking.provider.country != country) {
      throw ArgumentError(
        'Provider market ${booking.provider.country} does not match $country.',
      );
    }
    if (providerService.currency != currency) {
      throw ArgumentError(
        'Currency $currency does not match provider service currency ${providerService.currency}.',
      );
    }

    final authUser = _supabase.auth.currentUser;
    if (authUser == null) {
      throw Exception('User not authenticated');
    }

    final bookingDateTime = booking.dateTime;
    if (bookingDateTime == null) {
      throw ArgumentError('A booking date and time are required.');
    }
    final resolvedContactPhone = (contactPhone ?? booking.contactPhone).trim();
    if (resolvedContactPhone.isEmpty) {
      throw ArgumentError(
        'A contact phone number is required to create a booking.',
      );
    }
    if (booking.provider.id != providerService.providerId ||
        booking.service.id != providerService.serviceId) {
      throw ArgumentError(
        'The selected provider service does not match the booking.',
      );
    }
    final result = await _supabase.rpc(
      'create_authoritative_booking',
      params: buildAuthoritativeBookingParams(
        serviceId: booking.service.id,
        providerId: booking.provider.id,
        providerServiceId: providerService.id,
        bookingDateTime: bookingDateTime,
        country: country,
        currency: currency,
        serviceLocation: booking.serviceLocation,
        deliveryAddress: booking.deliveryAddress,
        deliveryCity: booking.deliveryCity,
        contactPhone: resolvedContactPhone,
        deliveryNotes: booking.deliveryNotes,
        promoCode: booking.appliedPromoCode,
        addons: booking.addons
            .where((addon) => addon.isSelected)
            .map(
              (addon) => {
                'addon_id': addon.addon.id,
                'quantity': addon.quantity,
              },
            )
            .toList(growable: false),
      ),
    );
    if (result is! Map) {
      throw const FormatException('Booking RPC returned an invalid response');
    }
    final bookingResult = BookingCreationResult.fromJson(
      Map<String, dynamic>.from(result),
    );

    // Create payment record ONLY for non-PawaPay flows.
    // PawaPay deposits are created by the Edge Function so the API key
    // never reaches the client, and so we don't prematurely flip the
    // booking status via the sync_payment_to_order trigger.
    if (createPaymentRecord) {
      await createPayment(
        bookingId: bookingResult.bookingId,
        amount: bookingResult.totalAmount,
        currency: bookingResult.currency,
        paymentMethod: paymentMethod,
        provider: paymentProvider,
        country: bookingResult.country,
        status: paymentMethod == 'cash' ? 'pending' : 'completed',
      );
    }

    return bookingResult;
  }
}
