export async function ensureProductOrderFulfillment(
  supabaseUrl: string,
  serviceKey: string,
  paymentId: string,
): Promise<void> {
  try {
    const result = await fetch(
      `${supabaseUrl}/rest/v1/rpc/fulfill_pawapay_product_order`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${serviceKey}`,
          apikey: serviceKey,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ p_payment_id: paymentId }),
      },
    );
    if (!result.ok) {
      console.error(
        "pawapay product fulfillment: server fulfillment retry failed",
        { status: result.status },
      );
    }
  } catch (error) {
    console.error(
      "pawapay product fulfillment: server fulfillment retry errored",
      { error: error instanceof Error ? error.name : "unknown" },
    );
  }
}

export async function startOutOfStockRefund(
  supabaseUrl: string,
  serviceKey: string,
  paymentId: string,
): Promise<void> {
  const secret = Deno.env.get("PAWAPAY_RECONCILE_SECRET");
  if (!secret) {
    console.error(
      "pawapay product fulfillment: refund scheduler secret is not configured",
    );
    return;
  }

  const headers = {
    Authorization: `Bearer ${serviceKey}`,
    apikey: serviceKey,
  };
  try {
    const lookup = await fetch(
      `${supabaseUrl}/rest/v1/product_order_fulfillments?payment_id=eq.${
        encodeURIComponent(paymentId)
      }&select=status,refund_status,refund_reference&limit=1`,
      { headers },
    );
    if (!lookup.ok) {
      console.error(
        "pawapay product fulfillment: could not read fulfillment status",
        { status: lookup.status },
      );
      return;
    }
    const rows = await lookup.json();
    if (
      !rows?.length || !["out_of_stock", "cancelled"].includes(rows[0].status)
    ) {
      return;
    }

    if (
      rows[0].refund_status === "initiated" &&
      typeof rows[0].refund_reference === "string"
    ) {
      const refundPayment = await fetch(
        `${supabaseUrl}/rest/v1/payments?provider_reference=eq.${
          encodeURIComponent(rows[0].refund_reference)
        }&select=status&limit=1`,
        { headers },
      );
      if (!refundPayment.ok) {
        console.error(
          "pawapay product fulfillment: could not reconcile refund outcome",
          { status: refundPayment.status },
        );
        return;
      }
      const refundRows = await refundPayment.json();
      const refundStatus = refundRows?.[0]?.status;
      if (
        refundStatus === "completed" || refundStatus === "failed" ||
        refundStatus === "expired"
      ) {
        await recordProductOrderRefundOutcome(
          supabaseUrl,
          serviceKey,
          paymentId,
          refundStatus === "completed" ? "completed" : "failed",
        );
      }
      return;
    }
    if (rows[0].refund_status !== "pending") return;

    const refundResponse = await fetch(
      `${supabaseUrl}/functions/v1/pawapay-refund`,
      {
        method: "POST",
        headers: {
          ...headers,
          "Content-Type": "application/json",
          "x-pawapay-reconcile-secret": secret,
        },
        body: JSON.stringify({
          paymentId,
          idempotencyKey: `product-stock-out:${paymentId}`,
        }),
      },
    );
    if (!refundResponse.ok) {
      console.error(
        "pawapay product fulfillment: automatic refund request failed",
        { status: refundResponse.status },
      );
      return;
    }

    const refund = await refundResponse.json();
    if (typeof refund.refundId !== "string" || !refund.refundId) {
      console.error(
        "pawapay product fulfillment: refund response omitted its reference",
      );
      return;
    }

    const update = await fetch(
      `${supabaseUrl}/rest/v1/product_order_fulfillments?payment_id=eq.${
        encodeURIComponent(paymentId)
      }&refund_status=eq.pending`,
      {
        method: "PATCH",
        headers: {
          ...headers,
          "Content-Type": "application/json",
          Prefer: "return=minimal",
        },
        body: JSON.stringify({
          refund_status: "initiated",
          refund_reference: refund.refundId,
          updated_at: new Date().toISOString(),
        }),
      },
    );
    if (!update.ok) {
      console.error(
        "pawapay product fulfillment: could not persist refund request",
        { status: update.status },
      );
    }
  } catch (error) {
    console.error(
      "pawapay product fulfillment: automatic refund request errored",
      { error: error instanceof Error ? error.name : "unknown" },
    );
  }
}

export async function recordProductOrderRefundOutcome(
  supabaseUrl: string,
  serviceKey: string,
  parentPaymentId: string,
  refundStatus: "completed" | "failed",
): Promise<void> {
  try {
    const result = await fetch(
      `${supabaseUrl}/rest/v1/product_order_fulfillments?payment_id=eq.${
        encodeURIComponent(parentPaymentId)
      }&status=in.(out_of_stock,cancelled)&refund_status=in.(pending,initiated)`,
      {
        method: "PATCH",
        headers: {
          Authorization: `Bearer ${serviceKey}`,
          apikey: serviceKey,
          "Content-Type": "application/json",
          Prefer: "return=minimal",
        },
        body: JSON.stringify({
          refund_status: refundStatus,
          updated_at: new Date().toISOString(),
        }),
      },
    );
    if (!result.ok) {
      console.error(
        "pawapay product fulfillment: could not record refund outcome",
        { status: result.status },
      );
    }
  } catch (error) {
    console.error(
      "pawapay product fulfillment: refund outcome update errored",
      { error: error instanceof Error ? error.name : "unknown" },
    );
  }
}
