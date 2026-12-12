import 'package:beloli/core/utils/refund_idempotency.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('reuses the refund key after loading preferences again', () async {
    final first = await RefundIdempotency.keyFor(paymentId: 'payment-1');
    SharedPreferences.setMockInitialValues({
      'pawapay_refund_idempotency_payment-1_full': first,
    });
    final retry = await RefundIdempotency.keyFor(paymentId: 'payment-1');

    expect(retry, first);
  });

  test('uses distinct keys for different payments or refund amounts', () async {
    final fullRefund = await RefundIdempotency.keyFor(paymentId: 'payment-1');
    final otherPayment = await RefundIdempotency.keyFor(paymentId: 'payment-2');
    final partialRefund = await RefundIdempotency.keyFor(
      paymentId: 'payment-1',
      amount: 12.5,
    );

    expect(otherPayment, isNot(fullRefund));
    expect(partialRefund, isNot(fullRefund));
    expect(partialRefund, isNot(otherPayment));
  });
}
