import 'package:intl/intl.dart';

class ProductMoney {
  ProductMoney._();

  static int decimalPlaces(String currency) =>
      const {'USD', 'KES', 'SLE', 'ZMW'}.contains(currency) ? 2 : 0;

  static int minorUnits(double amount, String currency) {
    final factor = _factor(currency);
    return (amount * factor).round();
  }

  static double round(double amount, String currency) {
    return minorUnits(amount, currency) / _factor(currency);
  }

  static double subtotal(double unitPrice, int quantity, String currency) {
    if (quantity <= 0) {
      throw ArgumentError.value(quantity, 'quantity', 'Must be positive');
    }
    return round(round(unitPrice, currency) * quantity, currency);
  }

  static double percentageDiscount(
    double subtotal,
    double percentage,
    String currency,
  ) {
    return round(subtotal * percentage / 100, currency);
  }

  static double fixedDiscount(
    double discountPerUnit,
    int quantity,
    double subtotal,
    String currency,
  ) {
    if (quantity <= 0) {
      throw ArgumentError.value(quantity, 'quantity', 'Must be positive');
    }
    return round(
      (discountPerUnit * quantity).clamp(0, subtotal).toDouble(),
      currency,
    );
  }

  static double total(
    double subtotal,
    double discount,
    String currency, {
    double additionalCharges = 0,
  }) {
    return round(subtotal - discount + additionalCharges, currency);
  }

  static String format(double amount, String currency) {
    final places = decimalPlaces(currency);
    final pattern = places == 0
        ? '#,##0'
        : '#,##0.${List.filled(places, '0').join()}';
    return NumberFormat(pattern).format(round(amount, currency));
  }

  static int _factor(String currency) {
    var factor = 1;
    for (var i = 0; i < decimalPlaces(currency); i++) {
      factor *= 10;
    }
    return factor;
  }
}
