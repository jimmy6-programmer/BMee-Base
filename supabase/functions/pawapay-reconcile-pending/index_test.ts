import { assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { handler } from "./index.ts";

function response(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

Deno.test("pending reconciler requires its scheduler secret", async () => {
  const previous = Deno.env.get("PAWAPAY_RECONCILE_SECRET");
  Deno.env.set("PAWAPAY_RECONCILE_SECRET", "test-secret");
  try {
    const response = await handler(
      new Request("https://test.functions/pawapay-reconcile-pending", {
        method: "POST",
        headers: { "x-pawapay-reconcile-secret": "wrong-secret" },
      }),
    );
    assertEquals(response.status, 401);
  } finally {
    if (previous === undefined) Deno.env.delete("PAWAPAY_RECONCILE_SECRET");
    else Deno.env.set("PAWAPAY_RECONCILE_SECRET", previous);
  }
});

Deno.test("pending reconciler applies matching authoritative completion once", async () => {
  const previousFetch = globalThis.fetch;
  const previous = {
    SUPABASE_URL: Deno.env.get("SUPABASE_URL"),
    SUPABASE_SERVICE_ROLE_KEY: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
    PAWAPAY_API_KEY: Deno.env.get("PAWAPAY_API_KEY"),
    PAWAPAY_ENVIRONMENT: Deno.env.get("PAWAPAY_ENVIRONMENT"),
    PAWAPAY_RECONCILE_SECRET: Deno.env.get("PAWAPAY_RECONCILE_SECRET"),
  };
  Deno.env.set("SUPABASE_URL", "https://test.supabase.co");
  Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "service-test");
  Deno.env.set("PAWAPAY_API_KEY", "pawa-test");
  Deno.env.set("PAWAPAY_ENVIRONMENT", "sandbox");
  Deno.env.set("PAWAPAY_RECONCILE_SECRET", "test-secret");

  const patches: Record<string, unknown>[] = [];
  globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    if (url.includes("/rest/v1/payments?")) {
      if (init?.method === "PATCH") {
        patches.push(JSON.parse(String(init.body)));
        return response([{ id: "payment-id" }]);
      }
      return response([{
        id: "payment-id",
        provider_reference: "deposit-id",
        operation_type: "deposit",
        amount: 120,
        currency: "RWF",
        transaction_id: null,
      }]);
    }
    if (url.includes("/rest/v1/product_order_fulfillments")) {
      return response([]);
    }
    if (url.includes("api.sandbox.pawapay.io/v2/deposits/deposit-id")) {
      return response({
        status: "FOUND",
        data: {
          depositId: "deposit-id",
          status: "COMPLETED",
          amount: "120",
          currency: "RWF",
          providerTransactionId: "provider-transaction",
        },
      });
    }
    return response({ error: "unexpected request" }, 404);
  }) as typeof fetch;

  try {
    const result = await handler(
      new Request("https://test.functions/pawapay-reconcile-pending", {
        method: "POST",
        headers: { "x-pawapay-reconcile-secret": "test-secret" },
      }),
    );
    assertEquals(result.status, 200);
    assertEquals(await result.json(), {
      checked: 1,
      updated: 1,
      pending: 0,
      errors: 0,
      refundsChecked: 0,
    });
    assertEquals(patches[0].status, "completed");
    assertEquals(patches[0].transaction_id, "provider-transaction");
  } finally {
    globalThis.fetch = previousFetch;
    for (const [key, value] of Object.entries(previous)) {
      if (value === undefined) Deno.env.delete(key);
      else Deno.env.set(key, value);
    }
  }
});

Deno.test("pending reconciler rejects mismatched provider details", async () => {
  const previousFetch = globalThis.fetch;
  const previous = {
    SUPABASE_URL: Deno.env.get("SUPABASE_URL"),
    SUPABASE_SERVICE_ROLE_KEY: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
    PAWAPAY_API_KEY: Deno.env.get("PAWAPAY_API_KEY"),
    PAWAPAY_ENVIRONMENT: Deno.env.get("PAWAPAY_ENVIRONMENT"),
    PAWAPAY_RECONCILE_SECRET: Deno.env.get("PAWAPAY_RECONCILE_SECRET"),
  };
  Deno.env.set("SUPABASE_URL", "https://test.supabase.co");
  Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "service-test");
  Deno.env.set("PAWAPAY_API_KEY", "pawa-test");
  Deno.env.set("PAWAPAY_ENVIRONMENT", "sandbox");
  Deno.env.set("PAWAPAY_RECONCILE_SECRET", "test-secret");
  let patchCount = 0;
  globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    if (url.includes("/rest/v1/payments?")) {
      if (init?.method === "PATCH") patchCount++;
      return response(
        init?.method === "PATCH" ? [{ id: "payment-id" }] : [{
          id: "payment-id",
          provider_reference: "deposit-id",
          operation_type: "deposit",
          amount: 120,
          currency: "RWF",
        }],
      );
    }
    if (url.includes("/rest/v1/product_order_fulfillments")) {
      return response([]);
    }
    if (url.includes("api.sandbox.pawapay.io/v2/deposits/deposit-id")) {
      return response({
        status: "FOUND",
        data: {
          depositId: "different-deposit",
          status: "COMPLETED",
          amount: "120",
          currency: "RWF",
        },
      });
    }
    return response({ error: "unexpected request" }, 404);
  }) as typeof fetch;

  try {
    const result = await handler(
      new Request("https://test.functions/pawapay-reconcile-pending", {
        method: "POST",
        headers: { "x-pawapay-reconcile-secret": "test-secret" },
      }),
    );
    assertEquals(result.status, 200);
    assertEquals(patchCount, 0);
    assertEquals((await result.json()).errors, 1);
  } finally {
    globalThis.fetch = previousFetch;
    for (const [key, value] of Object.entries(previous)) {
      if (value === undefined) Deno.env.delete(key);
      else Deno.env.set(key, value);
    }
  }
});

Deno.test("pending reconciler retries queued out-of-stock refunds", async () => {
  const previousFetch = globalThis.fetch;
  const previous = {
    SUPABASE_URL: Deno.env.get("SUPABASE_URL"),
    SUPABASE_SERVICE_ROLE_KEY: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
    PAWAPAY_RECONCILE_SECRET: Deno.env.get("PAWAPAY_RECONCILE_SECRET"),
  };
  Deno.env.set("SUPABASE_URL", "https://test.supabase.co");
  Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "service-test");
  Deno.env.set("PAWAPAY_RECONCILE_SECRET", "test-secret");
  let refundCalls = 0;
  const fulfillment = { status: "out_of_stock", refund_status: "pending" };
  globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    if (url.includes("/rest/v1/payments?")) return response([]);
    if (
      url.includes("/rest/v1/product_order_fulfillments") &&
      init?.method === "PATCH"
    ) {
      Object.assign(fulfillment, JSON.parse(String(init.body)));
      return response(null, 204);
    }
    if (url.includes("/rest/v1/product_order_fulfillments?payment_id=")) {
      return response([fulfillment]);
    }
    if (url.includes("/rest/v1/product_order_fulfillments")) {
      return response([{ payment_id: "payment-id" }]);
    }
    if (url.includes("/functions/v1/pawapay-refund")) {
      refundCalls++;
      return response({ refundId: "refund-reference", status: "pending" });
    }
    return response({ error: "unexpected request" }, 404);
  }) as typeof fetch;

  try {
    const result = await handler(
      new Request("https://test.functions/pawapay-reconcile-pending", {
        method: "POST",
        headers: { "x-pawapay-reconcile-secret": "test-secret" },
      }),
    );
    assertEquals(result.status, 200);
    assertEquals((await result.json()).refundsChecked, 1);
    assertEquals(refundCalls, 1);
    assertEquals(fulfillment.refund_status, "initiated");
  } finally {
    globalThis.fetch = previousFetch;
    for (const [key, value] of Object.entries(previous)) {
      if (value === undefined) Deno.env.delete(key);
      else Deno.env.set(key, value);
    }
  }
});
