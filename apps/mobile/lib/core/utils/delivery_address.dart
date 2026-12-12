/// Customer delivery address helpers shared by the order and booking flows.
///
/// The address is saved on the `users` profile (`delivery_address`, `city`,
/// `address_notes`) and snapshotted onto the order or booking when it is
/// created, so a later profile change never rewrites where an existing
/// transaction is delivered.
class CustomerDeliveryAddress {
  /// The address line itself.
  final String address;

  /// City, when the profile has one.
  final String? city;

  /// Additional delivery notes, when the profile has them.
  final String? notes;

  const CustomerDeliveryAddress({required this.address, this.city, this.notes});

  /// Address and city on a single line, for display in the app and in the
  /// admin dashboard.
  String get displayLabel {
    final parts = <String>[address];
    final city = this.city;
    if (city != null && city.isNotEmpty) parts.add(city);
    return parts.join(', ');
  }

  /// Whether [value] can be used as a delivery address.
  ///
  /// An empty or whitespace-only value is never a usable address.
  static bool isUsable(String? value) {
    if (value == null) return false;
    return value.trim().isNotEmpty;
  }

  /// Whether an address and city are both present after trimming.
  static bool hasRequiredFields(String? address, String? city) =>
      isUsable(address) && isUsable(city);

  /// Reads the delivery address from a profile map, as returned by
  /// `currentUserProfileProvider`.
  ///
  /// Returns `null` when the profile holds no usable delivery address.
  static CustomerDeliveryAddress? fromProfile(Map<String, dynamic>? profile) {
    if (profile == null) return null;

    final address = (profile['delivery_address'] ?? '').toString().trim();
    if (!isUsable(address)) return null;

    final city = (profile['city'] ?? '').toString().trim();
    final notes = (profile['address_notes'] ?? '').toString().trim();

    return CustomerDeliveryAddress(
      address: address,
      city: city.isEmpty ? null : city,
      notes: notes.isEmpty ? null : notes,
    );
  }

  /// Whether [error] is the server-side "delivery address required" error
  /// raised by the database trigger.
  static bool isMissingAddressError(Object? error) {
    if (error == null) return false;
    return error.toString().toLowerCase().contains(
      'delivery address is required',
    );
  }
}
