import { assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import {
  recordProductOrderRefundOutcome,
  startOutOfStockRefund,
} from "./pawapay-product-fulfillment.ts";

Deno.test("terminal refunds update only their parent product fulfillment record", async () => {
  const previousFetch = globalThis.fetch;
  const requests: Array<{ url: string; body: Record<string, unknown> }> = [];
  globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
    requests.push({
      url: String(input),
      body: JSON.parse(String(init?.body)) as Record<string, unknown>,
    });
    return new Response(null, { status: 204 });
  }) as typeof fetch;

  try {
    await recordProductOrderRefundOutcome(
      "https://test.supabase.co",
      "service-test-key",
      "deposit-payment-id",
      "completed",
    );
    assertEquals(requests.length, 1);
    assertEquals(
      requests[0].url.includes(
        "payment_id=eq.deposit-payment-id&status=in.(out_of_stock,cancelled)&refund_status=in.(pending,initiated)",
      ),
      true,
    );
    assertEquals(requests[0].body.refund_status, "completed");
  } finally {
    globalThis.fetch = previousFetch;
  }
});

Deno.test("initiated stock-out refunds reconcile terminal status after callback loss", async () => {
  const previousFetch = globalThis.fetch;
  const previousSecret = Deno.env.get("PAWAPAY_RECONCILE_SECRET");
  Deno.env.set("PAWAPAY_RECONCILE_SECRET", "internal-test-secret");
  const fulfillment: Record<string, unknown> = {
    status: "out_of_stock",
    refund_status: "initiated",
    refund_reference: "refund-reference",
  };
  globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    if (init?.method === "PATCH") {
      Object.assign(fulfillment, JSON.parse(String(init.body)));
      return new Response(null, { status: 204 });
    }
    if (url.includes("/rest/v1/payments?provider_reference=")) {
      return new Response(JSON.stringify([{ status: "completed" }]), {
        status: 200,
        headers: { "Content-Type": "application/json" },
      });
    }
    return new Response(JSON.stringify([fulfillment]), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  }) as typeof fetch;

  try {
    await startOutOfStockRefund(
      "https://test.supabase.co",
      "service-test-key",
      "deposit-payment-id",
    );
    assertEquals(fulfillment.refund_status, "completed");
  } finally {
    globalThis.fetch = previousFetch;
    if (previousSecret === undefined) {
      Deno.env.delete("PAWAPAY_RECONCILE_SECRET");
    } else {
      Deno.env.set("PAWAPAY_RECONCILE_SECRET", previousSecret);
    }
  }
});
