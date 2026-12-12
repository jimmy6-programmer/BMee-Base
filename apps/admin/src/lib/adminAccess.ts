export const ADMIN_ACCESS_DENIED_MESSAGE =
  "Access denied. This portal is restricted to administrators.";

export const VERIFY_FAILED_MESSAGE = "Access denied. Unable to verify administrator access.";

export const ADMIN_DENIAL_STORAGE_KEY = "bmee_admin_access_denied_reason";

export const ADMIN_REVALIDATION_INTERVAL_MS = 5 * 60 * 1000;

export const ADMIN_REVALIDATION_DEDUPE_MS = 30 * 1000;

export function getSessionStorage(): Storage | null {
  try {
    if (typeof window !== "undefined" && window.sessionStorage) {
      return window.sessionStorage;
    }
  } catch {
    // ignore unavailable storage
  }
  return null;
}

export function storeAdminDenialReason(reason: string): void {
  const storage = getSessionStorage();
  if (!storage) return;
  try {
    storage.setItem(ADMIN_DENIAL_STORAGE_KEY, reason);
  } catch {
    // ignore storage failures
  }
}

export function consumeAdminDenialReason(): string | null {
  const storage = getSessionStorage();
  if (!storage) return null;
  try {
    const reason = storage.getItem(ADMIN_DENIAL_STORAGE_KEY);
    if (reason !== null) {
      storage.removeItem(ADMIN_DENIAL_STORAGE_KEY);
    }
    return reason;
  } catch {
    return null;
  }
}

export function clearAdminDenialReason(): void {
  const storage = getSessionStorage();
  if (!storage) return;
  try {
    storage.removeItem(ADMIN_DENIAL_STORAGE_KEY);
  } catch {
    // ignore storage failures
  }
}

export type SessionIdentity = {
  userId: string;
  accessToken?: string | null;
};

export function isSameSessionIdentity(
  current: SessionIdentity | null | undefined,
  denied: SessionIdentity | null | undefined,
): boolean {
  if (!current?.userId || !denied?.userId) return false;
  if (current.userId !== denied.userId) return false;
  if (denied.accessToken != null) {
    return current.accessToken === denied.accessToken;
  }
  return true;
}

export function shouldRevalidateAdmin(
  lastVerifiedAt: number | null,
  now: number,
  intervalMs = ADMIN_REVALIDATION_INTERVAL_MS,
): boolean {
  if (lastVerifiedAt == null) return true;
  return now - lastVerifiedAt >= intervalMs;
}

export function selectAuthoritativeDenialReason(
  resultReason?: string | null,
  fallback = VERIFY_FAILED_MESSAGE,
): string {
  if (typeof resultReason === "string" && resultReason.trim().length > 0) return resultReason;
  return fallback;
}
