// supabase/functions/pawapay-initiate-payment/index.ts
//
// Purpose:
//   Receive a payment request from the Flutter app (or admin dashboard) and
//   forward it to PawaPay as a DEPOSIT. The PawaPay API key is read from
//   Supabase Secrets here and NEVER exposed to the client.
//
// Security / correctness:
//   - Requires an authenticated Supabase user (verify_jwt = true).
//   - Confirms the linked booking OR product order exists and belongs to the user.
//   - Reserves the pending payment row before contacting pawaPay. Database
//     unique indexes serialize active operations for each parent.
//   - Reuses the persisted provider_reference during ambiguous-outcome recovery.
//
// Input (JSON body):
//   {
//     "bookingId":   "uuid" | null,
//     "productOrderId": "uuid" | null,
//     "phoneNumber": "+2507...",
//     "amount": 15.00,
//     "currency": "RWF",
//     "country": "RW",
//     "paymentMethod": "mobile_money"
//   }
//
// Output (200):
//   { "paymentReference": "<pawapay depositId>", "transactionId": null, "status": "pending" }
//
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import {
  getActiveDepositOptions,
  pawapayGet,
  pawapayPost,
  validateDepositInput,
  uuidv4,
  errorResponse,
  jsonResponse,
} from "../_shared/pawapay.ts";

interface InitiateRequest {
  bookingId?: string | null;
  productOrderId?: string | null;
  phoneNumber: string;
  amount: number;
  currency: string;
  country: string;
  provider: string;
  paymentMethod?: string;
}

function sbHeaders(serviceKey: string) {
  return {
    "Authorization": `Bearer ${serviceKey}`,
    "Content-Type": "application/json",
    "apikey": serviceKey,
    "Prefer": "return=representation",
  };
}

function valuesMatch(actual: unknown, expected: unknown): boolean {
  if (Object.is(actual, expected)) return true;
  if (actual === null || expected === null || typeof actual !== typeof expected) {
    return false;
  }
  if (Array.isArray(actual) || Array.isArray(expected)) {
    return Array.isArray(actual) && Array.isArray(expected) &&
      actual.length === expected.length &&
      actual.every((value, index) => valuesMatch(value, expected[index]));
  }
  if (typeof actual === "object" && typeof expected === "object") {
    const actualRecord = actual as Record<string, unknown>;
    const expectedRecord = expected as Record<string, unknown>;
    const expectedKeys = Object.keys(expectedRecord);
    return expectedKeys.every((key) =>
      Object.hasOwn(actualRecord, key) &&
        valuesMatch(actualRecord[key], expectedRecord[key])
    );
  }
  return false;
}

export async function handler(req: Request): Promise<Response> {
  if (req.method !== "POST") return errorResponse("Method not allowed", 405);

  const authHeader = req.headers.get("Authorization") ?? "";
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceKey) return errorResponse("Server configuration error", 500);

  // 1) Authenticate the caller.
  const meRes = await fetch(`${supabaseUrl}/auth/v1/user`, {
    headers: { "Authorization": authHeader, "apikey": serviceKey },
  });
  if (!meRes.ok) return errorResponse("Authentication required", 401);
  const user = await meRes.json();
  if (!user?.id) return errorResponse("Authentication required", 401);
  const userId = user.id;

  let payload: InitiateRequest;
  try {
    payload = await req.json();
  } catch {
    return errorResponse("Invalid JSON body");
  }

  // 2) Validation.
  const { bookingId, productOrderId, phoneNumber, amount, country, provider, paymentMethod } = payload;

  if (typeof phoneNumber !== "string" || !phoneNumber) {
    return errorResponse("phoneNumber is required");
  }
  if (typeof amount !== "number" || !Number.isFinite(amount) || amount <= 0) {
    return errorResponse("amount must be a positive number");
  }
  if (typeof country !== "string" || typeof provider !== "string" ||
      typeof payload.currency !== "string") {
    return errorResponse("country, provider, and currency are required");
  }
  if ((!bookingId && !productOrderId) || (bookingId && productOrderId)) {
    return errorResponse("Provide exactly one of bookingId or productOrderId");
  }

  let depositOptions;
  try {
    depositOptions = await getActiveDepositOptions();
  } catch (error) {
    console.error("[pawapay-initiate] active configuration unavailable", error);
    return errorResponse("Payment configuration is temporarily unavailable", 503);
  }
  const validatedDeposit = validateDepositInput({
    country,
    provider,
    currency: payload.currency,
    phoneNumber,
    amount,
  }, depositOptions);
  if (!validatedDeposit) {
    return errorResponse("Unsupported or invalid country, operator, currency, phone number, or amount", 400);
  }
  const { option, msisdn, amount: amountStr } = validatedDeposit;
  const currency = option.currency;

  // 3) Confirm the parent exists and belongs to this user.
  let parentStatus: string | null = null;
  try {
    if (bookingId) {
      const r = await fetch(
        `${supabaseUrl}/rest/v1/bookings?id=eq.${encodeURIComponent(bookingId)}&select=id,user_id,status,final_price,currency,country&limit=1`,
        { headers: { "Authorization": `Bearer ${serviceKey}`, "apikey": serviceKey } },
      );
      if (!r.ok) throw new Error(`Booking lookup failed: ${r.status}`);
      const rows = await r.json();
      if (!rows?.length) {
        console.error(`[pawapay-initiate] booking ${bookingId} not found for user ${userId}`);
        return errorResponse("Booking not found", 404);
      }
      if (rows[0].user_id !== userId) {
        console.error(`[pawapay-initiate] booking ${bookingId} does not belong to user ${userId}`);
        return errorResponse("Booking does not belong to user", 403);
      }
      if (Number(rows[0].final_price) !== amount ||
          rows[0].currency !== currency || rows[0].country !== country) {
        return errorResponse("Payment details do not match the booking", 400);
      }
      parentStatus = rows[0].status;
      console.error(`[pawapay-initiate] booking ${bookingId} status=${parentStatus} user=${userId}`);
      if (parentStatus === "paid") {
        return errorResponse("Booking has already been paid.", 409);
      }
      if (parentStatus === "confirmed") {
        return errorResponse("Booking has already been confirmed.", 409);
      }
      if (parentStatus === "completed") {
        return errorResponse("Booking has already been completed.", 409);
      }
      if (parentStatus === "cancelled") {
        return errorResponse("Booking has been cancelled.", 409);
      }
      if (parentStatus !== "pending") {
        return errorResponse("Booking is not in a payable state. Current status: " + parentStatus, 409);
      }
    } else if (productOrderId) {
      const r = await fetch(
        `${supabaseUrl}/rest/v1/product_orders?id=eq.${encodeURIComponent(productOrderId)}&select=id,user_id,status,total_amount,currency,country&limit=1`,
        { headers: { "Authorization": `Bearer ${serviceKey}`, "apikey": serviceKey } },
      );
      if (!r.ok) throw new Error(`Product order lookup failed: ${r.status}`);
      const rows = await r.json();
      if (!rows?.length) {
        console.error(`[pawapay-initiate] product_order ${productOrderId} not found for user ${userId}`);
        return errorResponse("Product order not found", 404);
      }
      if (rows[0].user_id !== userId) {
        console.error(`[pawapay-initiate] product_order ${productOrderId} does not belong to user ${userId}`);
        return errorResponse("Product order does not belong to user", 403);
      }
      if (Number(rows[0].total_amount) !== amount ||
          rows[0].currency !== currency || rows[0].country !== country) {
        return errorResponse("Payment details do not match the product order", 400);
      }
      parentStatus = rows[0].status;
      console.error(`[pawapay-initiate] product_order ${productOrderId} status=${parentStatus} user=${userId}`);
      if (parentStatus === "paid") {
        return errorResponse("Product order has already been paid.", 409);
      }
      if (parentStatus === "completed") {
        return errorResponse("Product order has already been completed.", 409);
      }
      if (parentStatus === "cancelled") {
        return errorResponse("Product order has been cancelled.", 409);
      }
      if (parentStatus !== "pending") {
        return errorResponse("Product order is not in a payable state. Current status: " + parentStatus, 409);
      }
    }
  } catch (e) {
    console.error("initiate: parent lookup failed", e);
    return errorResponse("Failed to validate booking/order", 502);
  }

  const depositId = uuidv4();
  const merchantReference = `BL-${country}-${depositId.slice(0, 8).toUpperCase()}`;
  const body = (reference: string, merchantRef: string) => ({
    depositId: reference,
    amount: amountStr,
    currency,
    payer: {
      type: "MMO" as const,
      accountDetails: { phoneNumber: msisdn, provider: option.provider },
    },
    metadata: [
      { bookingId: bookingId ?? "" },
      { productOrderId: productOrderId ?? "" },
      { merchantReference: merchantRef },
    ],
  });
  const reserveUrl = `${supabaseUrl}/rest/v1/rpc/reserve_pawapay_deposit`;
  const reserveRes = await fetch(reserveUrl, {
    method: "POST",
    headers: {
      ...sbHeaders(serviceKey),
      "Prefer": "return=representation",
    },
    body: JSON.stringify({
      p_parent_type: bookingId ? "booking" : "product_order",
      p_parent_id: bookingId ?? productOrderId,
      p_user_id: userId,
      p_provider_reference: depositId,
      p_merchant_reference: merchantReference,
      p_amount: amount,
      p_currency: currency,
      p_country: country,
      p_operator: option.provider,
      p_phone_number: phoneNumber,
      p_payment_method: paymentMethod ?? "mobile_money",
    }),
  });

  let payment: Record<string, unknown> | null = null;
  let isNewReservation = false;
  if (reserveRes.ok) {
    const reservation = await reserveRes.json();
    if (reservation?.ok !== true) {
      const errors: Record<string, [string, number]> = {
        not_found: ["Booking or product order not found", 404],
        forbidden: ["Booking or product order does not belong to user", 403],
        parent_not_payable: ["Booking or product order is not payable", 409],
        payment_details_mismatch: ["Payment details do not match the booking or order", 400],
        operation_conflict: ["A different payment is already active for this booking or order", 409],
        invalid_parent_type: ["Invalid payment parent type", 400],
      };
      const [message, status] = errors[String(reservation?.code)] ??
        ["Could not reserve payment", 502];
      return errorResponse(message, status);
    }
    payment = reservation.payment ?? null;
    isNewReservation = reservation.created === true;
  } else if (reserveRes.status === 409) {
    const parentFilter = bookingId
      ? `booking_id=eq.${encodeURIComponent(bookingId)}`
      : `product_order_id=eq.${encodeURIComponent(productOrderId!)}`;
    const existingRes = await fetch(
      `${supabaseUrl}/rest/v1/payments?${parentFilter}&operation_type=eq.deposit&status=eq.pending&select=*&limit=1`,
      { headers: { "Authorization": `Bearer ${serviceKey}`, "apikey": serviceKey } },
    );
    if (!existingRes.ok) {
      return errorResponse("Could not load the active payment reservation", 502);
    }
    const existingRows = await existingRes.json();
    payment = existingRows?.[0] ?? null;
    if (!payment) return errorResponse("Payment reservation conflict; retry safely", 503);
    if (Number(payment.amount) !== amount ||
        payment.currency !== currency ||
        payment.country !== country ||
        payment.operator !== option.provider ||
        payment.phone_number !== phoneNumber) {
      return errorResponse("A different payment is already active for this order", 409);
    }
  } else {
    const message = await reserveRes.text();
    console.error("Failed to reserve payment before provider request:", reserveRes.status, message);
    return errorResponse("Could not reserve payment. No provider request was sent.", 502);
  }

  if (!payment?.provider_reference) {
    return errorResponse("Payment reservation did not return a provider reference", 502);
  }
  const reference = String(payment.provider_reference);
  const storedMerchantReference = String(payment.merchant_reference ?? merchantReference);
  const storedRequest = body(reference, storedMerchantReference);
  const paymentResponse = (
    status = "pending",
    additional: Record<string, unknown> = {},
  ) => jsonResponse({
    paymentReference: reference,
    merchantReference: storedMerchantReference,
    transactionId: payment?.transaction_id ?? null,
    status,
    databaseStatus: payment?.status ?? null,
    ...additional,
  });

  const updateReservation = async (
    patch: Record<string, unknown>,
    paymentStatus?: string,
  ): Promise<boolean> => {
    const filter = paymentStatus
      ? `&status=eq.${paymentStatus}`
      : "";
    const res = await fetch(
      `${supabaseUrl}/rest/v1/payments?id=eq.${encodeURIComponent(String(payment!.id))}${filter}`,
      {
        method: "PATCH",
        headers: {
          "Authorization": `Bearer ${serviceKey}`,
          "apikey": serviceKey,
          "Content-Type": "application/json",
          "Prefer": "return=representation",
        },
        body: JSON.stringify(patch),
      },
    );
    if (!res.ok) return false;
    const rows = await res.json();
    if (Array.isArray(rows) && rows.length > 0) {
      Object.assign(payment, rows[0]);
      return valuesMatch(rows[0], {
        id: payment!.id,
        provider_reference: reference,
        operation_type: "deposit",
        booking_id: bookingId ?? null,
        product_order_id: productOrderId ?? null,
      }) && valuesMatch(rows[0], patch);
    }
    const latest = await fetch(
      `${supabaseUrl}/rest/v1/payments?id=eq.${encodeURIComponent(String(payment!.id))}&select=*&limit=1`,
      {
        headers: {
          "Authorization": `Bearer ${serviceKey}`,
          "apikey": serviceKey,
        },
      },
    );
    if (!latest.ok) return false;
    const latestRows = await latest.json();
    if (!latestRows?.length) return false;
    Object.assign(payment, latestRows[0]);
    return valuesMatch(latestRows[0], {
      id: payment!.id,
      provider_reference: reference,
      operation_type: "deposit",
      booking_id: bookingId ?? null,
      product_order_id: productOrderId ?? null,
    }) && valuesMatch(latestRows[0], patch);
  };

  // A new reservation may be submitted immediately. A pre-existing pending
  // row must first be reconciled by its persisted pawaPay ID.
  if (!isNewReservation && payment.initiation_state !== "accepted") {
    try {
      const { status, data } = await pawapayGet(
        `/v2/deposits/${encodeURIComponent(reference)}`,
      );
      if (status !== 200 || !data) {
        return paymentResponse("pending", { reconciliationRequired: true });
      }
      if (data.status === "FOUND" && data.data) {
        const transaction = data.data as Record<string, unknown>;
        if (transaction.depositId !== reference ||
            Number(transaction.amount) !== amount ||
            transaction.currency !== currency) {
          return errorResponse("pawaPay deposit lookup did not match reservation", 502);
        }
        const providerStatus = String(transaction.status ?? "").toUpperCase();
        const finalStatus: Record<string, string> = {
          COMPLETED: "completed",
          FAILED: "failed",
          EXPIRED: "expired",
          REJECTED: "failed",
        };
        const mapped = finalStatus[providerStatus];
        const patch: Record<string, unknown> = {
          provider_status: providerStatus,
          callback_payload: transaction,
          initiation_state: "accepted",
          updated_at: new Date().toISOString(),
        };
        if (mapped) {
          patch.status = mapped;
          patch[`${mapped}_at`] = new Date().toISOString();
        }
        const persisted = await updateReservation(patch, "pending");
        if (!persisted) {
          return paymentResponse("pending", {
            providerStatus,
            persistenceStatus: "failed",
            reconciliationRequired: true,
          });
        }
        payment.status = mapped ?? "pending";
        payment.initiation_state = "accepted";
        payment.provider_status = providerStatus;
        return paymentResponse(mapped ?? "pending", {
          reconciliationRequired: false,
          persistenceStatus: "succeeded",
        });
      }
      if (data.status !== "NOT_FOUND") {
        return paymentResponse("pending", { reconciliationRequired: true });
      }
    } catch (error) {
      console.error("[pawapay-initiate] deposit reconciliation failed", error);
      return paymentResponse("pending", { reconciliationRequired: true });
    }
  }

  if (!isNewReservation && payment.initiation_state === "accepted") {
    return paymentResponse("pending", { replayed: true });
  }

  if (!(await updateReservation({
    initiation_state: "submitting",
    provider_status: "SUBMITTING",
  }, "pending"))) {
    return paymentResponse("pending", { reconciliationRequired: true });
  }

  try {
    const { status, data } = await pawapayPost("/v2/deposits", storedRequest);
    if (status === 200 && data?.status === "REJECTED") {
      const failureReason = data.failureReason ?? null;
      const persisted = await updateReservation({
        status: "failed",
        initiation_state: "rejected",
        provider_status: "REJECTED",
        callback_payload: data,
        failed_at: new Date().toISOString(),
      }, "pending");
      if (!persisted) {
        return paymentResponse("pending", {
          providerStatus: "REJECTED",
          persistenceStatus: "failed",
          reconciliationRequired: true,
        });
      }
      return errorResponse(
        failureReason?.failureMessage || "pawaPay rejected the deposit",
        502,
        { pawapay: data, failureReason },
      );
    }
    if (status === 200 &&
        (data?.status === "ACCEPTED" || data?.status === "DUPLICATE_IGNORED")) {
      const persisted = await updateReservation({
        initiation_state: "accepted",
        provider_status: data.status,
      }, "pending");
      if (!persisted) {
        return paymentResponse("pending", {
          providerStatus: data.status,
          persistenceStatus: "failed",
          reconciliationRequired: true,
        });
      }
      payment.initiation_state = "accepted";
      payment.provider_status = data.status;
      return paymentResponse("pending");
    }

    const persisted = await updateReservation({
      initiation_state: "unknown",
      provider_status: "INITIATION_UNKNOWN",
    }, "pending");
    return paymentResponse("pending", {
      persistenceStatus: persisted ? "succeeded" : "failed",
      reconciliationRequired: true,
    });
  } catch (error) {
    console.error("[pawapay-initiate] provider outcome is unknown", error);
    const persisted = await updateReservation({
      initiation_state: "unknown",
      provider_status: "INITIATION_UNKNOWN",
    }, "pending");
    return paymentResponse("pending", {
      persistenceStatus: persisted ? "succeeded" : "failed",
      reconciliationRequired: true,
    });
  }
}

if (import.meta.main) serve(handler);
