import 'package:beloli/core/utils/delivery_address.dart';
import 'package:beloli/shared/services/service_location_pricing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CustomerDeliveryAddress', () {
    test('reads saved address, city, and optional notes from profile', () {
      final address = CustomerDeliveryAddress.fromProfile({
        'delivery_address': '  10 Main Street  ',
        'city': ' Kigali ',
        'address_notes': '  Blue gate ',
      });

      expect(address?.address, '10 Main Street');
      expect(address?.city, 'Kigali');
      expect(address?.notes, 'Blue gate');
    });

    test('accepts a transaction-specific address and city', () {
      expect(
        CustomerDeliveryAddress.hasRequiredFields(
          'Different delivery location',
          'Huye',
        ),
        isTrue,
      );
    });

    test('requires non-empty address and city but not notes', () {
      expect(CustomerDeliveryAddress.hasRequiredFields('', 'Kigali'), isFalse);
      expect(
        CustomerDeliveryAddress.hasRequiredFields('Main Street', '  '),
        isFalse,
      );
      expect(
        CustomerDeliveryAddress.hasRequiredFields('Main Street', 'Kigali'),
        isTrue,
      );
    });

    test('does not treat a missing saved profile address as usable', () {
      expect(
        CustomerDeliveryAddress.fromProfile({
          'delivery_address': '  ',
          'city': 'Kigali',
        }),
        isNull,
      );
    });
  });

  group('service location pricing', () {
    test('does not add a surcharge for indoor bookings', () {
      expect(
        calculateServiceLocationSurcharge(
          serviceLocation: 'indoor',
          basePrice: 100,
        ),
        0,
      );
    });

    test('adds 25 percent for outdoor bookings', () {
      expect(
        calculateServiceLocationSurcharge(
          serviceLocation: 'outdoor',
          basePrice: 100,
        ),
        25,
      );
    });
  });
}
