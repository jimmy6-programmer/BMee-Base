import { assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import {
  activeDepositOptions,
  normalizePhoneNumber,
  PAWAPAY_COUNTRIES,
  pawapayGetWithRetry,
  validateDepositInput,
} from "./pawapay.ts";

const marketFixtures = [
  { apiCode: "BEN", country: "BJ", currencies: ["XOF"], operators: ["Moov", "MTN"], phone: "0191234567", normalized: "2290191234567" },
  { apiCode: "CMR", country: "CM", currencies: ["XAF"], operators: ["MTN"], phone: "651234567", normalized: "237651234567" },
  { apiCode: "CIV", country: "CI", currencies: ["XOF"], operators: ["MTN", "Orange"], phone: "0701234567", normalized: "2250701234567" },
  { apiCode: "COD", country: "CD", currencies: ["CDF", "USD"], operators: ["Airtel", "Orange", "Vodacom"], phone: "0812345678", normalized: "243812345678" },
  { apiCode: "GAB", country: "GA", currencies: ["XAF"], operators: ["Airtel"], phone: "06123456", normalized: "24106123456" },
  { apiCode: "KEN", country: "KE", currencies: ["KES"], operators: ["Safaricom/M-Pesa"], phone: "0712345678", normalized: "254712345678" },
  { apiCode: "COG", country: "CG", currencies: ["XAF"], operators: ["Airtel", "MTN"], phone: "061234567", normalized: "242061234567" },
  { apiCode: "RWA", country: "RW", currencies: ["RWF"], operators: ["Airtel", "MTN"], phone: "0781234567", normalized: "250781234567" },
  { apiCode: "SEN", country: "SN", currencies: ["XOF"], operators: ["Free", "Orange"], phone: "0771234567", normalized: "221771234567" },
  { apiCode: "SLE", country: "SL", currencies: ["SLE"], operators: ["Orange"], phone: "76123456", normalized: "23276123456" },
  { apiCode: "UGA", country: "UG", currencies: ["UGX"], operators: ["Airtel", "MTN"], phone: "0771234567", normalized: "256771234567" },
  { apiCode: "ZMB", country: "ZM", currencies: ["ZMW"], operators: ["MTN", "Zamtel"], phone: "0971234567", normalized: "260971234567" },
] as const;

Deno.test("PawaPay country map matches target order and API country codes", () => {
  assertEquals(
    PAWAPAY_COUNTRIES.map(({ code, pawapayCode, currencies }) => ({
      code,
      pawapayCode,
      currencies: [...currencies],
    })),
    [
      { code: "RW", pawapayCode: "RWA", currencies: ["RWF"] },
      { code: "CM", pawapayCode: "CMR", currencies: ["XAF"] },
      { code: "BJ", pawapayCode: "BEN", currencies: ["XOF"] },
      { code: "CI", pawapayCode: "CIV", currencies: ["XOF"] },
      { code: "CD", pawapayCode: "COD", currencies: ["CDF", "USD"] },
      { code: "GA", pawapayCode: "GAB", currencies: ["XAF"] },
      { code: "KE", pawapayCode: "KEN", currencies: ["KES"] },
      { code: "CG", pawapayCode: "COG", currencies: ["XAF"] },
      { code: "SN", pawapayCode: "SEN", currencies: ["XOF"] },
      { code: "SL", pawapayCode: "SLE", currencies: ["SLE"] },
      { code: "UG", pawapayCode: "UGA", currencies: ["UGX"] },
      { code: "ZM", pawapayCode: "ZMB", currencies: ["ZMW"] },
    ],
  );
});

function configuration() {
  return {
    countries: marketFixtures.map((market) => ({
      country: market.apiCode,
      providers: market.operators.map((displayName, operatorIndex) => ({
        provider: `TEST_ONLY_${market.country}_${operatorIndex}`,
        displayName,
        currencies: market.currencies.map((currency) => ({
          currency,
          operationTypes: {
            DEPOSIT: {
              status: "OPERATIONAL",
              minAmount: "100",
              maxAmount: "10000",
              decimalsInAmount: currency === "USD" ? "2 places" : "NONE",
              authType: "OTP",
            },
          },
        })),
      })),
    })),
  };
}

Deno.test("maps the target countries and separate DRC currencies", () => {
  const options = activeDepositOptions(configuration());
  assertEquals(
    options.length,
    marketFixtures.reduce(
      (count, market) => count + market.currencies.length * market.operators.length,
      0,
    ),
  );
  assertEquals(
    options.map(({ country, currency, displayName }) =>
      `${country}:${currency}:${displayName}`
    ).sort(),
    marketFixtures.flatMap((market) =>
      market.operators.flatMap((operator) =>
        market.currencies.map((currency) =>
          `${market.country}:${currency}:${operator}`
        )
      )
    ).sort(),
  );
});

Deno.test("active configuration is the authority for enabled provider combinations", () => {
  const config: unknown = {
    countries: [
      {
        country: "RWA",
        providers: [{
          provider: "TEST_ONLY_PROVIDER",
          displayName: "MTN",
          currencies: [{
            currency: "RWF",
            operationTypes: { DEPOSIT: { status: "NOT_OPERATIONAL" } },
          }],
        }],
      },
      {
        country: "XXX",
        providers: [{
          provider: "UNSUPPORTED_PROVIDER",
          displayName: "Unsupported",
          currencies: [{
            currency: "XXX",
            operationTypes: { DEPOSIT: { status: "OPERATIONAL" } },
          }],
        }],
      },
    ],
  };
  const options = activeDepositOptions(config);
  assertEquals(options.length, 0);
  assertEquals(
    options.some((option) => option.provider === "UNSUPPORTED_PROVIDER"),
    false,
  );
});

Deno.test("normalizes valid local-format phone numbers for all target markets", () => {
  for (const market of marketFixtures) {
    assertEquals(
      normalizePhoneNumber(market.phone, market.country),
      market.normalized,
      `phone normalization failed for ${market.country}`,
    );
  }
});

Deno.test("rejects invalid country prefixes and malformed phone numbers", () => {
  assertEquals(normalizePhoneNumber("0601234567", "RW"), null);
  assertEquals(normalizePhoneNumber("0123456789", "KE"), null);
  assertEquals(normalizePhoneNumber("not a phone", "BJ"), null);
});

Deno.test("validates deposit country, provider, currency, amount, and phone together", () => {
  const options = activeDepositOptions(configuration());
  const accepted = validateDepositInput({
    country: "CD",
    provider: "TEST_ONLY_CD_2",
    currency: "USD",
    phoneNumber: "0812345678",
    amount: 1500,
  }, options);
  assertEquals(accepted?.msisdn, "243812345678");
  assertEquals(accepted?.amount, "1500");
  assertEquals(validateDepositInput({
    country: "CD",
    provider: "TEST_ONLY_CD_0",
    currency: "CDF",
    phoneNumber: "0812345678",
    amount: 1500,
  }, options)?.option.currency, "CDF");

  const tamperedCombinations = [
    { country: "CD", provider: "TEST_ONLY_CD_2", currency: "EUR" },
    { country: "CD", provider: "TEST_ONLY_UNKNOWN", currency: "USD" },
    { country: "BJ", provider: "TEST_ONLY_BJ_0", currency: "CDF" },
  ];
  for (const combination of tamperedCombinations) {
    assertEquals(validateDepositInput({
      ...combination,
      phoneNumber: "0812345678",
      amount: 1500,
    }, options), null);
  }
});

Deno.test("rejects inactive and unsupported currency options", () => {
  const options = activeDepositOptions({
    countries: [{
      country: "COD",
      providers: [
        {
          provider: "TEST_ONLY_CD_CDF",
          displayName: "CDF test option",
          currencies: [{
            currency: "CDF",
            operationTypes: {
              DEPOSIT: {
                status: "OPERATIONAL",
                minAmount: "100",
                maxAmount: "10000",
                decimalsInAmount: "NONE",
              },
            },
          }],
        },
        {
          provider: "TEST_ONLY_CD_USD",
          displayName: "USD inactive test option",
          currencies: [{
            currency: "USD",
            operationTypes: {
              DEPOSIT: {
                status: "NOT_OPERATIONAL",
                minAmount: "100",
                maxAmount: "10000",
                decimalsInAmount: "2 places",
              },
            },
          }],
        },
        {
          provider: "TEST_ONLY_CD_EUR",
          displayName: "Unsupported-currency test option",
          currencies: [{
            currency: "EUR",
            operationTypes: {
              DEPOSIT: {
                status: "OPERATIONAL",
                minAmount: "100",
                maxAmount: "10000",
                decimalsInAmount: "2 places",
              },
            },
          }],
        },
      ],
    }],
  });

  assertEquals(options.map((option) => option.currency), ["CDF"]);
  assertEquals(validateDepositInput({
    country: "CD",
    provider: "TEST_ONLY_CD_EUR",
    currency: "EUR",
    phoneNumber: "0812345678",
    amount: 1500,
  }, options), null);
  assertEquals(validateDepositInput({
    country: "CD",
    provider: "TEST_ONLY_CD_USD",
    currency: "USD",
    phoneNumber: "0812345678",
    amount: 1500,
  }, options), null);
});

Deno.test("rejects amounts outside active provider limits or precision", () => {
  const options = activeDepositOptions(configuration());
  const input = {
    country: "CD",
    provider: "TEST_ONLY_CD_0",
    currency: "CDF",
    phoneNumber: "0812345678",
  };
  assertEquals(validateDepositInput({ ...input, amount: 99 }, options), null);
  assertEquals(validateDepositInput({ ...input, amount: 10001 }, options), null);
  assertEquals(validateDepositInput({ ...input, amount: 100.5 }, options), null);
});

Deno.test("pawaPay status GET retries transient server errors with bounded attempts", async () => {
  const previousFetch = globalThis.fetch;
  const previousKey = Deno.env.get("PAWAPAY_API_KEY");
  const previousEnvironment = Deno.env.get("PAWAPAY_ENVIRONMENT");
  Deno.env.set("PAWAPAY_API_KEY", "test-api-key");
  Deno.env.set("PAWAPAY_ENVIRONMENT", "sandbox");
  let calls = 0;
  globalThis.fetch = (async () => {
    calls++;
    return calls === 1
      ? new Response("temporary failure", { status: 503 })
      : new Response(JSON.stringify({ status: "FOUND" }), { status: 200 });
  }) as typeof fetch;

  try {
    const result = await pawapayGetWithRetry("/v2/deposits/test-id", {
      attempts: 2,
      timeoutMs: 1_000,
    });
    assertEquals(calls, 2);
    assertEquals(result.status, 200);
    assertEquals(result.data.status, "FOUND");
  } finally {
    globalThis.fetch = previousFetch;
    if (previousKey === undefined) Deno.env.delete("PAWAPAY_API_KEY");
    else Deno.env.set("PAWAPAY_API_KEY", previousKey);
    if (previousEnvironment === undefined) {
      Deno.env.delete("PAWAPAY_ENVIRONMENT");
    } else {
      Deno.env.set("PAWAPAY_ENVIRONMENT", previousEnvironment);
    }
  }
});
