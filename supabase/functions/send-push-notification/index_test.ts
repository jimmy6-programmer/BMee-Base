import { assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { handler } from "./index.ts";

function response(body: unknown, status = 200) {
  if (status === 204) return new Response(null, { status });
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function setTestEnv() {
  const previous = {
    SUPABASE_URL: Deno.env.get("SUPABASE_URL"),
    SUPABASE_SERVICE_ROLE_KEY: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
    FCM_PROJECT_ID: Deno.env.get("FCM_PROJECT_ID"),
    FCM_CLIENT_EMAIL: Deno.env.get("FCM_CLIENT_EMAIL"),
    FCM_PRIVATE_KEY: Deno.env.get("FCM_PRIVATE_KEY"),
  };
  Deno.env.set("SUPABASE_URL", "https://test.supabase.co");
  Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "service-test");
  Deno.env.set("FCM_PROJECT_ID", "test-project");
  Deno.env.set("FCM_CLIENT_EMAIL", "test@test-project.iam.gserviceaccount.com");
  Deno.env.set("FCM_PRIVATE_KEY", "-----BEGIN PRIVATE KEY-----\nTEST\n-----END PRIVATE KEY-----\n");
  return () => {
    for (const [key, value] of Object.entries(previous)) {
      if (value === undefined) Deno.env.delete(key);
      else Deno.env.set(key, value);
    }
  };
}

function claimedDelivery(overrides: Partial<Record<string, unknown>> = {}) {
  return {
    id: 1,
    notification_id: "notif-123",
    user_id: "user-456",
    device_id: "device-789",
    channel: "fcm",
    idempotency_key: "idem-key",
    attempt_count: 0,
    max_attempts: 3,
    ...overrides,
  };
}

function notificationRecord(overrides: Partial<Record<string, unknown>> = {}) {
  return {
    id: "notif-123",
    title: "Test Notification",
    message: "Test message",
    type: "booking",
    booking_id: "booking-123",
    order_id: "order-456",
    data: { custom: "value" },
    ...overrides,
  };
}

function deviceRecord(overrides: Partial<Record<string, unknown>> = {}) {
  return {
    id: "device-789",
    fcm_token: "fcm-token-abc",
    ...overrides,
  };
}

function createWorkerRequest(overrides: Partial<Record<string, unknown>> = {}) {
  return new Request("https://test.functions/send-push-notification", {
    method: "POST",
    headers: {
      "Authorization": "Bearer service-test",
      "x-worker-id": "test-worker",
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      worker_id: "test-worker",
      limit: 50,
      stale_claim_interval_minutes: 5,
      ...overrides,
    }),
  });
}

Deno.test("send-push-notification returns 401 without auth", async () => {
  const req = new Request("https://test.functions/send-push-notification", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
  });

  const resp = await handler(req);
  assertEquals(resp.status, 401);
  const body = await resp.json();
  assertEquals(body.error, "Missing Authorization header");
});

Deno.test("send-push-notification returns 401 with invalid token", async () => {
  const previousFetch = globalThis.fetch;
  const restoreEnv = setTestEnv();
  
  globalThis.fetch = async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url.includes("/auth/v1/user")) {
      return response({ error: "Invalid token" }, 401);
    }
    return response({});
  };

  try {
    const req = createWorkerRequest();
    const resp = await handler(req);
    assertEquals(resp.status, 401);
  } finally {
    globalThis.fetch = previousFetch;
    restoreEnv();
  }
});

Deno.test("send-push-notification processes claimed deliveries", async () => {
  const previousFetch = globalThis.fetch;
  const restoreEnv = setTestEnv();
  
  let authCall = 0;
  let claimCall = 0;
  let notifCall = 0;
  let deviceCall = 0;
  let fcmCall = 0;
  let markSentCall = 0;

  globalThis.fetch = async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    const method = init?.method || "GET";
    
    if (url.includes("/auth/v1/user")) {
      authCall++;
      return response({ id: "admin-user", email: "admin@test.com" });
    }
    
    if (url.includes("/rest/v1/users") && method === "GET") {
      return response([{ id: "admin-user", role: "admin" }]);
    }
    
    if (url.includes("claim_notification_deliveries")) {
      claimCall++;
      return response([claimedDelivery()]);
    }
    
    if (url.includes("/rest/v1/notifications")) {
      notifCall++;
      return response([notificationRecord()]);
    }
    
    if (url.includes("/rest/v1/user_devices")) {
      deviceCall++;
      return response([deviceRecord()]);
    }
    
    if (url.includes("fcm.googleapis.com")) {
      fcmCall++;
      return response({ name: "projects/test-project/messages/fcm-msg-id" });
    }
    
    if (url.includes("mark_delivery_sent")) {
      markSentCall++;
      return response({});
    }
    
    return response({});
  };

  try {
    const req = createWorkerRequest();
    const resp = await handler(req);
    const body = await resp.json();
    
    assertEquals(resp.status, 200);
    assertEquals(body.success, true);
    assertEquals(body.sent, 1);
    assertEquals(body.failed, 0);
    assertEquals(body.revoked, 0);
    assertEquals(authCall, 1);
    assertEquals(claimCall, 1);
    assertEquals(notifCall, 1);
    assertEquals(deviceCall, 1);
    assertEquals(fcmCall, 1);
    assertEquals(markSentCall, 1);
  } finally {
    globalThis.fetch = previousFetch;
    restoreEnv();
  }
});

Deno.test("send-push-notification handles UNREGISTERED token", async () => {
  const previousFetch = globalThis.fetch;
  const restoreEnv = setTestEnv();
  
  let fcmCall = 0;
  let revokeCall = 0;
  let markRevokedCall = 0;

  globalThis.fetch = async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    const method = init?.method || "GET";
    
    if (url.includes("/auth/v1/user")) {
      return response({ id: "admin-user" });
    }
    if (url.includes("/rest/v1/users")) {
      return response([{ id: "admin-user", role: "admin" }]);
    }
    if (url.includes("claim_notification_deliveries")) {
      return response([claimedDelivery()]);
    }
    if (url.includes("/rest/v1/notifications")) {
      return response([notificationRecord()]);
    }
    if (url.includes("/rest/v1/user_devices")) {
      return response([deviceRecord()]);
    }
    if (url.includes("fcm.googleapis.com")) {
      fcmCall++;
      return response({ error: { status: "UNREGISTERED", message: "Token unregistered" } }, 400);
    }
    if (url.includes("revoke_user_device_by_token")) {
      revokeCall++;
      return response({});
    }
    if (url.includes("mark_delivery_revoked")) {
      markRevokedCall++;
      return response({});
    }
    
    return response({});
  };

  try {
    const req = createWorkerRequest();
    const resp = await handler(req);
    const body = await resp.json();
    
    assertEquals(resp.status, 200);
    assertEquals(body.success, true);
    assertEquals(body.revoked, 1);
    assertEquals(body.sent, 0);
    assertEquals(fcmCall, 1);
    assertEquals(revokeCall, 1);
    assertEquals(markRevokedCall, 1);
  } finally {
    globalThis.fetch = previousFetch;
    restoreEnv();
  }
});

Deno.test("send-push-notification handles FCM quota exceeded (retryable)", async () => {
  const previousFetch = globalThis.fetch;
  const restoreEnv = setTestEnv();
  
  let fcmCall = 0;
  let markFailedCall = 0;

  globalThis.fetch = async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    const method = init?.method || "GET";
    
    if (url.includes("/auth/v1/user")) {
      return response({ id: "admin-user" });
    }
    if (url.includes("/rest/v1/users")) {
      return response([{ id: "admin-user", role: "admin" }]);
    }
    if (url.includes("claim_notification_deliveries")) {
      return response([claimedDelivery({ attempt_count: 0 })]);
    }
    if (url.includes("/rest/v1/notifications")) {
      return response([notificationRecord()]);
    }
    if (url.includes("/rest/v1/user_devices")) {
      return response([deviceRecord()]);
    }
    if (url.includes("fcm.googleapis.com")) {
      fcmCall++;
      return response({ error: { status: "QUOTA_EXCEEDED", message: "Quota exceeded" } }, 429);
    }
    if (url.includes("mark_delivery_failed")) {
      markFailedCall++;
      return response({});
    }
    
    return response({});
  };

  try {
    const req = createWorkerRequest();
    const resp = await handler(req);
    const body = await resp.json();
    
    assertEquals(resp.status, 200);
    assertEquals(body.success, true);
    assertEquals(body.failed, 1);
    assertEquals(fcmCall, 1);
    assertEquals(markFailedCall, 1);
  } finally {
    globalThis.fetch = previousFetch;
    restoreEnv();
  }
});

Deno.test("send-push-notification handles no device token", async () => {
  const previousFetch = globalThis.fetch;
  const restoreEnv = setTestEnv();
  
  let markFailedCall = 0;

  globalThis.fetch = async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    const method = init?.method || "GET";
    
    if (url.includes("/auth/v1/user")) {
      return response({ id: "admin-user" });
    }
    if (url.includes("/rest/v1/users")) {
      return response([{ id: "admin-user", role: "admin" }]);
    }
    if (url.includes("claim_notification_deliveries")) {
      return response([claimedDelivery({ device_id: null })]);
    }
    if (url.includes("/rest/v1/notifications")) {
      return response([notificationRecord()]);
    }
    if (url.includes("/rest/v1/user_devices")) {
      return response([]); // No devices found
    }
    if (url.includes("mark_delivery_failed")) {
      markFailedCall++;
      return response({});
    }
    
    return response({});
  };

  try {
    const req = createWorkerRequest();
    const resp = await handler(req);
    const body = await resp.json();
    
    assertEquals(resp.status, 200);
    assertEquals(body.success, true);
    assertEquals(body.failed, 1);
    assertEquals(markFailedCall, 1);
  } finally {
    globalThis.fetch = previousFetch;
    restoreEnv();
  }
});

Deno.test("send-push-notification returns no deliveries to process", async () => {
  const previousFetch = globalThis.fetch;
  const restoreEnv = setTestEnv();
  
  globalThis.fetch = async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url.includes("/auth/v1/user")) {
      return response({ id: "admin-user" });
    }
    if (url.includes("/rest/v1/users")) {
      return response([{ id: "admin-user", role: "admin" }]);
    }
    if (url.includes("claim_notification_deliveries")) {
      return response([]); // No deliveries
    }
    return response({});
  };

  try {
    const req = createWorkerRequest();
    const resp = await handler(req);
    const body = await resp.json();
    
    assertEquals(resp.status, 200);
    assertEquals(body.success, true);
    assertEquals(body.message, "No deliveries to process");
    assertEquals(body.processed, 0);
  } finally {
    globalThis.fetch = previousFetch;
    restoreEnv();
  }
});