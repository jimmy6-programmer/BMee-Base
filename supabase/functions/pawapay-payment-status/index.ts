// supabase/functions/pawapay-payment-status/index.ts
//
// Purpose:
//   Retrieve the latest payment status for a given PawaPay reference
//   (depositId) or our internal payment id. This powers the Flutter app's
//   polling/refresh of pending payments without ever touching PawaPay directly.
//
// Query params (GET):
//   reference  -> PawaPay provider_reference (depositId)
//   paymentId  -> our internal payments.id
//
// Output (200):
//   {
//     "id": "...",
//     "providerReference": "...",
//     "transactionId": "...",
//     "status": "pending|completed|failed|cancelled|expired",
//     "amount": 15.0,
//     "currency": "RWF",
//     "operationType": "deposit",
//     "updatedAt": "2026-..."
//   }
//
// Optional: if ?refresh=true and reference is provided, we first call
// PawaPay's Check Deposit Status to sync the latest status before returning.
//
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { pawapayGet, errorResponse, jsonResponse } from "../_shared/pawapay.ts";

serve(async (req: Request) => {
  const url = new URL(req.url);
  const reference = url.searchParams.get("reference");
  const paymentId = url.searchParams.get("paymentId");
  const refresh = url.searchParams.get("refresh") === "true";

  if (!reference && !paymentId) {
    return errorResponse("Provide either ?reference or ?paymentId");
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceKey) {
    return errorResponse("Server configuration error", 500);
  }

  // 1) Locate the payment row.
  let selectUrl: string;
  if (paymentId) {
    selectUrl = `${supabaseUrl}/rest/v1/payments?id=eq.${encodeURIComponent(paymentId)}&select=*&limit=1`;
  } else {
    selectUrl = `${supabaseUrl}/rest/v1/payments?provider_reference=eq.${encodeURIComponent(reference!)}&select=*&limit=1`;
  }

  const res = await fetch(selectUrl, {
    headers: { "Authorization": `Bearer ${serviceKey}`, "apikey": serviceKey },
  });
  if (!res.ok) {
    return errorResponse("Failed to load payment", 502);
  }
  const rows = await res.json();
  if (!rows || rows.length === 0) {
    return errorResponse("Payment not found", 404);
  }
  const payment = rows[0];

  // 2) Optionally refresh from PawaPay Check Deposit Status.
  if (refresh && payment.operation_type === "deposit" && payment.provider_reference) {
    try {
      const { status, data } = await pawapayGet(
        `/deposits/${encodeURIComponent(payment.provider_reference)}`,
      );
      if (status === 200 && data && data.status) {
        const mapped = ({ COMPLETED: "completed", PROCESSING: "pending", FAILED: "failed", EXPIRED: "expired", REJECTED: "failed" } as Record<string, string>)[data.status] ?? payment.status;
        if (mapped !== payment.status) {
          await fetch(`${supabaseUrl}/rest/v1/payments?id=eq.${payment.id}`, {
            method: "PATCH",
            headers: {
              "Authorization": `Bearer ${serviceKey}`,
              "Content-Type": "application/json",
              "apikey": serviceKey,
              "Prefer": "return=minimal",
            },
            body: JSON.stringify({
              status: mapped,
              transaction_id: data.providerTransactionId ?? payment.transaction_id,
              callback_payload: data,
            }),
          });
          payment.status = mapped;
        }
      }
    } catch (e) {
      console.error("pawapay-payment-status: refresh failed", e);
    }
  }

  return jsonResponse({
    id: payment.id,
    providerReference: payment.provider_reference,
    merchantReference: payment.merchant_reference,
    transactionId: payment.transaction_id,
    operator: payment.operator,
    providerStatus: payment.provider_status,
    status: payment.status,
    amount: payment.amount,
    currency: payment.currency,
    operationType: payment.operation_type,
    parentPaymentId: payment.parent_payment_id,
    updatedAt: payment.updated_at,
  });
});
