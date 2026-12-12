import 'package:beloli/features/products/screens/product_checkout_screen.dart';
import 'package:beloli/services/payment_service.dart';
import 'package:beloli/shared/models/models.dart';
import 'package:beloli/shared/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'delivery address wraps without checkout overflow on narrow screens',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const deliveryAddress =
          'Apartment 204, 18 Long Residential Boulevard, Kigali, Rwanda';
      final product = Product(
        id: 'product-1',
        name: 'Test Product',
        price: 1000,
        stockQuantity: 1,
      );

      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(375, 812),
          builder: (context, child) => ProviderScope(
            overrides: [
              productDetailProvider(
                product.id,
              ).overrideWith((ref) async => product),
              currentUserProfileProvider.overrideWith(
                (ref) async => {
                  'delivery_address': deliveryAddress,
                  'city': 'Kigali',
                },
              ),
            ],
            child: const MaterialApp(
              home: ProductCheckoutScreen(
                productId: 'product-1',
                loadPendingPayments: _noPendingPayments,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Delivery'), findsOneWidget);
      expect(find.text('$deliveryAddress, Kigali'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<List<PendingPayment>> _noPendingPayments() async => const [];
