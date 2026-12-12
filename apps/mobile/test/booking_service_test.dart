import 'package:beloli/services/booking_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('buildAuthoritativeBookingParams', () {
    test('sends booking choices but no client-calculated prices', () {
      final params = buildAuthoritativeBookingParams(
        serviceId: 'service-id',
        providerId: 'provider-id',
        providerServiceId: 'provider-service-id',
        bookingDateTime: DateTime(2026, 10, 27, 14, 5),
        country: 'RW',
        currency: 'RWF',
        serviceLocation: 'outdoor',
        deliveryAddress: '  KG 12  ',
        deliveryCity: ' Kigali ',
        contactPhone: '+250788123456',
        deliveryNotes: ' Call first ',
        promoCode: 'SAVE10',
        addons: const [
          {'addon_id': 'addon-id', 'quantity': 2},
        ],
      );

      expect(params['p_service_id'], 'service-id');
      expect(params['p_provider_id'], 'provider-id');
      expect(params['p_provider_service_id'], 'provider-service-id');
      expect(params['p_booking_date'], '2026-10-27');
      expect(params['p_booking_time'], '14:05:00');
      expect(params['p_country'], 'RW');
      expect(params['p_currency'], 'RWF');
      expect(params['p_delivery_address'], 'KG 12');
      expect(params['p_delivery_city'], 'Kigali');
      expect(params['p_delivery_notes'], 'Call first');
      expect(params['p_promo_code'], 'SAVE10');
      expect(params['p_addons'], [
        {'addon_id': 'addon-id', 'quantity': 2},
      ]);
      expect(
        params.keys.where(
          (key) => key.contains('price') || key.contains('discount'),
        ),
        isEmpty,
      );
    });
  });

  group('BookingCreationResult.fromJson', () {
    test('uses the totals returned by the database RPC', () {
      final result = BookingCreationResult.fromJson({
        'booking_id': 'booking-id',
        'booked_price': 10000,
        'applied_discount': 1000,
        'applied_discount_source': 'promo',
        'location_surcharge': 2500,
        'addons_total': 500,
        'final_price': 12000,
        'country': 'RW',
        'currency': 'RWF',
        'status': 'pending',
      });

      expect(result.bookingId, 'booking-id');
      expect(result.basePrice, 10000);
      expect(result.discountAmount, 1000);
      expect(result.locationSurcharge, 2500);
      expect(result.addonsTotal, 500);
      expect(result.totalAmount, 12000);
      expect(result.status, 'pending');
    });

    test('rejects an incomplete server response', () {
      expect(
        () => BookingCreationResult.fromJson({'booking_id': 'booking-id'}),
        throwsFormatException,
      );
    });
  });
}
