import 'package:flutter/material.dart';

import '../../services/payment_service.dart';

class PawaPayOperatorSelector extends StatelessWidget {
  final List<PawaPayDepositOption> options;
  final String? selectedId;
  final ValueChanged<PawaPayDepositOption?> onChanged;
  final bool isLoading;
  final Object? error;
  final VoidCallback? onRetry;

  const PawaPayOperatorSelector({
    super.key,
    required this.options,
    required this.selectedId,
    required this.onChanged,
    required this.isLoading,
    this.error,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: LinearProgressIndicator(),
      );
    }
    if (error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Mobile-money availability could not be verified. Please try again.',
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      );
    }
    if (options.isEmpty) {
      return const Text(
        'No mobile-money operator is enabled for this country and currency on the merchant account.',
      );
    }

    return DropdownButtonFormField<String>(
      initialValue: options.any((option) => option.id == selectedId)
          ? selectedId
          : options.length == 1
          ? options.single.id
          : null,
      decoration: const InputDecoration(
        labelText: 'Mobile-money operator',
        border: OutlineInputBorder(),
      ),
      hint: const Text('Select operator'),
      items: options
          .map(
            (option) => DropdownMenuItem(
              value: option.id,
              child: Text('${option.displayName} (${option.currency})'),
            ),
          )
          .toList(growable: false),
      onChanged: (id) {
        for (final option in options) {
          if (option.id == id) {
            onChanged(option);
            return;
          }
        }
        onChanged(null);
      },
    );
  }
}
