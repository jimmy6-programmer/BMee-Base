// supabase/functions/_shared/signature-verifier.ts
//
// RFC 9421 HTTP Message Signatures verification for PawaPay callbacks.
//
// PawaPay signs callbacks using RFC 9421 signatures over structured-field
// headers (Signature-Input, Signature, Content-Digest). This module provides
// a self-contained verifier with no external dependencies:
//
//   1. Parse Signature-Input / Signature / Content-Digest per RFC 8941
//      Structured Fields (minimal, focused parser — no regex-only splitting).
//   2. Reconstruct the signature base per RFC 9421 §2.3.
//   3. Validate Content-Digest against raw request body bytes.
//   4. Convert the provider's DER ECDSA signature to Web Crypto's P1363 form,
//      then verify using ECDSA P-256 / SHA-256.
//   5. Enforce signature freshness (Signature-Date / created within skew).
//
// Deno std@0.224.0 does not include an RFC 9421 library, and no compatible
// third-party dependency could be verified offline. This implementation is
// therefore hand-written and covered by focused unit tests against PawaPay's
// documented signature format (docs.pawapay.io/v2/docs/signatures).

import { PublicKeyCache, publicKeyCache } from "./pawapay.ts";
export { PublicKeyCache } from "./pawapay.ts";
export type { PawaPayPublicKey } from "./pawapay.ts";

// ---------------------------------------------------------------------------
// RFC 8941 Structured Fields — minimal focused parser
// ---------------------------------------------------------------------------

/** Position-aware string cursor. */
class Cursor {
  private i = 0;
  constructor(private s: string) {}

  get remaining(): string {
    return this.s.slice(this.i);
  }

  get position(): number {
    return this.i;
  }

  peek(): string | null {
    return this.i < this.s.length ? this.s[this.i] : null;
  }

  advance(n = 1): void {
    this.i += n;
  }

  skipOptionalWhitespace(): void {
    while (this.peek() === " " || this.peek() === "\t") this.advance();
  }

  match(ch: string): boolean {
    if (this.peek() === ch) {
      this.advance();
      return true;
    }
    return false;
  }

  matchString(str: string): boolean {
    if (this.remaining.startsWith(str)) {
      this.i += str.length;
      return true;
    }
    return false;
  }

  takeWhile(pred: (ch: string) => boolean): string {
    const start = this.i;
    while (this.i < this.s.length && pred(this.s[this.i])) this.i++;
    return this.s.slice(start, this.i);
  }

  takeUntil(ch: string): string {
    const start = this.i;
    while (this.i < this.s.length && this.s[this.i] !== ch) this.i++;
    return this.s.slice(start, this.i);
  }

  slice(start: number, end: number): string {
    return this.s.slice(start, end);
  }
}

/** RFC 8941 item value. */
type SfItem =
  | { type: "integer"; value: number }
  | { type: "string"; value: string }
  | { type: "bytes"; value: Uint8Array }
  | { type: "token"; value: string }
  | { type: "inner-list"; value: SfItem[] };

function parseInteger(cur: Cursor): number | null {
  const start = cur.position;
  let neg = false;
  if (cur.match("-")) neg = true;
  const digits = cur.takeWhile((c) => c >= "0" && c <= "9");
  if (!digits) return null;
  let val = 0;
  for (const c of digits) val = val * 10 + (c.charCodeAt(0) - 48);
  return neg ? -val : val;
}

function parseString(cur: Cursor): string | null {
  if (!cur.match('"')) return null;
  const parts: string[] = [];
  while (true) {
    const ch = cur.peek();
    if (ch === null) return null;
    if (ch === '"') {
      cur.advance();
      return parts.join("");
    }
    if (ch === "\\") {
      cur.advance();
      const esc = cur.peek();
      if (esc === null) return null;
      parts.push(esc);
      cur.advance();
    } else {
      parts.push(ch);
      cur.advance();
    }
  }
}

function parseToken(cur: Cursor): string | null {
  const tchars =
    "!#$%&'*+-.^_`|~0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";
  const val = cur.takeWhile((c) => tchars.includes(c));
  return val.length > 0 ? val : null;
}

function parseByteSequence(cur: Cursor): Uint8Array | null {
  if (!cur.match(":")) return null;
  const b64 = cur.takeUntil(":");
  if (!cur.match(":")) return null;
  try {
    const decoded = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
    return decoded;
  } catch {
    return null;
  }
}

function parseItem(cur: Cursor): SfItem | null {
  cur.skipOptionalWhitespace();
  if (cur.match("(")) {
    // Inner list
    const items: SfItem[] = [];
    cur.skipOptionalWhitespace();
    while (cur.peek() !== ")" && cur.peek() !== null) {
      const item = parseItem(cur);
      if (!item) break;
      items.push(item);
      cur.skipOptionalWhitespace();
    }
    if (!cur.match(")")) return null;
    return { type: "inner-list", value: items };
  }
  if (cur.peek() === '"') {
    const val = parseString(cur);
    if (val === null) return null;
    return { type: "string", value: val };
  }
  if (cur.peek() === ":") {
    const val = parseByteSequence(cur);
    if (val === null) return null;
    return { type: "bytes", value: val };
  }
  // Integer or token
  const intVal = parseInteger(cur);
  if (intVal !== null) {
    return { type: "integer", value: intVal };
  }
  const tok = parseToken(cur);
  if (tok === null) return null;
  return { type: "token", value: tok };
}

function parseParameters(
  cur: Cursor,
): Record<string, string | number | boolean> {
  const params: Record<string, string | number | boolean> = {};
  while (true) {
    cur.skipOptionalWhitespace();
    if (!cur.match(";")) break;
    cur.skipOptionalWhitespace();
    const key = parseToken(cur);
    if (key === null) break;
    cur.skipOptionalWhitespace();
    if (cur.match("=")) {
      const val = parseItem(cur);
      if (!val) break;
      if (val.type === "integer") params[key] = val.value;
      else if (val.type === "string") params[key] = val.value;
      else if (val.type === "token") params[key] = val.value;
    } else {
      // Boolean parameter (bare key)
      params[key] = true;
    }
  }
  return params;
}

function parseDictionaryItem(
  cur: Cursor,
): [string, SfItem, Record<string, string | number | boolean>, string] | null {
  cur.skipOptionalWhitespace();
  const key = parseToken(cur);
  if (key === null) return null;
  cur.skipOptionalWhitespace();
  if (!cur.match("=")) return null;
  cur.skipOptionalWhitespace();
  const serializedStart = cur.position;
  const value = parseItem(cur);
  if (!value) return null;
  const params = parseParameters(cur);
  return [key, value, params, cur.slice(serializedStart, cur.position)];
}

function parseDictionary(
  input: string,
): Map<string, {
  value: SfItem;
  params: Record<string, string | number | boolean>;
  serializedValue: string;
}> {
  const result = new Map();
  const cur = new Cursor(input);
  while (cur.remaining.length > 0) {
    const parsed = parseDictionaryItem(cur);
    if (!parsed) break;
    const [key, value, params, serializedValue] = parsed;
    result.set(key, { value, params, serializedValue });
    cur.skipOptionalWhitespace();
    if (cur.match(",")) continue;
    break;
  }
  return result;
}

// ---------------------------------------------------------------------------
// Header extractors
// ---------------------------------------------------------------------------

export interface SignatureInputLabel {
  label: string;
  components: string[];
  serializedParams: string;
  created?: number;
  keyid?: string;
  alg?: string;
  expires?: number;
}

export function parseSignatureInputHeader(
  header: string,
): Map<string, SignatureInputLabel> {
  const result = new Map();
  const dict = parseDictionary(header);
  for (const [label, entry] of dict) {
    const val = entry.value;
    if (val.type !== "inner-list") continue;
    const components: string[] = [];
    for (const item of val.value) {
      if (item.type === "string") components.push(item.value);
      else if (item.type === "token") components.push(item.value);
    }
    result.set(label, {
      label,
      components,
      serializedParams: entry.serializedValue,
      created: typeof entry.params.created === "number"
        ? entry.params.created
        : undefined,
      keyid: typeof entry.params.keyid === "string"
        ? entry.params.keyid
        : undefined,
      alg: typeof entry.params.alg === "string" ? entry.params.alg : undefined,
      expires: typeof entry.params.expires === "number"
        ? entry.params.expires
        : undefined,
    });
  }
  return result;
}

export interface SignatureEntry {
  label: string;
  signature: Uint8Array;
}

export function parseSignatureHeader(
  header: string,
): Map<string, SignatureEntry> {
  // PawaPay wraps each signature as a Structured Fields bytes item, e.g.
  //   Signature: sig-pp=:BASE64:
  // The leading/trailing colons are the bytes-item wrapper and the inner
  // value is base64. parseByteSequence (via parseItem) strips the wrapper
  // and base64-decodes into raw signature bytes, so no re-stringifying or
  // second decoding happens here.
  const result = new Map();
  const dict = parseDictionary(header);
  for (const [label, entry] of dict) {
    if (entry.value.type !== "bytes") continue;
    result.set(label, { label, signature: entry.value.value });
  }
  return result;
}

export interface ContentDigestEntry {
  algorithm: string;
  digest: Uint8Array;
}

export function parseContentDigestHeader(
  header: string,
): Map<string, ContentDigestEntry> {
  const result = new Map();
  const dict = parseDictionary(header);
  for (const [algo, entry] of dict) {
    if (entry.value.type !== "bytes") continue;
    result.set(algo.toLowerCase(), {
      algorithm: algo,
      digest: entry.value.value,
    });
  }
  return result;
}

// ---------------------------------------------------------------------------
// Signature base reconstruction (RFC 9421 §2.3)
// ---------------------------------------------------------------------------

/**
 * The exact values PawaPay signs for this callback, as confirmed by PawaPay
 * Support. Supabase Edge Functions rewrite req.url internally (stripping the
 * /functions/v1 prefix), so we MUST NOT derive @authority or @path from req.
 * We hardcode the dashboard-configured values that PawaPay signed.
 */
export const PAYAPAY_CALLBACK_AUTHORITY = "gyvrgmpwaebbbcmvvhix.supabase.co";
export const PAYAPAY_CALLBACK_PATH = "/functions/v1/pawapay-callback";

/**
 * Serialize a single signature input component value.
 *
 * @authority and @path use hardcoded constants matching the URL PawaPay
 * signed in their dashboard, not values derived from req.url (which Supabase
 * rewrites before the Edge Function handler runs).
 */
function serializeComponentValue(
  name: string,
  req: Request,
): string | null {
  const lc = name.toLowerCase();
  if (lc === "@method") return req.method.toUpperCase();
  if (lc === "@authority") return PAYAPAY_CALLBACK_AUTHORITY;
  if (lc === "@path") return PAYAPAY_CALLBACK_PATH;
  if (lc === "@scheme") return new URL(req.url).protocol.replace(/:$/, "");
  if (lc.startsWith("@")) return null;
  // Any other component name is treated as an HTTP header field name
  // (e.g. "content-digest", "signature-date", "content-type").
  try {
    return req.headers.get(name) ?? null;
  } catch {
    return null;
  }
}

/** Build the RFC 9421 signature base string. */
export function buildSignatureBase(
  req: Request,
  components: string[],
  signatureInputParamsSerialized: string,
): string | null {
  const lines: string[] = [];
  for (const name of components) {
    const val = serializeComponentValue(name, req);
    if (val === null) return null;
    lines.push(`"${name}": ${val}`);
  }
  lines.push(`"@signature-params": ${signatureInputParamsSerialized}`);
  return lines.join("\n");
}

/** Serialize the @signature-params value per RFC 9421 §2.3.2. */
export function serializeSignatureInputParams(
  components: string[],
  params: Record<string, string | number | boolean>,
): string {
  const compList = `(${components.map((c) => `"${c}"`).join(" ")})`;
  const parts: string[] = [compList];
  // Match the parameter order used by PawaPay's documented signature input.
  const orderedKeys = ["alg", "keyid", "created", "expires"];
  for (const k of orderedKeys) {
    if (k in params) {
      const v = params[k];
      if (typeof v === "string") parts.push(`${k}="${v}"`);
      else parts.push(`${k}=${v}`);
    }
  }
  return parts.join(";");
}

// ---------------------------------------------------------------------------
// Content-Digest validation
// ---------------------------------------------------------------------------

async function sha256Base64(bytes: Uint8Array): Promise<string> {
  const hash = await crypto.subtle.digest("SHA-256", new Uint8Array(bytes));
  const hashBytes = new Uint8Array(hash);
  let binary = "";
  for (const b of hashBytes) binary += String.fromCharCode(b);
  return btoa(binary);
}

async function sha512Base64(bytes: Uint8Array): Promise<string> {
  const hash = await crypto.subtle.digest("SHA-512", new Uint8Array(bytes));
  const hashBytes = new Uint8Array(hash);
  let binary = "";
  for (const b of hashBytes) binary += String.fromCharCode(b);
  return btoa(binary);
}

export async function validateContentDigest(
  req: Request,
  rawBody: Uint8Array,
): Promise<boolean> {
  const digestHeader = req.headers.get("content-digest");
  if (!digestHeader) return false;
  const digests = parseContentDigestHeader(digestHeader);
  // Support sha-256 and sha-512
  for (const algo of ["sha-256", "sha-512"]) {
    const entry = digests.get(algo);
    if (!entry) continue;
    const expected = algo === "sha-256"
      ? await sha256Base64(rawBody)
      : await sha512Base64(rawBody);
    const actualB64 = btoa(String.fromCharCode(...entry.digest));
    if (expected.length !== actualB64.length) continue;
    let diff = 0;
    for (let i = 0; i < expected.length; i++) {
      diff |= expected.charCodeAt(i) ^ actualB64.charCodeAt(i);
    }
    if (diff === 0) return true;
  }
  // If any digest present but none valid -> false; if no supported -> false
  return false;
}

// ---------------------------------------------------------------------------
// Signature verification
// ---------------------------------------------------------------------------

/** Import a PEM-encoded public key for ECDSA verification. */
async function importPublicKey(pem: string): Promise<CryptoKey> {
  const pemContents = pem
    .replace(/-----BEGIN PUBLIC KEY-----/, "")
    .replace(/-----END PUBLIC KEY-----/, "")
    .replace(/\s/g, "");
  const binaryDer = Uint8Array.from(atob(pemContents), (c) => c.charCodeAt(0));
  return crypto.subtle.importKey(
    "spki",
    binaryDer,
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["verify"],
  );
}

/** Verify an ECDSA P-256 signature over a signature base string. */
export async function verifyEcdsaP256(
  publicKeyPem: string,
  signatureBase: string,
  signature: Uint8Array,
): Promise<boolean> {
  try {
    const key = await importPublicKey(publicKeyPem);
    const encoder = new TextEncoder();
    const data = encoder.encode(signatureBase);
    return await crypto.subtle.verify(
      { name: "ECDSA", hash: "SHA-256" },
      key,
      new Uint8Array(signature),
      data,
    );
  } catch {
    return false;
  }
}

/** Convert a canonical ASN.1 DER ECDSA P-256 signature to Web Crypto format. */
export function decodeEcdsaP256DerSignature(
  signature: Uint8Array,
): Uint8Array | null {
  const p256Order = new Uint8Array([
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
  ]);
  const isValidScalar = (integer: Uint8Array): boolean => {
    let nonZero = false;
    let comparison = 0;
    for (let i = 0; i < integer.length; i++) {
      if (integer[i] !== 0) nonZero = true;
      if (comparison === 0) {
        const orderByte = p256Order[32 - integer.length + i];
        if (integer[i] < orderByte) comparison = -1;
        if (integer[i] > orderByte) comparison = 1;
      }
    }
    return nonZero && comparison < 0;
  };

  if (signature.length < 8 || signature[0] !== 0x30) return null;
  let offset = 1;
  const sequenceLength = signature[offset++];
  if (sequenceLength & 0x80 || sequenceLength !== signature.length - offset) {
    return null;
  }

  const readInteger = (): Uint8Array | null => {
    if (offset + 2 > signature.length || signature[offset++] !== 0x02) {
      return null;
    }
    const length = signature[offset++];
    if (length === 0 || length & 0x80 || offset + length > signature.length) {
      return null;
    }
    let integer = signature.subarray(offset, offset + length);
    offset += length;
    if ((integer[0] & 0x80) !== 0) return null;
    if (
      integer.length > 1 &&
      integer[0] === 0 &&
      (integer[1] & 0x80) === 0
    ) {
      return null;
    }
    if (integer[0] === 0) integer = integer.subarray(1);
    if (
      integer.length === 0 ||
      integer.length > 32 ||
      !isValidScalar(integer)
    ) return null;
    return integer;
  };

  const r = readInteger();
  const s = readInteger();
  if (!r || !s || offset !== signature.length) return null;

  const p1363 = new Uint8Array(64);
  p1363.set(r, 32 - r.length);
  p1363.set(s, 64 - s.length);
  return p1363;
}

/** Check signature freshness using created/expires parameters. */
export function isSignatureFresh(
  created?: number,
  expires?: number,
  maxAgeSeconds: number = 300, // 5 minutes
  clockSkewSeconds: number = 60, // 1 minute tolerance
): boolean {
  const now = Math.floor(Date.now() / 1000);

  if (created !== undefined) {
    if (created > now + clockSkewSeconds) return false; // future-dated
    if (now - created > maxAgeSeconds + clockSkewSeconds) return false; // too old
  }

  if (expires !== undefined) {
    if (now > expires) return false; // expired
  }

  return true;
}

// ---------------------------------------------------------------------------
// Top-level verifier
// ---------------------------------------------------------------------------

export interface VerificationResult {
  valid: boolean;
  reason?: string;
  signatureValid: boolean | null; // for DB persistence
}

const ALLOWED_ALGORITHMS = new Set(["ecdsa-p256-sha256"]);

/**
 * Verify a PawaPay callback request using RFC 9421 HTTP Message Signatures.
 *
 * Steps:
 *   1. Read raw body bytes.
 *   2. Validate Content-Digest against raw body.
 *   3. Parse Signature-Input and Signature headers.
 *   4. Match keyid to a cached public key.
 *   5. Reconstruct signature base and verify.
 *   6. Enforce freshness.
 */
export async function verifyPawaPayCallback(
  req: Request,
  rawBodyBytes?: Uint8Array,
  maxAgeSeconds: number = 300,
  cache?: PublicKeyCache,
): Promise<{ result: VerificationResult; rawBody: Uint8Array }> {
  const keyCache = cache ?? publicKeyCache;
  const rawBody = rawBodyBytes ?? new Uint8Array(await req.arrayBuffer());

  const signatureHeader = req.headers.get("signature");
  const signatureInputHeader = req.headers.get("signature-input");
  const contentDigestHeader = req.headers.get("content-digest");

  // Safe diagnostics: header presence and digest outcome only.
  let digestParseOk = false;
  let digestMatchesBody = false;
  let signatureInputIncludesContentDigest = false;
  if (signatureInputHeader) {
    try {
      const parsed = parseSignatureInputHeader(signatureInputHeader);
      for (const [, info] of parsed) {
        if (info.components.includes("content-digest")) {
          signatureInputIncludesContentDigest = true;
        }
      }
    } catch {
      // ignore parse errors here; handled later
    }
  }
  if (contentDigestHeader) {
    try {
      const digests = parseContentDigestHeader(contentDigestHeader);
      digestParseOk = digests.size > 0;
      digestMatchesBody = await validateContentDigest(req, rawBody);
    } catch {
      digestParseOk = false;
      digestMatchesBody = false;
    }
  }

  console.info("pawapay-callback diagnostics", {
    hasContentDigest: Boolean(contentDigestHeader),
    hasSignature: Boolean(signatureHeader),
    hasSignatureInput: Boolean(signatureInputHeader),
    signatureInputIncludesContentDigest,
    digestParseOk,
    digestMatchesBody,
    rawBodyLength: rawBody.length,
  });

  // Unsigned callback (no signature headers)
  if (!signatureHeader && !signatureInputHeader) {
    return {
      result: {
        valid: false,
        reason: "unsigned_callback",
        signatureValid: false,
      },
      rawBody,
    };
  }

  // --- Step 1: Content-Digest ---
  if (!contentDigestHeader) {
    return {
      result: {
        valid: false,
        reason: "missing_content_digest_header",
        signatureValid: false,
      },
      rawBody,
    };
  }
  const digests = parseContentDigestHeader(contentDigestHeader);
  if (digests.size === 0) {
    return {
      result: {
        valid: false,
        reason: "invalid_content_digest_syntax",
        signatureValid: false,
      },
      rawBody,
    };
  }
  const digestOk = await validateContentDigest(req, rawBody);
  if (!digestOk) {
    return {
      result: {
        valid: false,
        reason: "content_digest_mismatch",
        signatureValid: false,
      },
      rawBody,
    };
  }

  // --- Step 2: Parse Signature-Input ---
  if (!signatureInputHeader) {
    return {
      result: {
        valid: false,
        reason: "missing_signature_input_header",
        signatureValid: false,
      },
      rawBody,
    };
  }
  const sigInputs = parseSignatureInputHeader(signatureInputHeader);

  // --- Step 3: Parse Signature ---
  if (!signatureHeader) {
    return {
      result: {
        valid: false,
        reason: "missing_signature_header",
        signatureValid: false,
      },
      rawBody,
    };
  }
  const signatures = parseSignatureHeader(signatureHeader);

  // --- Step 4: Match a label present in both ---
  let matchedLabel: string | null = null;
  let matchedSigInput: SignatureInputLabel | null = null;
  let matchedSignature: SignatureEntry | null = null;

  for (const [label, sigInput] of sigInputs) {
    const sig = signatures.get(label);
    if (sig) {
      matchedLabel = label;
      matchedSigInput = sigInput;
      matchedSignature = sig;
      break;
    }
  }

  if (!matchedLabel || !matchedSigInput || !matchedSignature) {
    return {
      result: {
        valid: false,
        reason: "no_matching_signature_label",
        signatureValid: false,
      },
      rawBody,
    };
  }

  const requiredComponents = [
    "@method",
    "@authority",
    "@path",
    "signature-date",
    "content-digest",
    "content-type",
  ];
  if (
    requiredComponents.some((component) =>
      !matchedSigInput!.components.includes(component)
    )
  ) {
    return {
      result: {
        valid: false,
        reason: "missing_required_signature_component",
        signatureValid: false,
      },
      rawBody,
    };
  }

  if (
    matchedSigInput.created === undefined ||
    matchedSigInput.expires === undefined ||
    !matchedSigInput.keyid
  ) {
    return {
      result: {
        valid: false,
        reason: "missing_required_signature_parameter",
        signatureValid: false,
      },
      rawBody,
    };
  }

  // --- Step 5: Validate algorithm ---
  const alg = matchedSigInput.alg;
  if (!alg || !ALLOWED_ALGORITHMS.has(alg)) {
    return {
      result: {
        valid: false,
        reason: `unsupported_or_missing_algorithm:${alg ?? "none"}`,
        signatureValid: false,
      },
      rawBody,
    };
  }

  // --- Step 6: Freshness ---
  if (
    !isSignatureFresh(
      matchedSigInput.created,
      matchedSigInput.expires,
      maxAgeSeconds,
    )
  ) {
    return {
      result: {
        valid: false,
        reason: "signature_not_fresh",
        signatureValid: false,
      },
      rawBody,
    };
  }

  // --- Step 7: Resolve public key by keyid ---
  const keyId = matchedSigInput.keyid;
  if (!keyId) {
    return {
      result: {
        valid: false,
        reason: "missing_keyid",
        signatureValid: false,
      },
      rawBody,
    };
  }

  let publicKey: string | null = null;
  try {
    const key = await keyCache.get(keyId);
    publicKey = key?.key ?? null;
  } catch {
    // Transient fetch failure — fail closed unless we have a cached key
    const cached = keyCache.keyIds().includes(keyId);
    if (!cached) {
      return {
        result: {
          valid: false,
          reason: "public_key_unavailable",
          signatureValid: false,
        },
        rawBody,
      };
    }
    // Refresh failed and key is not in cache → fail closed
    return {
      result: {
        valid: false,
        reason: "public_key_unavailable_after_refresh_failure",
        signatureValid: false,
      },
      rawBody,
    };
  }

  if (!publicKey) {
    return {
      result: {
        valid: false,
        reason: "unknown_key_id",
        signatureValid: false,
      },
      rawBody,
    };
  }

  console.info("pawapay-callback diagnostics", {
    stage: "public_key_resolution",
    keyId,
    fetchedKeyIds: keyCache.keyIds(),
    keyFound: Boolean(publicKey),
  });

  // --- Step 8: Build signature base ---
  // Use the same hardcoded constants used in serializeComponentValue, and log
  // the exact values so a mismatch with what PawaPay signed is visible.
  const derivedAuthority = PAYAPAY_CALLBACK_AUTHORITY;
  const derivedPath = PAYAPAY_CALLBACK_PATH;

  const signatureBase = buildSignatureBase(
    req,
    matchedSigInput.components,
    matchedSigInput.serializedParams,
  );

  console.info("pawapay-callback diagnostics", {
    stage: "signature_base",
    components: matchedSigInput.components,
    derivedAuthority,
    derivedPath,
    signatureBaseBuilt: Boolean(signatureBase),
    signatureBase: signatureBase ?? null,
    signatureByteLength: matchedSignature.signature.length,
  });

  if (!signatureBase) {
    return {
      result: {
        valid: false,
        reason: "cannot_serialize_signature_base",
        signatureValid: false,
      },
      rawBody,
    };
  }

  // --- Step 9: Verify ---
  const signatureBytes = matchedSignature.signature;
  // PawaPay signs with raw 64-byte r||s (P1363) ECDSA P-256 signatures, NOT
  // DER-encoded. If the decoded bytes are already 64 bytes, use them directly.
  // Fall back to DER decoding only for backward compatibility with older
  // implementations that wrap r||s in ASN.1 DER.
  let webCryptoSignature: Uint8Array;
  let signatureEncoding: "raw_p1363" | "der";
  if (signatureBytes.length === 64) {
    webCryptoSignature = signatureBytes;
    signatureEncoding = "raw_p1363";
  } else {
    const decoded = decodeEcdsaP256DerSignature(signatureBytes);
    if (!decoded) {
      console.warn("pawapay-callback signature verification", {
        stage: "signature_encoding",
        outcome: "invalid_encoding",
        signatureLength: signatureBytes.length,
      });
      return {
        result: {
          valid: false,
          reason: "invalid_signature_encoding",
          signatureValid: false,
        },
        rawBody,
      };
    }
    webCryptoSignature = decoded;
    signatureEncoding = "der";
  }
  const verified = await verifyEcdsaP256(
    publicKey,
    signatureBase,
    webCryptoSignature,
  );
  console.info("pawapay-callback diagnostics", {
    stage: "cryptographic_verification",
    components: matchedSigInput.components,
    derivedAuthority,
    derivedPath,
    verified,
    signatureByteLength: signatureBytes.length,
    signatureEncoding,
  });
  console.info("pawapay-callback signature verification", {
    stage: "cryptographic_verification",
    outcome: verified ? "valid" : "invalid",
    algorithm: alg,
    signatureEncoding,
    signatureLength: signatureBytes.length,
  });

  return {
    result: {
      valid: verified,
      reason: verified ? undefined : "signature_verification_failed",
      signatureValid: verified,
    },
    rawBody,
  };
}
