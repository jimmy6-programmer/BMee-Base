/// Centralized, backward-compatible country and currency configuration.
///
/// Public market metadata. Payment availability is always supplied separately
/// by the authenticated server-side pawaPay active-configuration endpoint.
class CountryConfig {
  const CountryConfig({
    required this.code,
    required this.name,
    required this.currencyCode,
    this.additionalCurrencyCodes = const <String>[],
    required this.currencySymbol,
    required this.dialingCode,
    required this.decimalPlaces,
    this.additionalCurrencyDecimalPlaces = const <String, int>{},
  });

  /// ISO 3166-1 alpha-2 country code.
  final String code;

  /// Display name.
  final String name;

  /// ISO 4217 currency code.
  final String currencyCode;

  /// Additional currencies supported by this country, when applicable.
  final List<String> additionalCurrencyCodes;

  /// All static currency metadata for this country. Payment eligibility is
  /// still decided by the server-side active configuration.
  List<String> get supportedCurrencies => <String>[
    currencyCode,
    ...additionalCurrencyCodes,
  ];

  /// Currency symbol used for display.
  final String currencySymbol;

  /// International dialing code, including leading '+'.
  final String dialingCode;

  /// Number of decimal places for the currency.
  final int decimalPlaces;

  /// Precision for any additional supported currencies.
  final Map<String, int> additionalCurrencyDecimalPlaces;

  int decimalPlacesFor(String currency) {
    if (currency == currencyCode) return decimalPlaces;
    return additionalCurrencyDecimalPlaces[currency] ?? 0;
  }
}

/// The rollout markets. This list does not imply merchant-account enablement.
const List<CountryConfig> supportedCountries = <CountryConfig>[
  CountryConfig(
    code: 'RW',
    name: 'Rwanda',
    currencyCode: 'RWF',
    currencySymbol: 'RWF',
    dialingCode: '+250',
    decimalPlaces: 0,
  ),
  CountryConfig(
    code: 'CM',
    name: 'Cameroon',
    currencyCode: 'XAF',
    currencySymbol: 'XAF',
    dialingCode: '+237',
    decimalPlaces: 0,
  ),
  CountryConfig(
    code: 'BJ',
    name: 'Benin',
    currencyCode: 'XOF',
    currencySymbol: 'XOF',
    dialingCode: '+229',
    decimalPlaces: 0,
  ),
  CountryConfig(
    code: 'CI',
    name: 'Côte d’Ivoire',
    currencyCode: 'XOF',
    currencySymbol: 'XOF',
    dialingCode: '+225',
    decimalPlaces: 0,
  ),
  CountryConfig(
    code: 'CD',
    name: 'DR Congo',
    currencyCode: 'CDF',
    additionalCurrencyCodes: <String>['USD'],
    additionalCurrencyDecimalPlaces: <String, int>{'USD': 2},
    currencySymbol: 'CDF',
    dialingCode: '+243',
    decimalPlaces: 0,
  ),
  CountryConfig(
    code: 'GA',
    name: 'Gabon',
    currencyCode: 'XAF',
    currencySymbol: 'XAF',
    dialingCode: '+241',
    decimalPlaces: 0,
  ),
  CountryConfig(
    code: 'KE',
    name: 'Kenya',
    currencyCode: 'KES',
    currencySymbol: 'KSh',
    dialingCode: '+254',
    decimalPlaces: 2,
  ),
  CountryConfig(
    code: 'CG',
    name: 'Republic of the Congo',
    currencyCode: 'XAF',
    currencySymbol: 'XAF',
    dialingCode: '+242',
    decimalPlaces: 0,
  ),
  CountryConfig(
    code: 'SN',
    name: 'Senegal',
    currencyCode: 'XOF',
    currencySymbol: 'XOF',
    dialingCode: '+221',
    decimalPlaces: 0,
  ),
  CountryConfig(
    code: 'SL',
    name: 'Sierra Leone',
    currencyCode: 'SLE',
    currencySymbol: 'SLE',
    dialingCode: '+232',
    decimalPlaces: 2,
  ),
  CountryConfig(
    code: 'UG',
    name: 'Uganda',
    currencyCode: 'UGX',
    currencySymbol: 'UGX',
    dialingCode: '+256',
    decimalPlaces: 0,
  ),
  CountryConfig(
    code: 'ZM',
    name: 'Zambia',
    currencyCode: 'ZMW',
    currencySymbol: 'ZMW',
    dialingCode: '+260',
    decimalPlaces: 2,
  ),
];

CountryConfig? countryByCode(String code) {
  for (final c in supportedCountries) {
    if (c.code == code) return c;
  }
  return null;
}

const String defaultCountryCode = 'RW';
