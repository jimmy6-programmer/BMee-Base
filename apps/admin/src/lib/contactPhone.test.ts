import { assertEquals } from "jsr:@std/assert@1";
import { resolveContactPhone } from "./contactPhone.ts";

Deno.test("resolveContactPhone - transaction phone takes priority over profile phone", () => {
  const result = resolveContactPhone(
    { contact_phone: "+250788123456" },
    { phone: "+250799999999" }
  );
  assertEquals(result, "+250788123456");
});

Deno.test("resolveContactPhone - null transaction phone falls back to profile phone", () => {
  const result = resolveContactPhone(
    { contact_phone: null },
    { phone: "+250799999999" }
  );
  assertEquals(result, "+250799999999");
});

Deno.test("resolveContactPhone - empty transaction phone falls back to profile phone", () => {
  const result = resolveContactPhone(
    { contact_phone: "" },
    { phone: "+250799999999" }
  );
  assertEquals(result, "+250799999999");
});

Deno.test("resolveContactPhone - whitespace-only transaction phone falls back to profile phone", () => {
  const result = resolveContactPhone(
    { contact_phone: "   " },
    { phone: "+250799999999" }
  );
  assertEquals(result, "+250799999999");
});

Deno.test("resolveContactPhone - both numbers unavailable returns null", () => {
  const result = resolveContactPhone(
    { contact_phone: null },
    { phone: null }
  );
  assertEquals(result, null);
});

Deno.test("resolveContactPhone - both empty strings returns null", () => {
  const result = resolveContactPhone(
    { contact_phone: "" },
    { phone: "" }
  );
  assertEquals(result, null);
});

Deno.test("resolveContactPhone - transaction phone with whitespace trimmed", () => {
  const result = resolveContactPhone(
    { contact_phone: "  +250788123456  " },
    { phone: "+250799999999" }
  );
  assertEquals(result, "+250788123456");
});

Deno.test("resolveContactPhone - undefined transaction and profile", () => {
  const result = resolveContactPhone(undefined, undefined);
  assertEquals(result, null);
});

Deno.test("resolveContactPhone - only transaction phone available", () => {
  const result = resolveContactPhone(
    { contact_phone: "+250788123456" },
    { phone: null }
  );
  assertEquals(result, "+250788123456");
});

Deno.test("resolveContactPhone - only profile phone available", () => {
  const result = resolveContactPhone(
    { contact_phone: null },
    { phone: "+250799999999" }
  );
  assertEquals(result, "+250799999999");
});