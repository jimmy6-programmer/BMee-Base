import { assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { handler } from "./index.ts";

const SUPABASE_URL = "https://test.supabase.co";
const PAYMENT_ID = "payment-1";
const originalPayment = {
  id: PAYMENT_ID,
  operation_type: "deposit",
  status: "completed",
  provider: "pawapay",
  provider_reference: "deposit-reference",
  operator: "TEST_PROVIDER",
  country: "RW",
  currency: "RWF",
  amount: 15000,
  booking_id: "booking-1",
  product_order_id: null,
  phone_number: "250788123456",
  payment_method: "mobile_money",
  merchant_reference: "merchant-reference",
};

type Options = {
  authStatus?: number;
  role?: string;
  payment?: Record<string, unknown> | null;
  paymentStatus?: number;
  activeStatus?: number;
  activeProvider?: boolean;
  providerStatus?: number;
  providerBody?: Record<string, unknown>;
  throwAfterAcceptance?: boolean;
  reservationStatus?: number;
  completedRefunds?: number[];
  patchStatus?: number;
  lookupBody?: Record<string, unknown>;
  zeroRowsAfterProvider?: boolean;
  readStatus?: number;
  conflictingStatus?: string;
};

function response(body: unknown, status = 200): Response {
  return new Response(body === null ? null : JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function setup(options: Options = {}) {
  const previousFetch = globalThis.fetch;
  const keys = [
    "SUPABASE_URL",
    "SUPABASE_SERVICE_ROLE_KEY",
    "PAWAPAY_API_KEY",
    "PAWAPAY_RECONCILE_SECRET",
  ];
  const previousEnv = new Map(keys.map((key) => [key, Deno.env.get(key)]));
  const calls: Array<
    { url: string; method: string; body?: Record<string, unknown> }
  > = [];
  const reservations = new Map<string, Record<string, unknown>>();
  const providerRequests = new Map<string, Record<string, unknown>>();
  Deno.env.set("SUPABASE_URL", SUPABASE_URL);
  Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "test-service-key");
  Deno.env.set("PAWAPAY_API_KEY", "test-only-key");

  globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    const method = init?.method ?? "GET";
    const body = typeof init?.body === "string"
      ? JSON.parse(init.body) as Record<string, unknown>
      : undefined;
    calls.push({ url, method, body });

    if (url.includes("/auth/v1/user")) {
      return response({ id: "admin-1" }, options.authStatus ?? 200);
    }
    if (url.includes("/rest/v1/users")) {
      return response([{ role: options.role ?? "admin" }]);
    }
    if (url.includes("/rest/v1/payments") && method === "GET") {
      const requestedId = new URL(url).searchParams.get("id")?.replace(
        "eq.",
        "",
      );
      const requestedRefund = [...reservations.values()].find((refund) =>
        refund.id === requestedId
      );
      const isRefundReload = requestedRefund !== undefined;
      return response(
        isRefundReload
          ? [requestedRefund]
          : options.payment === null
          ? []
          : [options.payment ?? originalPayment],
        providerRequests.size > 0 && isRefundReload
          ? options.readStatus ?? options.paymentStatus ?? 200
          : options.paymentStatus ?? 200,
      );
    }
    if (url.includes("/v2/active-conf")) {
      if (options.activeStatus && options.activeStatus !== 200) {
        return response(
          { error: "configuration unavailable" },
          options.activeStatus,
        );
      }
      const providers = options.activeProvider === false ? [] : [{
        provider: "TEST_PROVIDER",
        displayName: "Test provider",
        currencies: [{
          currency: "RWF",
          operationTypes: {
            REFUND: {
              status: "OPERATIONAL",
              minAmount: "100",
              maxAmount: "100000",
              decimalsInAmount: "NONE",
            },
          },
        }],
      }];
      return response({ countries: [{ country: "RWA", providers }] });
    }
    if (url.includes("/rpc/reserve_pawapay_refund")) {
      if (options.reservationStatus && options.reservationStatus !== 200) {
        return response(
          { message: "Refund total exceeds captured amount" },
          options.reservationStatus,
        );
      }
      const existing = [...reservations.values()].find((refund) =>
        refund.idempotency_key === body?.p_idempotency_key
      );
      if (existing) {
        if (
          existing.parent_payment_id !== body?.p_payment_id ||
          Number(existing.amount) !== Number(body?.p_amount)
        ) {
          return response(
            { message: "Idempotency key parameter mismatch" },
            400,
          );
        }
        return response({ created: false, payment: existing });
      }
      const active = [...reservations.values()].find((refund) =>
        refund.status === "pending" &&
        refund.parent_payment_id === body?.p_payment_id
      );
      if (active) {
        return response({ message: "Different refund pending" }, 409);
      }
      const alreadyRefunded = (options.completedRefunds ?? []).reduce(
        (sum, n) => sum + n,
        0,
      );
      if (
        alreadyRefunded + Number(body?.p_amount) >
          Number(originalPayment.amount)
      ) {
        return response(
          { message: "Refund total exceeds captured amount" },
          400,
        );
      }
      const refund = {
        id: `refund-row-${reservations.size + 1}`,
        provider_reference: body?.p_refund_id,
        parent_payment_id: body?.p_payment_id,
        amount: body?.p_amount,
        currency: originalPayment.currency,
        status: "pending",
        operation_type: "refund",
        initiation_state: "reserved",
        idempotency_key: body?.p_idempotency_key,
      };
      reservations.set(String(refund.provider_reference), refund);
      return response({ created: true, payment: refund });
    }
    if (
      url.includes("api.sandbox.pawapay.io/v2/refunds/") && method === "GET"
    ) {
      const id = url.split("/").pop()!;
      const transaction = providerRequests.get(id);
      return response(
        transaction
          ? {
            status: "FOUND",
            data: options.lookupBody
              ? { ...options.lookupBody, refundId: id }
              : transaction,
          }
          : { status: "NOT_FOUND" },
      );
    }
    if (
      url.includes("api.sandbox.pawapay.io/v2/refunds") && method === "POST"
    ) {
      const refundId = String(body!.refundId);
      if (options.throwAfterAcceptance) {
        providerRequests.set(refundId, {
          refundId,
          status: "ACCEPTED",
          amount: body!.amount,
          currency: originalPayment.currency,
        });
        throw new Error("response lost after provider accepted request");
      }
      const result = options.providerBody ?? { status: "ACCEPTED" };
      if (
        result.status === "ACCEPTED" || result.status === "DUPLICATE_IGNORED"
      ) {
        providerRequests.set(refundId, {
          refundId,
          status: "ACCEPTED",
          amount: body!.amount,
          currency: originalPayment.currency,
        });
      }
      return response(result, options.providerStatus ?? 200);
    }
    if (url.includes("/rest/v1/payments") && method === "PATCH") {
      if (
        providerRequests.size > 0 && options.patchStatus &&
        options.patchStatus >= 400
      ) {
        return response({ error: "persistence failed" }, options.patchStatus);
      }
      if (providerRequests.size > 0 && options.zeroRowsAfterProvider) {
        if (options.conflictingStatus && body?.status !== undefined) {
          const refund = [...reservations.values()][0];
          Object.assign(refund, {
            status: options.conflictingStatus,
            initiation_state: "rejected",
            provider_status: options.conflictingStatus.toUpperCase(),
          });
        }
        return response([]);
      }
      const id = new URL(url).searchParams.get("id")?.replace("eq.", "");
      let updated: Record<string, unknown> | null = null;
      if (id) {
        for (const refund of reservations.values()) {
          if (refund.id === id) {
            Object.assign(refund, body);
            updated = refund;
          }
        }
      }
      return response(updated ? [updated] : []);
    }
    return response({ error: `unmocked request ${method} ${url}` }, 404);
  }) as typeof fetch;

  return {
    calls,
    reservations,
    providerRequests,
    restore() {
      globalThis.fetch = previousFetch;
      for (const [key, value] of previousEnv) {
        if (value === undefined) Deno.env.delete(key);
        else Deno.env.set(key, value);
      }
    },
  };
}

function request(
  amount?: number,
  idempotencyKey = "stable-refund-key",
  paymentId = PAYMENT_ID,
): Request {
  return new Request("https://test.functions/pawapay-refund", {
    method: "POST",
    headers: {
      Authorization: "Bearer test-admin-token",
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      paymentId,
      idempotencyKey,
      ...(amount === undefined ? {} : { amount }),
    }),
  });
}

Deno.test("trusted server can initiate stock-out refunds without admin auth", async () => {
  const mock = setup({ role: "customer" });
  Deno.env.set("PAWAPAY_RECONCILE_SECRET", "internal-test-secret");
  try {
    const result = await handler(
      new Request("https://test.functions/pawapay-refund", {
        method: "POST",
        headers: {
          Authorization: "Bearer internal-service-token",
          "Content-Type": "application/json",
          "x-pawapay-reconcile-secret": "internal-test-secret",
        },
        body: JSON.stringify({
          paymentId: PAYMENT_ID,
          idempotencyKey: `product-stock-out:${PAYMENT_ID}`,
        }),
      }),
    );
    assertEquals(result.status, 200);
    assertEquals(
      mock.calls.some((call) => call.url.includes("/auth/v1/user")),
      false,
    );
    assertEquals(mock.reservations.size, 1);
  } finally {
    mock.restore();
  }
});

Deno.test("refund reservation, retries, and cumulative limits are safe", async (t) => {
  await t.step(
    "rejects unauthenticated, non-admin, ineligible, and unsupported payments",
    async () => {
      for (
        const options of [
          { authStatus: 401 },
          { role: "customer" },
          { payment: null },
          { payment: { ...originalPayment, status: "pending" } },
          { payment: { ...originalPayment, operation_type: "refund" } },
          { payment: { ...originalPayment, operator: "UNKNOWN" } },
          { activeStatus: 503 },
          { activeProvider: false },
        ]
      ) {
        const mock = setup(options);
        try {
          assertEquals((await handler(request())).status >= 400, true);
          assertEquals(
            mock.calls.some((call) =>
              call.url.includes("api.sandbox.pawapay.io/v2/refunds") &&
              call.method === "POST"
            ),
            false,
          );
        } finally {
          mock.restore();
        }
      }
    },
  );

  await t.step(
    "rejects precision and amount errors before reservation",
    async () => {
      for (const amount of [0, 15000.5, 15001]) {
        const mock = setup();
        try {
          assertEquals((await handler(request(amount))).status, 400);
          assertEquals(
            mock.calls.some((call) =>
              call.url.includes("/rpc/reserve_pawapay_refund")
            ),
            false,
          );
        } finally {
          mock.restore();
        }
      }
    },
  );

  await t.step("atomically reserves before provider submission", async () => {
    const mock = setup();
    try {
      assertEquals((await handler(request(1000))).status, 200);
      const reserveIndex = mock.calls.findIndex((call) =>
        call.url.includes("/rpc/reserve_pawapay_refund")
      );
      const providerIndex = mock.calls.findIndex((call) =>
        call.url.includes("api.sandbox.pawapay.io/v2/refunds") &&
        call.method === "POST"
      );
      assertEquals(reserveIndex >= 0 && reserveIndex < providerIndex, true);
      assertEquals(mock.reservations.size, 1);
      assertEquals(
        mock.calls.find((call) =>
          call.url.includes("/rpc/reserve_pawapay_refund")
        )
          ?.body?.p_decimal_places,
        0,
      );
    } finally {
      mock.restore();
    }
  });

  await t.step(
    "two concurrent refunds share one provider refund ID",
    async () => {
      const mock = setup();
      try {
        const results = await Promise.all([
          handler(request(9000)),
          handler(request(9000)),
        ]);
        const bodies = await Promise.all(
          results.map((result) => result.json()),
        );
        assertEquals(bodies[0].refundId, bodies[1].refundId);
        assertEquals(new Set(mock.providerRequests.keys()).size, 1);
      } finally {
        mock.restore();
      }
    },
  );

  await t.step(
    "rejects reusing a refund key with a different amount",
    async () => {
      const mock = setup();
      try {
        await handler(request(1000, "immutable-refund-key"));
        const second = await handler(request(2000, "immutable-refund-key"));
        assertEquals(second.status, 400);
        assertEquals(
          mock.calls.filter((call) =>
            call.url.includes("api.sandbox.pawapay.io/v2/refunds") &&
            call.method === "POST"
          ).length,
          1,
        );
      } finally {
        mock.restore();
      }
    },
  );

  await t.step(
    "different concurrent partial refund cannot exceed captured total",
    async () => {
      const mock = setup();
      try {
        const results = await Promise.all([
          handler(request(9000, "partial-refund-a")),
          handler(request(7000, "partial-refund-b")),
        ]);
        const submittedIds = mock.calls
          .filter((call) =>
            call.url.includes("api.sandbox.pawapay.io/v2/refunds") &&
            call.method === "POST"
          )
          .map((call) => call.body?.refundId);
        assertEquals(submittedIds.length, 1);
        assertEquals(
          [...mock.reservations.values()].reduce(
            (sum, row) => sum + Number(row.amount),
            0,
          ) <= 15000,
          true,
        );
        assertEquals(results.filter((result) => result.status < 400).length, 1);
      } finally {
        mock.restore();
      }
    },
  );

  await t.step("database reservation errors never call provider", async () => {
    const mock = setup({ reservationStatus: 500 });
    try {
      assertEquals((await handler(request(1000))).status, 502);
      assertEquals(
        mock.calls.some((call) =>
          call.url.includes("api.sandbox.pawapay.io/v2/refunds") &&
          call.method === "POST"
        ),
        false,
      );
    } finally {
      mock.restore();
    }
  });

  await t.step(
    "an ambiguous provider response is reconciled by persisted refund ID",
    async () => {
      const mock = setup({ throwAfterAcceptance: true });
      try {
        const first = await handler(request(1000));
        const firstBody = await first.json();
        assertEquals(firstBody.reconciliationRequired, true);
        const retry = await handler(request(1000));
        const retryBody = await retry.json();
        assertEquals(retryBody.refundId, firstBody.refundId);
        assertEquals(retryBody.status, "pending");
        assertEquals(
          mock.calls.filter((call) =>
            call.url.includes("api.sandbox.pawapay.io/v2/refunds") &&
            call.method === "POST"
          ).length,
          1,
        );
      } finally {
        mock.restore();
      }
    },
  );

  await t.step(
    "a retry after completion returns the same refund without creating another",
    async () => {
      const mock = setup();
      try {
        const first = await handler(request(1000));
        const firstBody = await first.json();
        const refund = [...mock.reservations.values()][0];
        Object.assign(refund, {
          status: "completed",
          initiation_state: "accepted",
        });

        const retry = await handler(request(1000));
        const retryBody = await retry.json();
        assertEquals(retryBody.refundId, firstBody.refundId);
        assertEquals(retryBody.status, "completed");
        assertEquals(retryBody.replayed, true);
        assertEquals(
          mock.calls.filter((call) =>
            call.url.includes("api.sandbox.pawapay.io/v2/refunds") &&
            call.method === "POST"
          ).length,
          1,
        );
      } finally {
        mock.restore();
      }
    },
  );

  await t.step(
    "reconciliation does not report terminal provider status when persistence fails",
    async () => {
      const mock = setup({ patchStatus: 500 });
      try {
        await handler(request(1000));
        const refund = [...mock.reservations.values()][0];
        Object.assign(refund, { initiation_state: "unknown" });
        mock.providerRequests.set(String(refund.provider_reference), {
          refundId: refund.provider_reference,
          status: "COMPLETED",
          amount: "1000",
          currency: "RWF",
        });
        const retry = await handler(request(1000));
        const body = await retry.json();
        assertEquals(body.status, "pending");
        assertEquals(body.providerStatus, "COMPLETED");
        assertEquals(body.persistenceStatus, "failed");
        assertEquals(body.reconciliationRequired, true);
      } finally {
        mock.restore();
      }
    },
  );

  await t.step(
    "does not claim terminal persistence after a zero-row update",
    async () => {
      const mock = setup({
        zeroRowsAfterProvider: true,
        lookupBody: {
          status: "COMPLETED",
          amount: "1000",
          currency: "RWF",
        },
      });
      try {
        await handler(request(1000));
        const refund = [...mock.reservations.values()][0];
        Object.assign(refund, {
          initiation_state: "unknown",
          provider_status: "INITIATION_UNKNOWN",
        });
        const retry = await handler(request(1000));
        const body = await retry.json();
        assertEquals(body.status, "pending");
        assertEquals(body.databaseStatus, "pending");
        assertEquals(body.providerStatus, "COMPLETED");
        assertEquals(body.persistenceStatus, "failed");
        assertEquals(body.reconciliationRequired, true);
      } finally {
        mock.restore();
      }
    },
  );

  await t.step(
    "does not confuse a conflicting terminal row with the requested update",
    async () => {
      const mock = setup({
        zeroRowsAfterProvider: true,
        conflictingStatus: "failed",
        lookupBody: {
          status: "COMPLETED",
          amount: "1000",
          currency: "RWF",
        },
      });
      try {
        await handler(request(1000));
        const refund = [...mock.reservations.values()][0];
        Object.assign(refund, {
          initiation_state: "unknown",
          provider_status: "INITIATION_UNKNOWN",
        });
        const retry = await handler(request(1000));
        const body = await retry.json();
        assertEquals(body.status, "pending");
        assertEquals(body.databaseStatus, "failed");
        assertEquals(body.providerStatus, "COMPLETED");
        assertEquals(body.persistenceStatus, "failed");
        assertEquals(body.reconciliationRequired, true);
      } finally {
        mock.restore();
      }
    },
  );

  await t.step(
    "reports failed persistence when the fallback database read fails",
    async () => {
      const mock = setup({
        zeroRowsAfterProvider: true,
        readStatus: 503,
        lookupBody: {
          status: "COMPLETED",
          amount: "1000",
          currency: "RWF",
        },
      });
      try {
        await handler(request(1000));
        const refund = [...mock.reservations.values()][0];
        Object.assign(refund, {
          initiation_state: "unknown",
          provider_status: "INITIATION_UNKNOWN",
        });
        const retry = await handler(request(1000));
        const body = await retry.json();
        assertEquals(body.status, "pending");
        assertEquals(body.providerStatus, "COMPLETED");
        assertEquals(body.persistenceStatus, "failed");
        assertEquals(body.reconciliationRequired, true);
      } finally {
        mock.restore();
      }
    },
  );

  await t.step(
    "pawaPay rejection is recorded as terminal failure",
    async () => {
      const mock = setup({ providerBody: { status: "REJECTED" } });
      try {
        assertEquals((await handler(request(1000))).status, 502);
        assertEquals([...mock.reservations.values()][0].status, "failed");
      } finally {
        mock.restore();
      }
    },
  );
});
