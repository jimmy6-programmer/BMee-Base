import 'dart:async';

import 'package:beloli/features/products/screens/product_checkout_screen.dart';
import 'package:beloli/services/product_service.dart';
import 'package:beloli/shared/models/models.dart';
import 'package:beloli/shared/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final product = Product(
    id: 'product-1',
    name: 'Test Product',
    price: 10000,
    stockQuantity: 5,
    currency: 'RWF',
    isDiscountActive: true,
    discountType: 'percentage',
    discountValue: 10,
    promoCode: 'SAVE',
  );

  testWidgets('newer quantity validation wins over an older response', (
    tester,
  ) async {
    final validator = _FakePromoCodeValidator();
    await _pumpCheckout(tester, product, validator, mode: 'buy-now');
    await _applyPromoCode(tester);

    await _invokeGestureDetector(tester, find.byIcon(Icons.add));
    await tester.pump();

    expect(validator.quantities, [1, 2]);
    expect(find.text('Applying promo code...'), findsOneWidget);
    expect(find.text('-RWF 1,000'), findsNothing);

    validator.complete(1, 2000);
    await tester.pump();
    expect(find.text('-RWF 2,000'), findsOneWidget);

    validator.complete(0, 1000);
    await tester.pump();
    expect(find.text('-RWF 2,000'), findsOneWidget);
    expect(find.text('RWF 18,000'), findsOneWidget);
  });

  testWidgets('buy-now quantity changes revalidate an applied promo', (
    tester,
  ) async {
    final validator = _FakePromoCodeValidator();
    await _pumpCheckout(tester, product, validator, mode: 'buy-now');
    await _applyPromoCode(tester);
    validator.complete(0, 1000);
    await tester.pump();

    expect(find.text('-RWF 1,000'), findsOneWidget);

    await _invokeGestureDetector(tester, find.byIcon(Icons.add));
    await tester.pump();
    expect(validator.quantities, [1, 2]);
    expect(find.text('Applying promo code...'), findsOneWidget);

    validator.complete(1, 2000);
    await tester.pump();
    expect(find.text('-RWF 2,000'), findsOneWidget);
    expect(find.text('RWF 18,000'), findsOneWidget);
  });

  testWidgets('removing a pending promo ignores its late response', (
    tester,
  ) async {
    final validator = _FakePromoCodeValidator();
    await _pumpCheckout(tester, product, validator, mode: 'buy-now');
    await _applyPromoCode(tester);

    final removeButton = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Remove'),
    );
    removeButton.onPressed!();
    await tester.pump();
    expect(find.text('Applying promo code...'), findsNothing);

    validator.complete(0, 1000);
    await tester.pump();
    expect(find.text('SAVE applied'), findsNothing);
    expect(find.text('-RWF 1,000'), findsNothing);
    expect(find.text('RWF 10,000'), findsNWidgets(3));
  });

  testWidgets('checkout is disabled while the promo preview is pending', (
    tester,
  ) async {
    final validator = _FakePromoCodeValidator();
    await _pumpCheckout(tester, product, validator, mode: 'buy-now');
    await _applyPromoCode(tester);

    final placeOrderButton = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Place Order'),
    );
    expect(placeOrderButton.onPressed, isNull);
  });

  testWidgets('changing products invalidates a pending promo response', (
    tester,
  ) async {
    final validator = _FakePromoCodeValidator();
    final otherProduct = Product(
      id: 'product-2',
      name: 'Other Product',
      price: 20000,
      stockQuantity: 5,
      currency: 'RWF',
    );
    final container = ProviderContainer(
      overrides: [
        productDetailProvider(product.id).overrideWith((ref) async => product),
        productDetailProvider(
          otherProduct.id,
        ).overrideWith((ref) async => otherProduct),
        currentUserProfileProvider.overrideWith((ref) async => null),
        pawaPayDepositConfigurationProvider.overrideWith((ref) async => []),
      ],
    );
    addTearDown(container.dispose);
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Widget checkout(Product selectedProduct) => ScreenUtilInit(
      designSize: const Size(375, 812),
      builder: (context, child) => MaterialApp(
        home: ProductCheckoutScreen(
          productId: selectedProduct.id,
          mode: 'buy-now',
          promoCodeValidator: validator,
          loadPendingPayments: () async => const [],
        ),
      ),
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: checkout(product)),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await _applyPromoCode(tester);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: checkout(otherProduct),
      ),
    );
    await tester.pump();
    validator.complete(0, 1000);
    await tester.pump();

    expect(find.text('SAVE applied'), findsNothing);
    expect(find.text('-RWF 1,000'), findsNothing);
    expect(find.text('RWF 20,000'), findsNWidgets(3));
  });

  testWidgets('cart quantity changes revalidate an applied promo', (
    tester,
  ) async {
    final validator = _FakePromoCodeValidator();
    final container = ProviderContainer(
      overrides: [
        productDetailProvider(product.id).overrideWith((ref) async => product),
        currentUserProfileProvider.overrideWith((ref) async => null),
        pawaPayDepositConfigurationProvider.overrideWith((ref) async => []),
        cartProvider.overrideWith((ref) {
          return CartNotifier()..addItem(product);
        }),
      ],
    );
    addTearDown(container.dispose);

    await _pumpCheckout(tester, product, validator, container: container);
    await _applyPromoCode(tester);
    validator.complete(0, 1000);
    await tester.pump();

    container.read(cartProvider.notifier).updateQuantity(product.id, 2);
    await tester.pump();
    expect(validator.quantities, [1, 2]);
    expect(find.text('Applying promo code...'), findsOneWidget);

    validator.complete(1, 2000);
    await tester.pump();
    expect(find.text('-RWF 2,000'), findsOneWidget);
    expect(find.text('RWF 18,000'), findsOneWidget);
  });
}

Future<void> _pumpCheckout(
  WidgetTester tester,
  Product product,
  ProductPromoCodeValidator validator, {
  String mode = 'cart',
  ProviderContainer? container,
}) async {
  tester.view.physicalSize = const Size(375, 812);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final app = ScreenUtilInit(
    designSize: const Size(375, 812),
    builder: (context, child) => MaterialApp(
      home: ProductCheckoutScreen(
        productId: product.id,
        mode: mode,
        promoCodeValidator: validator,
        loadPendingPayments: () async => const [],
      ),
    ),
  );
  await tester.pumpWidget(
    container == null
        ? ProviderScope(
            overrides: [
              productDetailProvider(
                product.id,
              ).overrideWith((ref) async => product),
              currentUserProfileProvider.overrideWith((ref) async => null),
              pawaPayDepositConfigurationProvider.overrideWith(
                (ref) async => [],
              ),
            ],
            child: app,
          )
        : UncontrolledProviderScope(container: container, child: app),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _applyPromoCode(WidgetTester tester) async {
  final promoField = find.byWidgetPredicate(
    (widget) =>
        widget is TextField &&
        widget.decoration?.hintText == 'Enter promo code',
  );
  await tester.ensureVisible(promoField);
  await tester.pump(const Duration(milliseconds: 500));
  await tester.enterText(promoField, 'SAVE');
  tester.testTextInput.hide();
  await tester.pump();
  tester
      .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Apply'))
      .onPressed!
      .call();
  await tester.pump();
}

Future<void> _invokeGestureDetector(
  WidgetTester tester,
  Finder descendant,
) async {
  tester
      .widget<GestureDetector>(
        find
            .ancestor(of: descendant, matching: find.byType(GestureDetector))
            .first,
      )
      .onTap!
      .call();
  await tester.pump();
}

class _FakePromoCodeValidator implements ProductPromoCodeValidator {
  final List<int> quantities = [];
  final List<Completer<Map<String, dynamic>?>> _responses = [];

  @override
  Future<Map<String, dynamic>?> validateProductPromoCode(
    String productId,
    String promoCode, {
    int quantity = 1,
  }) {
    quantities.add(quantity);
    final response = Completer<Map<String, dynamic>?>();
    _responses.add(response);
    return response.future;
  }

  void complete(int requestIndex, double discountAmount) {
    _responses[requestIndex].complete({
      'is_valid': true,
      'discount_amount': discountAmount,
    });
  }
}
