// supabase/functions/_shared/signature-verifier_test.ts
//
// Unit tests for the RFC 9421 callback signature verifier.
// Run with: deno test _shared/signature-verifier_test.ts
//
// These tests use a locally generated ECDSA P-256 key pair (NOT a PawaPay
// key) to verify the verifier logic against the documented signature format.

import {
  assert,
  assertEquals,
  assertFalse,
  assertRejects,
} from "https://deno.land/std@0.224.0/testing/asserts.ts";
import {
  buildSignatureBase,
  decodeEcdsaP256DerSignature,
  isSignatureFresh,
  parseContentDigestHeader,
  parseSignatureHeader,
  parseSignatureInputHeader,
  type PawaPayPublicKey,
  PublicKeyCache,
  serializeSignatureInputParams,
  validateContentDigest,
  type VerificationResult,
  verifyEcdsaP256,
  verifyPawaPayCallback,
} from "./signature-verifier.ts";

// ---------------------------------------------------------------------------
// Test key pair (locally generated, NOT PawaPay)
// ---------------------------------------------------------------------------

let testPrivateKey: CryptoKeyPair;
let testPublicKeyPem: string;
let testKeyId = "TEST_KEY_1";

function encodePem(der: Uint8Array): string {
  let binary = "";
  for (const b of der) binary += String.fromCharCode(b);
  const b64 = btoa(binary);
  // Wrap at 64 chars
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

function derSequence(r: number[], s: number[]): Uint8Array {
  const integer = (value: number[]) => [0x02, value.length, ...value];
  const fields = [...integer(r), ...integer(s)];
  return new Uint8Array([0x30, fields.length, ...fields]);
}

async function setupKeys(): Promise<void> {
  testPrivateKey = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  );
  const exported = await crypto.subtle.exportKey(
    "spki",
    testPrivateKey.publicKey,
  );
  const der = new Uint8Array(exported);
  testPublicKeyPem = encodePem(der);
}

function cacheWithKey(keyId: string, pem: string): PublicKeyCache {
  const cache = new PublicKeyCache(60 * 60 * 1000); // 1 hour TTL
  // Manually inject into the cache map (bypasses fetch)
  (cache as any).keys.set(keyId, { id: keyId, key: pem });
  (cache as any).fetchedAt = Date.now();
  return cache;
}

// ---------------------------------------------------------------------------
// Helper: build a signed request mimicking PawaPay's callback format
// ---------------------------------------------------------------------------

interface SignedRequestOpts {
  method?: string;
  url?: string;
  body?: Record<string, unknown>;
  components?: string[];
  created?: number;
  expires?: number;
  alg?: string;
  tamperSignature?: boolean;
  tamperBody?: boolean;
  wrongKeyId?: string;
  der?: boolean;
}

async function createSignedRequest(opts: SignedRequestOpts = {}): Promise<{
  req: Request;
  rawBody: Uint8Array;
  signatureBase: string;
}> {
  const method = opts.method ?? "POST";
  const url = opts.url ?? "https://example.com/functions/v1/pawapay-callback";
  const bodyObj = opts.body ?? {
    depositId: "dep_test_123",
    status: "COMPLETED",
    amount: "15000",
    currency: "RWF",
  };
  const rawBody = new TextEncoder().encode(JSON.stringify(bodyObj));
  const tamperedBody = opts.tamperBody
    ? new TextEncoder().encode(JSON.stringify({ ...bodyObj, amount: "999999" }))
    : rawBody;

  // Content-Digest
  const digestBuffer = await crypto.subtle.digest(
    "SHA-256",
    rawBody,
  );
  const digestBytes = new Uint8Array(digestBuffer);
  let binary = "";
  for (const b of digestBytes) binary += String.fromCharCode(b);
  const contentDigestB64 = btoa(binary);
  const contentDigestValue = `sha-256=:${contentDigestB64}:`;

  // Components
  const components = opts.components ?? [
    "@method",
    "@authority",
    "@path",
    "signature-date",
    "content-digest",
    "content-type",
  ];

  const urlObj = new URL(url);
  const created = opts.created ?? Math.floor(Date.now() / 1000);
  const expires = opts.expires ?? created + 60;
  const alg = opts.alg ?? "ecdsa-p256-sha256";
  const keyId = opts.wrongKeyId ?? testKeyId;

  const signatureInputParamsSerialized = serializeSignatureInputParams(
    components,
    {
      created,
      keyid: keyId,
      alg,
      ...(expires !== undefined && { expires }),
    },
  );
  const signatureInput = `${testKeyId}=${signatureInputParamsSerialized}`;
  const signatureHeaders: Record<string, string> = {
    "content-type": "application/json; charset=UTF-8",
    "content-digest": contentDigestValue,
    "host": urlObj.host,
    "signature-input": signatureInput,
  };
  if (components.includes("signature-date")) {
    signatureHeaders["signature-date"] = new Date(created * 1000).toISOString();
  }
  const unsignedRequest = new Request(url, {
    method,
    body: opts.tamperBody ? tamperedBody : rawBody,
    headers: signatureHeaders,
  });
  const signatureBase = buildSignatureBase(
    unsignedRequest,
    components,
    signatureInputParamsSerialized,
  )!;

  // Sign
  const encoder = new TextEncoder();
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    testPrivateKey.privateKey,
    encoder.encode(signatureBase),
  );
  const p1363Signature = new Uint8Array(signature);
  // PawaPay signs with raw 64-byte r||s (P1363), not DER-encoded. Default to
  // raw; set der: true to produce a DER-wrapped signature for backward-compat
  // tests.
  const sigBytes = opts.der
    ? encodeDerSignature(p1363Signature)
    : p1363Signature;
  let sigBinary = "";
  for (const b of sigBytes) sigBinary += String.fromCharCode(b);
  const signatureB64 = btoa(sigBinary);
  const signatureValue = opts.tamperSignature
    ? `:${signatureB64.slice(0, -2)}XX:` // tamper last 2 chars
    : `:${signatureB64}:`;

  // Build headers
  const headers: Record<string, string> = {
    ...signatureHeaders,
    "signature": `${testKeyId}=${signatureValue}`,
  };

  const req = new Request(url, {
    method,
    body: opts.tamperBody ? tamperedBody : rawBody,
    headers,
  });

  return {
    req,
    rawBody: opts.tamperBody ? tamperedBody : rawBody,
    signatureBase,
  };
}

// ---------------------------------------------------------------------------
// Tests: Structured Fields parsing
// ---------------------------------------------------------------------------

Deno.test("parseSignatureInputHeader parses components and parameters", () => {
  const header =
    'sig1=("@method" "@path" "content-digest");created=1714653405;keyid="TEST_KEY:1";alg="ecdsa-p256-sha256"';
  const result = parseSignatureInputHeader(header);
  assertEquals(result.size, 1);
  const entry = result.get("sig1");
  assert(entry);
  assertEquals(entry.label, "sig1");
  assertEquals(entry.components, ["@method", "@path", "content-digest"]);
  assertEquals(entry.created, 1714653405);
  assertEquals(entry.keyid, "TEST_KEY:1");
  assertEquals(entry.alg, "ecdsa-p256-sha256");
  assertEquals(
    entry.serializedParams,
    '("@method" "@path" "content-digest");created=1714653405;keyid="TEST_KEY:1";alg="ecdsa-p256-sha256"',
  );
});

Deno.test("serializes PawaPay parameters in the documented order", () => {
  assertEquals(
    serializeSignatureInputParams(["@method", "content-digest"], {
      alg: "ecdsa-p256-sha256",
      keyid: "HTTP_EC_P256_KEY:1",
      created: 1714657551,
      expires: 1714657611,
    }),
    '("@method" "content-digest");alg="ecdsa-p256-sha256";keyid="HTTP_EC_P256_KEY:1";created=1714657551;expires=1714657611',
  );
});

Deno.test("parseSignatureInputHeader handles multiple labels", () => {
  const header =
    'sig1=("@method" "@path");created=100;keyid="k1", sig2=("@method");created=200;keyid="k2"';
  const result = parseSignatureInputHeader(header);
  assertEquals(result.size, 2);
  assert(result.get("sig1"));
  assert(result.get("sig2"));
  assertEquals(result.get("sig1")!.components, ["@method", "@path"]);
  assertEquals(result.get("sig2")!.components, ["@method"]);
});

Deno.test("parseSignatureHeader extracts signature bytes", () => {
  const b64 = btoa("hello world signature");
  const header = `sig1=:${b64}:`;
  const result = parseSignatureHeader(header);
  assertEquals(result.size, 1);
  const entry = result.get("sig1");
  assert(entry);
  const decoded = new TextDecoder().decode(entry.signature);
  assertEquals(decoded, "hello world signature");
});

Deno.test("parseContentDigestHeader extracts digest", () => {
  const b64 = btoa("digest bytes");
  const header = `sha-256=:${b64}:`;
  const result = parseContentDigestHeader(header);
  assertEquals(result.size, 1);
  const entry = result.get("sha-256");
  assert(entry);
  assertEquals(entry.algorithm, "sha-256");
});

// ---------------------------------------------------------------------------
// Tests: Signature base construction
// ---------------------------------------------------------------------------

Deno.test("buildSignatureBase constructs correct RFC 9421 base", () => {
  const req = new Request("https://example.com/callback", {
    method: "POST",
    headers: { host: "example.com", "content-digest": "sha-256=:abc:" },
  });
  const params = serializeSignatureInputParams(
    ["@method", "@path", "content-digest"],
    { created: 1000, keyid: "K1", alg: "ecdsa-p256-sha256" },
  );
  const base = buildSignatureBase(
    req,
    ["@method", "@authority", "@path", "content-digest"],
    params,
  );
  assert(base);
  assert(base!.includes('"@method": POST'));
  assert(
    base!.includes('"@authority": gyvrgmpwaebbbcmvvhix.supabase.co'),
  );
  assert(base!.includes('"@path": /functions/v1/pawapay-callback'));
  assert(base!.includes('"content-digest": sha-256=:abc:'));
  assert(
    base!.includes(
      '"@signature-params": ("@method" "@path" "content-digest");alg="ecdsa-p256-sha256";keyid="K1";created=1000',
    ),
  );
});

Deno.test("buildSignatureBase returns null for unknown component", () => {
  const req = new Request("https://example.com/callback", {
    method: "POST",
    headers: {},
  });
  const base = buildSignatureBase(
    req,
    ["@unknown-component"],
    "(@unknown-component)",
  );
  assertEquals(base, null);
});

// ---------------------------------------------------------------------------
// Tests: Content-Digest validation
// ---------------------------------------------------------------------------

Deno.test("validateContentDigest returns true for matching digest", async () => {
  const body = new TextEncoder().encode('{"test":true}');
  const hash = await crypto.subtle.digest("SHA-256", body);
  const hashBytes = new Uint8Array(hash);
  let binary = "";
  for (const b of hashBytes) binary += String.fromCharCode(b);
  const b64 = btoa(binary);
  const req = new Request("https://example.com/callback", {
    method: "POST",
    body,
    headers: { "content-digest": `sha-256=:${b64}:` },
  });
  assert(await validateContentDigest(req, body));
});

Deno.test("validateContentDigest returns false for mismatched digest", async () => {
  const body = new TextEncoder().encode('{"test":true}');
  const req = new Request("https://example.com/callback", {
    method: "POST",
    body,
    headers: { "content-digest": "sha-256=:" },
  });
  assertFalse(await validateContentDigest(req, body));
});

Deno.test("validateContentDigest returns false for missing header", async () => {
  const body = new TextEncoder().encode('{"test":true}');
  const req = new Request("https://example.com/callback", {
    method: "POST",
    body,
    headers: {},
  });
  assertFalse(await validateContentDigest(req, body));
});

// ---------------------------------------------------------------------------
// Tests: Freshness
// ---------------------------------------------------------------------------

Deno.test("isSignatureFresh accepts recent signature", () => {
  const now = Math.floor(Date.now() / 1000);
  assert(isSignatureFresh(now, undefined));
});

Deno.test("isSignatureFresh rejects future signature", () => {
  const now = Math.floor(Date.now() / 1000);
  assertFalse(isSignatureFresh(now + 1000, undefined));
});

Deno.test("isSignatureFresh rejects expired signature", () => {
  const now = Math.floor(Date.now() / 1000);
  assertFalse(isSignatureFresh(now - 600, undefined)); // 10 min old, max 5 min
});

Deno.test("isSignatureFresh respects expires parameter", () => {
  const now = Math.floor(Date.now() / 1000);
  assertFalse(isSignatureFresh(undefined, now - 10)); // expired 10s ago
});

Deno.test("isSignatureFresh respects clock skew", () => {
  const now = Math.floor(Date.now() / 1000);
  // created 1 minute in the future, within 1 minute skew tolerance
  assert(isSignatureFresh(now + 30, undefined, 300, 60));
});

// ---------------------------------------------------------------------------
// Tests: ECDSA verification
// ---------------------------------------------------------------------------

Deno.test("verifyEcdsaP256 verifies valid signature", async () => {
  await setupKeys();
  const data = new TextEncoder().encode("test message");
  const sig = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    testPrivateKey.privateKey,
    data,
  );
  const sigBytes = new Uint8Array(sig);
  assert(await verifyEcdsaP256(testPublicKeyPem, "test message", sigBytes));
});

Deno.test("verifyEcdsaP256 rejects invalid signature", async () => {
  await setupKeys();
  assertFalse(
    await verifyEcdsaP256(
      testPublicKeyPem,
      "test message",
      new Uint8Array([1, 2, 3]),
    ),
  );
});

Deno.test("verifyEcdsaP256 rejects wrong public key", async () => {
  await setupKeys();
  const wrongKeyPair = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  );
  const wrongExported = await crypto.subtle.exportKey(
    "spki",
    wrongKeyPair.publicKey,
  );
  const wrongDer = new Uint8Array(wrongExported);
  const wrongPem = encodePem(wrongDer);
  const data = new TextEncoder().encode("test message");
  const sig = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    testPrivateKey.privateKey,
    data,
  );
  const sigBytes = new Uint8Array(sig);
  assertFalse(await verifyEcdsaP256(wrongPem, "test message", sigBytes));
});

Deno.test("decodeEcdsaP256DerSignature converts canonical DER to Web Crypto format", async () => {
  await setupKeys();
  const data = new TextEncoder().encode(
    "pawaPay Node reference signature encoding",
  );
  const signed = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    testPrivateKey.privateKey,
    data,
  );
  const der = encodeDerSignature(new Uint8Array(signed));
  const decoded = decodeEcdsaP256DerSignature(der);
  assert(decoded);
  assertEquals(decoded.length, 64);
  assert(
    await verifyEcdsaP256(
      testPublicKeyPem,
      new TextDecoder().decode(data),
      decoded,
    ),
  );
});

Deno.test("Node crypto DER fixture converts to 64 bytes and verifies in Web Crypto", async () => {
  const publicKeyPem = `-----BEGIN PUBLIC KEY-----
MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEIusxaycd5VpJFAzl38vquyY3k9im
LF2HfkR/JA1SWNt4drU0H+rpEpY83CLW1ZJeh/xlpU73E84LgMW+fQvpcA==
-----END PUBLIC KEY-----`;
  const signatureBase =
    `"@method": POST\n"@authority": example.com\n"@path": /functions/v1/pawapay-callback\n"signature-date": 2026-10-27T09:06:40.000Z\n"content-digest": sha-512=:wEJzsGjEwkbxap8//grpMaj2ldZX11geb5UYGfFIoST5FTqHYAKCXR3vSGMHzGOitIVxQnkM30TdPBMVtE2dJQ==:\n"content-type": application/json; charset=UTF-8\n"@signature-params": ("@method" "@authority" "@path" "signature-date" "content-digest" "content-type");alg="ecdsa-p256-sha256";keyid="NODE_CRYPTO_TEST_KEY";created=1793092000;expires=1793092060`;
  const der = Uint8Array.from(
    atob(
      "MEUCIQCVHRGKISJYSaxUkGiAn0yoUikOp8w9iqidMIqvLs70wgIgBy8UwhGO9wEnfLpUFANS7IXqhqEkNtG6cRkNpIyOd1A=",
    ),
    (character) => character.charCodeAt(0),
  );
  const decoded = decodeEcdsaP256DerSignature(der);
  assert(decoded);
  assertEquals(decoded.length, 64);
  assert(await verifyEcdsaP256(publicKeyPem, signatureBase, decoded));
});

Deno.test("decodeEcdsaP256DerSignature rejects malformed and non-canonical DER", () => {
  assertEquals(decodeEcdsaP256DerSignature(new Uint8Array([0x30, 0x00])), null);
  assertEquals(
    decodeEcdsaP256DerSignature(
      new Uint8Array([0x30, 0x06, 0x02, 0x02, 0x00, 0x01, 0x02, 0x00]),
    ),
    null,
  );
});

Deno.test("decodeEcdsaP256DerSignature validates P-256 scalar encodings", () => {
  const p256Order = [
    0xff,
    0xff,
    0xff,
    0xff,
    0x00,
    0x00,
    0x00,
    0x00,
    0xff,
    0xff,
    0xff,
    0xff,
    0xff,
    0xff,
    0xff,
    0xff,
    0xbc,
    0xe6,
    0xfa,
    0xad,
    0xa7,
    0x17,
    0x9e,
    0x84,
    0xf3,
    0xb9,
    0xca,
    0xc2,
    0xfc,
    0x63,
    0x25,
    0x51,
  ];
  const p256OrderPlusOne = [...p256Order];
  p256OrderPlusOne[p256OrderPlusOne.length - 1]++;
  const valid = decodeEcdsaP256DerSignature(derSequence([0x01], [0x02]));
  assert(valid);
  assertEquals(valid.length, 64);
  assertEquals(valid[31], 0x01);
  assertEquals(valid[63], 0x02);

  assertEquals(decodeEcdsaP256DerSignature(derSequence([0x00], [0x02])), null);
  assertEquals(decodeEcdsaP256DerSignature(derSequence([0x80], [0x02])), null);
  assertEquals(
    decodeEcdsaP256DerSignature(derSequence([0x00, 0x01], [0x02])),
    null,
  );
  assertEquals(
    decodeEcdsaP256DerSignature(
      new Uint8Array([0x30, 0x06, 0x02, 0x02, 0x01, 0x02, 0x02, 0x00]),
    ),
    null,
  );
  assertEquals(
    decodeEcdsaP256DerSignature(
      new Uint8Array([0x30, 0x06, 0x02, 0x02, 0x01, 0x02, 0x02, 0x01]),
    ),
    null,
  );
  assertEquals(
    decodeEcdsaP256DerSignature(
      derSequence([0x00, ...p256Order], [0x02]),
    ),
    null,
  );
  assertEquals(
    decodeEcdsaP256DerSignature(
      derSequence([0x00, ...p256OrderPlusOne], [0x02]),
    ),
    null,
  );
});

// ---------------------------------------------------------------------------
// Tests: Full callback verification
// ---------------------------------------------------------------------------

Deno.test("verifyPawaPayCallback accepts valid signed callback", async () => {
  await setupKeys();
  const cache = cacheWithKey(testKeyId, testPublicKeyPem);
  const { req, rawBody } = await createSignedRequest();
  const result = await verifyPawaPayCallback(req, rawBody, 300, cache);
  assertEquals(result.result.valid, true);
  assertEquals(result.result.signatureValid, true);
});

Deno.test("verifyPawaPayCallback accepts raw 64-byte r||s signatures", async () => {
  // Default: raw signature (P1363), no DER wrapping
  await setupKeys();
  const cache = cacheWithKey(testKeyId, testPublicKeyPem);
  const { req, rawBody } = await createSignedRequest();
  const result = await verifyPawaPayCallback(req, rawBody, 300, cache);
  assertEquals(result.result.valid, true);
  assertEquals(result.result.signatureValid, true);
});

Deno.test("verifyPawaPayCallback accepts DER-encoded ECDSA signatures (backward compat)", async () => {
  await setupKeys();
  const cache = cacheWithKey(testKeyId, testPublicKeyPem);
  const { req, rawBody } = await createSignedRequest({ der: true });
  const result = await verifyPawaPayCallback(req, rawBody, 300, cache);
  assertEquals(result.result.valid, true);
});

Deno.test("verifyPawaPayCallback rejects malformed signature encoding", async () => {
  await setupKeys();
  const cache = cacheWithKey(testKeyId, testPublicKeyPem);
  // 30 bytes is neither 64 (raw P1363) nor valid DER
  const body = new TextEncoder().encode(
    JSON.stringify({ depositId: "dep_test_123", status: "COMPLETED" }),
  );
  const digestBuffer = await crypto.subtle.digest("SHA-256", body);
  const digestBytes = new Uint8Array(digestBuffer);
  let binary = "";
  for (const b of digestBytes) binary += String.fromCharCode(b);
  const contentDigestB64 = btoa(binary);
  const components = [
    "@method",
    "@authority",
    "@path",
    "signature-date",
    "content-digest",
    "content-type",
  ];
  const created = Math.floor(Date.now() / 1000);
  const expires = created + 60;
  const paramsSerialized = serializeSignatureInputParams(components, {
    created,
    keyid: testKeyId,
    alg: "ecdsa-p256-sha256",
    expires,
  });
  const signatureBase =
    `"@method": POST\n"@authority": gyvrgmpwaebbbcmvvhix.supabase.co\n"@path": /functions/v1/pawapay-callback\n"signature-date": ${new Date(created * 1000).toISOString()}\n"content-digest": sha-256=:${contentDigestB64}:\n"content-type": application/json; charset=UTF-8\n"@signature-params": ("@method" "@authority" "@path" "signature-date" "content-digest" "content-type");alg="ecdsa-p256-sha256";keyid="${testKeyId}";created=${created};expires=${expires}`;
  const badSig = new Uint8Array(30); // invalid length
  let sigBinary = "";
  for (const b of badSig) sigBinary += String.fromCharCode(b);
  const signatureB64 = btoa(sigBinary);
  const req = new Request("https://example.com/pawapay-callback", {
    method: "POST",
    body,
    headers: {
      "content-type": "application/json; charset=UTF-8",
      "content-digest": `sha-256=:${contentDigestB64}:`,
      "host": "gyvrgmpwaebbbcmvvhix.supabase.co",
      "signature-date": new Date(created * 1000).toISOString(),
      "signature-input": `${testKeyId}=${paramsSerialized}`,
      signature: `${testKeyId}=:${signatureB64}:`,
    },
  });
  const result = await verifyPawaPayCallback(req, body, 300, cache);
  assertEquals(result.result.valid, false);
  assertEquals(result.result.reason, "invalid_signature_encoding");
});

Deno.test("verifyPawaPayCallback accepts valid callback regardless of req.url", async () => {
  // @authority and @path are hardcoded constants, so req.url being stripped
  // of /functions/v1 by Supabase does not affect verification.
  await setupKeys();
  const cache = cacheWithKey(testKeyId, testPublicKeyPem);
  const { req, rawBody } = await createSignedRequest({
    url: "https://example.com/pawapay-callback",
  });
  const result = await verifyPawaPayCallback(req, rawBody, 300, cache);
  assertEquals(result.result.valid, true);
  assertEquals(result.result.signatureValid, true);
});

Deno.test("verifyPawaPayCallback rejects tampered signature", async () => {
  await setupKeys();
  const cache = cacheWithKey(testKeyId, testPublicKeyPem);
  const { req, rawBody } = await createSignedRequest({ tamperSignature: true });
  const result = await verifyPawaPayCallback(req, rawBody, 300, cache);
  assertEquals(result.result.valid, false);
  assertEquals(result.result.signatureValid, false);
});

Deno.test("verifyPawaPayCallback rejects missing signature-input header", async () => {
  await setupKeys();
  const cache = cacheWithKey(testKeyId, testPublicKeyPem);
  const body = new TextEncoder().encode(
    JSON.stringify({ depositId: "dep_1", status: "COMPLETED" }),
  );
  const digest = await crypto.subtle.digest("SHA-256", body);
  const digestBytes = new Uint8Array(digest);
  let binary = "";
  for (const b of digestBytes) binary += String.fromCharCode(b);
  const b64 = btoa(binary);
  const req = new Request("https://example.com/callback", {
    method: "POST",
    body,
    headers: {
      "content-type": "application/json",
      "content-digest": `sha-256=:${b64}:`,
      "host": "example.com",
    },
  });
  const result = await verifyPawaPayCallback(req, body, 300, cache);
  assertEquals(result.result.valid, false);
  assertEquals(result.result.reason, "unsigned_callback");
});

Deno.test("verifyPawaPayCallback rejects missing signature header", async () => {
  await setupKeys();
  const cache = cacheWithKey(testKeyId, testPublicKeyPem);
  const body = new TextEncoder().encode(
    JSON.stringify({ depositId: "dep_1", status: "COMPLETED" }),
  );
  const digest = await crypto.subtle.digest("SHA-256", body);
  const digestBytes = new Uint8Array(digest);
  let binary = "";
  for (const b of digestBytes) binary += String.fromCharCode(b);
  const b64 = btoa(binary);
  const req = new Request("https://example.com/callback", {
    method: "POST",
    body,
    headers: {
      "content-type": "application/json",
      "content-digest": `sha-256=:${b64}:`,
      "host": "example.com",
      "signature-input": `${testKeyId}=("@method" "@path");created=${
        Math.floor(Date.now() / 1000)
      };keyid="${testKeyId}";alg="ecdsa-p256-sha256"`,
    },
  });
  const result = await verifyPawaPayCallback(req, body, 300, cache);
  assertEquals(result.result.valid, false);
  assertEquals(result.result.reason, "missing_signature_header");
});

Deno.test("verifyPawaPayCallback rejects unknown key ID", async () => {
  await setupKeys();
  const cache = cacheWithKey(testKeyId, testPublicKeyPem);
  const { req, rawBody } = await createSignedRequest({
    wrongKeyId: "UNKNOWN_KEY:999",
  });
  const originalFetch = globalThis.fetch;
  const originalApiKey = Deno.env.get("PAWAPAY_API_KEY");
  Deno.env.set("PAWAPAY_API_KEY", "test-api-key");
  globalThis.fetch = (() =>
    Promise.resolve(
      new Response(
        JSON.stringify([{
          id: testKeyId,
          key: testPublicKeyPem,
        }]),
        { status: 200 },
      ),
    )) as typeof fetch;
  try {
    const result = await verifyPawaPayCallback(req, rawBody, 300, cache);
    assertEquals(result.result.valid, false);
    assertEquals(result.result.reason, "unknown_key_id");
  } finally {
    globalThis.fetch = originalFetch;
    if (originalApiKey === undefined) Deno.env.delete("PAWAPAY_API_KEY");
    else Deno.env.set("PAWAPAY_API_KEY", originalApiKey);
  }
});

Deno.test("verifyPawaPayCallback rejects expired signature", async () => {
  await setupKeys();
  const cache = cacheWithKey(testKeyId, testPublicKeyPem);
  const now = Math.floor(Date.now() / 1000);
  const { req, rawBody } = await createSignedRequest({
    created: now - 600,
    expires: now - 300,
  });
  const result = await verifyPawaPayCallback(req, rawBody, 300, cache);
  assertEquals(result.result.valid, false);
});

Deno.test("verifyPawaPayCallback rejects tampered body (bad Content-Digest)", async () => {
  await setupKeys();
  const cache = cacheWithKey(testKeyId, testPublicKeyPem);
  const { req, rawBody } = await createSignedRequest({ tamperBody: true });
  const result = await verifyPawaPayCallback(req, rawBody, 300, cache);
  assertEquals(result.result.valid, false);
  assertEquals(result.result.reason, "content_digest_mismatch");
});

Deno.test("verifyPawaPayCallback rejects unsupported algorithm", async () => {
  await setupKeys();
  const cache = cacheWithKey(testKeyId, testPublicKeyPem);
  const { req, rawBody } = await createSignedRequest({
    alg: "rsa-pkcs1-sha256",
  });
  const result = await verifyPawaPayCallback(req, rawBody, 300, cache);
  assertEquals(result.result.valid, false);
  assertEquals(
    result.result.reason,
    "unsupported_or_missing_algorithm:rsa-pkcs1-sha256",
  );
});

Deno.test("verifyPawaPayCallback fails closed when key unavailable", async () => {
  // Empty cache — no keys at all
  const emptyCache = new PublicKeyCache(60 * 60 * 1000);
  const { req, rawBody } = await createSignedRequest();
  const result = await verifyPawaPayCallback(req, rawBody, 300, emptyCache);
  // Key fetch will fail (no network in test), key not in cache → fail closed
  assertEquals(result.result.valid, false);
  assertEquals(result.result.signatureValid, false);
});

// ---------------------------------------------------------------------------
// Tests: PublicKeyCache
// ---------------------------------------------------------------------------

Deno.test("PublicKeyCache.get rejects when configuration credentials are missing", async () => {
  const cache = new PublicKeyCache(60 * 60 * 1000);
  await assertRejects(
    () => cache.get("ANY_KEY"),
    Error,
    "PAWAPAY_API_KEY secret is not configured",
  );
});

Deno.test("PublicKeyCache.keyIds returns cached IDs", () => {
  const cache = cacheWithKey("KEY:1", testPublicKeyPem);
  assertEquals(cache.keyIds(), ["KEY:1"]);
});
