import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/providers/providers.dart';
import 'delivery_address.dart';

/// Shown when a customer tries to order or book without a delivery address.
const String deliveryAddressRequiredMessage =
    'Add a delivery address to your profile before placing an order or booking a service.';

/// Ensures the signed-in customer has a usable delivery address.
///
/// Returns `true` when the order or booking may continue. When the address is
/// missing, a dialog explains the requirement and offers to open the profile
/// address editor. The editor is pushed on top of the current screen, so the
/// cart and the booking selection are kept; when the user comes back the
/// profile is read again and a freshly saved address lets them continue.
Future<bool> ensureDeliveryAddress(
  BuildContext context,
  WidgetRef ref,
) async {
  if (await _readDeliveryAddress(ref) != null) return true;
  if (!context.mounted) return false;

  final shouldOpenProfile = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Delivery address required'),
          content: const Text(deliveryAddressRequiredMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Add delivery address'),
            ),
          ],
        ),
      ) ??
      false;

  if (!shouldOpenProfile) return false;
  if (!context.mounted) return false;

  await context.push('/edit-profile');
  if (!context.mounted) return false;

  ref.invalidate(currentUserProfileProvider);
  if (await _readDeliveryAddress(ref) != null) return true;

  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text(deliveryAddressRequiredMessage),
      backgroundColor: Colors.red,
    ),
  );
  return false;
}

/// Reads the delivery address from the cached customer profile.
///
/// Returns `null` when the profile is missing, unreadable or holds no usable
/// delivery address.
Future<CustomerDeliveryAddress?> _readDeliveryAddress(WidgetRef ref) async {
  try {
    final profile = await ref.read(currentUserProfileProvider.future);
    return CustomerDeliveryAddress.fromProfile(profile);
  } catch (_) {
    return null;
  }
}
