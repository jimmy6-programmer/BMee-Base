import 'dart:async';
import 'package:beloli/core/utils/phone_number_utils.dart';
import 'package:beloli/core/utils/product_money.dart';
import 'package:beloli/services/payment_service.dart';
import 'package:beloli/services/product_service.dart';
import 'package:flutter/foundation.dart';

/// Result of a shared mobile money payment flow.
class MobileMoneyFlowResult {
  final String parentId;
  final String? paymentReference;
  final String? merchantReference;
  final bool success;
  final bool pending;

  MobileMoneyFlowResult({
    required this.parentId,
    this.paymentReference,
    this.merchantReference,
    required this.success,
    this.pending = false,
  });
}

/// Shared mobile money payment flow for both bookings and product orders.
///
/// This encapsulates the common PawaPay flow so the UI screens stay thin:
///   1. Create the parent record (booking or product order).
///   2. Validate + format the phone number.
///   3. Initiate the PawaPay deposit via the Edge Function.
///   4. Persist and return the reference for cancellable screen-level recovery.
class MobileMoneyPaymentFlow {
  MobileMoneyPaymentFlow._();

  /// Create and initiate a mobile money payment for a product order.
  ///
  /// [createOrder] is invoked first to create the pending order.
  /// The returned order ID is then used for the PawaPay deposit.
  ///
  /// Returns with the saved reference so the screen can offer bounded,
  /// cancellable status recovery independently of callback delivery.
  static Future<MobileMoneyFlowResult> initiateProductPayment({
    required Future<ProductOrderPaymentDetails> Function() createOrder,
    required String rawPhone,
    required String country,
    required String provider,
    required String currency,
    required double expectedAmount,
    required String paymentMethod,
    void Function(String)? onPaymentInitiated,
  }) async {
    debugPrint('[PaymentFlow] Starting product payment flow');
    debugPrint(
      '[PaymentFlow] rawPhone=${PhoneNumberUtils.mask(rawPhone)} country=$country amount=$expectedAmount currency=$currency',
    );

    // 1) Validate phone
    final (
      formattedPhone,
      phoneError,
    ) = PhoneNumberUtils.validateAndFormatForCountry(
      rawPhone,
      countryCode: country,
    );
    if (phoneError != null || formattedPhone == null) {
      debugPrint('[PaymentFlow] Phone validation failed: $phoneError');
      throw Exception(phoneError ?? 'Invalid phone number.');
    }

    debugPrint(
      '[PaymentFlow] formattedPhone=${PhoneNumberUtils.mask(formattedPhone)}',
    );

    // 2) Create pending product order
    final order = await createOrder();
    if (order.currency != currency ||
        order.country != country ||
        order.totalMinorUnits !=
            ProductMoney.minorUnits(expectedAmount, currency)) {
      throw StateError(
        'Persisted order total or currency does not match checkout.',
      );
    }
    debugPrint('[PaymentFlow] Created product order: ${order.id}');

    // 3) Initiate PawaPay deposit
    final initiation = await PaymentService().initiateDeposit(
      productOrderId: order.id,
      phoneNumber: formattedPhone,
      amount: order.totalAmount,
      country: country,
      provider: provider,
      currency: currency,
      paymentMethod: paymentMethod,
    );
    debugPrint(
      '[PaymentFlow] PawaPay deposit initiated: ${initiation.paymentReference}',
    );
    try {
      await PaymentService().savePendingPayment(
        paymentReference: initiation.paymentReference,
        parentId: order.id,
        parentType: 'product_order',
      );
    } catch (error) {
      debugPrint(
        '[PaymentFlow] pending payment persistence failed (${error.runtimeType})',
      );
    }
    onPaymentInitiated?.call(initiation.paymentReference);

    return MobileMoneyFlowResult(
      parentId: order.id,
      paymentReference: initiation.paymentReference,
      merchantReference: initiation.merchantReference,
      success: false,
      pending: true,
    );
  }

  /// Execute the full mobile money payment flow for a booking.
  ///
  /// [createBooking] is invoked first to create the pending booking.
  static Future<MobileMoneyFlowResult> executeBookingPayment({
    required Future<String> Function() createBooking,
    required String rawPhone,
    required String country,
    required String provider,
    required double amount,
    required String currency,
    required String paymentMethod,
    void Function(PaymentUiState)? onStateChange,
    void Function(String)? onPaymentInitiated,
    Duration timeout = const Duration(minutes: 5),
  }) async {
    debugPrint('[PaymentFlow] Starting booking payment flow');
    debugPrint(
      '[PaymentFlow] rawPhone=${PhoneNumberUtils.mask(rawPhone)} country=$country amount=$amount currency=$currency',
    );

    // 1) Validate phone
    final (
      formattedPhone,
      phoneError,
    ) = PhoneNumberUtils.validateAndFormatForCountry(
      rawPhone,
      countryCode: country,
    );
    if (phoneError != null || formattedPhone == null) {
      debugPrint('[PaymentFlow] Phone validation failed: $phoneError');
      throw Exception(phoneError ?? 'Invalid phone number.');
    }

    // 2) Create pending booking
    final bookingId = await createBooking();
    debugPrint('[PaymentFlow] Created booking: $bookingId');

    // 3) Initiate PawaPay deposit
    final initiation = await PaymentService().initiateDeposit(
      bookingId: bookingId,
      phoneNumber: formattedPhone,
      amount: amount,
      country: country,
      provider: provider,
      currency: currency,
      paymentMethod: paymentMethod,
    );
    debugPrint(
      '[PaymentFlow] PawaPay deposit initiated: ${initiation.paymentReference}',
    );
    try {
      await PaymentService().savePendingPayment(
        paymentReference: initiation.paymentReference,
        parentId: bookingId,
        parentType: 'booking',
      );
    } catch (error) {
      debugPrint(
        '[PaymentFlow] pending payment persistence failed (${error.runtimeType})',
      );
    }
    onPaymentInitiated?.call(initiation.paymentReference);

    // 4) Watch payment
    final stream = PaymentService().watchPayment(
      reference: initiation.paymentReference,
      timeout: timeout,
    );

    PaymentUiState finalState = PaymentUiState.idle;
    await for (final state in stream) {
      finalState = state;
      onStateChange?.call(state);
      if (state == PaymentUiState.success) {
        await PaymentService().clearPendingPayment(initiation.paymentReference);
        break;
      }
      if (state == PaymentUiState.failure) {
        await PaymentService().clearPendingPayment(initiation.paymentReference);
        throw Exception('Payment failed. Please try again.');
      }
      if (state == PaymentUiState.cancelled) {
        await PaymentService().clearPendingPayment(initiation.paymentReference);
        throw Exception('Payment was cancelled.');
      }
      if (state == PaymentUiState.timeout) {
        return MobileMoneyFlowResult(
          parentId: bookingId,
          paymentReference: initiation.paymentReference,
          merchantReference: initiation.merchantReference,
          success: false,
          pending: true,
        );
      }
    }

    debugPrint('[PaymentFlow] Payment final state: $finalState');
    return MobileMoneyFlowResult(
      parentId: bookingId,
      paymentReference: initiation.paymentReference,
      merchantReference: initiation.merchantReference,
      success: finalState == PaymentUiState.success,
    );
  }
}
