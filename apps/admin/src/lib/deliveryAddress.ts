/**
 * Delivery address helpers for the admin dashboard.
 *
 * The address shown next to a booking or a product order is the snapshot
 * stored on the transaction itself, never the customer's current profile
 * address: a later profile change must not rewrite where an existing
 * transaction is delivered.
 *
 * Legacy transactions created before the snapshot existed have no address.
 * Those are reported as "Address not available" instead of falling back to
 * the profile address, which would claim a delivery address that was never
 * recorded.
 */

export const ADDRESS_NOT_AVAILABLE = "Address not available";

export interface DeliveryAddressFields {
  delivery_address?: string | null;
  delivery_city?: string | null;
  delivery_notes?: string | null;
}

function clean(value?: string | null): string {
  return (value ?? "").trim();
}

/**
 * Formats the delivery address of a transaction.
 *
 * Returns ADDRESS_NOT_AVAILABLE when the transaction has no address.
 */
export function formatDeliveryAddress(row: DeliveryAddressFields | null | undefined): string {
  const address = clean(row?.delivery_address);
  if (!address) return ADDRESS_NOT_AVAILABLE;

  const city = clean(row?.delivery_city);
  return city ? `${address}, ${city}` : address;
}

/**
 * Formats the delivery notes of a transaction, or null when there are none.
 */
export function formatDeliveryNotes(row: DeliveryAddressFields | null | undefined): string | null {
  const notes = clean(row?.delivery_notes);
  return notes ? notes : null;
}
