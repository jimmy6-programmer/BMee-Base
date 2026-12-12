// supabase/functions/_shared/pawapay.ts
//
// Shared helper module for all PawaPay Edge Functions.
//
// Responsibilities:
//   - Resolve the correct PawaPay base URL from the PAWAPAY_ENVIRONMENT secret.
//   - Attach the API key from secrets (NEVER hardcoded).
//   - Provide typed request helpers.
//
// This module is intentionally free of any business logic so it can be
// imported by initiate / callback / status / refund functions alike.

export type PawaPayEnvironment = "sandbox" | "production";

// Maps our ISO country codes (RW/CM) to PawaPay's 3-letter country codes
// and the default mobile-money correspondent per country.
export const COUNTRY_MAP: Record<
  string,
  { pawapay: string; correspondent: string; currency: string }
> = {
  RW: { pawapay: "RWA", correspondent: "MTN_MOMO_RWA", currency: "RWF" },
  CM: { pawapay: "CMR", correspondent: "MTN_MOMO_CMR", currency: "XAF" },
};

export interface PawaPayCountry {
  code: string;
  pawapayCode: string;
  name: string;
  currencies: readonly string[];
}

export const PAWAPAY_COUNTRIES: readonly PawaPayCountry[] = [
  { code: "RW", pawapayCode: "RWA", name: "Rwanda", currencies: ["RWF"] },
  { code: "CM", pawapayCode: "CMR", name: "Cameroon", currencies: ["XAF"] },
  { code: "BJ", pawapayCode: "BEN", name: "Benin", currencies: ["XOF"] },
  {
    code: "CI",
    pawapayCode: "CIV",
    name: "Côte d’Ivoire",
    currencies: ["XOF"],
  },
  {
    code: "CD",
    pawapayCode: "COD",
    name: "DR Congo",
    currencies: ["CDF", "USD"],
  },
  { code: "GA", pawapayCode: "GAB", name: "Gabon", currencies: ["XAF"] },
  { code: "KE", pawapayCode: "KEN", name: "Kenya", currencies: ["KES"] },
  {
    code: "CG",
    pawapayCode: "COG",
    name: "Republic of the Congo",
    currencies: ["XAF"],
  },
  { code: "SN", pawapayCode: "SEN", name: "Senegal", currencies: ["XOF"] },
  { code: "SL", pawapayCode: "SLE", name: "Sierra Leone", currencies: ["SLE"] },
  { code: "UG", pawapayCode: "UGA", name: "Uganda", currencies: ["UGX"] },
  { code: "ZM", pawapayCode: "ZMB", name: "Zambia", currencies: ["ZMW"] },
];

interface PhoneRules {
  callingCode: string;
  subscriberLength: number;
  validPrefixes?: readonly string[];
}

const PHONE_RULES: Readonly<Record<string, PhoneRules>> = {
  RW: {
    callingCode: "250",
    subscriberLength: 9,
    validPrefixes: ["78", "79", "73", "72", "71", "70"],
  },
  CM: {
    callingCode: "237",
    subscriberLength: 9,
    validPrefixes: [
      "67",
      "65",
      "69",
      "62",
      "68",
      "66",
      "63",
      "61",
      "60",
      "55",
      "56",
      "57",
      "58",
      "59",
    ],
  },
  BJ: { callingCode: "229", subscriberLength: 10 },
  CI: {
    callingCode: "225",
    subscriberLength: 10,
    validPrefixes: ["01", "05", "07"],
  },
  CD: {
    callingCode: "243",
    subscriberLength: 9,
    validPrefixes: [
      "80",
      "81",
      "82",
      "83",
      "84",
      "85",
      "86",
      "87",
      "88",
      "89",
      "90",
      "91",
      "92",
      "93",
      "94",
      "95",
      "96",
      "97",
      "98",
      "99",
    ],
  },
  GA: { callingCode: "241", subscriberLength: 8 },
  KE: {
    callingCode: "254",
    subscriberLength: 9,
    validPrefixes: [
      "10",
      "11",
      "70",
      "71",
      "72",
      "73",
      "74",
      "75",
      "76",
      "77",
      "78",
      "79",
    ],
  },
  CG: { callingCode: "242", subscriberLength: 9 },
  SN: {
    callingCode: "221",
    subscriberLength: 9,
    validPrefixes: ["70", "71", "72", "73", "74", "75", "76", "77", "78", "79"],
  },
  SL: { callingCode: "232", subscriberLength: 8 },
  UG: {
    callingCode: "256",
    subscriberLength: 9,
    validPrefixes: [
      "30",
      "31",
      "32",
      "39",
      "70",
      "71",
      "72",
      "73",
      "74",
      "75",
      "76",
      "77",
      "78",
      "79",
    ],
  },
  ZM: {
    callingCode: "260",
    subscriberLength: 9,
    validPrefixes: ["76", "77", "95", "96", "97"],
  },
};

export interface PawaPayDepositOption {
  country: string;
  provider: string;
  displayName: string;
  currency: string;
  minAmount: number | null;
  maxAmount: number | null;
  decimalPlaces: number | null;
  authType: string | null;
}

function asRecord(value: unknown): Record<string, unknown> | null {
  return typeof value === "object" && value !== null && !Array.isArray(value)
    ? value as Record<string, unknown>
    : null;
}

function parseAmount(value: unknown): number | null {
  if (typeof value === "number") return Number.isFinite(value) ? value : null;
  if (typeof value !== "string" || !/^\d+(?:\.\d+)?$/.test(value.trim())) {
    return null;
  }
  const amount = Number(value);
  return Number.isFinite(amount) ? amount : null;
}

function parseDecimalPlaces(value: unknown): number | null {
  if (typeof value === "number") {
    return Number.isInteger(value) && value >= 0 && value <= 20 ? value : null;
  }
  if (typeof value !== "string") return null;
  if (value.toUpperCase() === "NONE") return 0;
  const match = /^(\d+)\s+places?$/i.exec(value.trim());
  if (!match) return null;
  const places = Number(match[1]);
  return Number.isInteger(places) && places <= 20 ? places : null;
}

export function activeDepositOptions(
  configuration: unknown,
): PawaPayDepositOption[] {
  const root = asRecord(configuration);
  if (!root || !Array.isArray(root.countries)) {
    throw new Error("PawaPay active configuration has an invalid shape");
  }

  const options: PawaPayDepositOption[] = [];
  for (const countryEntry of root.countries) {
    const countryConfig = asRecord(countryEntry);
    if (!countryConfig || typeof countryConfig.country !== "string") continue;
    const market = PAWAPAY_COUNTRIES.find((item) =>
      item.pawapayCode === countryConfig.country
    );
    if (!market || !Array.isArray(countryConfig.providers)) continue;

    for (const providerEntry of countryConfig.providers) {
      const providerConfig = asRecord(providerEntry);
      if (
        !providerConfig ||
        typeof providerConfig.provider !== "string" ||
        !providerConfig.provider ||
        typeof providerConfig.displayName !== "string" ||
        !Array.isArray(providerConfig.currencies)
      ) continue;

      for (const currencyEntry of providerConfig.currencies) {
        const currencyConfig = asRecord(currencyEntry);
        if (
          !currencyConfig ||
          typeof currencyConfig.currency !== "string" ||
          !market.currencies.includes(currencyConfig.currency)
        ) continue;
        const operationTypes = asRecord(currencyConfig.operationTypes);
        const deposit = asRecord(operationTypes?.DEPOSIT);
        if (
          typeof deposit?.status !== "string" ||
          deposit.status.toUpperCase() !== "OPERATIONAL"
        ) continue;

        const minAmount = parseAmount(deposit.minAmount);
        const maxAmount = parseAmount(deposit.maxAmount);
        const decimalPlaces = parseDecimalPlaces(deposit.decimalsInAmount);
        if (minAmount !== null && maxAmount !== null && maxAmount < minAmount) {
          continue;
        }

        options.push({
          country: market.code,
          provider: providerConfig.provider,
          displayName: providerConfig.displayName,
          currency: currencyConfig.currency,
          minAmount,
          maxAmount,
          decimalPlaces,
          authType: typeof deposit.authType === "string"
            ? deposit.authType
            : null,
        });
      }
    }
  }
  return options;
}

export async function getActiveDepositOptions(): Promise<
  PawaPayDepositOption[]
> {
  const { status, data } = await pawapayGet(
    "/v2/active-conf?operationType=DEPOSIT",
  );
  if (status !== 200) {
    throw new Error(
      `Failed to load PawaPay deposit configuration: HTTP ${status}`,
    );
  }
  return activeDepositOptions(data);
}

export function normalizePhoneNumber(
  phoneNumber: string,
  country: string,
): string | null {
  const rules = Object.hasOwn(PHONE_RULES, country)
    ? PHONE_RULES[country]
    : null;
  if (
    !rules ||
    typeof phoneNumber !== "string" ||
    !/^[+\d\s().-]+$/.test(phoneNumber.trim())
  ) return null;

  const trimmed = phoneNumber.trim();
  const plusCount = (trimmed.match(/\+/g) ?? []).length;
  if (plusCount > 1 || (plusCount === 1 && !trimmed.startsWith("+"))) {
    return null;
  }
  let digits = trimmed.replace(/\D/g, "");
  if (!digits) return null;

  let subscriber: string;
  if (trimmed.startsWith("+")) {
    if (!digits.startsWith(rules.callingCode)) return null;
    subscriber = digits.slice(rules.callingCode.length);
  } else if (
    digits.startsWith(rules.callingCode) &&
    digits.length === rules.callingCode.length + rules.subscriberLength
  ) {
    subscriber = digits.slice(rules.callingCode.length);
  } else {
    if (
      country !== "CI" &&
      digits.startsWith("0") &&
      digits.length === rules.subscriberLength + 1
    ) {
      digits = digits.slice(1);
    }
    subscriber = digits;
  }

  if (
    subscriber.length !== rules.subscriberLength ||
    !/^\d+$/.test(subscriber) ||
    (rules.validPrefixes &&
      !rules.validPrefixes.includes(subscriber.slice(0, 2)))
  ) return null;
  return `${rules.callingCode}${subscriber}`;
}

export function validateDepositInput(
  input: {
    country: string;
    provider: string;
    currency: string;
    phoneNumber: string;
    amount: number;
  },
  options: readonly PawaPayDepositOption[],
): {
  option: PawaPayDepositOption;
  msisdn: string;
  amount: string;
} | null {
  if (
    typeof input.country !== "string" ||
    typeof input.provider !== "string" ||
    typeof input.currency !== "string" ||
    typeof input.phoneNumber !== "string" ||
    typeof input.amount !== "number" ||
    !Number.isFinite(input.amount) ||
    input.amount <= 0
  ) return null;

  const option = options.find((candidate) =>
    candidate.country === input.country &&
    candidate.provider === input.provider &&
    candidate.currency === input.currency
  );
  if (
    !option ||
    (option.minAmount !== null && input.amount < option.minAmount) ||
    (option.maxAmount !== null && input.amount > option.maxAmount)
  ) return null;

  const decimalPlaces = option.decimalPlaces ?? 0;
  if (!Number.isInteger(decimalPlaces) || decimalPlaces < 0) return null;
  const fixedAmount = input.amount.toFixed(Math.min(decimalPlaces, 3));
  if (Number(fixedAmount) !== input.amount) return null;
  const msisdn = normalizePhoneNumber(input.phoneNumber, input.country);
  if (!msisdn) return null;
  return {
    option,
    msisdn,
    amount: Number(fixedAmount).toString(),
  };
}

export function getEnvironment(): PawaPayEnvironment {
  const env = (Deno.env.get("PAWAPAY_ENVIRONMENT") || "sandbox").toLowerCase();
  return env === "production" ? "production" : "sandbox";
}

export function getBaseUrl(): string {
  return getEnvironment() === "production"
    ? "https://api.pawapay.io"
    : "https://api.sandbox.pawapay.io";
}

export function getApiKey(): string {
  const key = Deno.env.get("PAWAPAY_API_KEY");
  if (!key) {
    throw new Error("PAWAPAY_API_KEY secret is not configured");
  }
  return key;
}

/** Build the standard Authorization header for PawaPay. */
export function authHeaders(): Record<string, string> {
  return {
    "Authorization": `Bearer ${getApiKey()}`,
    "Content-Type": "application/json",
  };
}

/**
 * Generic PawaPay POST. Keeps the API key server-side only.
 */
export async function pawapayPost(
  path: string,
  body: unknown,
): Promise<{ status: number; data: any; rawText: string; headers: Headers }> {
  const url = `${getBaseUrl()}${path}`;
  const res = await fetch(url, {
    method: "POST",
    headers: authHeaders(),
    body: JSON.stringify(body),
  });

  const headers = res.headers;
  let rawText = "";
  try {
    rawText = await res.text();
  } catch {
    // ignore
  }

  let data: any = null;
  try {
    data = JSON.parse(rawText);
  } catch {
    // Some error responses may be empty or non-JSON.
  }

  console.error(`[pawapay] POST ${url}`, {
    status: res.status,
    request: body,
    responseHeaders: Object.fromEntries(headers.entries()),
    rawResponse: rawText,
    parsedResponse: data,
  });

  return { status: res.status, data, rawText, headers };
}

/**
 * Generic PawaPay GET. Keeps the API key server-side only.
 */
export async function pawapayGet(
  path: string,
): Promise<{ status: number; data: any }> {
  const res = await fetch(`${getBaseUrl()}${path}`, {
    method: "GET",
    headers: authHeaders(),
  });
  let data: any = null;
  try {
    data = await res.json();
  } catch {
    // ignore
  }
  return { status: res.status, data };
}

/**
 * Generic PawaPay GET with retry and per-attempt timeout.
 */
export async function pawapayGetWithRetry(
  path: string,
  { attempts = 3, timeoutMs = 10_000 }: {
    attempts?: number;
    timeoutMs?: number;
  } = {},
): Promise<{ status: number; data: any }> {
  let lastError: unknown = null;
  for (let attempt = 1; attempt <= attempts; attempt++) {
    try {
      const controller = new AbortController();
      const timeoutId = setTimeout(() => controller.abort(), timeoutMs);
      try {
        const res = await fetch(`${getBaseUrl()}${path}`, {
          method: "GET",
          headers: authHeaders(),
          signal: controller.signal,
        });
        let data: any = null;
        try {
          data = await res.json();
        } catch {
          // ignore
        }
         if (res.status === 503 && attempt < attempts) {
           continue;
         }
         return { status: res.status, data };
      } finally {
        clearTimeout(timeoutId);
      }
    } catch (error) {
      lastError = error;
      if (attempt < attempts) continue;
    }
  }
  throw lastError ??
    new Error(`pawapay GET ${path} failed after ${attempts} attempts`);
}

/** Generate an RFC-4122 v4 UUID without external deps. */
export function uuidv4(): string {
  return crypto.randomUUID();
}

// ---------------------------------------------------------------------------
// PawaPay public-key cache for RFC 9421 callback signature verification
// ---------------------------------------------------------------------------

/** A single PawaPay public key. */
export interface PawaPayPublicKey {
  id: string; // e.g. "HTTP_EC_P256_KEY:1"
  key: string; // PEM-encoded public key
}

/** In-memory cache of PawaPay public keys with a TTL and rotation policy. */
export class PublicKeyCache {
  private keys = new Map<string, PawaPayPublicKey>();
  private fetchedAt = 0;
  private readonly ttlMs: number;
  private refreshPromise: Promise<void> | null = null;

  constructor(ttlMs: number = 60 * 60 * 1000) {
    this.ttlMs = ttlMs;
  }

  private isStale(): boolean {
    return this.keys.size === 0 || Date.now() - this.fetchedAt > this.ttlMs;
  }

  async refresh(): Promise<void> {
    if (this.refreshPromise) return this.refreshPromise;
    this.refreshPromise = (async () => {
      try {
        const { status, data } = await pawapayGet("/v2/public-key/http");
        if (status !== 200 || !Array.isArray(data)) {
          throw new Error(
            `Failed to fetch PawaPay public keys: HTTP ${status}`,
          );
        }
        const fresh = new Map<string, PawaPayPublicKey>();
        for (const item of data) {
          if (
            item && typeof item.id === "string" && typeof item.key === "string"
          ) {
            fresh.set(item.id, { id: item.id, key: item.key });
          }
        }
        if (fresh.size === 0) {
          throw new Error("PawaPay returned zero public keys");
        }
        this.keys = fresh;
        this.fetchedAt = Date.now();
      } finally {
        this.refreshPromise = null;
      }
    })();
    return this.refreshPromise;
  }

  async get(keyId: string): Promise<PawaPayPublicKey | null> {
    if (this.isStale()) {
      await this.refresh();
    }
    const cached = this.keys.get(keyId);
    if (cached) return cached;
    await this.refresh();
    return this.keys.get(keyId) ?? null;
  }

  keyIds(): string[] {
    return Array.from(this.keys.keys());
  }
}

/** Singleton cache shared across invocations within the same isolate. */
export const publicKeyCache = new PublicKeyCache();

/** Standardised JSON error response. */
export function errorResponse(
  message: string,
  status = 400,
  extra?: Record<string, unknown>,
) {
  return new Response(
    JSON.stringify({ error: true, message, ...extra }),
    { status, headers: { "Content-Type": "application/json" } },
  );
}

/** Standardised JSON success response. */
export function jsonResponse(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
