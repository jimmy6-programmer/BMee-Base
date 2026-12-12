import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// AdminPaymentService
///
/// Admin-only counterpart to the mobile PaymentService. Talks ONLY to the
/// Supabase Edge Functions (which hold the PawaPay secret). The refund endpoint
/// enforces admin privileges server-side, so the caller must be an
/// authenticated admin user.
///
/// Supports:
///   - payment history (platform-wide)
///   - callback audit logs
///   - live payment status (with optional PawaPay refresh)
///   - refund initiation
class AdminPaymentService {
  static final AdminPaymentService _instance = AdminPaymentService._internal();
  factory AdminPaymentService() => _instance;
  AdminPaymentService._internal();

  final _supabase = Supabase.instance.client;

  String get _functionsBaseUrl {
    final fromEnv = dotenv.env['SUPABASE_FUNCTIONS_URL'];
    if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
    final supabaseUrl = dotenv.env['SUPABASE_URL'] ?? '';
    return '${supabaseUrl.replaceAll(RegExp(r'/$'), '')}/functions/v1';
  }

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    'Authorization':
        'Bearer ${_supabase.auth.currentSession?.accessToken ?? ''}',
    'apikey': dotenv.env['SUPABASE_ANON_KEY'] ?? '',
  };

  /// Platform-wide payment history (admin-only RLS).
  Future<List<Map<String, dynamic>>> getPayments({int limit = 100}) async {
    final res = await _supabase
        .from('payments')
        .select(
          '*, bookings(booking_date, services(title)), product_orders(order_number)',
        )
        .order('created_at', ascending: false)
        .limit(limit);
    return List<Map<String, dynamic>>.from(res as List);
  }

  /// Callback audit log (admin-only RLS).
  Future<List<Map<String, dynamic>>> getCallbackLogs({int limit = 100}) async {
    final res = await _supabase
        .from('payment_callbacks')
        .select('*')
        .order('processed_at', ascending: false)
        .limit(limit);
    return List<Map<String, dynamic>>.from(res as List);
  }

  /// Live status for a single payment (optionally refreshed from PawaPay).
  Future<Map<String, dynamic>> getStatus({
    String? reference,
    String? paymentId,
    bool refresh = false,
  }) async {
    final query = <String, String>{
      if (reference != null) 'reference': reference,
      if (paymentId != null) 'paymentId': paymentId,
      if (refresh) 'refresh': 'true',
    };
    final uri = Uri.parse(
      '$_functionsBaseUrl/pawapay-payment-status',
    ).replace(queryParameters: query);
    final res = await http.get(uri, headers: _headers);
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400 || decoded['error'] == true) {
      throw Exception(decoded['message'] ?? 'Failed to load status');
    }
    return decoded;
  }

  /// Initiate a refund via the Edge Function (admin only).
  Future<Map<String, dynamic>> requestRefund({
    required String paymentId,
    required String idempotencyKey,
    double? amount,
  }) async {
    final uri = Uri.parse('$_functionsBaseUrl/pawapay-refund');
    final res = await http.post(
      uri,
      headers: _headers,
      body: jsonEncode({
        'paymentId': paymentId,
        'idempotencyKey': idempotencyKey,
        if (amount != null) 'amount': amount,
      }),
    );
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400 || decoded['error'] == true) {
      throw Exception(decoded['message'] ?? 'Refund failed');
    }
    return decoded;
  }
}
