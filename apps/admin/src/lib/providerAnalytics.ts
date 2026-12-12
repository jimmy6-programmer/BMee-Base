/**
 * Provider-scoped analytics helpers (pure, unit-testable).
 * Calculations only use values supplied from provider-owned queries.
 */

export type PaymentLike = {
  amount: number | string | null;
  status?: string | null;
  operation_type?: string | null;
  currency?: string | null;
  created_at?: string | null;
  completed_at?: string | null;
};

export type BookingLike = {
  status?: string | null;
  created_at?: string | null;
  booking_date?: string | null;
};

export type ReviewLike = {
  rating?: number | string | null;
};

export const COMPLETED_PAYMENT_STATUSES = new Set(["completed"]);
export const EXCLUDED_EARNINGS_PAYMENT_STATUSES = new Set([
  "pending",
  "failed",
  "cancelled",
  "expired",
]);

export function isEligibleEarningsPayment(p: PaymentLike): boolean {
  const status = String(p.status ?? "").toLowerCase();
  const op = String(p.operation_type ?? "deposit").toLowerCase();
  if (!COMPLETED_PAYMENT_STATUSES.has(status)) return false;
  if (EXCLUDED_EARNINGS_PAYMENT_STATUSES.has(status)) return false;
  if (op === "refund") return false;
  if (op && op !== "deposit") return false;
  const amount = Number(p.amount ?? 0);
  return Number.isFinite(amount);
}

export function sumEligibleEarnings(payments: PaymentLike[]): number {
  return payments.reduce((sum, p) => {
    if (!isEligibleEarningsPayment(p)) return sum;
    return sum + Number(p.amount ?? 0);
  }, 0);
}

export function countBookingsByStatus(bookings: BookingLike[]) {
  let total = 0;
  let completed = 0;
  let pending = 0;
  for (const b of bookings) {
    total += 1;
    const s = String(b.status ?? "").toLowerCase();
    if (s === "completed") completed += 1;
    if (s === "pending") pending += 1;
  }
  return { total, completed, pending };
}

export function reviewStats(reviews: ReviewLike[]) {
  if (reviews.length === 0) return { count: 0, average: null as number | null };
  let sum = 0;
  let n = 0;
  for (const r of reviews) {
    const rating = Number(r.rating);
    if (!Number.isFinite(rating)) continue;
    sum += rating;
    n += 1;
  }
  if (n === 0) return { count: reviews.length, average: null as number | null };
  return { count: reviews.length, average: sum / n };
}

export type TrendPoint = { label: string; value: number; key: string };

function toDate(input: string | null | undefined): Date | null {
  if (!input) return null;
  const d = new Date(input);
  return Number.isNaN(d.getTime()) ? null : d;
}

function startOfUtcDay(d: Date): Date {
  return new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()));
}

function addUtcDays(d: Date, days: number): Date {
  const n = new Date(d);
  n.setUTCDate(n.getUTCDate() + days);
  return n;
}

function monthKey(d: Date): string {
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, "0")}`;
}

function dayKey(d: Date): string {
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, "0")}-${String(d.getUTCDate()).padStart(2, "0")}`;
}

export function buildEarningsTrend(
  payments: PaymentLike[],
  range: "7d" | "30d" | "12m",
  now = new Date(),
): TrendPoint[] {
  const eligible = payments.filter(isEligibleEarningsPayment);
  if (range === "12m") {
    const buckets = new Map<string, number>();
    const end = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1));
    for (let i = 11; i >= 0; i--) {
      const d = new Date(Date.UTC(end.getUTCFullYear(), end.getUTCMonth() - i, 1));
      buckets.set(monthKey(d), 0);
    }
    for (const p of eligible) {
      const d = toDate(p.completed_at ?? p.created_at);
      if (!d) continue;
      const k = monthKey(new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), 1)));
      if (!buckets.has(k)) continue;
      buckets.set(k, (buckets.get(k) ?? 0) + Number(p.amount ?? 0));
    }
    return Array.from(buckets.entries()).map(([k, value]) => {
      const [y, m] = k.split("-").map(Number);
      const label = new Date(Date.UTC(y, m - 1, 1)).toLocaleString("en-US", {
        month: "short",
        timeZone: "UTC",
      });
      return { key: k, label, value };
    });
  }

  const days = range === "30d" ? 30 : 7;
  const end = startOfUtcDay(now);
  const start = addUtcDays(end, -(days - 1));
  const buckets = new Map<string, number>();
  for (let i = 0; i < days; i++) {
    buckets.set(dayKey(addUtcDays(start, i)), 0);
  }
  for (const p of eligible) {
    const d = toDate(p.completed_at ?? p.created_at);
    if (!d) continue;
    const k = dayKey(startOfUtcDay(d));
    if (!buckets.has(k)) continue;
    buckets.set(k, (buckets.get(k) ?? 0) + Number(p.amount ?? 0));
  }
  return Array.from(buckets.entries()).map(([k, value]) => {
    const [y, m, day] = k.split("-").map(Number);
    const label = new Date(Date.UTC(y, m - 1, day)).toLocaleString("en-US", {
      month: "short",
      day: "numeric",
      timeZone: "UTC",
    });
    return { key: k, label, value };
  });
}

export function buildBookingTrend(
  bookings: BookingLike[],
  range: "7d" | "30d" | "12m",
  now = new Date(),
): TrendPoint[] {
  if (range === "12m") {
    const buckets = new Map<string, number>();
    const end = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1));
    for (let i = 11; i >= 0; i--) {
      const d = new Date(Date.UTC(end.getUTCFullYear(), end.getUTCMonth() - i, 1));
      buckets.set(monthKey(d), 0);
    }
    for (const b of bookings) {
      const d = toDate(b.created_at ?? b.booking_date);
      if (!d) continue;
      const k = monthKey(new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), 1)));
      if (!buckets.has(k)) continue;
      buckets.set(k, (buckets.get(k) ?? 0) + 1);
    }
    return Array.from(buckets.entries()).map(([k, value]) => {
      const [y, m] = k.split("-").map(Number);
      const label = new Date(Date.UTC(y, m - 1, 1)).toLocaleString("en-US", {
        month: "short",
        timeZone: "UTC",
      });
      return { key: k, label, value };
    });
  }

  const days = range === "30d" ? 30 : 7;
  const end = startOfUtcDay(now);
  const start = addUtcDays(end, -(days - 1));
  const buckets = new Map<string, number>();
  for (let i = 0; i < days; i++) {
    buckets.set(dayKey(addUtcDays(start, i)), 0);
  }
  for (const b of bookings) {
    const d = toDate(b.created_at ?? b.booking_date);
    if (!d) continue;
    const k = dayKey(startOfUtcDay(d));
    if (!buckets.has(k)) continue;
    buckets.set(k, (buckets.get(k) ?? 0) + 1);
  }
  return Array.from(buckets.entries()).map(([k, value]) => {
    const [y, m, day] = k.split("-").map(Number);
    const label = new Date(Date.UTC(y, m - 1, day)).toLocaleString("en-US", {
      month: "short",
      day: "numeric",
      timeZone: "UTC",
    });
    return { key: k, label, value };
  });
}

export function formatMoneyAmount(amount: number, currency?: string | null): string {
  const cur = currency && currency.trim() ? currency.trim().toUpperCase() : "RWF";
  const n = Number.isFinite(amount) ? amount : 0;
  const fractionDigits = cur === "RWF" || cur === "XAF" ? 0 : 2;
  try {
    return new Intl.NumberFormat("en-US", {
      style: "currency",
      currency: cur,
      minimumFractionDigits: fractionDigits,
      maximumFractionDigits: fractionDigits,
    }).format(n);
  } catch {
    return `${cur} ${n.toLocaleString("en-US", { maximumFractionDigits: fractionDigits })}`;
  }
}
