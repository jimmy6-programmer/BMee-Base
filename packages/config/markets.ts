const CURRENCY_PRECISION = {
  RWF: 0,
  XAF: 0,
  XOF: 0,
  CDF: 0,
  UGX: 0,
  USD: 2,
  KES: 2,
  SLE: 2,
  ZMW: 2,
} as const;

export type MarketCurrency = keyof typeof CURRENCY_PRECISION;

type MarketDefinition = {
  countryCode: string;
  countryName: string;
  countryFlag: string;
  currencies: readonly MarketCurrency[];
};

export const MARKETS = [
  { countryCode: "RW", countryName: "Rwanda", countryFlag: "🇷🇼", currencies: ["RWF"] },
  { countryCode: "CM", countryName: "Cameroon", countryFlag: "🇨🇲", currencies: ["XAF"] },
  { countryCode: "BJ", countryName: "Benin", countryFlag: "🇧🇯", currencies: ["XOF"] },
  { countryCode: "CI", countryName: "Côte d’Ivoire", countryFlag: "🇨🇮", currencies: ["XOF"] },
  { countryCode: "CD", countryName: "DR Congo", countryFlag: "🇨🇩", currencies: ["CDF", "USD"] },
  { countryCode: "GA", countryName: "Gabon", countryFlag: "🇬🇦", currencies: ["XAF"] },
  { countryCode: "KE", countryName: "Kenya", countryFlag: "🇰🇪", currencies: ["KES"] },
  {
    countryCode: "CG",
    countryName: "Republic of the Congo",
    countryFlag: "🇨🇬",
    currencies: ["XAF"],
  },
  { countryCode: "SN", countryName: "Senegal", countryFlag: "🇸🇳", currencies: ["XOF"] },
  { countryCode: "SL", countryName: "Sierra Leone", countryFlag: "🇸🇱", currencies: ["SLE"] },
  { countryCode: "UG", countryName: "Uganda", countryFlag: "🇺🇬", currencies: ["UGX"] },
  { countryCode: "ZM", countryName: "Zambia", countryFlag: "🇿🇲", currencies: ["ZMW"] },
] as const satisfies readonly MarketDefinition[];

export type MarketCountryCode = (typeof MARKETS)[number]["countryCode"];

export function getMarket(countryCode: string | null | undefined) {
  return MARKETS.find((market) => market.countryCode === countryCode);
}

export function getCurrenciesForCountry(countryCode: string | null | undefined) {
  return getMarket(countryCode)?.currencies ?? [];
}

export function getCurrencyPrecision(currency: string): number {
  return Object.prototype.hasOwnProperty.call(CURRENCY_PRECISION, currency)
    ? CURRENCY_PRECISION[currency as MarketCurrency]
    : 0;
}

export function roundCurrencyAmount(amount: number, currency: string): number {
  const factor = 10 ** getCurrencyPrecision(currency);
  return Math.round(amount * factor) / factor;
}

export function getMarketCurrencyError(
  countryCode: string | null | undefined,
  currency: string | null | undefined,
): string | null {
  const market = getMarket(countryCode);
  if (!market) {
    return `Country "${countryCode || "unknown"}" is not supported for catalog pricing.`;
  }

  if (
    !currency ||
    !(market.currencies as readonly MarketCurrency[]).includes(currency as MarketCurrency)
  ) {
    return `${currency || "No currency"} is not available in ${market.countryName}. Choose ${market.currencies.join(" or ")}.`;
  }

  return null;
}
