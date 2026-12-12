import 'package:beloli/features/booking/screens/booking_summary_screen.dart';
import 'package:beloli/shared/models/models.dart' as models;
import 'package:beloli/shared/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'outdoor fee label wraps and keeps its amount visible on narrow screens',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final service = models.Service(
        id: 'service-1',
        categoryId: 'category-1',
        category: 'Test',
        name: 'Test Service',
        description: '',
        imageUrl: '',
        rating: 5,
        reviewCount: 0,
        duration: const Duration(hours: 1),
      );
      final provider = models.Provider(
        id: 'provider-1',
        name: 'Test Provider',
        imageUrl: '',
        rating: 5,
        reviewCount: 0,
        distance: 0,
        experience: '',
        services: const ['service-1'],
        servicesPrices: [
          models.ProviderService(
            id: 'provider-service-1',
            providerId: 'provider-1',
            serviceId: 'service-1',
            price: 100,
            currency: 'RWF',
            isAvailable: true,
          ),
        ],
        materials: const [],
      );
      final bookingNotifier = CurrentBookingNotifier()
        ..startBooking(service, provider)
        ..updateDateTime(DateTime(2026, 10, 22, 10))
        ..setServiceLocation('outdoor');

      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(375, 812),
          builder: (context, child) => ProviderScope(
            overrides: [
              currentBookingProvider.overrideWith((ref) => bookingNotifier),
              currentUserProfileProvider.overrideWith((ref) async => null),
            ],
            child: const MaterialApp(home: BookingSummaryScreen()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Outdoor service fee (25%)'), findsOneWidget);
      expect(find.text('RWF 25'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
