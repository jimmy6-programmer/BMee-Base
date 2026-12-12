import 'dart:async';

import 'package:beloli/features/products/screens/product_checkout_screen.dart';
import 'package:beloli/services/payment_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lottie/lottie.dart';

const _pendingProductPayment = PendingPayment(
  paymentReference: 'product-deposit-reference',
  parentId: 'product-order-reference',
  parentType: 'product_order',
  userId: 'user-reference',
);

PaymentRecord _record(PaymentStatus status) => PaymentRecord(
  id: 'payment-record',
  status: status,
  operationType: 'deposit',
);

PaymentRecord _recordWithFulfillment(
  PaymentStatus status, {
  required String fulfillmentStatus,
}) => PaymentRecord(
  id: 'payment-record',
  status: status,
  operationType: 'deposit',
  fulfillmentStatus: fulfillmentStatus,
);

GoRouter _router(Widget screen) => GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(path: '/', builder: (context, state) => screen),
    GoRoute(
      path: '/product-orders',
      builder: (context, state) => const Text('product orders'),
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('restores and watches a saved product-order payment', (
    tester,
  ) async {
    var streamCancelled = false;
    final states = StreamController<PaymentUiState>(
      onCancel: () => streamCancelled = true,
    );
    String? watchedReference;
    final screen = ProductCheckoutScreen(
      productId: 'product-id',
      mode: 'buy-now',
      loadPendingPayments: () async => [_pendingProductPayment],
      watchPayment: (reference) {
        watchedReference = reference;
        return states.stream;
      },
    );
    final router = _router(screen);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();
    await tester.pump();

    expect(watchedReference, _pendingProductPayment.paymentReference);
    expect(find.text('Processing your payment…'), findsOneWidget);
    expect(
      find.text(
        'Please wait while we confirm your payment with the mobile money provider.',
      ),
      findsOneWidget,
    );
    expect(find.byType(LottieBuilder), findsOneWidget);
    expect(find.text('Check payment status'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const SizedBox.shrink());
    expect(streamCancelled, isTrue);
  });

  testWidgets('product payment screen adapts to compact and large phones', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final states = StreamController<PaymentUiState>();
    final router = _router(
      ProductCheckoutScreen(
        productId: 'product-id',
        mode: 'buy-now',
        loadPendingPayments: () async => [_pendingProductPayment],
        watchPayment: (_) => states.stream,
      ),
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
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

  testWidgets('pending remains recoverable after a status timeout', (
    tester,
  ) async {
    final screen = ProductCheckoutScreen(
      productId: 'product-id',
      mode: 'buy-now',
      loadPendingPayments: () async => [_pendingProductPayment],
      watchPayment: (_) => Stream.value(PaymentUiState.timeout),
      checkPaymentStatus: (reference) async {
        expect(reference, _pendingProductPayment.paymentReference);
        return _record(PaymentStatus.pending);
      },
      clearPendingPayment: (_) async {},
    );
    final router = _router(screen);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'We haven’t received confirmation yet. Your payment may still be processing—please check before trying again.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Check payment status'));
    await tester.pumpAndSettle();

    expect(find.text('Check payment status'), findsOneWidget);
    expect(find.text('product orders'), findsNothing);
    await tester.tap(find.text('Leave safely'));
    await tester.pumpAndSettle();
    expect(find.text('product orders'), findsOneWidget);
  });

  testWidgets('status-service failure retains reference for a manual retry', (
    tester,
  ) async {
    var statusChecks = 0;
    final screen = ProductCheckoutScreen(
      productId: 'product-id',
      mode: 'buy-now',
      loadPendingPayments: () async => [_pendingProductPayment],
      watchPayment: (_) => Stream.value(PaymentUiState.timeout),
      checkPaymentStatus: (_) async {
        statusChecks++;
        if (statusChecks == 1) throw TimeoutException('offline');
        return _record(PaymentStatus.pending);
      },
      clearPendingPayment: (_) async {},
    );
    final router = _router(screen);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check payment status'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'We haven’t received confirmation yet. Your payment may still be processing—please check before trying again.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Check payment status'));
    await tester.pumpAndSettle();
    expect(statusChecks, 2);
    expect(find.text('Check payment status'), findsOneWidget);
  });

  testWidgets('successful watch checks the exact payment reference', (
    tester,
  ) async {
    String? checkedReference;
    final router = _router(
      ProductCheckoutScreen(
        productId: 'product-id',
        mode: 'buy-now',
        loadPendingPayments: () async => [_pendingProductPayment],
        watchPayment: (_) => Stream.value(PaymentUiState.success),
        checkPaymentStatus: (reference) async {
          checkedReference = reference;
          return _recordWithFulfillment(
            PaymentStatus.completed,
            fulfillmentStatus: 'out_of_stock',
          );
        },
        clearPendingPayment: (_) async {},
      ),
    );

    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(checkedReference, _pendingProductPayment.paymentReference);
    expect(find.text('Payment received'), findsOneWidget);
    expect(
      find.text(
        'Your payment was received, but the item is no longer available. A refund is being processed.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('disposing checkout cancels its active payment watcher', (
    tester,
  ) async {
    var streamCancelled = false;
    final states = StreamController<PaymentUiState>(
      onCancel: () => streamCancelled = true,
    );
    final router = _router(
      ProductCheckoutScreen(
        productId: 'product-id',
        mode: 'buy-now',
        loadPendingPayments: () async => [_pendingProductPayment],
        watchPayment: (_) => states.stream,
      ),
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());

    expect(streamCancelled, isTrue);
  });

  testWidgets(
    'successful watch with null fulfillment does not crash',
    (tester) async {
      // Simulates the database already showing payment status = completed but
      // fulfillmentStatus not yet set. The screen must receive success and
      // attempt completion instead of staying stuck on "Processing your payment…".
      final router = _router(
        ProductCheckoutScreen(
          productId: 'product-id',
          mode: 'buy-now',
          loadPendingPayments: () async => [_pendingProductPayment],
          watchPayment: (_) => Stream.value(PaymentUiState.success),
          checkPaymentStatus: (reference) async {
            expect(reference, _pendingProductPayment.paymentReference);
            return PaymentRecord(
              id: 'payment-record',
              status: PaymentStatus.completed,
              operationType: 'deposit',
              fulfillmentStatus: null,
            );
          },
          clearPendingPayment: (_) async {},
        ),
      );

      await tester.pumpWidget(
        ProviderScope(child: MaterialApp.router(routerConfig: router)),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
      // Let the retry loop's delayed timers (up to 3 x 1s) complete so no
      // timers are pending when the widget is disposed.
      await tester.pump(const Duration(seconds: 5));

      expect(find.text('Payment received'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
