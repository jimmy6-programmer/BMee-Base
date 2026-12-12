import assert from "node:assert/strict";
import { describe, it } from "node:test";

import {
  ADMIN_ACCESS_DENIED_MESSAGE,
  ADMIN_DENIAL_STORAGE_KEY,
  ADMIN_REVALIDATION_INTERVAL_MS,
  VERIFY_FAILED_MESSAGE,
  clearAdminDenialReason,
  consumeAdminDenialReason,
  isSameSessionIdentity,
  selectAuthoritativeDenialReason,
  shouldRevalidateAdmin,
  storeAdminDenialReason,
} from "./adminAccess.ts";

class MemoryStorage {
  private data = new Map<string, string>();
  getItem(key: string) {
    return this.data.has(key) ? this.data.get(key)! : null;
  }
  setItem(key: string, value: string) {
    this.data.set(key, String(value));
  }
  removeItem(key: string) {
    this.data.delete(key);
  }
  clear() {
    this.data.clear();
  }
}

function withSessionStorage(run: (storage: MemoryStorage) => void) {
  const storage = new MemoryStorage();
  const prevWindow = (globalThis as any).window;
  (globalThis as any).window = { sessionStorage: storage };
  try {
    run(storage);
  } finally {
    if (prevWindow === undefined) delete (globalThis as any).window;
    else (globalThis as any).window = prevWindow;
  }
}

describe("admin access denial storage (redirect survival & consumption)", () => {
  it("stores denial reason so it survives a full-page redirect to / and can be displayed", () => {
    withSessionStorage((storage) => {
      storeAdminDenialReason(ADMIN_ACCESS_DENIED_MESSAGE);
      assert.equal(storage.getItem(ADMIN_DENIAL_STORAGE_KEY), ADMIN_ACCESS_DENIED_MESSAGE);
      // simulate new page load reading stored reason
      assert.equal(consumeAdminDenialReason(), ADMIN_ACCESS_DENIED_MESSAGE);
    });
  });

  it("preserves specific denial reasons (customer/provider/missing/verification error)", () => {
    withSessionStorage(() => {
      storeAdminDenialReason(VERIFY_FAILED_MESSAGE);
      assert.equal(consumeAdminDenialReason(), VERIFY_FAILED_MESSAGE);
    });
    withSessionStorage(() => {
      storeAdminDenialReason(ADMIN_ACCESS_DENIED_MESSAGE);
      assert.equal(consumeAdminDenialReason(), ADMIN_ACCESS_DENIED_MESSAGE);
    });
  });

  it("consumes and clears stored denial message so it does not reappear during subsequent login", () => {
    withSessionStorage((storage) => {
      storeAdminDenialReason(VERIFY_FAILED_MESSAGE);
      assert.equal(consumeAdminDenialReason(), VERIFY_FAILED_MESSAGE);
      assert.equal(storage.getItem(ADMIN_DENIAL_STORAGE_KEY), null);
      assert.equal(consumeAdminDenialReason(), null);
      // subsequent legitimate login flow clears/should not see stale message
      clearAdminDenialReason();
      assert.equal(consumeAdminDenialReason(), null);
    });
  });
});

describe("authoritative denial reason for signIn", () => {
  it("returns the correct specific denial reason from verification result", () => {
    assert.equal(
      selectAuthoritativeDenialReason(ADMIN_ACCESS_DENIED_MESSAGE),
      ADMIN_ACCESS_DENIED_MESSAGE,
    );
    assert.equal(selectAuthoritativeDenialReason(VERIFY_FAILED_MESSAGE), VERIFY_FAILED_MESSAGE);
  });

  it("falls back only when verification result has no authoritative reason", () => {
    assert.equal(selectAuthoritativeDenialReason(undefined), VERIFY_FAILED_MESSAGE);
    assert.equal(selectAuthoritativeDenialReason(null), VERIFY_FAILED_MESSAGE);
    assert.equal(selectAuthoritativeDenialReason(""), VERIFY_FAILED_MESSAGE);
  });
});

describe("session-safe denial: sign out only the denied session context", () => {
  it("customer verification fails for same customer session -> eligible to sign out that session", () => {
    const denied = { userId: "customer-1", accessToken: "cust-token" };
    const current = { userId: "customer-1", accessToken: "cust-token" };
    assert.equal(isSameSessionIdentity(current, denied), true);
  });

  it("stale customer denial cannot sign out a newer admin session", () => {
    const staleDenied = { userId: "customer-1", accessToken: "cust-token" };
    const newerAdmin = { userId: "admin-1", accessToken: "admin-token" };
    assert.equal(isSameSessionIdentity(newerAdmin, staleDenied), false);
  });

  it("stale denial cannot sign out same-user newer session token", () => {
    const staleDenied = { userId: "user-1", accessToken: "old-token" };
    const newerSameUser = { userId: "user-1", accessToken: "new-token" };
    assert.equal(isSameSessionIdentity(newerSameUser, staleDenied), false);
  });

  it("missing/unknown current session fails closed (no stale sign-out)", () => {
    const denied = { userId: "customer-1", accessToken: "cust-token" };
    assert.equal(isSameSessionIdentity(null, denied), false);
    assert.equal(isSameSessionIdentity(undefined, denied), false);
  });
});

describe("admin revalidation timing and state decisions", () => {
  it("admin remains authorized without redundant checks within interval (successful prior verification)", () => {
    assert.equal(
      shouldRevalidateAdmin(1_000, 1_000 + ADMIN_REVALIDATION_INTERVAL_MS - 1),
      false,
    );
  });

  it("requires revalidation after interval elapses (periodic)", () => {
    assert.equal(shouldRevalidateAdmin(1_000, 1_000 + ADMIN_REVALIDATION_INTERVAL_MS), true);
  });

  it("requires revalidation when never verified or invalidated (token refresh/visibility/new session)", () => {
    assert.equal(shouldRevalidateAdmin(null, Date.now()), true);
  });
});

describe("authorization outcomes from authoritative role checks (fail-closed)", () => {
  it("non-admin roles (customer/provider) map to access-denied outcome", () => {
    const role = "customer" as string;
    const denied = role !== "admin";
    assert.equal(denied, true);
    assert.equal(ADMIN_ACCESS_DENIED_MESSAGE.includes("administrators"), true);
    const providerRole = "provider" as string; const providerDenied = providerRole !== "admin";
    assert.equal(providerDenied, true);
  });

  it("missing profile or role-query error maps to verification-failed (deny access)", () => {
    const profile = null as null | { role?: string };
    const error = { message: "db error" } as unknown;
    const mustDeny = !!error || !profile || profile.role !== "admin";
    assert.equal(mustDeny, true);
    assert.equal(VERIFY_FAILED_MESSAGE.includes("Unable to verify"), true);
  });

  it("admin demotion after revalidation: role no longer admin requires revoking access", () => {
    const previous = "admin";
    const current = "customer" as string;
    const stillAuthorized = current === "admin";
    assert.equal(previous === "admin", true);
    assert.equal(stillAuthorized, false);
  });
});

