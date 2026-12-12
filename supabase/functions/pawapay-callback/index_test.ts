// supabase/functions/pawapay-callback/index_test.ts
import { assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { serve } from "./index.ts";
import { publicKeyCache } from "../_shared/pawapay.ts";
import {
  buildSignatureBase,
  serializeSignatureInputParams,
} from "../_shared/signature-verifier.ts";

let testPrivateKey: CryptoKeyPair;
let testPublicKeyPem: string;
let testKeyId = "TEST_KEY_0";
let testKeyCounter = 0;

function encodePem(der: Uint8Array): string {
  let binary = "";
  for (const b of der) binary += String.fromCharCode(b);
  const b64 = btoa(binary);
  const wrapped = b64.match(/.{1,64}/g)?.join("\n") ?? b64;
  return `-----BEGIN PUBLIC KEY-----\n${wrapped}\n-----END PUBLIC KEY-----`;
}

function encodeDerSignature(p1363: Uint8Array): Uint8Array {
  const encodeInteger = (value: Uint8Array): Uint8Array => {
    let start = 0;
    while (start < value.length - 1 && value[start] === 0) start++;
    const integer = value.subarray(start);
    const needsPadding = (integer[0] & 0x80) !== 0;
    const encoded = new Uint8Array(2 + integer.length + (needsPadding ? 1 : 0));
    encoded[0] = 0x02;
    encoded[1] = integer.length + (needsPadding ? 1 : 0);
    encoded.set(integer, needsPadding ? 3 : 2);
    return encoded;
  };
  const r = encodeInteger(p1363.subarray(0, 32));
  const s = encodeInteger(p1363.subarray(32, 64));
  const der = new Uint8Array(2 + r.length + s.length);
  der[0] = 0x30;
  der[1] = r.length + s.length;
  der.set(r, 2);
  der.set(s, 2 + r.length);
  return der;
}

async function setupKeys(): Promise<void> {
  testKeyId = `TEST_KEY_${++testKeyCounter}`;
  testPrivateKey = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  );
  const exported = await crypto.subtle.exportKey(
    "spki",
    testPrivateKey.publicKey,
  );
  testPublicKeyPem = encodePem(new Uint8Array(exported));
}

async function signedCallbackRequest(opts: {
  body?: Record<string, unknown>;
  tamperSignature?: boolean;
  tamperBody?: boolean;
  missingSigHeaders?: boolean;
  expired?: boolean;
  wrongKeyId?: string;
  created?: number;
} = {}): Promise<Request> {
  const bodyObj = opts.body ?? {
    depositId: "dep_cb_123",
    status: "COMPLETED",
    amount: "15000",
    currency: "RWF",
  };
  const rawBody = opts.tamperBody
    ? new TextEncoder().encode(JSON.stringify({ ...bodyObj, amount: "999999" }))
    : new TextEncoder().encode(JSON.stringify(bodyObj));

  const digestBuffer = await crypto.subtle.digest("SHA-256", rawBody);
  const digestBytes = new Uint8Array(digestBuffer);
  let binary = "";
  for (const b of digestBytes) binary += String.fromCharCode(b);
  const contentDigestB64 = btoa(binary);
  const contentDigestValue = `sha-256=:${contentDigestB64}:`;

  const components = [
    "@method",
    "@authority",
    "@path",
    "signature-date",
    "content-digest",
    "content-type",
  ];
  const created = opts.created ?? Math.floor(Date.now() / 1000);
  const expires = created + 60;
  const keyId = opts.wrongKeyId ?? testKeyId;
  const alg = "ecdsa-p256-sha256";
  const url = new URL("https://example.com/functions/v1/pawapay-callback");
  const params = serializeSignatureInputParams(components, {
    alg,
    keyid: keyId,
    created,
    expires,
  });
  const signatureInput = `${keyId}=${params}`;
  const unsignedRequest = new Request(url.toString(), {
    method: "POST",
    body: rawBody,
    headers: {
      "content-type": "application/json; charset=UTF-8",
      "content-digest": contentDigestValue,
      "host": url.host,
      "signature-date": new Date(created * 1000).toISOString(),
      "signature-input": signatureInput,
    },
  });
  const signatureBase = buildSignatureBase(
    unsignedRequest,
    components,
    params,
  )!;

  const encoder = new TextEncoder();
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    testPrivateKey.privateKey,
    encoder.encode(signatureBase),
  );
  const sigBytes = encodeDerSignature(new Uint8Array(signature));
  let sigBinary = "";
  for (const b of sigBytes) sigBinary += String.fromCharCode(b);
  const signatureB64 = btoa(sigBinary);
  const signatureValue = opts.tamperSignature
    ? `:${signatureB64.slice(0, -2)}XX:`
    : `:${signatureB64}:`;

  const headers: Record<string, string> = {
    "content-type": "application/json; charset=UTF-8",
    "content-digest": contentDigestValue,
    "host": url.host,
    "signature-date": new Date(created * 1000).toISOString(),
    "signature-input": signatureInput,
    "signature": `${keyId}=${signatureValue}`,
  };

  if (opts.missingSigHeaders) {
    delete headers["content-digest"];
    delete headers["signature-input"];
    delete headers["signature"];
  }

  return new Request(url.toString(), {
    method: "POST",
    body: rawBody,
    headers,
  });
}

type FetchMock = {
  calls: Array<{ url: string; method: string; body?: unknown }>;
  responses: Map<string, Response>;
  setResponse: (pattern: string, response: Response) => void;
};

function createFetchMock(): FetchMock {
  const calls: Array<{ url: string; method: string; body?: unknown }> = [];
  const responses = new Map<string, Response>();

  const mockFetch = (url: string | Request, init?: RequestInit) => {
    const urlStr = typeof url === "string" ? url : url.url;
    const method = init?.method ?? "GET";
    let body: unknown = undefined;
    if (init?.body) {
      try {
        body = JSON.parse(String(init.body));
      } catch {
        body = String(init.body);
      }
    }
    calls.push({ url: urlStr, method, body });
    for (const [pattern, response] of responses) {
      if (urlStr.includes(pattern)) return Promise.resolve(response.clone());
    }
    return Promise.resolve(
      new Response(JSON.stringify({ error: "not mocked" }), { status: 404 }),
    );
  };

  return {
    calls,
    responses,
    setResponse: (pattern: string, response: Response) =>
      responses.set(pattern, response),
  };
}

let originalFetch: typeof globalThis.fetch;
let fetchMock: FetchMock;

function installFetchMock() {
  originalFetch = globalThis.fetch;
  fetchMock = createFetchMock();
  (globalThis as any).fetch = (url: string | Request, init?: RequestInit) => {
    const urlStr = typeof url === "string" ? url : url.url;
    const method = init?.method ?? "GET";
    let body: unknown = undefined;
    if (init?.body) {
      try {
        body = JSON.parse(String(init.body));
      } catch {
        body = String(init.body);
      }
    }
    fetchMock.calls.push({ url: urlStr, method, body });
    for (const [pattern, response] of fetchMock.responses) {
      if (urlStr.includes(pattern)) return Promise.resolve(response.clone());
    }
    return Promise.resolve(
      new Response(JSON.stringify({ error: "not mocked" }), { status: 404 }),
    );
  };
}

function restoreFetch() {
  (globalThis as any).fetch = originalFetch;
}

const originalEnv = Deno.env.toObject();

function setTestEnv() {
  Deno.env.set("SUPABASE_URL", "https://test.supabase.co");
  Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "test-service-key");
  Deno.env.set("PAWAPAY_API_KEY", "test-api-key");
  Deno.env.set("PAWAPAY_ENVIRONMENT", "sandbox");
}

function restoreEnv() {
  for (const [key, value] of Object.entries(originalEnv)) {
    Deno.env.set(key, value);
  }
  for (
    const key of [
      "SUPABASE_URL",
      "SUPABASE_SERVICE_ROLE_KEY",
      "PAWAPAY_API_KEY",
      "PAWAPAY_ENVIRONMENT",
    ]
  ) {
    if (!(key in originalEnv)) Deno.env.delete(key);
  }
}

Deno.test("callback acknowledges an invalid signature with no matching payment", async () => {
  await setupKeys();
  setTestEnv();
  installFetchMock();
  fetchMock.setResponse(
    "/v2/public-key/http",
    new Response(JSON.stringify([{ id: testKeyId, key: testPublicKeyPem }]), {
      status: 200,
    }),
  );
  fetchMock.setResponse(
    "/rest/v1/payment_callbacks?on_conflict=event_key",
    new Response(null, { status: 204 }),
  );
  fetchMock.setResponse(
    "/rest/v1/payments?provider_reference=eq.dep_cb_123",
    new Response(JSON.stringify([]), { status: 200 }),
  );
  try {
    const req = await signedCallbackRequest({ tamperSignature: true });
    const res = await serve(req);
    assertEquals(res.status, 200);
    assertEquals((await res.json()).reconciled, false);
  } finally {
    restoreFetch();
    restoreEnv();
  }
});

Deno.test("unsigned callback completes only after pawaPay confirms status", async () => {
  setTestEnv();
  installFetchMock();
  fetchMock.setResponse(
    "/rest/v1/payment_callbacks?on_conflict=event_key",
    new Response(null, { status: 204 }),
  );
  fetchMock.setResponse(
    "/rest/v1/payments?provider_reference=eq.dep_cb_123",
    new Response(
      JSON.stringify([{
        id: "pay_uuid_1",
        provider: "pawapay",
        provider_reference: "dep_cb_123",
        status: "pending",
        operation_type: "deposit",
        amount: "15000",
        currency: "RWF",
        booking_id: "booking-uuid",
        product_order_id: null,
      }]),
      { status: 200 },
    ),
  );
  fetchMock.setResponse(
    "api.sandbox.pawapay.io/v2/deposits/dep_cb_123",
    new Response(
      JSON.stringify({
        status: "FOUND",
        data: {
          depositId: "dep_cb_123",
          status: "COMPLETED",
          amount: "15000",
          currency: "RWF",
          providerTransactionId: "provider-txn",
        },
      }),
      { status: 200 },
    ),
  );
  fetchMock.setResponse(
    "/rest/v1/payments?id=eq.pay_uuid_1&status=eq.pending",
    new Response(null, { status: 204 }),
  );

  try {
    const req = await signedCallbackRequest({
      missingSigHeaders: true,
      body: {
        depositId: "dep_cb_123",
        status: "COMPLETED",
        amount: "1",
        currency: "USD",
      },
    });
    const res = await serve(req);
    assertEquals(res.status, 200);
    assertEquals((await res.json()).reconciled, true);
    const patch = fetchMock.calls.find((call) =>
      call.method === "PATCH" && call.url.includes("/rest/v1/payments?")
    );
    assertEquals(
      (patch?.body as Record<string, unknown>)?.status,
      "completed",
    );
    assertEquals(
      fetchMock.calls.some((call) =>
        call.url.includes("/v2/deposits/dep_cb_123")
      ),
      true,
    );
  } finally {
    restoreFetch();
    restoreEnv();
  }
});

Deno.test("invalid callback signature cannot override provider status", async () => {
  await setupKeys();
  setTestEnv();
  installFetchMock();
  fetchMock.setResponse(
    "/v2/public-key/http",
    new Response(
      JSON.stringify([{ id: testKeyId, key: testPublicKeyPem }]),
      { status: 200 },
    ),
  );
  fetchMock.setResponse(
    "/rest/v1/payment_callbacks?on_conflict=event_key",
    new Response(null, { status: 204 }),
  );
  fetchMock.setResponse(
    "/rest/v1/payments?provider_reference=eq.dep_cb_123",
    new Response(
      JSON.stringify([{
        id: "pay_uuid_1",
        provider: "pawapay",
        provider_reference: "dep_cb_123",
        status: "pending",
        operation_type: "deposit",
        amount: "15000",
        currency: "RWF",
        booking_id: "booking-uuid",
        product_order_id: null,
      }]),
      { status: 200 },
    ),
  );
  fetchMock.setResponse(
    "api.sandbox.pawapay.io/v2/deposits/dep_cb_123",
    new Response(
      JSON.stringify({
        status: "FOUND",
        data: {
          depositId: "dep_cb_123",
          status: "PENDING",
          amount: "15000",
          currency: "RWF",
        },
      }),
      { status: 200 },
    ),
  );
  try {
    const req = await signedCallbackRequest({ tamperSignature: true });
    const res = await serve(req);
    assertEquals(res.status, 202);
    assertEquals((await res.json()).reconciled, false);
    assertEquals(
      fetchMock.calls.some((call) =>
        call.method === "PATCH" && call.url.includes("/rest/v1/payments?")
      ),
      false,
    );
  } finally {
    restoreFetch();
    restoreEnv();
  }
});

Deno.test("callback returns 200 for valid signed callback with existing payment", async () => {
  await setupKeys();
  setTestEnv();
  installFetchMock();
  fetchMock.setResponse(
    "/v2/public-key/http",
    new Response(JSON.stringify([{ id: testKeyId, key: testPublicKeyPem }]), {
      status: 200,
    }),
  );
  fetchMock.setResponse(
    "/rest/v1/payments?provider_reference=eq.dep_cb_123",
    new Response(
      JSON.stringify([{
        id: "pay_uuid_1",
        provider_reference: "dep_cb_123",
        status: "pending",
        operation_type: "deposit",
        amount: "15000",
        currency: "RWF",
        booking_id: null,
        product_order_id: null,
      }]),
      { status: 200 },
    ),
  );
  fetchMock.setResponse(
    "/rest/v1/payment_callbacks?on_conflict=event_key",
    new Response(JSON.stringify({ id: "cb_uuid" }), { status: 201 }),
  );
  fetchMock.setResponse(
    "/rest/v1/payments?id=eq.pay_uuid_1&status=eq.pending",
    new Response(JSON.stringify({ ok: true }), { status: 200 }),
  );
  try {
    const req = await signedCallbackRequest();
    const res = await serve(req);
    assertEquals(res.status, 200);
    const body = await res.json();
    assertEquals(body.received, true);
  } finally {
    restoreFetch();
    restoreEnv();
  }
});

Deno.test("verified FAILED callback applies the failure state", async () => {
  await setupKeys();
  setTestEnv();
  installFetchMock();
  fetchMock.setResponse(
    "/v2/public-key/http",
    new Response(
      JSON.stringify([{ id: testKeyId, key: testPublicKeyPem }]),
      { status: 200 },
    ),
  );
  fetchMock.setResponse(
    "/rest/v1/payments?provider_reference=eq.dep_cb_123",
    new Response(
      JSON.stringify([{
        id: "pay_uuid_1",
        provider: "pawapay",
        provider_reference: "dep_cb_123",
        status: "pending",
        operation_type: "deposit",
        amount: "15000",
        currency: "RWF",
        booking_id: "booking-uuid",
        product_order_id: null,
      }]),
      { status: 200 },
    ),
  );
  fetchMock.setResponse(
    "/rest/v1/payment_callbacks?on_conflict=event_key",
    new Response(null, { status: 204 }),
  );
  fetchMock.setResponse(
    "/rest/v1/payments?id=eq.pay_uuid_1&status=eq.pending",
    new Response(null, { status: 204 }),
  );

  try {
    const req = await signedCallbackRequest({
      body: {
        depositId: "dep_cb_123",
        status: "FAILED",
        amount: "15000",
        currency: "RWF",
      },
    });
    const result = await serve(req);
    assertEquals(result.status, 200);
    const update = fetchMock.calls.find((call) =>
      call.method === "PATCH" && call.url.includes("/rest/v1/payments?")
    );
    assertEquals((update?.body as Record<string, unknown>)?.status, "failed");
  } finally {
    restoreFetch();
    restoreEnv();
  }
});

Deno.test("callback returns 200 for valid callback with unknown payment reference", async () => {
  await setupKeys();
  setTestEnv();
  installFetchMock();
  fetchMock.setResponse(
    "/v2/public-key/http",
    new Response(JSON.stringify([{ id: testKeyId, key: testPublicKeyPem }]), {
      status: 200,
    }),
  );
  fetchMock.setResponse(
    "/rest/v1/payments?provider_reference=eq.dep_cb_123",
    new Response(JSON.stringify([]), { status: 200 }),
  );
  fetchMock.setResponse(
    "/rest/v1/payment_callbacks?on_conflict=event_key",
    new Response(JSON.stringify({ id: "cb_uuid" }), { status: 201 }),
  );
  try {
    const req = await signedCallbackRequest();
    const res = await serve(req);
    assertEquals(res.status, 200);
  } finally {
    restoreFetch();
    restoreEnv();
  }
});

Deno.test("callback rejects unknown provider statuses", async () => {
  await setupKeys();
  setTestEnv();
  installFetchMock();
  fetchMock.setResponse(
    "/v2/public-key/http",
    new Response(JSON.stringify([{ id: testKeyId, key: testPublicKeyPem }]), {
      status: 200,
    }),
  );
  try {
    const req = await signedCallbackRequest({
      body: {
        depositId: "dep_cb_123",
        status: "MAYBE",
        amount: "15000",
        currency: "RWF",
      },
    });
    const res = await serve(req);
    assertEquals(res.status, 400);
  } finally {
    restoreFetch();
    restoreEnv();
  }
});

Deno.test("callback treats repeated delivery as an idempotent pending-only update", async () => {
  await setupKeys();
  setTestEnv();
  installFetchMock();
  fetchMock.setResponse(
    "/v2/public-key/http",
    new Response(JSON.stringify([{ id: testKeyId, key: testPublicKeyPem }]), {
      status: 200,
    }),
  );
  fetchMock.setResponse(
    "/rest/v1/payments?provider_reference=eq.dep_cb_123",
    new Response(
      JSON.stringify([{
        id: "pay_uuid_1",
        provider_reference: "dep_cb_123",
        status: "pending",
        operation_type: "deposit",
        amount: "15000",
        currency: "RWF",
        booking_id: null,
        product_order_id: null,
      }]),
      { status: 200 },
    ),
  );
  fetchMock.setResponse(
    "/rest/v1/payment_callbacks?on_conflict=event_key",
    new Response(null, { status: 204 }),
  );
  fetchMock.setResponse(
    "/rest/v1/payments?id=eq.pay_uuid_1&status=eq.pending",
    new Response(null, { status: 204 }),
  );

  try {
    const firstResponse = await serve(await signedCallbackRequest());
    const retryResponse = await serve(await signedCallbackRequest());
    assertEquals(firstResponse.status, 200);
    assertEquals(retryResponse.status, 200);

    const inserts = fetchMock.calls.filter((call) =>
      call.method === "POST" && call.url.includes("/rest/v1/payment_callbacks?")
    );
    assertEquals(inserts.length, 2);
    assertEquals(
      (inserts[0].body as { event_key: string }).event_key,
      (inserts[1].body as { event_key: string }).event_key,
    );

    const updates = fetchMock.calls.filter((call) =>
      call.method === "PATCH" && call.url.includes("/rest/v1/payments?")
    );
    assertEquals(updates.length, 2);
    assertEquals(
      updates.every((call) => call.url.includes("&status=eq.pending")),
      true,
    );
  } finally {
    restoreFetch();
    restoreEnv();
  }
});

Deno.test("callback ignores pending statuses before applying a terminal status", async () => {
  await setupKeys();
  setTestEnv();
  installFetchMock();
  fetchMock.setResponse(
    "/v2/public-key/http",
    new Response(JSON.stringify([{ id: testKeyId, key: testPublicKeyPem }]), {
      status: 200,
    }),
  );
  fetchMock.setResponse(
    "/rest/v1/payments?provider_reference=eq.dep_cb_123",
    new Response(
      JSON.stringify([{
        id: "pay_uuid_1",
        provider_reference: "dep_cb_123",
        status: "pending",
        operation_type: "deposit",
        amount: "15000",
        currency: "RWF",
        booking_id: null,
        product_order_id: null,
      }]),
      { status: 200 },
    ),
  );
  fetchMock.setResponse(
    "/rest/v1/payment_callbacks?on_conflict=event_key",
    new Response(null, { status: 204 }),
  );
  fetchMock.setResponse(
    "/rest/v1/payments?id=eq.pay_uuid_1&status=eq.pending",
    new Response(null, { status: 204 }),
  );

  try {
    const pendingResponse = await serve(
      await signedCallbackRequest({
        body: {
          depositId: "dep_cb_123",
          status: "PROCESSING",
          amount: "15000",
          currency: "RWF",
        },
      }),
    );
    const completedResponse = await serve(await signedCallbackRequest());
    assertEquals(pendingResponse.status, 200);
    assertEquals(completedResponse.status, 200);
    const updates = fetchMock.calls.filter((call) =>
      call.method === "PATCH" && call.url.includes("/rest/v1/payments?")
    );
    assertEquals(updates.length, 1);
  } finally {
    restoreFetch();
    restoreEnv();
  }
});

Deno.test("callback treats IN_RECONCILIATION as pending", async () => {
  await setupKeys();
  setTestEnv();
  installFetchMock();

  fetchMock.setResponse(
    "/v2/public-key/http",
    new Response(
      JSON.stringify([{ id: testKeyId, key: testPublicKeyPem }]),
      { status: 200 },
    ),
  );

  fetchMock.setResponse(
    "/rest/v1/payments?provider_reference=eq.dep_cb_123",
    new Response(
      JSON.stringify([{
        id: "pay_uuid_1",
        provider_reference: "dep_cb_123",
        status: "pending",
        operation_type: "deposit",
        amount: "15000",
        currency: "RWF",
        booking_id: null,
        product_order_id: null,
      }]),
      { status: 200 },
    ),
  );

  fetchMock.setResponse(
    "/rest/v1/payment_callbacks?on_conflict=event_key",
    new Response(null, { status: 204 }),
  );

  try {
    const res = await serve(
      await signedCallbackRequest({
        body: {
          depositId: "dep_cb_123",
          status: "IN_RECONCILIATION",
          amount: "15000",
          currency: "RWF",
        },
      }),
    );

    assertEquals(res.status, 200);

    const updates = fetchMock.calls.filter(
      (call) =>
        call.method === "PATCH" &&
        call.url.includes("/rest/v1/payments?"),
    );

    assertEquals(updates.length, 0);
  } finally {
    restoreFetch();
    restoreEnv();
  }
});

Deno.test("callback cannot change a terminal payment status", async () => {
  await setupKeys();
  setTestEnv();
  installFetchMock();
  fetchMock.setResponse(
    "/v2/public-key/http",
    new Response(JSON.stringify([{ id: testKeyId, key: testPublicKeyPem }]), {
      status: 200,
    }),
  );
  fetchMock.setResponse(
    "/rest/v1/payments?provider_reference=eq.dep_cb_123",
    new Response(
      JSON.stringify([{
        id: "pay_uuid_1",
        provider_reference: "dep_cb_123",
        status: "failed",
        operation_type: "deposit",
        amount: "15000",
        currency: "RWF",
        booking_id: null,
        product_order_id: null,
      }]),
      { status: 200 },
    ),
  );
  fetchMock.setResponse(
    "/rest/v1/payment_callbacks?on_conflict=event_key",
    new Response(null, { status: 204 }),
  );

  try {
    const res = await serve(await signedCallbackRequest());
    assertEquals(res.status, 200);
    assertEquals(
      fetchMock.calls.some((call) =>
        call.method === "PATCH" && call.url.includes("/rest/v1/payments?")
      ),
      false,
    );
  } finally {
    restoreFetch();
    restoreEnv();
  }
});

Deno.test("callback rejects details associated with a different payment", async () => {
  await setupKeys();
  setTestEnv();
  installFetchMock();
  fetchMock.setResponse(
    "/v2/public-key/http",
    new Response(JSON.stringify([{ id: testKeyId, key: testPublicKeyPem }]), {
      status: 200,
    }),
  );
  fetchMock.setResponse(
    "/rest/v1/payments?provider_reference=eq.dep_cb_123",
    new Response(
      JSON.stringify([{
        id: "pay_uuid_1",
        provider_reference: "dep_cb_123",
        status: "pending",
        operation_type: "deposit",
        amount: "16000",
        currency: "RWF",
        booking_id: null,
        product_order_id: null,
      }]),
      { status: 200 },
    ),
  );
  fetchMock.setResponse(
    "/rest/v1/payment_callbacks?on_conflict=event_key",
    new Response(null, { status: 204 }),
  );

  try {
    const res = await serve(await signedCallbackRequest());
    assertEquals(res.status, 500);
    assertEquals(
      fetchMock.calls.some((call) =>
        call.method === "PATCH" && call.url.includes("/rest/v1/payments?")
      ),
      false,
    );
  } finally {
    restoreFetch();
    restoreEnv();
  }
});

Deno.test("callback returns 405 for non-POST method", async () => {
  await setupKeys();
  setTestEnv();
  try {
    const req = new Request("https://example.com/callback", { method: "GET" });
    const res = await serve(req);
    assertEquals(res.status, 405);
  } finally {
    restoreEnv();
  }
});
