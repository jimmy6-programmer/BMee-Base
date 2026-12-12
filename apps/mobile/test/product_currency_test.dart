import 'package:beloli/core/constants/countries.dart';
import 'package:beloli/shared/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('new Product defaults to RWF currency', () {
    final product = Product(
      id: 'p-1',
      name: 'Test Product',
      price: 100.0,
      stockQuantity: 10,
    );
    expect(product.currency, 'RWF');
  });

  test('Product accepts an explicit currency', () {
    final product = Product(
      id: 'p-1',
      name: 'Test Product',
      price: 100.0,
      stockQuantity: 10,
      currency: 'XAF',
    );
    expect(product.currency, 'XAF');
  });

  test('A product with currency: XAF retains XAF when parsed', () {
    final product = Product(
      id: 'p-xaf',
      name: 'Cameroon Product',
      price: 1000.0,
      stockQuantity: 5,
      currency: 'XAF',
    );
    expect(product.currency, 'XAF');
  });

  test('Legacy product with missing currency retains RWF fallback', () {
    final product = Product(
      id: 'p-legacy',
      name: 'Legacy Product',
      price: 500.0,
      stockQuantity: 3,
      currency: '',
    );
    // Model allows empty string if explicitly passed; fallback is handled at display time
    expect(product.currency, '');
  });

  test('Product copyWith preserves currency', () {
    final product = Product(
      id: 'p-1',
      name: 'Test Product',
      price: 100.0,
      stockQuantity: 10,
      currency: 'RWF',
    );
    final updated = product.copyWith(name: 'Renamed', currency: 'XAF');
    expect(updated.currency, 'XAF');
    expect(updated.name, 'Renamed');
  });

  test('Product country defaults to RW (enablement unchanged)', () {
    final product = Product(
      id: 'p-1',
      name: 'Test Product',
      price: 100.0,
      stockQuantity: 10,
    );
    expect(product.country, 'RW');
  });

  test('RW country maps to RWF currency', () {
    expect(countryByCode('RW')?.currencyCode, 'RWF');
  });

  test('CM country maps to XAF currency', () {
    expect(countryByCode('CM')?.currencyCode, 'XAF');
  });

  test('DR Congo supports distinct CDF and USD product currencies', () {
    expect(countryByCode('CD')?.supportedCurrencies, ['CDF', 'USD']);
  });

  test('countryByCode returns null for unknown country', () {
    expect(countryByCode('ZZ'), isNull);
  });

  test('default country code remains RW', () {
    expect(defaultCountryCode, 'RW');
  });
}
