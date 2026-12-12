"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.MARKETS = void 0;
exports.getMarket = getMarket;
exports.getCurrenciesForCountry = getCurrenciesForCountry;
exports.getCurrencyPrecision = getCurrencyPrecision;
exports.roundCurrencyAmount = roundCurrencyAmount;
exports.getMarketCurrencyError = getMarketCurrencyError;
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
};
exports.MARKETS = [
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
];
function getMarket(countryCode) {
    return exports.MARKETS.find((market) => market.countryCode === countryCode);
}
function getCurrenciesForCountry(countryCode) {
    return getMarket(countryCode)?.currencies ?? [];
}
function getCurrencyPrecision(currency) {
    return Object.prototype.hasOwnProperty.call(CURRENCY_PRECISION, currency)
        ? CURRENCY_PRECISION[currency]
        : 0;
}
function roundCurrencyAmount(amount, currency) {
    const factor = 10 ** getCurrencyPrecision(currency);
    return Math.round(amount * factor) / factor;
}
function getMarketCurrencyError(countryCode, currency) {
    const market = getMarket(countryCode);
    if (!market) {
        return `Country "${countryCode || "unknown"}" is not supported for catalog pricing.`;
    }
    if (!currency ||
        !market.currencies.includes(currency)) {
        return `${currency || "No currency"} is not available in ${market.countryName}. Choose ${market.currencies.join(" or ")}.`;
    }
    return null;
}
