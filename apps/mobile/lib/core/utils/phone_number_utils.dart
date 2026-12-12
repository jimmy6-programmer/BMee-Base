// Shared phone number utilities for E.164 formatting, validation,
// and user-friendly error messages.
//
// Phone-number country handling is independent of the app's product /
// service market country (`countryProvider`). A user may register with a
// phone number from any country regardless of the selected market.
//
// A number entered with an explicit international calling code (a leading
// '+') is preserved and interpreted using its own code — it is never
// silently replaced with the market default (+250 for Rwanda). National
// format input (no leading '+') is interpreted only from an explicitly
// selected calling code; the app never guesses the phone's country from the
// user's physical location or the selected market.
//
// Signup entry (`validateInternational`) requires the user to type the full
// international number, calling code included (e.g. `+1 202 555 0123`,
// `+237 6XX XXX XXX`, `+250 7XX XXX XXX`). The calling code the user types
// is the one that is kept.

/// A country understood for phone-number parsing, keyed by its calling code
/// digits (the country calling code without the leading '+').
class PhoneCountry {
  /// ISO 3166-1 alpha-2 country code.
  final String isoCode;

  /// Display name.
  final String name;

  /// Country calling code digits, without the leading '+' (e.g. '250').
  final String dialingCodeDigits;

  /// Expected number of subscriber digits after the calling code.
  final int subscriberLength;

  /// Valid two-digit subscriber prefixes, or `null` to accept any prefix
  /// for this numbering plan (e.g. NANP / +1).
  final List<String>? validPrefixes;

  const PhoneCountry({
    required this.isoCode,
    required this.name,
    required this.dialingCodeDigits,
    required this.subscriberLength,
    this.validPrefixes,
  });

  /// Calling code with the leading '+' (e.g. '+250').
  String get dialingCode => '+$dialingCodeDigits';
}

/// Countries supported for national-format parsing and validation.
///
/// This is phone configuration only. It does not enable product markets,
/// checkout, or payments, and is independent of `countryProvider`.
const List<PhoneCountry> phoneCountries = <PhoneCountry>[
  PhoneCountry(
    isoCode: 'BJ',
    name: 'Benin',
    dialingCodeDigits: '229',
    subscriberLength: 10,
  ),
  PhoneCountry(
    isoCode: 'RW',
    name: 'Rwanda',
    dialingCodeDigits: '250',
    subscriberLength: 9,
    validPrefixes: <String>['78', '79', '73', '72', '71', '70'],
  ),
  PhoneCountry(
    isoCode: 'CM',
    name: 'Cameroon',
    dialingCodeDigits: '237',
    subscriberLength: 9,
    validPrefixes: <String>[
      '67',
      '65',
      '69',
      '62',
      '68',
      '66',
      '63',
      '61',
      '60',
      '55',
      '56',
      '57',
      '58',
      '59',
    ],
  ),
  PhoneCountry(
    isoCode: 'KE',
    name: 'Kenya',
    dialingCodeDigits: '254',
    subscriberLength: 9,
    validPrefixes: <String>[
      '10',
      '11',
      '70',
      '71',
      '72',
      '73',
      '74',
      '75',
      '76',
      '77',
      '78',
      '79',
    ],
  ),
  PhoneCountry(
    isoCode: 'GA',
    name: 'Gabon',
    dialingCodeDigits: '241',
    subscriberLength: 8,
  ),
  PhoneCountry(
    isoCode: 'CG',
    name: 'Republic of the Congo',
    dialingCodeDigits: '242',
    subscriberLength: 9,
  ),
  PhoneCountry(
    isoCode: 'UG',
    name: 'Uganda',
    dialingCodeDigits: '256',
    subscriberLength: 9,
    validPrefixes: <String>[
      '30',
      '31',
      '32',
      '39',
      '70',
      '71',
      '72',
      '73',
      '74',
      '75',
      '76',
      '77',
      '78',
      '79',
    ],
  ),
  PhoneCountry(
    isoCode: 'TZ',
    name: 'Tanzania',
    dialingCodeDigits: '255',
    subscriberLength: 9,
    validPrefixes: <String>[
      '62',
      '65',
      '67',
      '68',
      '69',
      '71',
      '73',
      '74',
      '75',
      '76',
      '77',
      '78',
      '79',
    ],
  ),
  PhoneCountry(
    isoCode: 'CD',
    name: 'Democratic Republic of the Congo',
    dialingCodeDigits: '243',
    subscriberLength: 9,
    validPrefixes: <String>[
      '80',
      '81',
      '82',
      '83',
      '84',
      '85',
      '86',
      '87',
      '88',
      '89',
      '90',
      '91',
      '92',
      '93',
      '94',
      '95',
      '96',
      '97',
      '98',
      '99',
    ],
  ),
  PhoneCountry(
    isoCode: 'GH',
    name: 'Ghana',
    dialingCodeDigits: '233',
    subscriberLength: 9,
    validPrefixes: <String>[
      '20',
      '23',
      '24',
      '26',
      '27',
      '28',
      '50',
      '54',
      '55',
      '56',
      '57',
      '59',
    ],
  ),
  PhoneCountry(
    isoCode: 'CI',
    name: "Côte d'Ivoire",
    dialingCodeDigits: '225',
    subscriberLength: 10,
    validPrefixes: <String>['01', '05', '07'],
  ),
  PhoneCountry(
    isoCode: 'NG',
    name: 'Nigeria',
    dialingCodeDigits: '234',
    subscriberLength: 10,
    validPrefixes: <String>[
      '70',
      '71',
      '72',
      '73',
      '74',
      '75',
      '76',
      '77',
      '78',
      '79',
      '80',
      '81',
      '82',
      '83',
      '84',
      '85',
      '86',
      '87',
      '88',
      '89',
      '90',
      '91',
    ],
  ),
  PhoneCountry(
    isoCode: 'SN',
    name: 'Senegal',
    dialingCodeDigits: '221',
    subscriberLength: 9,
    validPrefixes: <String>[
      '70',
      '71',
      '72',
      '73',
      '74',
      '75',
      '76',
      '77',
      '78',
      '79',
    ],
  ),
  PhoneCountry(
    isoCode: 'SL',
    name: 'Sierra Leone',
    dialingCodeDigits: '232',
    subscriberLength: 8,
  ),
  PhoneCountry(
    isoCode: 'ZM',
    name: 'Zambia',
    dialingCodeDigits: '260',
    subscriberLength: 9,
    validPrefixes: <String>['76', '77', '95', '96', '97'],
  ),
  PhoneCountry(
    isoCode: 'MW',
    name: 'Malawi',
    dialingCodeDigits: '265',
    subscriberLength: 9,
    validPrefixes: <String>['88', '89', '98', '99'],
  ),
  PhoneCountry(
    isoCode: 'US',
    name: 'United States',
    dialingCodeDigits: '1',
    subscriberLength: 10,
    validPrefixes: null, // NANP numbering plan — do not over-restrict.
  ),
];

/// Look up a supported country by ISO code.
PhoneCountry? countryByIso(String isoCode) {
  for (final country in phoneCountries) {
    if (country.isoCode == isoCode) return country;
  }
  return null;
}

/// Look up the supported country whose calling code is the longest prefix of
/// [digits], or `null` if none matches.
PhoneCountry? countryByDialingDigits(String digits) {
  PhoneCountry? best;
  for (final country in phoneCountries) {
    if (digits.startsWith(country.dialingCodeDigits)) {
      if (best == null ||
          country.dialingCodeDigits.length > best.dialingCodeDigits.length) {
        best = country;
      }
    }
  }
  return best;
}

class PhoneNumberUtils {
  PhoneNumberUtils._();

  /// Format [raw] to E.164.
  ///
  /// Behavior:
  ///   * An explicit leading '+' is preserved and normalized (e.g.
  ///     `+1 415-555-2671` → `+14155552671`). The calling code is never
  ///     overwritten by [countryCode].
  ///   * Digits that already begin with a known calling code (e.g.
  ///     `237671234567`) are formatted with a leading '+'.
  ///   * National format (with or without a leading '0') is only converted
  ///     when [countryCode] is explicitly supplied; the supplied calling
  ///     code is prepended.
  ///
  /// Returns `null` if the number cannot be parsed.
  static String? formatToE164(String raw, {String? countryCode}) {
    if (raw.isEmpty) return null;

    final trimmed = raw.trim();
    if (!RegExp(r'^[+\d\s().-]+$').hasMatch(trimmed)) return null;
    final digitsOnly = trimmed.replaceAll(RegExp(r'\D'), '');

    // Explicit international calling code: preserve it, never overwrite it.
    if (trimmed.startsWith('+')) {
      return '+$digitsOnly';
    }

    // Number already carries a calling code without a leading '+'.
    final codeCountry = countryByDialingDigits(digitsOnly);
    if (codeCountry != null) {
      return '+$digitsOnly';
    }

    // National format: apply only the explicitly selected calling code.
    if (countryCode != null) {
      final country = countryByIso(countryCode);
      if (country == null) return null;
      final subscriber =
          trimmed.startsWith('0') &&
              digitsOnly.length == country.subscriberLength + 1 &&
              country.isoCode != 'CI'
          ? digitsOnly.substring(1)
          : digitsOnly;
      if (subscriber.isEmpty) return null;
      return '+${country.dialingCodeDigits}$subscriber';
    }

    return null;
  }

  /// Validates and normalizes a payment number against the selected market.
  static (String?, String?) validateAndFormatForCountry(
    String raw, {
    required String countryCode,
  }) {
    final country = countryByIso(countryCode);
    if (country == null) {
      return (null, 'Mobile money is not configured for this country.');
    }
    final formatted = formatToE164(raw, countryCode: countryCode);
    if (formatted == null) {
      return (null, 'Please enter a valid ${country.name} phone number.');
    }
    final digits = formatted.substring(1);
    if (!digits.startsWith(country.dialingCodeDigits)) {
      return (
        null,
        'Choose a phone number with the ${country.name} country code '
            '${country.dialingCode}.',
      );
    }
    final subscriber = digits.substring(country.dialingCodeDigits.length);
    if (subscriber.length != country.subscriberLength ||
        !RegExp(r'^\d+$').hasMatch(subscriber)) {
      return (
        null,
        '${country.name} phone numbers must have '
            '${country.subscriberLength} digits after ${country.dialingCode}.',
      );
    }
    if (country.validPrefixes != null &&
        !country.validPrefixes!.contains(subscriber.substring(0, 2))) {
      return (null, 'Please enter a valid ${country.name} mobile number.');
    }
    return (formatted, null);
  }

  /// Validate [raw] and return a friendly error message, or `null` if valid.
  ///
  /// [countryCode] is the ISO code of the country whose calling code applies
  /// to national-format input (no leading '+'). It is independent of the
  /// app's market country. When [raw] already carries an explicit '+'
  /// calling code, [countryCode] is ignored and the number is validated
  /// against its own calling code. A number is never rejected solely because
  /// it belongs to another country.
  static String? validate(String raw, {String? countryCode}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'Please enter a phone number.';
    }

    final formatted = formatToE164(trimmed, countryCode: countryCode);
    if (formatted == null) {
      return 'Please include a valid country code (for example, +1, +237 or +250).';
    }

    final digits = formatted.substring(1); // strip the leading '+'
    final country = countryByDialingDigits(digits);

    if (country == null) {
      // Explicit international code for a country without detailed rules:
      // accept any plausible E.164 number, never reject a foreign country.
      if (digits.length < 6 || digits.length > 15) {
        return 'Please enter a valid phone number.';
      }
      return null;
    }

    final subscriber = digits.substring(country.dialingCodeDigits.length);
    if (subscriber.length != country.subscriberLength) {
      return '${country.name} phone numbers must have '
          '${country.subscriberLength} digits after +${country.dialingCodeDigits}.';
    }

    if (country.validPrefixes != null &&
        !country.validPrefixes!.contains(subscriber.substring(0, 2))) {
      return 'Please enter a valid ${country.name} phone number.';
    }

    return null; // valid
  }

  /// Validate a phone number typed as a full international number and return
  /// the E.164 form, or `null` together with a friendly error message.
  ///
  /// The number must carry its own country calling code with a leading '+'
  /// (e.g. '+1 202 555 0123', '+237 6XX XXX XXX', '+250 7XX XXX XXX').
  /// Surrounding whitespace is trimmed and separators are removed, but the
  /// country calling code is never changed: it is never replaced by the app's
  /// market country (such as '+250'), never inferred from the market country,
  /// and a foreign number is never rejected for being foreign.
  static (String?, String?) validateInternational(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return (null, 'Please enter your phone number.');
    }

    if (!trimmed.startsWith('+')) {
      return (
        null,
        'Please enter your phone number with its country code, '
            'for example +1 202 555 0123.',
      );
    }

    if (trimmed.substring(1).contains('+')) {
      return (
        null,
        'Please enter your phone number with a single country code, '
            'for example +1 202 555 0123.',
      );
    }

    final error = validate(trimmed);
    if (error != null) return (null, error);

    final formatted = formatToE164(trimmed);
    if (formatted == null) {
      return (null, 'Please enter a valid phone number.');
    }

    return (formatted, null);
  }

  /// Validate and return the E.164 formatted number, or `null` with a
  /// friendly error message if invalid.
  static (String?, String?) validateAndFormat(
    String raw, {
    String? countryCode,
  }) {
    final error = validate(raw, countryCode: countryCode);
    if (error != null) return (null, error);
    final formatted = formatToE164(raw, countryCode: countryCode);
    return (formatted, null);
  }

  /// Mask a phone number for debug logging: +250788123456 → +250***456
  static String mask(String? phone) {
    if (phone == null || phone.isEmpty) return '';
    if (phone.length <= 6) return '***';
    return '${phone.substring(0, 4)}***${phone.substring(phone.length - 3)}';
  }
}
