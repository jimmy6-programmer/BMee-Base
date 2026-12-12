import 'package:beloli/core/utils/phone_number_utils.dart';

/// How the Mobile Money payment number is chosen at checkout.
enum MobileMoneyPhoneMode {
  /// Reuse the customer contact phone as the payment number.
  sameAsContact,

  /// Use a separate Mobile Money number entered by the customer.
  different,
}

/// Pure checkout phone selection logic shared by service bookings and
/// product orders.
///
/// The contact phone is the number BMee, the service provider, or the delivery
/// team may use to reach the customer. The payment phone is the number a
/// Mobile Money deposit is requested on. They are distinct concepts even when
/// they hold the same value.
class CheckoutPhoneSelection {
  CheckoutPhoneSelection._();

  /// Validate and normalize the customer contact phone.
  ///
  /// Returns the E.164 value and `null` error when valid, or `null` with a
  /// friendly error message. Explicit international numbers keep their own
  /// calling code; national input uses [countryCode].
  static (String?, String?) normalizeContactPhone(
    String raw, {
    required String countryCode,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return (null, 'Enter the phone number we can reach you at.');
    }
    return PhoneNumberUtils.validateAndFormat(
      trimmed,
      countryCode: countryCode,
    );
  }

  /// Validate and normalize the Mobile Money payment phone.
  ///
  /// PawaPay requires a number in the selected market, so this uses the same
  /// country-scoped validation as payment initiation.
  static (String?, String?) normalizePaymentPhone(
    String raw, {
    required String countryCode,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return (null, 'Enter the Mobile Money number to pay with.');
    }
    return PhoneNumberUtils.validateAndFormatForCountry(
      trimmed,
      countryCode: countryCode,
    );
  }

  /// Resolve the payment phone for the selected mode.
  ///
  /// When [mode] is [MobileMoneyPhoneMode.sameAsContact] the (already
  /// validated) contact phone is returned and any previously typed separate
  /// number is ignored. Otherwise the separate number is returned untouched.
  static String resolvePaymentPhone({
    required String contactPhone,
    required MobileMoneyPhoneMode mode,
    required String differentPaymentPhone,
  }) {
    return mode == MobileMoneyPhoneMode.sameAsContact
        ? contactPhone.trim()
        : differentPaymentPhone.trim();
  }
}
