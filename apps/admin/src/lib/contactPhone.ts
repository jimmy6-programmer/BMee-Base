/**
 * Contact phone resolution for the admin dashboard.
 *
 * The phone shown next to a booking or a product order prioritizes the
 * transaction-specific contact_phone (the number the customer provided at
 * checkout). If that is not available, it falls back to the customer's
 * current profile phone from the users table.
 *
 * Legacy transactions created before the contact_phone column existed have
 * no transaction phone. Those fall back to the profile phone.
 *
 * Empty strings are treated as unavailable to ensure proper fallback.
 */

export interface ContactPhoneFields {
  contact_phone?: string | null;
  contactPhone?: string | null;
}

export interface ProfilePhoneFields {
  phone?: string | null;
}

function clean(value?: string | null): string {
  return (value ?? "").trim();
}

/**
 * Resolves the display phone for a transaction.
 *
 * Priority:
 * 1. Non-empty transaction contact_phone / contactPhone
 * 2. Non-empty profile phone
 * 3. null (caller decides how to render "not provided")
 */
export function resolveContactPhone(
  transaction: ContactPhoneFields | null | undefined,
  profile: ProfilePhoneFields | null | undefined
): string | null {
  const txPhone = clean(
    transaction?.contact_phone ?? transaction?.contactPhone
  );
  if (txPhone.length > 0) return txPhone;

  const profilePhone = clean(profile?.phone);
  if (profilePhone.length > 0) return profilePhone;

  return null;
}