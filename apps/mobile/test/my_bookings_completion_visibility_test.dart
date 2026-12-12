import 'package:beloli/features/profile/screens/my_bookings_screen.dart';
import 'package:beloli/shared/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('my_bookings_screen completion visibility', () {
    Future<void> pumpScreen(
      WidgetTester tester, {
      required String status,
    }) async {
      final bookings = [
        {
          'id': 'booking-1',
          'status': status,
          'booking_date': '2026-11-25',
          'booking_time': '10:00',
          'title': 'Test Service',
          'service_location': 'indoor',
          'service_provider_services': {
            'business_name': 'Test Provider',
            'currency': 'RWF',
          },
          'payments': null,
        },
      ];

      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(375, 812),
          builder: (context, child) => ProviderScope(
            overrides: [
              userBookingsProvider.overrideWith((ref) => bookings),
            ],
            child: const MaterialApp(home: MyBookingsScreen()),
          ),
        ),
      );
    }

    testWidgets('shows "Mark as Completed" when status is in_progress', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester, status: 'in_progress');
      expect(find.text('Mark as Completed'), findsOneWidget);
    });

    testWidgets('hides "Mark as Completed" when status is paid', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester, status: 'paid');
      expect(find.text('Mark as Completed'), findsNothing);
    });

    testWidgets('hides "Mark as Completed" when status is pending', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester, status: 'pending');
      expect(find.text('Mark as Completed'), findsNothing);
    });

    testWidgets('hides "Mark as Completed" when status is confirmed', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester, status: 'confirmed');
      expect(find.text('Mark as Completed'), findsNothing);
    });

    testWidgets('hides "Mark as Completed" when status is completed', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester, status: 'completed');
      expect(find.text('Mark as Completed'), findsNothing);
    });

    testWidgets('hides "Mark as Completed" when status is cancelled', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester, status: 'cancelled');
      expect(find.text('Mark as Completed'), findsNothing);
    });
  });
}
