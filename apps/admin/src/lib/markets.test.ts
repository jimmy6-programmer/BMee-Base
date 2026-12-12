import assert from "node:assert/strict";
import { describe, it } from "node:test";

import {
  getCurrenciesForCountry,
  getCurrencyPrecision,
  getMarketCurrencyError,
  MARKETS,
} from "./markets.ts";

describe("admin markets", () => {
  it("lists all requested markets with Rwanda and Cameroon first", () => {
    assert.deepEqual(
      MARKETS.map(({ countryCode, currencies }) => [countryCode, ...currencies]),
      [
        ["RW", "RWF"],
        ["CM", "XAF"],
        ["BJ", "XOF"],
        ["CI", "XOF"],
        ["CD", "CDF", "USD"],
        ["GA", "XAF"],
        ["KE", "KES"],
        ["CG", "XAF"],
        ["SN", "XOF"],
        ["SL", "SLE"],
        ["UG", "UGX"],
        ["ZM", "ZMW"],
      ],
    );
  });

  it("allows both configured currencies for DR Congo only", () => {
    assert.deepEqual(getCurrenciesForCountry("CD"), ["CDF", "USD"]);
    assert.deepEqual(getCurrenciesForCountry("CM"), ["XAF"]);
    assert.deepEqual(getCurrenciesForCountry("unknown"), []);
  });

  it("uses market-specific currency precision", () => {
    for (const currency of ["RWF", "XAF", "XOF", "CDF", "UGX"]) {
      assert.equal(getCurrencyPrecision(currency), 0);
    }
    for (const currency of ["USD", "KES", "SLE", "ZMW"]) {
      assert.equal(getCurrencyPrecision(currency), 2);
    }
  });

  it("returns a helpful message for unsupported country and currency pairs", () => {
    assert.equal(getMarketCurrencyError("RW", "RWF"), null);
    assert.match(getMarketCurrencyError("CD", "XAF") ?? "", /Choose CDF or USD/);
    assert.match(getMarketCurrencyError("XX", "RWF") ?? "", /Country "XX" is not supported/);
  });
});
