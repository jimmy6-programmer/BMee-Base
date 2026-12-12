import assert from "node:assert/strict";
import { describe, it } from "node:test";

import {
  ADDRESS_NOT_AVAILABLE,
  formatDeliveryAddress,
  formatDeliveryNotes,
} from "./deliveryAddress.ts";

describe("formatDeliveryAddress", () => {
  it("returns the stored address and city", () => {
    assert.equal(
      formatDeliveryAddress({
        delivery_address: "KG 12 Kimihurura",
        delivery_city: "Kigali",
      }),
      "KG 12 Kimihurura, Kigali",
    );
  });

  it("returns the address alone when there is no city", () => {
    assert.equal(
      formatDeliveryAddress({ delivery_address: "KG 12 Kimihurura" }),
      "KG 12 Kimihurura",
    );
  });

  it("trims surrounding whitespace", () => {
    assert.equal(
      formatDeliveryAddress({
        delivery_address: "  KG 12 Kimihurura  ",
        delivery_city: "  Kigali  ",
      }),
      "KG 12 Kimihurura, Kigali",
    );
  });

  it("falls back to an honest message for legacy rows without an address", () => {
    assert.equal(formatDeliveryAddress({}), ADDRESS_NOT_AVAILABLE);
    assert.equal(formatDeliveryAddress({ delivery_address: null }), ADDRESS_NOT_AVAILABLE);
    assert.equal(formatDeliveryAddress({ delivery_address: "   " }), ADDRESS_NOT_AVAILABLE);
    assert.equal(formatDeliveryAddress(null), ADDRESS_NOT_AVAILABLE);
    assert.equal(formatDeliveryAddress(undefined), ADDRESS_NOT_AVAILABLE);
  });

  it("never falls back to a city on its own", () => {
    assert.equal(formatDeliveryAddress({ delivery_city: "Kigali" }), ADDRESS_NOT_AVAILABLE);
  });
});

describe("formatDeliveryNotes", () => {
  it("returns the notes when present", () => {
    assert.equal(
      formatDeliveryNotes({ delivery_notes: "Gate next to the pharmacy" }),
      "Gate next to the pharmacy",
    );
  });

  it("returns null when there are no notes", () => {
    assert.equal(formatDeliveryNotes({}), null);
    assert.equal(formatDeliveryNotes({ delivery_notes: "  " }), null);
    assert.equal(formatDeliveryNotes(null), null);
  });
});
