import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class RefundIdempotency {
  static Future<String> keyFor({
    required String paymentId,
    double? amount,
  }) async {
    final amountKey = amount == null ? 'full' : amount.toStringAsFixed(3);
    final storageKey =
        'pawapay_refund_idempotency_${Uri.encodeComponent(paymentId)}_$amountKey';
    final preferences = await SharedPreferences.getInstance();
    final existing = preferences.getString(storageKey);
    if (existing != null) return existing;

    final key = const Uuid().v4();
    await preferences.setString(storageKey, key);
    return key;
  }
}
