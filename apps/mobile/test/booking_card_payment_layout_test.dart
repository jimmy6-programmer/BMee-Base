import 'package:beloli/features/booking/screens/booking_card_payment_screen.dart';
import 'package:beloli/shared/models/models.dart' as models;
import 'package:beloli/shared/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('card payment layout adapts to compact and large phones', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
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
      ..updateDateTime(DateTime(2026, 10, 22, 10));

    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        builder: (context, child) => ProviderScope(
          overrides: [
            currentBookingProvider.overrideWith((ref) => bookingNotifier),
          ],
          child: const MaterialApp(home: BookingCardPaymentScreen()),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Estimated total'), findsOneWidget);
    expect(find.text('CARD NUMBER'), findsOneWidget);
    expect(find.text('Enter your card details'), findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(430, 932);
    await tester.pump();

    expect(find.text('Estimated total'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
