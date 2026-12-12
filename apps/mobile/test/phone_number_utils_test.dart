import 'package:beloli/core/utils/phone_number_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PhoneNumberUtils.formatToE164', () {
    test('preserves an explicit US +1 calling code', () {
      expect(PhoneNumberUtils.formatToE164('+1 415-555-2671'), '+14155552671');
    });

    test('preserves an explicit Cameroon +237 calling code', () {
      expect(
        PhoneNumberUtils.formatToE164('+237 671 234 567'),
        '+237671234567',
      );
    });

    test('preserves an explicit Rwanda +250 calling code', () {
      expect(PhoneNumberUtils.formatToE164('+250788123456'), '+250788123456');
    });

    test('does not overwrite +237 with +250 when market country is RW', () {
      expect(
        PhoneNumberUtils.formatToE164('+237671234567', countryCode: 'RW'),
        '+237671234567',
      );
    });

    test('does not overwrite +1 with +250 when market country is RW', () {
      expect(
        PhoneNumberUtils.formatToE164('+14155552671', countryCode: 'RW'),
        '+14155552671',
      );
    });

    test('formats digits that already carry a calling code without +', () {
      expect(PhoneNumberUtils.formatToE164('237671234567'), '+237671234567');
      expect(PhoneNumberUtils.formatToE164('250788123456'), '+250788123456');
      expect(PhoneNumberUtils.formatToE164('14155552671'), '+14155552671');
    });

    test('formats Rwandan national format with explicit RW calling code', () {
      expect(
        PhoneNumberUtils.formatToE164('0788123456', countryCode: 'RW'),
        '+250788123456',
      );
      expect(
        PhoneNumberUtils.formatToE164('788123456', countryCode: 'RW'),
        '+250788123456',
      );
    });

    test(
      'formats Cameroonian national format with explicit CM calling code',
      () {
        expect(
          PhoneNumberUtils.formatToE164('0671234567', countryCode: 'CM'),
          '+237671234567',
        );
      },
    );

    test('formats US national format with explicit US calling code', () {
      expect(
        PhoneNumberUtils.formatToE164('4155552671', countryCode: 'US'),
        '+14155552671',
      );
    });

    test('returns null for empty input', () {
      expect(PhoneNumberUtils.formatToE164(''), isNull);
    });

    test('returns null for national format without a calling code', () {
      expect(PhoneNumberUtils.formatToE164('788123456'), isNull);
    });
  });

  group('PhoneNumberUtils.validate', () {
    test(
      'accepts a valid US number beginning with +1 regardless of market',
      () {
        expect(
          PhoneNumberUtils.validate('+14155552671', countryCode: 'RW'),
          isNull,
        );
        expect(
          PhoneNumberUtils.validate('+14155552671', countryCode: 'CM'),
          isNull,
        );
      },
    );

    test(
      'accepts a valid Cameroon number beginning with +237 regardless of market',
      () {
        expect(
          PhoneNumberUtils.validate('+237671234567', countryCode: 'RW'),
          isNull,
        );
        expect(
          PhoneNumberUtils.validate('+237671234567', countryCode: 'US'),
          isNull,
        );
      },
    );

    test(
      'accepts a valid Rwanda number beginning with +250 regardless of market',
      () {
        expect(
          PhoneNumberUtils.validate('+250788123456', countryCode: 'CM'),
          isNull,
        );
        expect(
          PhoneNumberUtils.validate('+250788123456', countryCode: 'US'),
          isNull,
        );
      },
    );

    test('accepts an unfamiliar international country without rejecting it', () {
      // +44 United Kingdom — not in the supported phone list, but a valid E.164
      // international number must never be rejected solely for being foreign.
      expect(PhoneNumberUtils.validate('+447700900123'), isNull);
    });

    test('rejects empty input', () {
      expect(PhoneNumberUtils.validate(''), isNotNull);
      expect(PhoneNumberUtils.validate('   '), isNotNull);
    });

    test('rejects malformed input', () {
      expect(PhoneNumberUtils.validate('abcdef', countryCode: 'RW'), isNotNull);
      expect(PhoneNumberUtils.validate('12345', countryCode: 'RW'), isNotNull);
      expect(PhoneNumberUtils.validate('not-a-phone'), isNotNull);
    });

    test('rejects national format when no calling code is selected', () {
      // The app must not guess the phone's country from the market/location.
      expect(PhoneNumberUtils.validate('788123456'), isNotNull);
      expect(PhoneNumberUtils.validate('0788123456'), isNotNull);
    });

    test(
      'rejects a national number interpreted under the wrong calling code',
      () {
        // A Rwandan national number must not be accepted as Cameroonian.
        expect(
          PhoneNumberUtils.validate('0788123456', countryCode: 'CM'),
          isNotNull,
        );
      },
    );

    test('validates a Rwandan national number under the RW calling code', () {
      expect(
        PhoneNumberUtils.validate('0788123456', countryCode: 'RW'),
        isNull,
      );
    });

    test(
      'validates a Cameroonian national number under the CM calling code',
      () {
        expect(
          PhoneNumberUtils.validate('0671234567', countryCode: 'CM'),
          isNull,
        );
      },
    );
  });

  group('PhoneNumberUtils.validateAndFormat', () {
    test('returns E.164 and no error for a valid number', () {
      final (formatted, error) = PhoneNumberUtils.validateAndFormat(
        '+237671234567',
      );
      expect(error, isNull);
      expect(formatted, '+237671234567');
    });

    group('PhoneNumberUtils.validateAndFormatForCountry', () {
      const validMobileNumbers = {
        'BJ': '0191234567',
        'GA': '06123456',
        'CG': '061234567',
        'SL': '76123456',
        'RW': '0788123456',
        'CM': '0671234567',
        'KE': '0712345678',
        'UG': '0771234567',
        'CD': '0812345678',
        'CI': '0712345678',
        'SN': '0771234567',
        'ZM': '0971234567',
      };

      test('accepts local formats for all 12 rollout countries', () {
        for (final entry in validMobileNumbers.entries) {
          final (
            formatted,
            error,
          ) = PhoneNumberUtils.validateAndFormatForCountry(
            entry.value,
            countryCode: entry.key,
          );
          expect(error, isNull, reason: entry.key);
          expect(formatted, startsWith('+'), reason: entry.key);
        }
      });

      test('preserves Benin national leading zero in E.164 format', () {
        final (formatted, error) = PhoneNumberUtils.validateAndFormatForCountry(
          validMobileNumbers['BJ']!,
          countryCode: 'BJ',
        );
        expect(error, isNull);
        expect(formatted, '+2290191234567');
      });

      test(
        'accepts international format and rejects a foreign country number',
        () {
          final (
            formatted,
            error,
          ) = PhoneNumberUtils.validateAndFormatForCountry(
            '+254 712 345 678',
            countryCode: 'KE',
          );
          expect(error, isNull);
          expect(formatted, '+254712345678');

          final (
            foreignNumber,
            foreignError,
          ) = PhoneNumberUtils.validateAndFormatForCountry(
            '+250 788 123 456',
            countryCode: 'KE',
          );
          expect(foreignNumber, isNull);
          expect(foreignError, isNotNull);
        },
      );

      test('rejects invalid mobile prefixes and non-numeric characters', () {
        expect(
          PhoneNumberUtils.validateAndFormatForCountry(
            '0123456789',
            countryCode: 'GH',
          ).$1,
          isNull,
        );
        expect(
          PhoneNumberUtils.validateAndFormatForCountry(
            '+254 7AB 345 678',
            countryCode: 'KE',
          ).$1,
          isNull,
        );
      });
    });

    test('returns null and an error for an invalid number', () {
      final (formatted, error) = PhoneNumberUtils.validateAndFormat(
        'abcdef',
        countryCode: 'RW',
      );
      expect(formatted, isNull);
      expect(error, isNotNull);
    });
  });

  group('PhoneNumberUtils.validateInternational', () {
    test('accepts a full US number with its +1 calling code', () {
      final (formatted, error) = PhoneNumberUtils.validateInternational(
        '+1 202 555 0123',
      );
      expect(error, isNull);
      expect(formatted, '+12025550123');
    });

    test('accepts a full Cameroon number with its +237 calling code', () {
      final (formatted, error) = PhoneNumberUtils.validateInternational(
        '+237 671 234 567',
      );
      expect(error, isNull);
      expect(formatted, '+237671234567');
    });

    test('accepts a full Rwanda number with its +250 calling code', () {
      final (formatted, error) = PhoneNumberUtils.validateInternational(
        '+250 788 123 456',
      );
      expect(error, isNull);
      expect(formatted, '+250788123456');
    });

    test('trims surrounding whitespace and strips separators', () {
      final (formatted, error) = PhoneNumberUtils.validateInternational(
        '   +1 (202) 555-0123   ',
      );
      expect(error, isNull);
      expect(formatted, '+12025550123');
    });

    test('keeps the calling code the user typed instead of the market one', () {
      // No market country is involved at all: +1 stays +1 and +237 stays
      // +237, whatever the app's selected market is.
      expect(
        PhoneNumberUtils.validateInternational('+1 202 555 0123').$1,
        '+12025550123',
      );
      expect(
        PhoneNumberUtils.validateInternational('+237 671 234 567').$1,
        '+237671234567',
      );
      expect(
        PhoneNumberUtils.validateInternational('+250 788 123 456').$1,
        '+250788123456',
      );
    });

    test('accepts an international country without detailed rules', () {
      // +44 United Kingdom — foreign numbers are never rejected for being
      // foreign, as long as they are plausible E.164 numbers.
      final (formatted, error) = PhoneNumberUtils.validateInternational(
        '+44 7700 900123',
      );
      expect(error, isNull);
      expect(formatted, '+447700900123');
    });

    test('rejects empty input', () {
      final (formatted, error) = PhoneNumberUtils.validateInternational('');
      expect(formatted, isNull);
      expect(error, isNotNull);

      final (formatted2, error2) = PhoneNumberUtils.validateInternational(
        '    ',
      );
      expect(formatted2, isNull);
      expect(error2, isNotNull);
    });

    test('rejects a number entered without its country code', () {
      final (formatted, error) = PhoneNumberUtils.validateInternational(
        '788123456',
      );
      expect(formatted, isNull);
      expect(error, isNotNull);
    });

    test('rejects a national-format number', () {
      final (formatted, error) = PhoneNumberUtils.validateInternational(
        '0788123456',
      );
      expect(formatted, isNull);
      expect(error, isNotNull);
    });

    test('rejects malformed input', () {
      expect(PhoneNumberUtils.validateInternational('+').$1, isNull);
      expect(PhoneNumberUtils.validateInternational('+abc').$1, isNull);
      expect(PhoneNumberUtils.validateInternational('not-a-phone').$1, isNull);
      expect(PhoneNumberUtils.validateInternational('+1 555').$1, isNull);
    });

    test('rejects more than one country code', () {
      final (formatted, error) = PhoneNumberUtils.validateInternational(
        '++250788123456',
      );
      expect(formatted, isNull);
      expect(error, isNotNull);
    });
  });

  group('PhoneNumberUtils.phoneCountries', () {
    test('includes RW (+250), CM (+237), and US (+1)', () {
      final codes = <String>{};
      for (final country in phoneCountries) {
        codes.add(country.dialingCodeDigits);
      }
      expect(codes, contains('250'));
      expect(codes, contains('237'));
      expect(codes, contains('1'));
    });
  });
}
