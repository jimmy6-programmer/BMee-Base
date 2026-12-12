import 'package:beloli/core/utils/product_money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ProductMoney', () {
    test('USD unit price 10.99 keeps cents', () {
      expect(ProductMoney.subtotal(10.99, 1, 'USD'), 10.99);
      expect(ProductMoney.format(10.99, 'USD'), '10.99');
    });

    test('USD quantity subtotal rounds unit price before multiplication', () {
      expect(ProductMoney.subtotal(10.99, 3, 'USD'), 32.97);
      expect(ProductMoney.subtotal(10.995, 2, 'USD'), 22.0);
    });

    test('USD percentage and fixed discounts retain cents', () {
      final subtotal = ProductMoney.subtotal(10.99, 3, 'USD');
      final percentageDiscount = ProductMoney.percentageDiscount(
        subtotal,
        15,
        'USD',
      );
      expect(percentageDiscount, 4.95);
      expect(ProductMoney.total(subtotal, percentageDiscount, 'USD'), 28.02);

      final fixedDiscount = ProductMoney.fixedDiscount(
        2.50,
        3,
        subtotal,
        'USD',
      );
      expect(fixedDiscount, 7.50);
      expect(ProductMoney.total(subtotal, fixedDiscount, 'USD'), 25.47);
    });

    test('additional charges share the same currency precision', () {
      expect(
        ProductMoney.total(10.99, 0, 'USD', additionalCharges: 1.25),
        12.24,
      );
    });

    test('CDF keeps the established whole-unit product behavior', () {
      expect(ProductMoney.decimalPlaces('CDF'), 0);
      expect(ProductMoney.subtotal(10.99, 3, 'CDF'), 33);
      expect(ProductMoney.format(10.99, 'CDF'), '11');
    });

    test('RWF and XAF use whole-unit rounding', () {
      for (final currency in ['RWF', 'XAF']) {
        expect(ProductMoney.decimalPlaces(currency), 0);
        expect(ProductMoney.subtotal(10.99, 2, currency), 22);
      }
    });

    test('KES, SLE, and ZMW retain two decimal places', () {
      for (final currency in ['KES', 'SLE', 'ZMW']) {
        expect(ProductMoney.decimalPlaces(currency), 2);
        expect(ProductMoney.subtotal(10.99, 2, currency), 21.98);
        expect(ProductMoney.format(10.99, currency), '10.99');
      }
    });
  });
}
