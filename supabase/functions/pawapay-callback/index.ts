// supabase/functions/pawapay-callback/index.ts
//
// Purpose:
//   Single webhook endpoint for ALL PawaPay callbacks (deposits, refunds).
//   PawaPay posts the final status here when configured. We:
//
//     1. Verify the RFC 9421 callback signature BEFORE any state change.
//     2. Validate the payload shape + known fields.
//     3. Persist a raw row to payment_callbacks (audit log, idempotent).
//     4. Update the matching `payments` record's status + lifecycle timestamps.
//     5. Sync the linked booking / product order to "paid".
//     6. Return appropriate status codes: 200 on success, 401 on invalid
//        signature, 500 on retryable processing failures.
//
// Idempotency: callbacks may arrive more than once. We record each callback
// (de-duplicated by provider_reference + status) and only re-apply the status
// transition when it actually changes the payment row.
//
// Security: An unauthenticated or invalid callback MUST NEVER mark a payment
// completed or mark its booking/product order as paid. Signature verification
// is enforced before any database write.
//
// URL: https://<project-ref>.supabase.co/functions/v1/pawapay-callback
//
// (no serve import needed)
import {
  type VerificationResult,
  verifyPawaPayCallback,
} from "../_shared/signature-verifier.ts";
import { pawapayGetWithRetry } from "../_shared/pawapay.ts";
import {
  ensureProductOrderFulfillment,
  recordProductOrderRefundOutcome,
  startOutOfStockRefund,
} from "../_shared/pawapay-product-fulfillment.ts";

// Map PawaPay statuses to our payments.status vocabulary.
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

function mapStatus(pawaStatus: unknown): string | null {
  if (typeof pawaStatus !== "string") return null;
  return STATUS_MAP[pawaStatus.toUpperCase()] ?? null;
}

// Determine whether a callback body is a deposit or refund.
function detectOperation(body: any): "deposit" | "refund" {
  if (body && (body.refundId || (body.refund && body.refund.refundId))) {
    return "refund";
  }
  return "deposit";
}

function extractReference(body: any): string | null {
  if (!body) return null;
  return body.depositId ?? body.refundId ?? body.paymentId ?? null;
}

const sbHeaders = (serviceKey: string) => ({
  "Authorization": `Bearer ${serviceKey}`,
  "Content-Type": "application/json",
  "apikey": serviceKey,
  "Prefer": "return=minimal",
});

// Mask a reference for safe logging.
function maskRef(ref: string | null | undefined): string {
  if (!ref) return "-";
  if (ref.length <= 8) return "***";
  return `${ref.slice(0, 4)}***${ref.slice(ref.length - 4)}`;
}

// Idempotent callback audit: only insert if this (reference, status) pair is new.
async function persistCallbackLog(
  supabaseUrl: string,
  serviceKey: string,
  operationType: string,
  reference: string,
  rawStatus: string | null,
  rawBody: any,
  signatureValid: boolean | null,
): Promise<void> {
  // The database unique index on event_key makes duplicate delivery atomic.
  // Keep this stable for the same provider event, even if optional fields
  // differ between retries.
  const digestInput = new TextEncoder().encode(
    JSON.stringify({ operationType, reference, rawStatus, signatureValid }),
  );
  const digest = new Uint8Array(
    await crypto.subtle.digest("SHA-256", digestInput),
  );
  const eventKey = Array.from(
    digest,
    (byte) => byte.toString(16).padStart(2, "0"),
  ).join("");
  const insertRes = await fetch(
    `${supabaseUrl}/rest/v1/payment_callbacks?on_conflict=event_key`,
    {
      method: "POST",
      headers: {
        ...sbHeaders(serviceKey),
        "Prefer": "resolution=ignore-duplicates,return=minimal",
      },
      body: JSON.stringify({
        operation_type: operationType,
        provider_reference: reference,
        status: rawStatus,
        raw_body: rawBody,
        signature_valid: signatureValid,
        event_key: eventKey,
      }),
    },
  );

  if (!insertRes.ok) {
    const txt = await insertRes.text();
    throw new Error(
      `Failed to persist callback log: ${insertRes.status} ${txt}`,
    );
  }
}

async function findPayment(
  supabaseUrl: string,
  serviceKey: string,
  reference: string,
) {
  const res = await fetch(
    `${supabaseUrl}/rest/v1/payments?provider_reference=eq.${
      encodeURIComponent(reference)
    }&select=*&limit=1`,
    {
      headers: {
        "Authorization": `Bearer ${serviceKey}`,
        "apikey": serviceKey,
      },
    },
  );
  if (!res.ok) {
    const txt = await res.text();
    throw new Error(`Failed to look up payment: ${res.status} ${txt}`);
  }
  const rows = await res.json();
  return rows?.length ? rows[0] : null;
}

// Apply the status transition with lifecycle timestamps + parent sync.
async function updatePayment(
  supabaseUrl: string,
  serviceKey: string,
  payment: any,
  mappedStatus: string,
  providerStatus: string | null,
  providerTxnId: string | null,
  rawBody: any,
): Promise<void> {
  const transaction = rawBody.refund && typeof rawBody.refund === "object"
    ? rawBody.refund
    : rawBody;
  if (
    payment.operation_type !== detectOperation(rawBody) ||
    Number(payment.amount) !== Number(transaction.amount ?? rawBody.amount) ||
    payment.currency !== (transaction.currency ?? rawBody.currency)
  ) {
    throw new Error("Callback details do not match the payment record");
  }
  const callbackProvider = rawBody?.payer?.accountDetails?.provider;
  if (
    callbackProvider && payment.operator &&
    callbackProvider !== payment.operator
  ) {
    throw new Error("Callback provider does not match the payment record");
  }
  if (payment.status !== "pending" || mappedStatus === "pending") {
    if (
      payment.operation_type === "refund" &&
      (payment.status === "completed" ||
        payment.status === "failed" ||
        payment.status === "expired") &&
      typeof payment.parent_payment_id === "string"
    ) {
      await recordProductOrderRefundOutcome(
        supabaseUrl,
        serviceKey,
        payment.parent_payment_id,
        payment.status === "completed" ? "completed" : "failed",
      );
    }
    if (
      payment.status === "completed" &&
      payment.provider === "pawapay" &&
      payment.operation_type === "deposit" &&
      payment.product_order_id
    ) {
      await ensureProductOrderFulfillment(
        supabaseUrl,
        serviceKey,
        payment.id,
      );
      await startOutOfStockRefund(supabaseUrl, serviceKey, payment.id);
    }
    return;
  }

  const now = new Date().toISOString();
  const patch: any = {
    status: mappedStatus,
    provider_status: providerStatus,
    initiation_state: "accepted",
    transaction_id: providerTxnId,
    callback_payload: rawBody,
    updated_at: now,
  };
  if (mappedStatus === "completed") patch.completed_at = now;
  if (mappedStatus === "failed") patch.failed_at = now;
  if (mappedStatus === "cancelled") patch.cancelled_at = now;
  if (mappedStatus === "expired") patch.expired_at = now;

  const patchRes = await fetch(
    `${supabaseUrl}/rest/v1/payments?id=eq.${payment.id}&status=eq.pending`,
    {
      method: "PATCH",
      headers: sbHeaders(serviceKey),
      body: JSON.stringify(patch),
    },
  );
  if (!patchRes.ok) {
    const txt = await patchRes.text();
    throw new Error(
      `Failed to update payment status: ${patchRes.status} ${txt}`,
    );
  }
  if (
    mappedStatus === "completed" &&
    payment.provider === "pawapay" &&
    payment.operation_type === "deposit" &&
    payment.product_order_id
  ) {
    await ensureProductOrderFulfillment(
      supabaseUrl,
      serviceKey,
      payment.id,
    );
    await startOutOfStockRefund(supabaseUrl, serviceKey, payment.id);
  }
  if (
    payment.operation_type === "refund" &&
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
}

async function reconcileFromPawaPay(
  supabaseUrl: string,
  serviceKey: string,
  payment: any,
): Promise<string | null> {
  if (payment.provider !== "pawapay" || !payment.provider_reference) {
    return null;
  }

  const operationType = payment.operation_type === "refund"
    ? "refund"
    : "deposit";
  const endpoint = operationType === "refund" ? "refunds" : "deposits";
  const { status, data } = await pawapayGetWithRetry(
    `/v2/${endpoint}/${encodeURIComponent(payment.provider_reference)}`,
    { attempts: 2, timeoutMs: 3_500 },
  );
  if (status !== 200 || data?.status !== "FOUND" || !data.data) return null;

  const transaction = data.data as Record<string, unknown>;
  const providerReference = operationType === "refund"
    ? transaction.refundId
    : transaction.depositId;
  if (
    providerReference !== payment.provider_reference ||
    !Number.isFinite(Number(transaction.amount)) ||
    Number(transaction.amount) !== Number(payment.amount) ||
    transaction.currency !== payment.currency
  ) {
    throw new Error(
      "pawaPay status response does not match the stored payment",
    );
  }

  const mappedStatus = mapStatus(transaction.status);
  if (!mappedStatus) return null;
  await updatePayment(
    supabaseUrl,
    serviceKey,
    payment,
    mappedStatus,
    typeof transaction.status === "string"
      ? transaction.status.toUpperCase()
      : null,
    typeof transaction.providerTransactionId === "string"
      ? transaction.providerTransactionId
      : null,
    transaction,
  );
  return mappedStatus;
}

export async function serve(req: Request): Promise<Response> {
  const jsonAck = (payload: unknown, status = 200) =>
    new Response(JSON.stringify(payload), {
      status,
      headers: { "Content-Type": "application/json" },
    });

  if (req.method !== "POST") {
    return jsonAck({ error: "Method not allowed" }, 405);
  }

  // --- Step 1: Capture raw body bytes BEFORE parsing ---
  // We need the raw bytes for Content-Digest and signature verification.
  let rawBody: Uint8Array;
  try {
    rawBody = new Uint8Array(await req.arrayBuffer());
  } catch {
    console.error("pawapay-callback: cannot read request body");
    return jsonAck({ error: "cannot read request body" }, 400);
  }

  // --- Step 2: Verify RFC 9421 signature before any state change ---
  let verification: VerificationResult;
  try {
    const vr = await verifyPawaPayCallback(req, rawBody);
    verification = vr.result;
    // Re-construct req from raw body for downstream parsing (Deno Request is
    // single-use; we already consumed it via arrayBuffer). We pass rawBody to
    // verification which already validated Content-Digest against it.
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    console.error(`pawapay-callback: verification error: ${msg}`);
    return jsonAck({ error: "signature verification unavailable" }, 503);
  }

  if (!verification.valid) {
    // Never trust a status from an unsigned or invalid callback. Use its
    // reference only to locate the local row, then confirm with pawaPay.
    let body: any = null;
    try {
      body = JSON.parse(new TextDecoder().decode(rawBody));
    } catch {
      return jsonAck({ error: "invalid JSON body" }, 400);
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !serviceKey) {
      return jsonAck({ error: "server configuration error" }, 500);
    }

    const reference = extractReference(body);
    const signatureState = verification.reason === "unsigned_callback"
      ? "missing"
      : "invalid";
    console.warn("pawapay-callback: signature verification did not pass", {
      signatureState,
      reason: verification.reason ?? "unknown",
      reference: maskRef(reference),
    });
    if (!reference || typeof reference !== "string") {
      return jsonAck({ error: "callback signature required" }, 401);
    }

    try {
      await persistCallbackLog(
        supabaseUrl,
        serviceKey,
        detectOperation(body),
        reference,
        body?.status ?? body?.refund?.status ?? null,
        body,
        false,
      );
      const payment = await findPayment(supabaseUrl, serviceKey, reference);
      if (!payment) {
        return jsonAck({ received: true, reconciled: false }, 200);
      }
      const providerStatus = await reconcileFromPawaPay(
        supabaseUrl,
        serviceKey,
        payment,
      );
      if (providerStatus && providerStatus !== "pending") {
        return jsonAck({ received: true, reconciled: true }, 200);
      }
      return jsonAck({ received: true, reconciled: false }, 202);
    } catch (error) {
      const name = error instanceof Error ? error.name : "unknown";
      console.error(
        `pawapay-callback: authoritative reconciliation failed for ${
          maskRef(reference)
        } (${name})`,
      );
      return jsonAck({ error: "status reconciliation unavailable" }, 503);
    }
  }

  // --- Step 3: Parse JSON body (signature already validated) ---
  let body: any;
  try {
    body = JSON.parse(new TextDecoder().decode(rawBody));
  } catch {
    console.error("pawapay-callback: invalid JSON body");
    return jsonAck({ error: "invalid JSON body" }, 400);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceKey) {
    console.error("pawapay-callback: server configuration error");
    return jsonAck({ error: "server configuration error" }, 500);
  }

  const operationType = detectOperation(body);
  const reference = extractReference(body);
  const rawStatus = body?.status ?? body?.refund?.status ?? null;
  const mappedStatus = mapStatus(rawStatus);
  const providerTxnId = body?.providerTransactionId ?? null;
  const providerStatus = typeof rawStatus === "string"
    ? rawStatus.toUpperCase()
    : null;
  // Validate payload fields.
  if (
    !reference || typeof reference !== "string" ||
    (body?.amount == null && body?.refund?.amount == null) ||
    (body?.currency == null && body?.refund?.currency == null) ||
    mappedStatus == null
  ) {
    console.error("pawapay-callback: payload failed validation");
    // Still log with signature_valid: true (signature was valid, payload incomplete)
    try {
      await persistCallbackLog(
        supabaseUrl,
        serviceKey,
        operationType,
        reference ?? "unknown",
        rawStatus,
        body,
        true,
      );
    } catch {
      // Don't mask the 400.
    }
    return jsonAck({ error: "invalid payload" }, 400);
  }

  try {
    const payment = await findPayment(supabaseUrl, serviceKey, reference);

    // Persist callback audit log with accurate signature_valid result.
    await persistCallbackLog(
      supabaseUrl,
      serviceKey,
      operationType,
      reference,
      rawStatus,
      body,
      true, // signature verified above
    );

    if (payment) {
      await updatePayment(
        supabaseUrl,
        serviceKey,
        payment,
        mappedStatus,
        providerStatus,
        providerTxnId,
        body,
      );
    } else {
      console.warn(
        `pawapay-callback: no payment row for reference ${maskRef(reference)}`,
      );
    }

    return jsonAck({ received: true }, 200);
  } catch (e) {
    // DB or sync error — return 500 so PawaPay retries. Do NOT report success.
    const msg = e instanceof Error ? e.message : String(e);
    console.error(
      `pawapay-callback: processing error for ${maskRef(reference)}: ${msg}`,
    );
    return jsonAck({ error: "processing error", message: msg }, 500);
  }
}

Deno.serve(serve);
