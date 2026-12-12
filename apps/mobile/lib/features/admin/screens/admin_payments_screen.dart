import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../services/admin_payment_service.dart';
import '../../../shared/providers/providers.dart';
import '../../../core/utils/refund_idempotency.dart';

/// Admin payments dashboard.
///
/// Provides: payment history, per-payment status, refund initiation, and a
/// link to the callback logs. All data flows through the Supabase Edge
/// Functions — the PawaPay API key never leaves the server.
class AdminPaymentsScreen extends ConsumerStatefulWidget {
  const AdminPaymentsScreen({super.key});

  @override
  ConsumerState<AdminPaymentsScreen> createState() =>
      _AdminPaymentsScreenState();
}

class _AdminPaymentsScreenState extends ConsumerState<AdminPaymentsScreen> {
  List<Map<String, dynamic>> _payments = [];
  bool _loading = true;
  String? _error;
  String _query = '';
  String? _statusFilter; // null = all

  final List<String> _statusOptions = [
    'all',
    'pending',
    'completed',
    'failed',
    'cancelled',
    'expired',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _payments = await AdminPaymentService().getPayments(limit: 200);
      _error = null;
    } catch (e) {
      _error = e.toString();
    } finally {
      setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> get _filtered {
    final q = _query.trim().toLowerCase();
    return _payments.where((p) {
      if (_statusFilter != null &&
          _statusFilter != 'all' &&
          p['status'] != _statusFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      final hay = [
        p['provider_reference'] ?? '',
        p['merchant_reference'] ?? '',
        p['transaction_id'] ?? '',
        p['bookings']?['services']?['title'] ?? '',
        p['product_orders']?['order_number'] ?? '',
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  Color _statusColor(String? status) {
    switch (status) {
      case 'completed':
        return Colors.green;
      case 'failed':
      case 'expired':
        return Colors.red;
      case 'pending':
        return Colors.orange;
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Payments',
          style: AppFonts.poppins(fontWeight: FontWeight.w600),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.webhook_rounded),
            tooltip: 'Callback logs',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const AdminCallbackLogsScreen(),
              ),
            ),
          ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                TextField(
                  decoration: const InputDecoration(
                    hintText:
                        'Search reference, merchant ref, transaction, name…',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _statusOptions.map((s) {
                      final selected = (_statusFilter ?? 'all') == s;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(s.toUpperCase()),
                          selected: selected,
                          onSelected: (_) => setState(() => _statusFilter = s),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text('Error: $_error'))
                : filtered.isEmpty
                ? const Center(child: Text('No payments found'))
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final p = filtered[i];
                      final amount = (p['amount'] as num?)?.toDouble() ?? 0;
                      final currency = p['currency'] ?? '';
                      final op = p['operation_type'] ?? 'deposit';
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: _statusColor(
                              p['status'],
                            ).withValues(alpha: 0.15),
                            child: Icon(
                              Icons.payment,
                              color: _statusColor(p['status']),
                            ),
                          ),
                          title: Text(
                            '$currency ${amount.toStringAsFixed(2)}',
                            style: AppFonts.poppins(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            '${op.toUpperCase()} • ref: ${p['provider_reference'] ?? '-'}\n'
                            'merchant: ${p['merchant_reference'] ?? '-'}\n'
                            '${p['bookings']?['services']?['title'] ?? p['product_orders']?['order_number'] ?? '—'}',
                          ),
                          trailing: Chip(
                            label: Text(
                              (p['status'] ?? 'pending').toUpperCase(),
                            ),
                            backgroundColor: _statusColor(
                              p['status'],
                            ).withValues(alpha: 0.15),
                            labelStyle: TextStyle(
                              color: _statusColor(p['status']),
                            ),
                          ),
                          onTap: () => _showDetails(p),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  void _showDetails(Map<String, dynamic> p) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PaymentDetailSheet(payment: p),
    );
  }
}

class _PaymentDetailSheet extends ConsumerStatefulWidget {
  final Map<String, dynamic> payment;
  const _PaymentDetailSheet({required this.payment});

  @override
  ConsumerState<_PaymentDetailSheet> createState() =>
      _PaymentDetailSheetState();
}

class _PaymentDetailSheetState extends ConsumerState<_PaymentDetailSheet> {
  bool _busy = false;

  Future<void> _refund() async {
    setState(() => _busy = true);
    try {
      final paymentId = widget.payment['id'] as String;
      final idempotencyKey = await RefundIdempotency.keyFor(
        paymentId: paymentId,
      );
      await AdminPaymentService().requestRefund(
        paymentId: paymentId,
        idempotencyKey: idempotencyKey,
      );
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Refund initiated'),
            backgroundColor: Colors.green,
          ),
        );
        ref.invalidate(currentUserProfileProvider);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Refund failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.payment;
    final canRefund =
        p['operation_type'] == 'deposit' && p['status'] == 'completed';
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
        left: 20,
        right: 20,
        top: 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Payment Details',
            style: AppFonts.poppins(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          _row('Status', p['status']),
          _row('Operation', p['operation_type']),
          _row('Amount', '${p['currency']} ${p['amount']}'),
          _row('Reference', p['provider_reference'] ?? '-'),
          _row('Merchant Ref', p['merchant_reference'] ?? '-'),
          _row('Transaction', p['transaction_id'] ?? '-'),
          _row('Operator', p['operator'] ?? '-'),
          _row('Provider Status', p['provider_status'] ?? '-'),
          _row('Parent Payment', p['parent_payment_id'] != null ? 'yes' : '-'),
          _row('Country', p['country'] ?? '-'),
          _row('Created', p['created_at'] ?? '-'),
          const SizedBox(height: 16),
          if (canRefund)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _busy ? null : _refund,
                icon: const Icon(Icons.replay_rounded),
                label: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Initiate Refund'),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              ),
            ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AdminCallbackLogsScreen(
                    providerReference: p['provider_reference'] as String?,
                  ),
                ),
              ),
              icon: const Icon(Icons.history_rounded),
              label: const Text('View callback history'),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _row(String label, String? value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        SizedBox(
          width: 110,
          child: Text(label, style: const TextStyle(color: Colors.grey)),
        ),
        Expanded(
          child: Text(
            value ?? '-',
            style: AppFonts.poppins(fontWeight: FontWeight.w500),
          ),
        ),
      ],
    ),
  );
}

/// Callback audit logs screen (admin only).
class AdminCallbackLogsScreen extends ConsumerStatefulWidget {
  final String? providerReference;
  const AdminCallbackLogsScreen({super.key, this.providerReference});

  @override
  ConsumerState<AdminCallbackLogsScreen> createState() =>
      _AdminCallbackLogsScreenState();
}

class _AdminCallbackLogsScreenState
    extends ConsumerState<AdminCallbackLogsScreen> {
  List<Map<String, dynamic>> _logs = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _logs = await AdminPaymentService().getCallbackLogs(limit: 200);
      if (widget.providerReference != null) {
        _logs = _logs
            .where((l) => l['provider_reference'] == widget.providerReference)
            .toList();
      }
    } catch (e) {
      _logs = [];
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.providerReference != null
              ? 'Callbacks: ${widget.providerReference}'
              : 'Callback Logs',
          style: AppFonts.poppins(fontWeight: FontWeight.w600),
        ),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _logs.isEmpty
          ? const Center(child: Text('No callbacks received'))
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: _logs.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final log = _logs[i];
                final ts = log['processed_at'];
                return Card(
                  child: ListTile(
                    title: Text(
                      '${log['operation_type']?.toUpperCase()} • ${log['status'] ?? '-'}',
                    ),
                    subtitle: Text(
                      'ref: ${log['provider_reference'] ?? '-'}\n'
                      '${ts != null ? DateFormat('yyyy-MM-dd HH:mm').format(DateTime.parse(ts)) : ''}',
                    ),
                    trailing: log['signature_valid'] == false
                        ? const Icon(
                            Icons.warning_amber_rounded,
                            color: Colors.orange,
                          )
                        : const Icon(
                            Icons.check_circle_outline,
                            color: Colors.green,
                          ),
                  ),
                );
              },
            ),
    );
  }
}
