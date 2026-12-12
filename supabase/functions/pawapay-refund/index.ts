// supabase/functions/pawapay-refund/index.ts
//
// Purpose:
//   Allow the ADMIN dashboard to initiate a refund through PawaPay by
//   referencing a completed deposit. The PawaPay API key stays server-side.
//
// This endpoint requires admin privileges: the caller must be an
// authenticated user whose `users.role = 'admin'`. We verify this before
// issuing any financial request.
//
// Input (JSON body):
//   {
//     "paymentId": "uuid",       // our payments.id (deposit, completed)
//     "amount": 15.00            // optional: full refund if omitted
//   }
//
// Output (200):
//   {
//     "refundId": "<pawapay refundId>",
//     "status": "pending"
//   }
//
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { pawapayPost, uuidv4, errorResponse, jsonResponse } from "../_shared/pawapay.ts";

interface RefundRequest {
  paymentId: string;
  amount?: number;
}

// Verify the caller is an admin (mirrors RLS policy convention).
async function requireAdmin(supabaseUrl: string, serviceKey: string, authHeader: string): Promise<boolean> {
  const me = await fetch(`${supabaseUrl}/auth/v1/user`, {
    headers: { "Authorization": authHeader, "apikey": serviceKey },
  });
  if (!me.ok) return false;
  const user = await me.json();
  if (!user?.id) return false;

  const roleRes = await fetch(
    `${supabaseUrl}/rest/v1/users?id=eq.${user.id}&select=role&limit=1`,
    { headers: { "Authorization": `Bearer ${serviceKey}`, "apikey": serviceKey } },
  );
  if (!roleRes.ok) return false;
  const roleRows = await roleRes.json();
  return roleRows?.length > 0 && roleRows[0].role === "admin";
}

serve(async (req: Request) => {
  if (req.method !== "POST") {
    return errorResponse("Method not allowed", 405);
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceKey) {
    return errorResponse("Server configuration error", 500);
  }

  // 1) Admin gate.
  const admin = await requireAdmin(supabaseUrl, serviceKey, authHeader);
  if (!admin) {
    return errorResponse("Admin privileges required", 403);
  }

  // 2) Parse + validate input.
  let payload: RefundRequest;
  try {
    payload = await req.json();
  } catch {
    return errorResponse("Invalid JSON body");
  }
  if (!payload.paymentId) {
    return errorResponse("paymentId is required");
  }

  // 3) Load the deposit payment row.
  const payRes = await fetch(
    `${supabaseUrl}/rest/v1/payments?id=eq.${encodeURIComponent(payload.paymentId)}&select=*&limit=1`,
    { headers: { "Authorization": `Bearer ${serviceKey}`, "apikey": serviceKey } },
  );
  if (!payRes.ok) return errorResponse("Failed to load payment", 502);
  const rows = await payRes.json();
  if (!rows?.length) return errorResponse("Payment not found", 404);

  const payment = rows[0];
  if (payment.operation_type !== "deposit") {
    return errorResponse("Only deposits can be refunded");
  }
  if (payment.status !== "completed") {
    return errorResponse("Only completed payments can be refunded", 409);
  }

  const refundId = uuidv4();
  const refundAmount = payload.amount ?? payment.amount;

  // 4) Call PawaPay refund endpoint.
  try {
    const { status, data } = await pawapayPost("/refunds", {
      refundId,
      depositId: payment.provider_reference,
      amount: refundAmount.toFixed(2),
      metadata: [{ fieldName: "paymentId", fieldValue: payment.id }],
    });

    if (status !== 200 || !data || data.status === "REJECTED") {
      console.error("PawaPay refund rejected:", status, JSON.stringify(data));
      return errorResponse("PawaPay rejected the refund", 502, { pawapay: data });
    }

    // 5) Record the refund as a new payment row (operation_type=refund).
    await fetch(`${supabaseUrl}/rest/v1/payments`, {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${serviceKey}`,
        "Content-Type": "application/json",
        "apikey": serviceKey,
        "Prefer": "return=minimal",
      },
      body: JSON.stringify({
        booking_id: payment.booking_id,
        product_order_id: payment.product_order_id,
        provider: "pawapay",
        provider_reference: refundId,
        parent_payment_id: payment.id,
        merchant_reference: payment.merchant_reference,
        transaction_id: null,
        amount: refundAmount,
        currency: payment.currency,
        country: payment.country,
        phone_number: payment.phone_number,
        payment_method: payment.payment_method,
        status: "pending",
        provider_status: "PENDING",
        operation_type: "refund",
        callback_payload: data,
      }),
    });

    // Mark the original deposit as refunded for quick admin filtering.
    await fetch(`${supabaseUrl}/rest/v1/payments?id=eq.${payment.id}`, {
      method: "PATCH",
      headers: {
        "Authorization": `Bearer ${serviceKey}`,
        "Content-Type": "application/json",
        "apikey": serviceKey,
        "Prefer": "return=minimal",
      },
      body: JSON.stringify({ refunded_at: new Date().toISOString() }),
    });

    return jsonResponse({ refundId, status: "pending" });
  } catch (err) {
    console.error("pawapay-refund error:", err);
    return errorResponse("Internal error while issuing refund", 500);
  }
});
