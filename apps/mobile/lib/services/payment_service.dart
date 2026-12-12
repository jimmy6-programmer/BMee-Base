import 'dart:async';
import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/utils/phone_number_utils.dart';

/// Payment status vocabulary returned by the Edge Function.
enum PaymentStatus {
  pending,
  completed,
  failed,
  cancelled,
  expired,
  unknown;

  static PaymentStatus from(String? value) {
    return PaymentStatus.values.firstWhere(
      (e) => e.name == (value ?? 'unknown'),
      orElse: () => PaymentStatus.unknown,
    );
  }
}

/// High-level state machine for the UI: loading, pending (awaiting callback),
/// success, failure, timeout, cancellation.
enum PaymentUiState {
  idle,
  loading,
  pending,
  success,
  failure,
  timeout,
  cancelled,
}

/// Result of an initiated payment.
class PaymentInitiation {
  final String paymentReference;
  final String? merchantReference;
  final String? transactionId;
  final String status;

  PaymentInitiation({
    required this.paymentReference,
    this.merchantReference,
    this.transactionId,
    required this.status,
  });

  factory PaymentInitiation.fromJson(Map<String, dynamic> json) {
    return PaymentInitiation(
      paymentReference: json['paymentReference'] as String,
      merchantReference: json['merchantReference'] as String?,
      transactionId: json['transactionId'] as String?,
      status: (json['status'] as String?) ?? 'pending',
    );
  }
}

/// A payment record returned by the status endpoint.
class PaymentRecord {
  final String id;
  final String? providerReference;
  final String? merchantReference;
  final String? transactionId;
  final String? operator;
  final String? providerStatus;
  final PaymentStatus status;
  final double? amount;
  final String? currency;
  final String operationType;
  final String? parentPaymentId;
  final String? fulfillmentStatus;
  final String? refundStatus;
  final DateTime? updatedAt;

  PaymentRecord({
    required this.id,
    this.providerReference,
    this.merchantReference,
    this.transactionId,
    this.operator,
    this.providerStatus,
    required this.status,
    this.amount,
    this.currency,
    required this.operationType,
    this.parentPaymentId,
    this.fulfillmentStatus,
    this.refundStatus,
    this.updatedAt,
  });

  factory PaymentRecord.fromJson(Map<String, dynamic> json) {
    return PaymentRecord(
      id: json['id'] as String,
      providerReference: json['providerReference'] as String?,
      merchantReference: json['merchantReference'] as String?,
      transactionId: json['transactionId'] as String?,
      operator: json['operator'] as String?,
      providerStatus: json['providerStatus'] as String?,
      status: PaymentStatus.from(json['status'] as String?),
      amount: (json['amount'] as num?)?.toDouble(),
      currency: json['currency'] as String?,
      operationType: (json['operationType'] as String?) ?? 'deposit',
      parentPaymentId: json['parentPaymentId'] as String?,
      fulfillmentStatus: json['fulfillmentStatus'] as String?,
      refundStatus: json['refundStatus'] as String?,
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'] as String)
          : null,
    );
  }
}

class PendingPayment {
  final String paymentReference;
  final String parentId;
  final String parentType;
  final String userId;

  const PendingPayment({
    required this.paymentReference,
    required this.parentId,
    required this.parentType,
    required this.userId,
  });

  factory PendingPayment.fromJson(Map<String, dynamic> json) {
    return PendingPayment(
      paymentReference: json['paymentReference'] as String,
      parentId: json['parentId'] as String,
      parentType: json['parentType'] as String,
      userId: json['userId'] as String,
    );
  }

  Map<String, String> toJson() => {
    'paymentReference': paymentReference,
    'parentId': parentId,
    'parentType': parentType,
    'userId': userId,
  };
}

class PendingPaymentStore {
  static const _storageKey = 'pending_pawapay_payments';

  Future<List<PendingPayment>> load() async {
    final preferences = await SharedPreferences.getInstance();
    final encoded = preferences.getString(_storageKey);
    if (encoded == null) return const [];
    final decoded = jsonDecode(encoded);
    if (decoded is! List) {
      throw const FormatException('Saved pending payments are malformed.');
    }
    return decoded
        .map((value) {
          if (value is! Map<String, dynamic>) {
            throw const FormatException('Saved pending payment is malformed.');
          }
          return PendingPayment.fromJson(value);
        })
        .toList(growable: false);
  }

  Future<void> save(List<PendingPayment> payments) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(
      _storageKey,
      jsonEncode(payments.map((payment) => payment.toJson()).toList()),
    );
    if (!saved) {
      throw StateError('Could not persist the pending payment reference.');
    }
  }
}

class PawaPayDepositOption {
  final String country;
  final String provider;
  final String displayName;
  final String currency;
  final double? minAmount;
  final double? maxAmount;
  final int? decimalPlaces;
  final String? authType;

  const PawaPayDepositOption({
    required this.country,
    required this.provider,
    required this.displayName,
    required this.currency,
    this.minAmount,
    this.maxAmount,
    this.decimalPlaces,
    this.authType,
  });

  String get id => '$provider:$currency';

  factory PawaPayDepositOption.fromJson(
    String country,
    Map<String, dynamic> json,
  ) {
    return PawaPayDepositOption(
      country: country,
      provider: json['provider'] as String,
      displayName: json['displayName'] as String,
      currency: json['currency'] as String,
      minAmount: (json['minAmount'] as num?)?.toDouble(),
      maxAmount: (json['maxAmount'] as num?)?.toDouble(),
      decimalPlaces: json['decimalPlaces'] as int?,
      authType: json['authType'] as String?,
    );
  }
}

class PawaPayCountryConfiguration {
  final String code;
  final String name;
  final List<PawaPayDepositOption> options;

  const PawaPayCountryConfiguration({
    required this.code,
    required this.name,
    required this.options,
  });
}

/// PaymentService
///
/// The ONLY Flutter entry point for PawaPay payments. It never calls PawaPay
/// directly and never holds any PawaPay secret — every financial request is
/// routed through a Supabase Edge Function (server-side), which injects the
/// API key from Supabase Secrets.
///
/// Supported flows:
///   - initiateDeposit(...)  -> booking OR product order
///   - getStatus(...)        -> latest status (optional live refresh)
///   - pollUntilFinal(...)   -> convenience poller that stops on a terminal state
///   - requestRefund(...)    -> admin only, via Edge Function
class PaymentService {
  static const _requestTimeout = Duration(seconds: 35);
  static final PaymentService _instance = PaymentService._internal();
  factory PaymentService() => _instance;
  PaymentService._internal();

  late final _supabase = Supabase.instance.client;
  final _pendingPaymentStore = PendingPaymentStore();
  final Map<String, Future<PaymentRecord>> _statusRequests = {};

  /// Base URL of the Supabase project's Edge Functions.
  /// Reads from .env (SUPABASE_FUNCTIONS_URL). Falls back to the standard
  /// Supabase functions host derived from SUPABASE_URL.
  String get _functionsBaseUrl {
    final fromEnv = dotenv.env['SUPABASE_FUNCTIONS_URL'];
    if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
    final supabaseUrl = dotenv.env['SUPABASE_URL'] ?? '';
    // https://<ref>.supabase.co  ->  https://<ref>.supabase.co/functions/v1
    return '${supabaseUrl.replaceAll(RegExp(r'/$'), '')}/functions/v1';
  }

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    'Authorization':
        'Bearer ${_supabase.auth.currentSession?.accessToken ?? _supabase.auth.currentUser?.id ?? ''}',
    'apikey': dotenv.env['SUPABASE_ANON_KEY'] ?? '',
  };

  Future<Map<String, dynamic>> _invoke(
    String functionName, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    final uri = Uri.parse(
      '$_functionsBaseUrl/$functionName',
    ).replace(queryParameters: query);
    final response =
        await (body == null
                ? http.get(uri, headers: _headers)
                : http.post(uri, headers: _headers, body: jsonEncode(body)))
            .timeout(
              _requestTimeout,
              onTimeout: () => throw TimeoutException(
                'Payment service request timed out.',
                _requestTimeout,
              ),
            );

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400 || decoded['error'] == true) {
      final pawapay = decoded['pawapay'] as Map<String, dynamic>?;
      final failureReason = pawapay?['failureReason'] as Map<String, dynamic>?;
      final message =
          failureReason?['failureMessage'] ??
          decoded['message'] ??
          decoded['error'] ??
          'Request failed';
      throw Exception(message);
    }
    return decoded;
  }

  /// Initiate a deposit for a booking OR a product order.
  Future<PaymentInitiation> initiateDeposit({
    String? bookingId,
    String? productOrderId,
    required String phoneNumber,
    required double amount,
    required String country,
    required String provider,
    String? currency,
    String? paymentMethod,
  }) async {
    debugPrint('PAYMENT_SERVICE: initiateDeposit called');
    debugPrint(
      'PAYMENT_SERVICE: phoneNumber=${PhoneNumberUtils.mask(phoneNumber)} country=$country amount=$amount currency=$currency paymentMethod=$paymentMethod',
    );
    final decoded = await _invoke(
      'pawapay-initiate-payment',
      body: {
        'bookingId': bookingId,
        'productOrderId': productOrderId,
        'phoneNumber': phoneNumber,
        'amount': amount,
        'country': country,
        'provider': provider,
        if (currency != null) 'currency': currency,
        if (paymentMethod != null) 'paymentMethod': paymentMethod,
      },
    );
    debugPrint(
      'PAYMENT_SERVICE: initiateDeposit success reference=${decoded['paymentReference'] ?? decoded['reference'] ?? 'unknown'}',
    );
    return PaymentInitiation.fromJson(decoded);
  }

  /// Loads only deposit providers enabled for this merchant account.
  Future<List<PawaPayCountryConfiguration>> getDepositConfiguration() async {
    final decoded = await _invoke('pawapay-configuration');
    final countries = decoded['countries'];
    if (countries is! List) {
      throw const FormatException('Invalid merchant payment configuration');
    }
    return countries
        .map((entry) {
          if (entry is! Map<String, dynamic>) {
            throw const FormatException(
              'Invalid merchant country configuration',
            );
          }
          final code = entry['code'];
          final name = entry['name'];
          final options = entry['options'];
          if (code is! String || name is! String || options is! List) {
            throw const FormatException(
              'Invalid merchant country configuration',
            );
          }
          return PawaPayCountryConfiguration(
            code: code,
            name: name,
            options: options
                .map((option) {
                  if (option is! Map<String, dynamic>) {
                    throw const FormatException(
                      'Invalid merchant provider configuration',
                    );
                  }
                  return PawaPayDepositOption.fromJson(code, option);
                })
                .toList(growable: false),
          );
        })
        .toList(growable: false);
  }

  /// Fetch the latest payment status. Set [refresh] true to also ask PawaPay
  /// for the live status before returning.
  Future<PaymentRecord> getStatus({
    String? reference,
    String? paymentId,
    bool refresh = false,
  }) {
    final requestKey = '${reference ?? paymentId}:$refresh';
    final pendingRequest = _statusRequests[requestKey];
    if (pendingRequest != null) return pendingRequest;

    final request = _getStatus(
      reference: reference,
      paymentId: paymentId,
      refresh: refresh,
    ).whenComplete(() => _statusRequests.remove(requestKey));
    _statusRequests[requestKey] = request;
    return request;
  }

  Future<PaymentRecord> _getStatus({
    String? reference,
    String? paymentId,
    required bool refresh,
  }) async {
    debugPrint(
      'PAYMENT_SERVICE getStatus: invoking pawapay-payment-status reference=$reference refresh=$refresh',
    );
    final decoded = await _invoke(
      'pawapay-payment-status',
      query: {
        if (reference != null) 'reference': reference,
        if (paymentId != null) 'paymentId': paymentId,
        if (refresh) 'refresh': 'true',
      },
    );
    debugPrint(
      'PAYMENT_SERVICE getStatus: edge function returned status=${decoded['status']} id=${decoded['id']}',
    );
    return PaymentRecord.fromJson(decoded);
  }

  /// Read the payment status directly from the `payments` table via Supabase,
  /// bypassing the Edge Function. Used as a fallback when the Edge Function
  /// is unreachable or returns an error, so the payment screen doesn't hang
  /// forever on "Processing your payment…".
  Future<PaymentStatus> readPaymentStatusDirectly(String reference) async {
    try {
      debugPrint(
        'PAYMENT_SERVICE direct DB read: payments.provider_reference = $reference',
      );
      final data = await _supabase
          .from('payments')
          .select('status')
          .eq('provider_reference', reference)
          .maybeSingle();
      if (data == null || data.isEmpty) {
        debugPrint(
          'PAYMENT_SERVICE direct DB read: no payment row found for $reference',
        );
        return PaymentStatus.unknown;
      }
      final status = data['status'] as String?;
      debugPrint('PAYMENT_SERVICE direct DB read: status = $status');
      return PaymentStatus.from(status);
    } catch (error, stack) {
      debugPrint('PAYMENT_SERVICE direct DB read failed: $error\n$stack');
      return PaymentStatus.unknown;
    }
  }

  Future<void> savePendingPayment({
    required String paymentReference,
    required String parentId,
    required String parentType,
  }) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) {
      throw StateError(
        'Cannot save a pending payment without an authenticated user.',
      );
    }
    final pending = await _pendingPaymentStore.load();
    final updated = [
      ...pending.where(
        (payment) => payment.paymentReference != paymentReference,
      ),
      PendingPayment(
        paymentReference: paymentReference,
        parentId: parentId,
        parentType: parentType,
        userId: userId,
      ),
    ];
    await _pendingPaymentStore.save(updated);
  }

  Future<List<PendingPayment>> getSavedPendingPayments({
    String? parentType,
  }) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return const [];
    final pending = await _pendingPaymentStore.load();
    return pending
        .where(
          (payment) =>
              payment.userId == userId &&
              (parentType == null || payment.parentType == parentType),
        )
        .toList(growable: false);
  }

  Future<void> clearPendingPayment(String paymentReference) async {
    try {
      final pending = await _pendingPaymentStore.load();
      final updated = pending
          .where((payment) => payment.paymentReference != paymentReference)
          .toList(growable: false);
      await _pendingPaymentStore.save(updated);
    } catch (error) {
      debugPrint(
        'PAYMENT_SERVICE: could not clear local payment reference (${error.runtimeType})',
      );
    }
  }

  Future<void> reconcileSavedPayments() async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return;

    late final List<PendingPayment> pending;
    try {
      pending = await _pendingPaymentStore.load();
    } catch (error) {
      debugPrint(
        'PAYMENT_SERVICE: could not load saved payment references (${error.runtimeType})',
      );
      return;
    }
    for (final payment in pending.where((item) => item.userId == userId)) {
      try {
        final record = await getStatus(
          reference: payment.paymentReference,
          refresh: true,
        );
        // Screens consume completed references to finish their local navigation
        // and order confirmation after an app restart.
        if (record.status == PaymentStatus.failed ||
            record.status == PaymentStatus.cancelled ||
            record.status == PaymentStatus.expired) {
          await clearPendingPayment(payment.paymentReference);
        }
      } catch (error) {
        debugPrint(
          'PAYMENT_SERVICE: startup status reconciliation failed (${error.runtimeType})',
        );
      }
    }
  }

  /// Admin-only refund through the Edge Function.
  Future<Map<String, dynamic>> requestRefund({
    required String paymentId,
    required String idempotencyKey,
    double? amount,
  }) async {
    return _invoke(
      'pawapay-refund',
      body: {
        'paymentId': paymentId,
        'idempotencyKey': idempotencyKey,
        if (amount != null) 'amount': amount,
      },
    );
  }

  /// Poll the payment status until it reaches a terminal state or [timeout]
  /// elapses. Emits a UI state the screen can render directly.
  ///
  /// Returns the final PaymentRecord (or throws on timeout).
  Stream<PaymentUiState> pollUntilFinal({
    required String reference,
    Duration timeout = const Duration(minutes: 5),
    Duration interval = const Duration(seconds: 5),
  }) async* {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      final record = await getStatus(reference: reference, refresh: true);
      switch (record.status) {
        case PaymentStatus.completed:
          yield PaymentUiState.success;
          return;
        case PaymentStatus.failed:
          yield PaymentUiState.failure;
          return;
        case PaymentStatus.cancelled:
          yield PaymentUiState.cancelled;
          return;
        case PaymentStatus.expired:
          yield PaymentUiState.failure;
          return;
        case PaymentStatus.pending:
        case PaymentStatus.unknown:
          yield PaymentUiState.pending;
      }
      if (DateTime.now().isAfter(deadline)) {
        yield PaymentUiState.timeout;
        return;
      }
      await Future.delayed(interval);
    }
  }

  /// Realtime watcher: emits a [PaymentUiState] whenever the payment row with
  /// the given provider [reference] changes in Supabase. This is preferred over
  /// polling — the callback handler updates the row and the client reacts
  /// instantly, even if the app was closed and reopened (re-arms on reconnect).
  ///
  /// Falls back to polling if Realtime is unavailable.
  ///
  /// Debug logging is emitted at every stage so a hung payment screen can be
  /// diagnosed (subscription established, payload received, state transitions,
  /// poll results).
  Stream<PaymentUiState> watchPayment({
    required String reference,
    Duration timeout = const Duration(minutes: 5),
    Duration fallbackInterval = const Duration(seconds: 4),
  }) {
    const debug = true;
    void log(String message, [Object? error, StackTrace? stack]) {
      if (!debug) return;
      final prefix = 'PAYMENT_SERVICE watchPayment[$reference]';
      var text = '$prefix $message';
      if (error != null) {
        text += '\n  error: $error';
      }
      if (stack != null) {
        text += '\n  stack: $stack';
      }
      debugPrint(text);
    }

    final controller = StreamController<PaymentUiState>();
    final deadline = DateTime.now().add(timeout);
    StreamSubscription? rtSub;
    Timer? pollTimer;
    bool closed = false;
    bool pollInFlight = false;

    void finish(PaymentUiState state) {
      if (closed) return;
      closed = true;
      log('finish -> $state');
      controller.add(state);
      controller.close();
      rtSub?.cancel();
      pollTimer?.cancel();
    }

    void emitFromStatus(String? status) {
      if (closed) return;
      final s = PaymentStatus.from(status);
      log('emitFromStatus: raw=$status mapped=${s.name}');
      switch (s) {
        case PaymentStatus.completed:
          finish(PaymentUiState.success);
          break;
        case PaymentStatus.failed:
          finish(PaymentUiState.failure);
          break;
        case PaymentStatus.cancelled:
          finish(PaymentUiState.cancelled);
          break;
        case PaymentStatus.expired:
          finish(PaymentUiState.failure);
          break;
        default:
          controller.add(PaymentUiState.pending);
          log('emitted PaymentUiState.pending (non-terminal)');
          if (DateTime.now().isAfter(deadline)) {
            finish(PaymentUiState.timeout);
          }
      }
    }

    // --- Immediate one-time status check (catches race condition where the
    // payment already reached a terminal state between initiation and the
    // Realtime subscription being established) ---
    Future<PaymentStatus> statusWithFallback() async {
      const maxAttempts = 3;
      Object? lastError;
      for (var attempt = 0; attempt < maxAttempts; attempt++) {
        if (attempt > 0) {
          await Future.delayed(
            Duration(milliseconds: 200 * (1 << (attempt - 1))),
          );
        }
        try {
          final record = await getStatus(reference: reference, refresh: true);
          log(
            'status check result: status=${record.status.name} id=${record.id}',
          );
          return record.status;
        } catch (error, stack) {
          lastError = error;
          log(
            'Edge Function status check failed, falling back to direct DB read',
            error,
            stack,
          );
        }
      }
      final directStatus = await readPaymentStatusDirectly(reference);
      log('direct DB read result: status=${directStatus.name}');
      if (directStatus != PaymentStatus.unknown) return directStatus;
      log('status reads remained unknown after retries', lastError);
      return PaymentStatus.unknown;
    }

    Future<void> immediateStatusCheck() async {
      try {
        log('immediate status check');
        final status = await statusWithFallback();
        emitFromStatus(status.name);
      } catch (error, stack) {
        log('immediate status check failed', error, stack);
        // Not fatal — Realtime + polling will take over.
      }
    }

    Future<void> runFirstPoll() async {
      await Future.delayed(Duration.zero);
      if (closed) return;
      pollInFlight = true;
      try {
        log('first immediate poll');
        final status = await statusWithFallback();
        emitFromStatus(status.name);
      } catch (error) {
        log('first immediate poll failed', error);
      } finally {
        pollInFlight = false;
      }
    }

    try {
      log('establishing Realtime subscription on payments table');
      log('filter: provider_reference = $reference, primaryKey: [id]');
      rtSub = _supabase
          .from('payments')
          .stream(primaryKey: ['id'])
          .eq('provider_reference', reference)
          .map((rows) => rows.isNotEmpty ? rows.first : null)
          .listen(
            (row) {
              log(
                'Realtime payload received: ${row == null ? 'null' : row.toString()}',
              );
              if (closed) return;
              if (row != null) {
                log('Realtime row status: ${row['status']}');
                emitFromStatus(row['status'] as String?);
              } else if (DateTime.now().isAfter(deadline)) {
                log('Realtime row null and deadline passed -> timeout');
                finish(PaymentUiState.timeout);
              }
            },
            onError: (Object error, StackTrace stackTrace) {
              log('Realtime watch error', error, stackTrace);
            },
          );
      log('Realtime subscription established');
    } catch (_) {
      log('Realtime subscription setup failed, relying on polling');
      rtSub = null;
    }

    // Run the immediate status check without blocking stream emission.
    unawaited(immediateStatusCheck());

    // Fallback / safety-net polling in case Realtime misses the event.
    // The first poll fires immediately so a terminal state is detected
    // within a fraction of a second even if Realtime is silent.
    if (!closed) {
      pollTimer = Timer.periodic(fallbackInterval, (_) async {
        if (closed || pollInFlight) return;
        if (DateTime.now().isAfter(deadline)) {
          log('polling deadline passed -> timeout');
          finish(PaymentUiState.timeout);
          return;
        }
        pollInFlight = true;
        try {
          log('polling status check');
          final status = await statusWithFallback();
          log('poll result: status=${status.name}');
          emitFromStatus(status.name);
        } catch (error) {
          log('payment status poll failed', error);
          if (DateTime.now().isAfter(deadline)) {
            finish(PaymentUiState.timeout);
          }
        } finally {
          pollInFlight = false;
        }
      });
      // Fire the first poll immediately instead of waiting one interval.
      unawaited(runFirstPoll());
    }

    controller.onCancel = () {
      log('stream cancelled by listener');
      closed = true;
      rtSub?.cancel();
      pollTimer?.cancel();
    };

    return controller.stream;
  }
}
