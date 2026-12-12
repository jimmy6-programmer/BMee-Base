import test from "node:test";
import assert from "node:assert/strict";
import {
  buildBookingTrend,
  buildEarningsTrend,
  countBookingsByStatus,
  formatMoneyAmount,
  isEligibleEarningsPayment,
  reviewStats,
  sumEligibleEarnings,
} from "./providerAnalytics.ts";

test("isEligibleEarningsPayment includes only completed non-refund deposits", () => {
  assert.equal(isEligibleEarningsPayment({ amount: 1000, status: "completed", operation_type: "deposit" }), true);
  assert.equal(isEligibleEarningsPayment({ amount: 1000, status: "completed" }), true);
  assert.equal(isEligibleEarningsPayment({ amount: 1000, status: "pending", operation_type: "deposit" }), false);
  assert.equal(isEligibleEarningsPayment({ amount: 1000, status: "failed", operation_type: "deposit" }), false);
  assert.equal(isEligibleEarningsPayment({ amount: 1000, status: "cancelled", operation_type: "deposit" }), false);
  assert.equal(isEligibleEarningsPayment({ amount: 1000, status: "completed", operation_type: "refund" }), false);
});

test("sumEligibleEarnings sums eligible payments and ignores others", () => {
  const total = sumEligibleEarnings([
    { amount: 5000, status: "completed", operation_type: "deposit" },
    { amount: 2000, status: "pending", operation_type: "deposit" },
    { amount: 1000, status: "completed", operation_type: "refund" },
    { amount: 3000, status: "failed", operation_type: "deposit" },
    { amount: 2500, status: "completed", operation_type: "deposit" },
  ]);
  assert.equal(total, 7500);
});

test("countBookingsByStatus counts total, completed, and pending", () => {
  const counts = countBookingsByStatus([
    { status: "pending" },
    { status: "completed" },
    { status: "confirmed" },
    { status: "cancelled" },
    { status: "completed" },
  ]);
  assert.deepEqual(counts, { total: 5, completed: 2, pending: 1 });
});

test("reviewStats returns count and average or null for empty/invalid", () => {
  assert.deepEqual(reviewStats([]), { count: 0, average: null });
  assert.deepEqual(reviewStats([{ rating: 5 }, { rating: 3 }]), { count: 2, average: 4 });
  assert.deepEqual(reviewStats([{ rating: "bad" as any }]), { count: 1, average: null });
});

test("buildEarningsTrend buckets eligible payments into 7d range", () => {
  const now = new Date("2026-11-12T12:00:00Z");
  const trend = buildEarningsTrend(
    [
      { amount: 1000, status: "completed", operation_type: "deposit", completed_at: "2026-11-12T08:00:00Z" },
      { amount: 500, status: "completed", operation_type: "deposit", created_at: "2026-11-10T08:00:00Z" },
      { amount: 900, status: "pending", operation_type: "deposit", created_at: "2026-11-12T08:00:00Z" },
      { amount: 700, status: "completed", operation_type: "deposit", created_at: "2025-01-01T08:00:00Z" },
    ],
    "7d",
    now,
  );
  assert.equal(trend.length, 7);
  const byKey = Object.fromEntries(trend.map((p) => [p.key, p.value]));
  assert.equal(byKey["2026-11-12"], 1000);
  assert.equal(byKey["2026-11-10"], 500);
  assert.equal(byKey["2026-11-11"], 0);
});

test("buildBookingTrend counts bookings in 7d range", () => {
  const now = new Date("2026-11-12T12:00:00Z");
  const trend = buildBookingTrend(
    [
      { status: "pending", created_at: "2026-11-12T08:00:00Z" },
      { status: "completed", created_at: "2026-11-12T09:00:00Z" },
      { status: "confirmed", created_at: "2026-11-09T09:00:00Z" },
      { status: "pending", created_at: "2025-01-01T09:00:00Z" },
    ],
    "7d",
    now,
  );
  assert.equal(trend.length, 7);
  const byKey = Object.fromEntries(trend.map((p) => [p.key, p.value]));
  assert.equal(byKey["2026-11-12"], 2);
  assert.equal(byKey["2026-11-09"], 1);
});

test("formatMoneyAmount formats currency safely", () => {
  const rwf = formatMoneyAmount(12000, "RWF");
  assert.match(rwf, /RWF/);
  assert.match(rwf, /12,000/);
  const usd = formatMoneyAmount(12.5, "USD");
  assert.match(usd, /12\.50/);
});
