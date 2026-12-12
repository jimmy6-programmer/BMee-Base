import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { jsonResponse, pawapayGetWithRetry } from "../_shared/pawapay.ts";
import {
  recordProductOrderRefundOutcome,
  startOutOfStockRefund,
} from "../_shared/pawapay-product-fulfillment.ts";

const STATUS_MAP: Record<string, string> = {
  COMPLETED: "completed",
  ACCEPTED: "pending",
  ENQUEUED: "pending",
  PENDING: "pending",
  PROCESSING: "pending",
  IN_RECONCILIATION: "pending",
  FAILED: "failed",
  EXPIRED: "expired",
  REJECTED: "failed",
};

const MAX_BATCH_SIZE = 25;
const STALE_AGE_MS = 5 * 60 * 1000;

function equalSecret(expected: string, supplied: string): boolean {
  const encoder = new TextEncoder();
  const expectedBytes = encoder.encode(expected);
  const suppliedBytes = encoder.encode(supplied);
  if (expectedBytes.length !== suppliedBytes.length) return false;
  let difference = 0;
  for (let index = 0; index < expectedBytes.length; index++) {
    difference |= expectedBytes[index] ^ suppliedBytes[index];
  }
  return difference === 0;
}

function statusPatch(
  status: string,
  transaction: Record<string, unknown>,
  currentTransactionId: string | null,
): Record<string, unknown> {
  const now = new Date().toISOString();
  return {
    status,
    provider_status: transaction.status,
    initiation_state: "accepted",
    transaction_id: transaction.providerTransactionId ?? currentTransactionId,
    callback_payload: transaction,
    ...(status === "completed" ? { completed_at: now } : {}),
    ...(status === "failed" ? { failed_at: now } : {}),
    ...(status === "expired" ? { expired_at: now } : {}),
  };
}

async function reconcileOne(
  payment: Record<string, unknown>,
  supabaseUrl: string,
  serviceKey: string,
): Promise<"updated" | "pending" | "skipped" | "error"> {
  const reference = payment.provider_reference;
  const operationType = payment.operation_type;
  if (
    typeof reference !== "string" ||
    (operationType !== "deposit" && operationType !== "refund")
  ) return "skipped";

  try {
    const { status, data } = await pawapayGetWithRetry(
      `/v2/${operationType === "refund" ? "refunds" : "deposits"}/${
        encodeURIComponent(reference)
      }`,
      { attempts: 2, timeoutMs: 5_000 },
    );
    if (status !== 200 || data?.status !== "FOUND" || !data.data) {
      if (status === 200 && data?.status === "NOT_FOUND") {
        await updatePayment(supabaseUrl, serviceKey, payment, {
          provider_status: "NOT_FOUND",
        });
      }
      return "pending";
    }

    const transaction = data.data as Record<string, unknown>;
    const returnedReference = operationType === "refund"
      ? transaction.refundId
      : transaction.depositId;
    if (
      returnedReference !== reference ||
      !Number.isFinite(Number(transaction.amount)) ||
      Number(transaction.amount) !== Number(payment.amount) ||
      transaction.currency !== payment.currency
    ) {
      console.error("pawapay-reconcile-pending: provider response mismatch", {
        operationType,
      });
      return "error";
    }

    const providerStatus = typeof transaction.status === "string"
      ? transaction.status.toUpperCase()
      : "";
    const mappedStatus = STATUS_MAP[providerStatus];
    if (!mappedStatus) {
      await updatePayment(supabaseUrl, serviceKey, payment, {
        provider_status: providerStatus || "UNKNOWN",
        callback_payload: transaction,
      });
      return "pending";
    }

    const patch = mappedStatus === "pending"
      ? { provider_status: providerStatus, callback_payload: transaction }
      : statusPatch(
        mappedStatus,
        transaction,
        typeof payment.transaction_id === "string"
          ? payment.transaction_id
          : null,
      );
    const updated = await updatePayment(
      supabaseUrl,
      serviceKey,
      payment,
      patch,
    );
    if (
      updated &&
      operationType === "refund" &&
      (mappedStatus === "completed" ||
        mappedStatus === "failed" ||
        mappedStatus === "expired") &&
      typeof payment.parent_payment_id === "string"
    ) {
      await recordProductOrderRefundOutcome(
        supabaseUrl,
        serviceKey,
        payment.parent_payment_id,
        mappedStatus === "completed" ? "completed" : "failed",
      );
    }
    return mappedStatus !== "pending" && updated ? "updated" : "pending";
  } catch (error) {
    console.error(
      "pawapay-reconcile-pending: status request or update failed",
      { errorType: error instanceof Error ? error.name : "unknown" },
    );
    return "error";
  }
}

async function updatePayment(
  supabaseUrl: string,
  serviceKey: string,
  payment: Record<string, unknown>,
  patch: Record<string, unknown>,
): Promise<boolean> {
  const response = await fetch(
    `${supabaseUrl}/rest/v1/payments?id=eq.${
      encodeURIComponent(String(payment.id))
    }&status=eq.pending`,
    {
      method: "PATCH",
      headers: {
        Authorization: `Bearer ${serviceKey}`,
        apikey: serviceKey,
        "Content-Type": "application/json",
        Prefer: "return=representation",
      },
      body: JSON.stringify(patch),
    },
  );
  if (!response.ok) {
    throw new Error(`Payment update failed with HTTP ${response.status}`);
  }
  const updated = await response.json();
  return Array.isArray(updated) && updated.length > 0;
}

export async function handler(req: Request): Promise<Response> {
  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }
  const expectedSecret = Deno.env.get("PAWAPAY_RECONCILE_SECRET");
  if (!expectedSecret) {
    console.error(
      "pawapay-reconcile-pending: scheduler secret is not configured",
    );
    return jsonResponse({ error: "Server configuration error" }, 500);
  }
  const suppliedSecret = req.headers.get("x-pawapay-reconcile-secret") ?? "";
  if (!equalSecret(expectedSecret, suppliedSecret)) {
    return jsonResponse({ error: "Unauthorized" }, 401);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceKey) {
    return jsonResponse({ error: "Server configuration error" }, 500);
  }

  const staleBefore = new Date(Date.now() - STALE_AGE_MS).toISOString();
  const query = new URLSearchParams({
    provider: "eq.pawapay",
    status: "eq.pending",
    updated_at: `lt.${staleBefore}`,
    select:
      "id,provider_reference,operation_type,amount,currency,transaction_id,parent_payment_id",
    order: "updated_at.asc",
    limit: String(MAX_BATCH_SIZE),
  });
  const response = await fetch(
    `${supabaseUrl}/rest/v1/payments?${query}`,
    {
      headers: {
        Authorization: `Bearer ${serviceKey}`,
        apikey: serviceKey,
      },
    },
  );
  if (!response.ok) {
    console.error("pawapay-reconcile-pending: pending payment lookup failed", {
      status: response.status,
    });
    return jsonResponse({ error: "Could not load stale payments" }, 502);
  }

  const payments = await response.json() as Array<Record<string, unknown>>;
  const counts = {
    checked: payments.length,
    updated: 0,
    pending: 0,
    errors: 0,
  };
  for (let index = 0; index < payments.length; index += 5) {
    const batch = payments.slice(index, index + 5);
    const results = await Promise.all(
      batch.map((payment) => reconcileOne(payment, supabaseUrl, serviceKey)),
    );
    for (const result of results) {
      if (result === "updated") counts.updated++;
      else if (result === "pending") counts.pending++;
      else if (result === "error") counts.errors++;
    }
  }

  const refundQueue = await fetch(
    `${supabaseUrl}/rest/v1/product_order_fulfillments?status=in.(out_of_stock,cancelled)&refund_status=in.(pending,initiated)&select=payment_id&order=created_at.asc&limit=${MAX_BATCH_SIZE}`,
    {
      headers: {
        Authorization: `Bearer ${serviceKey}`,
        apikey: serviceKey,
      },
    },
  );
  if (!refundQueue.ok) {
    console.error("pawapay-reconcile-pending: refund queue lookup failed", {
      status: refundQueue.status,
    });
    return jsonResponse({ error: "Could not load pending stock refunds" }, 502);
  }
  const refundRows = await refundQueue.json() as Array<
    { payment_id?: unknown }
  >;
  for (const row of refundRows) {
    if (typeof row.payment_id !== "string") continue;
    await startOutOfStockRefund(supabaseUrl, serviceKey, row.payment_id);
  }

  return jsonResponse({ ...counts, refundsChecked: refundRows.length });
}

if (import.meta.main) serve(handler);
