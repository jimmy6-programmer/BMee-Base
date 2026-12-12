import { assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { handler } from "./index.ts";

const SUPABASE_URL = "https://test.supabase.co";
const SERVICE_KEY = "test-service-key";
const USER_ID = "user-1";
const BOOKING_ID = "booking-1";

type Options = {
  authStatus?: number;
  activeStatus?: number;
  activeProvider?: boolean;
  parent?: Record<string, unknown> | null;
  parentStatus?: number;
  insertStatus?: number;
  patchStatus?: number;
  reservationCode?: string;
  providerStatus?: number;
  providerBody?: Record<string, unknown>;
  throwProvider?: boolean;
  lookupStatus?: number;
  lookupBody?: Record<string, unknown>;
  zeroRowsAfterProvider?: boolean;
  readStatus?: number;
  conflictingStatus?: string;
  activeCountry?: string;
  activeCurrency?: string;
  activeProviderId?: string;
};

function response(body: unknown, status = 200): Response {
  return new Response(body === null ? null : JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function setup(options: Options = {}) {
  const previousFetch = globalThis.fetch;
  const previousEnv = {
    SUPABASE_URL: Deno.env.get("SUPABASE_URL"),
    SUPABASE_SERVICE_ROLE_KEY: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
    PAWAPAY_API_KEY: Deno.env.get("PAWAPAY_API_KEY"),
  };
  const calls: Array<{ url: string; method: string; body?: Record<string, unknown> }> = [];
  let reservedPayment: Record<string, unknown> | null = null;
  const providerRequests = new Map<string, Record<string, unknown>>();
  Deno.env.set("SUPABASE_URL", SUPABASE_URL);
  Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", SERVICE_KEY);
  Deno.env.set("PAWAPAY_API_KEY", "test-only-key");

  globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    const method = init?.method ?? "GET";
    const body = typeof init?.body === "string"
      ? JSON.parse(init.body) as Record<string, unknown>
      : undefined;
    calls.push({ url, method, body });

    if (url.includes("/auth/v1/user")) {
      return response({ id: USER_ID }, options.authStatus ?? 200);
    }
    if (url.includes("/v2/active-conf")) {
      if (options.activeStatus !== undefined && options.activeStatus !== 200) {
        return response({ error: "configuration unavailable" }, options.activeStatus);
      }
      const operation = url.includes("REFUND") ? "REFUND" : "DEPOSIT";
      const provider = options.activeProvider === false
        ? []
        : [{
          provider: options.activeProviderId ?? "TEST_PROVIDER",
          displayName: "Test provider",
          currencies: [{
            currency: options.activeCurrency ?? "RWF",
            operationTypes: {
              [operation]: {
                status: "OPERATIONAL",
                minAmount: options.activeCurrency === "USD" ? "1" : "100",
                maxAmount: "100000",
                decimalsInAmount: options.activeCurrency === "USD"
                  ? "2 places"
                  : "NONE",
              },
            },
          }],
        }];
      return response({
        countries: [{
          country: options.activeCountry ?? "RWA",
          providers: provider,
        }],
      });
    }
    if (url.includes("/rest/v1/bookings")) {
      const parent = options.parent === null
        ? []
        : [options.parent ?? {
          id: BOOKING_ID,
          user_id: USER_ID,
          status: "pending",
          final_price: 15000,
          currency: "RWF",
          country: "RW",
        }];
      return response(parent, options.parentStatus ?? 200);
    }
    if (url.includes("/rest/v1/product_orders")) {
      const parent = options.parent === null
        ? []
        : [options.parent ?? {
          id: "order-1",
          user_id: USER_ID,
          status: "pending",
          total_amount: 15000,
          currency: "RWF",
          country: "RW",
        }];
      return response(parent, options.parentStatus ?? 200);
    }
    if (url.includes("api.sandbox.pawapay.io/v2/deposits/") && method === "GET") {
      if (options.lookupStatus && options.lookupStatus !== 200) {
        return response({ status: "REJECTED" }, options.lookupStatus);
      }
      const reference = url.split("/").pop()!;
      const known = providerRequests.get(reference);
      return response(known
        ? {
          status: "FOUND",
          data: options.lookupBody
            ? { ...options.lookupBody, depositId: reference }
            : known,
        }
        : { status: "NOT_FOUND" });
    }
    if (url.includes("/rpc/reserve_pawapay_deposit")) {
      if (options.insertStatus && options.insertStatus >= 400) {
        return response({ error: "insert failed" }, options.insertStatus);
      }
      if (options.reservationCode) {
        return response({ ok: false, code: options.reservationCode });
      }
      if (reservedPayment) {
        const matches = Number(reservedPayment.amount) === Number(body?.p_amount) &&
          reservedPayment.currency === body?.p_currency &&
          reservedPayment.country === body?.p_country &&
          reservedPayment.operator === body?.p_operator &&
          reservedPayment.phone_number === body?.p_phone_number;
        return response(matches
          ? { ok: true, created: false, payment: reservedPayment }
          : { ok: false, code: "operation_conflict" });
      }
      reservedPayment = {
        booking_id: body?.p_parent_type === "booking" ? body.p_parent_id : null,
        product_order_id: body?.p_parent_type === "product_order" ? body.p_parent_id : null,
        provider: "pawapay",
        provider_reference: body?.p_provider_reference,
        merchant_reference: body?.p_merchant_reference,
        amount: body?.p_amount,
        currency: body?.p_currency,
        country: body?.p_country,
        operator: body?.p_operator,
        phone_number: body?.p_phone_number,
        payment_method: body?.p_payment_method,
        status: "pending",
        operation_type: "deposit",
        initiation_state: "reserved",
        id: "payment-1",
        transaction_id: null,
      };
      return response({ ok: true, created: true, payment: reservedPayment });
    }
    if (url.includes("/rest/v1/payments") && method === "GET") {
      return response(
        reservedPayment ? [reservedPayment] : [],
        options.readStatus ?? options.lookupStatus ?? 200,
      );
    }
    if (url.includes("/rest/v1/payments") && method === "PATCH") {
      if (providerRequests.size > 0 && options.patchStatus && options.patchStatus >= 400) {
        return response({ error: "persistence failed" }, options.patchStatus);
      }
      if (providerRequests.size > 0 && options.zeroRowsAfterProvider) {
        if (reservedPayment && options.conflictingStatus) {
          reservedPayment.status = options.conflictingStatus;
          reservedPayment.initiation_state = "accepted";
          reservedPayment.provider_status = options.conflictingStatus.toUpperCase();
        }
        return response([]);
      }
      if (reservedPayment) Object.assign(reservedPayment, body);
      return response(reservedPayment ? [reservedPayment] : []);
    }
    if (url.includes("api.sandbox.pawapay.io/v2/deposits")) {
      if (options.throwProvider) {
        const requestBody = body!;
        providerRequests.set(String(requestBody.depositId), {
          ...requestBody,
          status: "ACCEPTED",
        });
        throw new Error("mock response lost after provider acceptance");
      }
      const result = options.providerBody ?? { status: "ACCEPTED" };
      if (result.status === "ACCEPTED" || result.status === "DUPLICATE_IGNORED") {
        providerRequests.set(String(body!.depositId), {
          ...body,
          status: "ACCEPTED",
        });
      }
      return response(result, options.providerStatus ?? 200);
    }
    return response({ error: `unmocked request ${method} ${url}` }, 404);
  }) as typeof fetch;

  return {
    calls,
    getPayment: () => reservedPayment,
    restore() {
      globalThis.fetch = previousFetch;
      for (const [key, value] of Object.entries(previousEnv)) {
        if (value === undefined) Deno.env.delete(key);
        else Deno.env.set(key, value);
      }
    },
  };
}

function request(overrides: Record<string, unknown> = {}): Request {
  return new Request("https://test.functions/pawapay-initiate-payment", {
    method: "POST",
    headers: { Authorization: "Bearer test-user-token", "Content-Type": "application/json" },
    body: JSON.stringify({
      bookingId: BOOKING_ID,
      phoneNumber: "+250788123456",
      amount: 15000,
      currency: "RWF",
      country: "RW",
      provider: "TEST_PROVIDER",
      ...overrides,
    }),
  });
}

Deno.test("initiation validates access, merchant options, parent, and persistence", async (t) => {
  await t.step("requires authenticated caller", async () => {
    const mock = setup({ authStatus: 401 });
    try {
      assertEquals((await handler(request())).status, 401);
      assertEquals(mock.calls.some((call) => call.url.includes("/v2/deposits")), false);
    } finally {
      mock.restore();
    }
  });

  await t.step("rejects unsupported country, provider, currency, phone, and amount", async () => {
    for (const overrides of [
      { country: "ZZ" },
      { provider: "NOT_ENABLED" },
      { currency: "XAF" },
      { phoneNumber: "+237699123456" },
      { amount: 15000.5 },
    ]) {
      const mock = setup();
      try {
        const result = await handler(request(overrides));
        assertEquals(result.status, 400, JSON.stringify(overrides));
        assertEquals(mock.calls.some((call) => call.url.includes("/v2/deposits")), false);
      } finally {
        mock.restore();
      }
    }
  });

  await t.step("fails closed when active configuration is unavailable", async () => {
    const mock = setup({ activeStatus: 503 });
    try {
      assertEquals((await handler(request())).status, 503);
    } finally {
      mock.restore();
    }
  });

  await t.step("rejects missing or unauthorized booking and mismatched payment details", async () => {
    for (const options of [
      { parent: null },
      { parent: { id: BOOKING_ID, user_id: "other-user", status: "pending", final_price: 15000, currency: "RWF", country: "RW" } },
      { parent: { id: BOOKING_ID, user_id: USER_ID, status: "pending", final_price: 1000, currency: "RWF", country: "RW" } },
    ]) {
      const mock = setup(options);
      try {
        const result = await handler(request());
        assertEquals([403, 404, 400].includes(result.status), true);
        assertEquals(mock.calls.some((call) => call.url.includes("/v2/deposits")), false);
      } finally {
        mock.restore();
      }
    }
  });

  await t.step("fails closed on parent lookup errors and validates product orders", async () => {
    const failedLookup = setup({ parentStatus: 503 });
    try {
      assertEquals((await handler(request())).status, 502);
      assertEquals(failedLookup.calls.some((call) => call.url.includes("/v2/deposits")), false);
    } finally {
      failedLookup.restore();
    }

    const orderRequest = () => request({ bookingId: null, productOrderId: "order-1" });
    const validOrder = setup();
    try {
      assertEquals((await handler(orderRequest())).status, 200);
      assertEquals(validOrder.calls.some((call) => call.url.includes("/rest/v1/product_orders")), true);
      assertEquals(
        validOrder.calls.find((call) => call.url.includes("/rpc/reserve_pawapay_deposit"))
          ?.body?.p_parent_type,
        "product_order",
      );
    } finally {
      validOrder.restore();
    }

    const mismatchedOrder = setup({
      parent: {
        id: "order-1",
        user_id: USER_ID,
        status: "pending",
        total_amount: 15000,
        currency: "XAF",
        country: "CM",
      },
    });
    try {
      assertEquals((await handler(orderRequest())).status, 400);
      assertEquals(mismatchedOrder.calls.some((call) => call.url.includes("/v2/deposits")), false);
    } finally {
      mismatchedOrder.restore();
    }
  });

  await t.step("accepts fractional USD orders and reserves the exact persisted amount", async () => {
    const usdOrder = setup({
      activeCountry: "COD",
      activeCurrency: "USD",
      activeProviderId: "TEST_CD_USD",
      parent: {
        id: "order-1",
        user_id: USER_ID,
        status: "pending",
        total_amount: 10.99,
        currency: "USD",
        country: "CD",
      },
    });
    try {
      const result = await handler(request({
        bookingId: null,
        productOrderId: "order-1",
        phoneNumber: "+243812345678",
        country: "CD",
        currency: "USD",
        provider: "TEST_CD_USD",
        amount: 10.99,
      }));
      assertEquals(result.status, 200);
      const providerCall = usdOrder.calls.find((call) =>
        call.url.includes("api.sandbox.pawapay.io/v2/deposits") &&
        call.method === "POST"
      );
      assertEquals(providerCall?.body?.amount, "10.99");
      const reservation = usdOrder.calls.find((call) =>
        call.url.includes("/rpc/reserve_pawapay_deposit")
      );
      assertEquals(reservation?.body?.p_amount, 10.99);
      assertEquals(reservation?.body?.p_currency, "USD");
    } finally {
      usdOrder.restore();
    }
  });

  await t.step("persists the reservation before sending the provider request", async () => {
    const mock = setup();
    try {
      const result = await handler(request());
      assertEquals(result.status, 200);
      const insert = mock.calls.find((call) => call.method === "POST" && call.url.includes("/rpc/reserve_pawapay_deposit"));
      assertEquals(insert?.body?.p_parent_type, "booking");
      assertEquals(insert?.body?.p_user_id, USER_ID);
      assertEquals(insert?.body?.p_operator, "TEST_PROVIDER");
      assertEquals(insert?.body?.p_country, "RW");
      assertEquals(
        mock.calls.findIndex((call) => call.method === "POST" && call.url.includes("/rpc/reserve_pawapay_deposit")) <
          mock.calls.findIndex((call) => call.url.includes("api.sandbox.pawapay.io/v2/deposits")),
        true,
      );
    } finally {
      mock.restore();
    }

    const failedInsert = setup({ insertStatus: 500 });
    try {
      const result = await handler(request());
      assertEquals(result.status, 502);
      assertStringIncludes((await result.text()), "No provider request was sent");
      assertEquals(failedInsert.calls.some((call) => call.url.includes("api.sandbox.pawapay.io/v2/deposits")), false);
    } finally {
      failedInsert.restore();
    }
  });

  await t.step("does not report a provider rejection as successful", async () => {
    const mock = setup({ providerBody: { status: "REJECTED" } });
    try {
      assertEquals((await handler(request())).status, 502);
      assertEquals(mock.calls.some((call) => call.url.includes("api.sandbox.pawapay.io/v2/deposits")), true);
    } finally {
      mock.restore();
    }
  });

  await t.step("keeps a durable unknown reservation after an ambiguous response and reconciles retry", async () => {
    const mock = setup({ throwProvider: true });
    try {
      const first = await handler(request());
      assertEquals(first.status, 200);
      const firstBody = await first.json();
      assertEquals(firstBody.reconciliationRequired, true);
      assertEquals(mock.getPayment()?.initiation_state, "unknown");
      const firstReference = firstBody.paymentReference;
      const second = await handler(request());
      const secondBody = await second.json();
      assertEquals(secondBody.paymentReference, firstReference);
      assertEquals(secondBody.status, "pending");
      assertEquals(
        mock.calls.filter((call) => call.url.includes("api.sandbox.pawapay.io/v2/deposits") && call.method === "POST").length,
        1,
      );
    } finally {
      mock.restore();
    }
  });

  await t.step("simultaneous requests share one reserved provider reference", async () => {
    const mock = setup();
    try {
      const results = await Promise.all([handler(request()), handler(request())]);
      const bodies = await Promise.all(results.map((result) => result.json()));
      assertEquals(bodies[0].paymentReference, bodies[1].paymentReference);
      assertEquals(
        new Set(
          mock.calls
            .filter((call) => call.url.includes("api.sandbox.pawapay.io/v2/deposits") && call.method === "POST")
            .map((call) => call.body?.depositId),
        ).size,
        1,
      );
    } finally {
      mock.restore();
    }
  });

  await t.step("a provider terminal result is not reported when persistence fails", async () => {
    const mock = setup({ patchStatus: 500 });
    try {
      const result = await handler(request());
      const body = await result.json();
      assertEquals(body.status, "pending");
      assertEquals(body.providerStatus, "ACCEPTED");
      assertEquals(body.persistenceStatus, "failed");
      assertEquals(body.reconciliationRequired, true);
    } finally {
      mock.restore();
    }
  });

  await t.step("atomic reservation refuses a parent that changed to paid", async () => {
    const mock = setup({ reservationCode: "parent_not_payable" });
    try {
      assertEquals((await handler(request())).status, 409);
      assertEquals(
        mock.calls.some((call) =>
          call.url.includes("api.sandbox.pawapay.io/v2/deposits") &&
          call.method === "POST"
        ),
        false,
      );
    } finally {
      mock.restore();
    }
  });

  await t.step(
    "does not claim terminal persistence after a zero-row update",
    async () => {
      const mock = setup({
        lookupBody: {
          depositId: "deposit-reference",
          status: "COMPLETED",
          amount: "15000",
          currency: "RWF",
        },
        zeroRowsAfterProvider: true,
      });
      try {
        await handler(request());
        mock.getPayment()!.initiation_state = "unknown";
        const retry = await handler(request());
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
    "keeps a conflicting terminal database status distinct from provider status",
    async () => {
      const mock = setup({
        lookupBody: {
          depositId: "deposit-reference",
          status: "COMPLETED",
          amount: "15000",
          currency: "RWF",
        },
        zeroRowsAfterProvider: true,
        conflictingStatus: "failed",
      });
      try {
        await handler(request());
        mock.getPayment()!.initiation_state = "unknown";
        const retry = await handler(request());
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
        lookupBody: {
          depositId: "deposit-reference",
          status: "COMPLETED",
          amount: "15000",
          currency: "RWF",
        },
        zeroRowsAfterProvider: true,
        readStatus: 503,
      });
      try {
        await handler(request());
        mock.getPayment()!.initiation_state = "unknown";
        const retry = await handler(request());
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
});
