import 'package:beloli/core/constants/countries.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('supportedCountries has 12 unique country codes', () {
    expect(supportedCountries.length, 12);
    final codes = supportedCountries.map((c) => c.code).toSet();
    expect(codes, {
      'BJ',
      'RW',
      'CM',
      'CI',
      'CD',
      'GA',
      'KE',
      'CG',
      'SN',
      'SL',
      'UG',
      'ZM',
    });
  });

  test('markets are ordered with Rwanda and Cameroon first', () {
    expect(supportedCountries.map((country) => country.code), [
      'RW',
      'CM',
      'BJ',
      'CI',
      'CD',
      'GA',
      'KE',
      'CG',
      'SN',
      'SL',
      'UG',
      'ZM',
    ]);
  });

  test('all currency codes are 3-letter ISO', () {
    for (final c in supportedCountries) {
      expect(c.currencyCode.length, 3);
      expect(RegExp(r'^[A-Z]{3}$').hasMatch(c.currencyCode), isTrue);
    }
  });

  test('default country is RW', () {
    expect(defaultCountryCode, 'RW');
    final rw = countryByCode(defaultCountryCode);
    expect(rw, isNotNull);
    expect(rw!.currencyCode, 'RWF');
  });

  test('RW and CM preserved', () {
    expect(countryByCode('RW')?.currencyCode, 'RWF');
    expect(countryByCode('CM')?.currencyCode, 'XAF');
  });

  test('rollout currency metadata matches each selected country', () {
    const expected = {
      'RW': 'RWF',
      'CM': 'XAF',
      'KE': 'KES',
      'UG': 'UGX',
      'CD': 'CDF',
      'CI': 'XOF',
      'SN': 'XOF',
      'ZM': 'ZMW',
      'BJ': 'XOF',
      'GA': 'XAF',
      'CG': 'XAF',
      'SL': 'SLE',
    };
    for (final entry in expected.entries) {
      expect(countryByCode(entry.key)?.currencyCode, entry.value);
    }
  });

  test('DR Congo has distinct CDF and USD currency metadata', () {
    expect(countryByCode('CD')?.supportedCurrencies, ['CDF', 'USD']);
    expect(countryByCode('CD')?.decimalPlacesFor('CDF'), 0);
    expect(countryByCode('CD')?.decimalPlacesFor('USD'), 2);
  });

  test('country currency precision matches rollout currency rules', () {
    for (final code in ['RW', 'CM', 'BJ', 'CI', 'CD', 'GA', 'CG', 'SN', 'UG']) {
      expect(countryByCode(code)?.decimalPlaces, 0, reason: code);
    }
    for (final code in ['KE', 'SL', 'ZM']) {
      expect(countryByCode(code)?.decimalPlaces, 2, reason: code);
    }
  });

  test('countryByCode returns null for unknown', () {
    expect(countryByCode('ZZ'), isNull);
  });
}
