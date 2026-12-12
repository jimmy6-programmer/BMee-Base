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
    PAWAPAY_API_KEY: Deno.env.get("PAWAPAY_API_KEY"),
    PAWAPAY_ENVIRONMENT: Deno.env.get("PAWAPAY_ENVIRONMENT"),
    PAWAPAY_RECONCILE_SECRET: Deno.env.get("PAWAPAY_RECONCILE_SECRET"),
  };
  Deno.env.set("SUPABASE_URL", "https://test.supabase.co");
  Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "service-test");
  Deno.env.set("PAWAPAY_API_KEY", "key-test");
  Deno.env.set("PAWAPAY_ENVIRONMENT", "sandbox");
  Deno.env.set("PAWAPAY_RECONCILE_SECRET", "internal-test-secret");
  return () => {
    for (const [key, value] of Object.entries(previous)) {
      if (value === undefined) Deno.env.delete(key);
      else Deno.env.set(key, value);
    }
  };
}

function paymentRecord(): Record<string, unknown> {
  return {
    id: "payment-id",
    provider: "pawapay",
    booking_id: "booking-id",
    product_order_id: null,
    provider_reference: "provider-id",
    operation_type: "deposit",
    initiation_state: "accepted",
    status: "pending",
    amount: 100,
    currency: "RWF",
    transaction_id: null,
  };
}

function statusRequest() {
  return new Request(
    "https://test.functions/pawapay-payment-status?reference=provider-id",
    { headers: { Authorization: "Bearer test-user-token" } },
  );
}

Deno.test("payment status reconciles an accepted pending payment to completed", async () => {
  const previousFetch = globalThis.fetch;
  const restoreEnv = setTestEnv();
  const payment = paymentRecord();
  let patchCount = 0;
  globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    if (url.includes("/auth/v1/user")) return response({ id: "user-id" });
    if (url.includes("/rest/v1/payments") && init?.method === "PATCH") {
      patchCount++;
      Object.assign(payment, JSON.parse(String(init.body)));
      return response([payment]);
    }
    if (url.includes("/rest/v1/payments")) return response([payment]);
    if (url.includes("/rest/v1/bookings")) {
      return response([{ user_id: "user-id" }]);
    }
    if (url.includes("/v2/deposits/provider-id")) {
      return response({
        status: "FOUND",
        data: {
          depositId: "provider-id",
          status: "COMPLETED",
          amount: "100",
          currency: "RWF",
          providerTransactionId: "provider-transaction",
        },
      });
    }
    return response({ error: "unexpected request" }, 404);
  }) as typeof fetch;

  try {
    const result = await handler(statusRequest());
    assertEquals(result.status, 200);
    assertEquals((await result.json()).status, "completed");
    assertEquals(payment.status, "completed");
    assertEquals(patchCount, 1);
  } finally {
    globalThis.fetch = previousFetch;
    restoreEnv();
  }
});

Deno.test("pending deposit remains pending and later adopts provider completion", async () => {
  const previousFetch = globalThis.fetch;
  const restoreEnv = setTestEnv();
  const payment = paymentRecord();
  let providerStatus = "PENDING";
  globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    if (url.includes("/auth/v1/user")) return response({ id: "user-id" });
    if (url.includes("/rest/v1/payments") && init?.method === "PATCH") {
      Object.assign(payment, JSON.parse(String(init.body)));
      return response([payment]);
    }
    if (url.includes("/rest/v1/payments")) return response([payment]);
    if (url.includes("/rest/v1/bookings")) {
      return response([{ user_id: "user-id" }]);
    }
    if (url.includes("/v2/deposits/provider-id")) {
      return response({
        status: "FOUND",
        data: {
          depositId: "provider-id",
          status: providerStatus,
          amount: "100",
          currency: "RWF",
        },
      });
    }
    return response({ error: "unexpected request" }, 404);
  }) as typeof fetch;

  try {
    const pendingResult = await handler(statusRequest());
    assertEquals((await pendingResult.json()).status, "pending");
    assertEquals(payment.status, "pending");

    providerStatus = "COMPLETED";
    const completedResult = await handler(statusRequest());
    assertEquals((await completedResult.json()).status, "completed");
    assertEquals(payment.status, "completed");
  } finally {
    globalThis.fetch = previousFetch;
    restoreEnv();
  }
});

Deno.test("provider status endpoint errors leave payment pending", async () => {
  const previousFetch = globalThis.fetch;
  const restoreEnv = setTestEnv();
  const payment = paymentRecord();
  let patchCount = 0;
  globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    if (url.includes("/auth/v1/user")) return response({ id: "user-id" });
    if (url.includes("/rest/v1/payments") && init?.method === "PATCH") {
      patchCount++;
      return response([payment]);
    }
    if (url.includes("/rest/v1/payments")) return response([payment]);
    if (url.includes("/rest/v1/bookings")) {
      return response([{ user_id: "user-id" }]);
    }
    if (url.includes("/v2/deposits/provider-id")) {
      return response({ error: "provider unavailable" }, 503);
    }
    return response({ error: "unexpected request" }, 404);
  }) as typeof fetch;

  try {
    const result = await handler(statusRequest());
    const body = await result.json();
    assertEquals(result.status, 200);
    assertEquals(body.status, "pending");
    assertEquals(body.reconciliationPersistence, "failed");
    assertEquals(patchCount, 0);
  } finally {
    globalThis.fetch = previousFetch;
    restoreEnv();
  }
});

Deno.test("payment status does not expose another user's payment", async () => {
  const previousFetch = globalThis.fetch;
  const restoreEnv = setTestEnv();
  let providerRequestCount = 0;
  globalThis.fetch = (async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url.includes("/auth/v1/user")) return response({ id: "user-id" });
    if (url.includes("/rest/v1/payments")) return response([paymentRecord()]);
    if (url.includes("/rest/v1/bookings")) {
      return response([{ user_id: "different-user-id" }]);
    }
    if (url.includes("/v2/deposits/provider-id")) providerRequestCount++;
    return response({ error: "unexpected request" }, 404);
  }) as typeof fetch;

  try {
    const result = await handler(statusRequest());
    assertEquals(result.status, 404);
    assertEquals(providerRequestCount, 0);
  } finally {
    globalThis.fetch = previousFetch;
    restoreEnv();
  }
});

Deno.test("provider identity, amount, and currency mismatches stay pending", async () => {
  const previousFetch = globalThis.fetch;
  const restoreEnv = setTestEnv();
  const mismatches = [
    { depositId: "different-id", amount: "100", currency: "RWF" },
    { depositId: "provider-id", amount: "999", currency: "RWF" },
    { depositId: "provider-id", amount: "100", currency: "USD" },
  ];

  try {
    for (const mismatch of mismatches) {
      const payment = paymentRecord();
      let patchCount = 0;
      globalThis.fetch =
        (async (input: RequestInfo | URL, init?: RequestInit) => {
          const url = String(input);
          if (url.includes("/auth/v1/user")) {
            return response({ id: "user-id" });
          }
          if (url.includes("/rest/v1/payments") && init?.method === "PATCH") {
            patchCount++;
            return response([payment]);
          }
          if (url.includes("/rest/v1/payments")) return response([payment]);
          if (url.includes("/rest/v1/bookings")) {
            return response([{ user_id: "user-id" }]);
          }
          if (url.includes("/v2/deposits/provider-id")) {
            return response({
              status: "FOUND",
              data: { ...mismatch, status: "COMPLETED" },
            });
          }
          return response({ error: "unexpected request" }, 404);
        }) as typeof fetch;

      const result = await handler(statusRequest());
      assertEquals((await result.json()).status, "pending");
      assertEquals(patchCount, 0);
    }
  } finally {
    globalThis.fetch = previousFetch;
    restoreEnv();
  }
});

Deno.test("completed product payment reports server-side inventory fulfillment", async () => {
  const previousFetch = globalThis.fetch;
  const restoreEnv = setTestEnv();
  const payment = paymentRecord();
  payment.status = "completed";
  payment.booking_id = null;
  payment.product_order_id = "order-id";
  let fulfillmentRpcCount = 0;
  let refundRequestCount = 0;
  globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    if (url.includes("/auth/v1/user")) return response({ id: "user-id" });
    if (url.includes("/rest/v1/payments")) return response([payment]);
    if (url.includes("/rest/v1/product_orders")) {
      return response([{ user_id: "user-id" }]);
    }
    if (url.includes("/rpc/fulfill_pawapay_product_order")) {
      fulfillmentRpcCount++;
      return response("fulfilled");
    }
    if (url.includes("/product_order_fulfillments")) {
      return response([{ status: "fulfilled", refund_status: "not_required" }]);
    }
    if (url.includes("/functions/v1/pawapay-refund")) refundRequestCount++;
    return response({ error: "unexpected request" }, 404);
  }) as typeof fetch;

  try {
    const result = await handler(statusRequest());
    const body = await result.json();
    assertEquals(result.status, 200);
    assertEquals(body.status, "completed");
    assertEquals(body.fulfillmentStatus, "fulfilled");
    assertEquals(body.refundStatus, "not_required");
    assertEquals(fulfillmentRpcCount, 1);
    assertEquals(refundRequestCount, 0);
  } finally {
    globalThis.fetch = previousFetch;
    restoreEnv();
  }
});

Deno.test("out-of-stock product completion starts an idempotent refund", async () => {
  const previousFetch = globalThis.fetch;
  const restoreEnv = setTestEnv();
  const payment = paymentRecord();
  payment.status = "completed";
  payment.booking_id = null;
  payment.product_order_id = "order-id";
  const fulfillment: Record<string, unknown> = {
    status: "out_of_stock",
    refund_status: "pending",
  };
  let refundRequestCount = 0;
  let refundPatchCount = 0;
  globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    if (url.includes("/auth/v1/user")) return response({ id: "user-id" });
    if (url.includes("/rest/v1/payments")) return response([payment]);
    if (url.includes("/rest/v1/product_orders")) {
      return response([{ user_id: "user-id" }]);
    }
    if (url.includes("/rpc/fulfill_pawapay_product_order")) {
      return response("out_of_stock");
    }
    if (url.includes("/functions/v1/pawapay-refund")) {
      refundRequestCount++;
      assertEquals(
        new Headers(init?.headers).get("x-pawapay-reconcile-secret"),
        "internal-test-secret",
      );
      assertEquals(
        JSON.parse(String(init?.body)).idempotencyKey,
        "product-stock-out:payment-id",
      );
      return response({ refundId: "refund-reference", status: "pending" });
    }
    if (
      url.includes("/product_order_fulfillments") &&
      init?.method === "PATCH"
    ) {
      refundPatchCount++;
      Object.assign(fulfillment, JSON.parse(String(init.body)));
      return response(null, 204);
    }
    if (url.includes("/product_order_fulfillments")) {
      return response([fulfillment]);
    }
    return response({ error: "unexpected request" }, 404);
  }) as typeof fetch;

  try {
    const result = await handler(statusRequest());
    const body = await result.json();
    assertEquals(result.status, 200);
    assertEquals(body.status, "completed");
    assertEquals(body.fulfillmentStatus, "out_of_stock");
    assertEquals(body.refundStatus, "initiated");
    assertEquals(refundRequestCount, 1);
    assertEquals(refundPatchCount, 1);
    assertEquals(fulfillment.refund_reference, "refund-reference");
  } finally {
    globalThis.fetch = previousFetch;
    restoreEnv();
  }
});
