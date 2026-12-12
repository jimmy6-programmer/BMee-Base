import 'dart:async';

import 'package:beloli/features/booking/screens/booking_mobile_money_screen.dart';
import 'package:beloli/services/payment_service.dart';
import 'package:beloli/shared/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _pendingPayment = PendingPayment(
  paymentReference: 'deposit-reference',
  parentId: 'booking-reference',
  parentType: 'booking',
  userId: 'user-reference',
);

PaymentRecord _record(PaymentStatus status) => PaymentRecord(
  id: 'payment-record',
  status: status,
  operationType: 'deposit',
);

GoRouter _router(Widget screen) => GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(path: '/', builder: (context, state) => screen),
    GoRoute(
      path: '/booking/confirmation',
      builder: (context, state) =>
          Text('confirmed:${state.uri.queryParameters['bookingId']}'),
    ),
    GoRoute(
      path: '/blank',
      builder: (context, state) => const SizedBox.shrink(),
    ),
  ],
);

Widget _testApp(GoRouter router) {
  return ProviderScope(
    overrides: [
      currentBookingProvider.overrideWith((ref) => CurrentBookingNotifier()),
      currentUserProfileProvider.overrideWith((ref) async => null),
      countryProvider.overrideWith((ref) => CountryNotifier()),
      pawaPayDepositConfigurationProvider.overrideWith((ref) async => []),
    ],
    child: MaterialApp.router(routerConfig: router),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('restores and watches a saved booking payment', (tester) async {
    final states = StreamController<PaymentUiState>();
    String? watchedReference;
    final screen = BookingMobileMoneyScreen(
      loadPendingPayments: () async => [_pendingPayment],
      watchPayment: (reference) {
        watchedReference = reference;
        return states.stream;
      },
      clearPendingPayment: (_) async {},
    );
    final router = _router(screen);

    await tester.pumpWidget(_testApp(router));
    await tester.pump();
    await tester.pump();

    expect(watchedReference, _pendingPayment.paymentReference);
    expect(find.text('Processing your payment…'), findsOneWidget);
    expect(
      find.text(
        'Please wait while we confirm your payment with the mobile money provider.',
      ),
      findsOneWidget,
    );
    await states.close();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('processing screen fits compact and large phone viewports', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final states = StreamController<PaymentUiState>();
    final screen = BookingMobileMoneyScreen(
      loadPendingPayments: () async => [_pendingPayment],
      watchPayment: (_) => states.stream,
      clearPendingPayment: (_) async {},
    );
    final router = _router(screen);

    await tester.pumpWidget(_testApp(router));
    await tester.pump();
    await tester.pump();

    expect(find.text('Processing your payment…'), findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(430, 932);
    await tester.pump();
    expect(find.text('Processing your payment…'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await states.close();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shows a clear failed-payment state after the watcher fails', (
    tester,
  ) async {
    final screen = BookingMobileMoneyScreen(
      loadPendingPayments: () async => [_pendingPayment],
      watchPayment: (_) => Stream.value(PaymentUiState.failure),
      clearPendingPayment: (_) async {},
    );
    final router = _router(screen);

    await tester.pumpWidget(_testApp(router));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.text('Payment not completed'), findsOneWidget);
    expect(
      find.text(
        'The payment could not be completed. You can safely try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Leave safely'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'manual check with no in-memory booking retains pending after timeout',
    (tester) async {
      var statusChecks = 0;
      final screen = BookingMobileMoneyScreen(
        loadPendingPayments: () async => [_pendingPayment],
        watchPayment: (_) => Stream.value(PaymentUiState.timeout),
        checkPaymentStatus: (reference) async {
          expect(reference, _pendingPayment.paymentReference);
          statusChecks++;
          return _record(PaymentStatus.pending);
        },
        clearPendingPayment: (_) async {},
      );
      final router = _router(screen);

      await tester.pumpWidget(_testApp(router));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'We haven’t received confirmation yet. Your payment may still be processing—please check before trying again.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Check payment status'));
      await tester.pumpAndSettle();

      expect(statusChecks, 1);
      expect(
        find.text(
          'We haven’t received confirmation yet. Your payment may still be processing—please check before trying again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Check payment status'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'manual check confirms restored payment without in-memory booking',
    (tester) async {
      final screen = BookingMobileMoneyScreen(
        loadPendingPayments: () async => [_pendingPayment],
        watchPayment: (_) => Stream.value(PaymentUiState.timeout),
        checkPaymentStatus: (_) async => _record(PaymentStatus.completed),
        clearPendingPayment: (_) async {},
      );
      final router = _router(screen);

      await tester.pumpWidget(_testApp(router));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check payment status'));
      await tester.pumpAndSettle();

      expect(find.text('confirmed:booking-reference'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('does not navigate until server-confirmed success', (
    tester,
  ) async {
    var streamCancelled = false;
    final states = StreamController<PaymentUiState>(
      onCancel: () => streamCancelled = true,
    );
    final screen = BookingMobileMoneyScreen(
      loadPendingPayments: () async => [_pendingPayment],
      watchPayment: (_) => states.stream,
      clearPendingPayment: (_) async {},
    );
    final router = _router(screen);

    await tester.pumpWidget(_testApp(router));
    await tester.pump();
    await tester.pump();
    states.add(PaymentUiState.pending);
    await tester.pump();
    expect(find.text('confirmed:booking-reference'), findsNothing);

    states.add(PaymentUiState.success);
    final closeStream = states.close();
    await tester.pump();
    await tester.pump();
    expect(find.text('confirmed:booking-reference'), findsOneWidget);
    expect(streamCancelled, isTrue);

    await closeStream;
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('disposal cancels the active payment status stream', (
    tester,
  ) async {
    var streamCancelled = false;
    final states = StreamController<PaymentUiState>(
      onCancel: () => streamCancelled = true,
    );
    final screen = BookingMobileMoneyScreen(
      loadPendingPayments: () async => [_pendingPayment],
      watchPayment: (_) => states.stream,
      clearPendingPayment: (_) async {},
    );
    final router = _router(screen);

    await tester.pumpWidget(_testApp(router));
    await tester.pump();
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());

    expect(streamCancelled, isTrue);
  });
}
