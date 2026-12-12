import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:beloli/services/payment_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('pending payment reference survives service recreation', () async {
    SharedPreferences.setMockInitialValues({});
    const pending = PendingPayment(
      paymentReference: 'deposit-test-id',
      parentId: 'booking-test-id',
      parentType: 'booking',
      userId: 'user-test-id',
    );

    await PendingPaymentStore().save([pending]);
    final restored = await PendingPaymentStore().load();

    expect(restored, hasLength(1));
    expect(restored.single.paymentReference, pending.paymentReference);
    expect(restored.single.parentId, pending.parentId);
    expect(restored.single.parentType, pending.parentType);
    expect(restored.single.userId, pending.userId);
  });

  test('product order reference survives app restart', () async {
    SharedPreferences.setMockInitialValues({});
    const pending = PendingPayment(
      paymentReference: 'product-deposit-test-id',
      parentId: 'product-order-test-id',
      parentType: 'product_order',
      userId: 'user-test-id',
    );

    await PendingPaymentStore().save([pending]);
    final restored = await PendingPaymentStore().load();

    expect(restored, hasLength(1));
    expect(restored.single.paymentReference, pending.paymentReference);
    expect(restored.single.parentId, pending.parentId);
    expect(restored.single.parentType, 'product_order');
  });

  test(
    'payment records expose server-side order fulfillment and refund state',
    () {
      final payment = PaymentRecord.fromJson({
        'id': 'payment-test-id',
        'status': 'completed',
        'operationType': 'deposit',
        'fulfillmentStatus': 'out_of_stock',
        'refundStatus': 'initiated',
      });

      expect(payment.status, PaymentStatus.completed);
      expect(payment.fulfillmentStatus, 'out_of_stock');
      expect(payment.refundStatus, 'initiated');
    },
  );

  test('readPaymentStatusDirectly degrades gracefully without Supabase init', () async {
    final service = PaymentService();
    final status = await service.readPaymentStatusDirectly('some-reference');
    expect(status, PaymentStatus.unknown);
  });
}
