import { supabase } from "@project/supabase/client";

export interface DashboardMetrics {
  totalUsers: number | null;
  activeProviders: number | null;
  totalBookings: number | null;
  totalRevenue: number | null;
}

export async function fetchDashboardMetrics(): Promise<DashboardMetrics> {
  const [usersRes, providersRes, bookingsRes, revenueRes] = await Promise.all([
    supabase.from("users").select("id", { count: "exact", head: true }),
    supabase
      .from("service_providers")
      .select("id", { count: "exact", head: true })
      .eq("approval_status", "approved"),
    supabase.from("bookings").select("id", { count: "exact", head: true }),
    fetchTotalRevenue(),
  ]);

  return {
    totalUsers: usersRes.error ? null : (usersRes.count ?? 0),
    activeProviders: providersRes.error ? null : (providersRes.count ?? 0),
    totalBookings: bookingsRes.error ? null : (bookingsRes.count ?? 0),
    totalRevenue: revenueRes.error
      ? null
      : (revenueRes.data?.reduce((sum, p) => sum + Number(p.amount ?? 0), 0) ?? 0),
  };
}

async function fetchTotalRevenue(): Promise<{ data: any[] | null; error: any }> {
  const { data, error } = await supabase
    .from("payments")
    .select("amount")
    .eq("status", "completed");

  return { data, error };
}

export function formatRwf(amount: number | null): string {
  if (amount === null) return "—";
  if (!Number.isFinite(amount)) return "—";

  const abs = Math.abs(amount);
  const sign = amount < 0 ? "-" : "";

  if (abs >= 1_000_000) {
    return `${sign}RWF ${(abs / 1_000_000).toFixed(1).replace(/\.0$/, "")}M`;
  }
  if (abs >= 1_000) {
    return `${sign}RWF ${(abs / 1_000).toFixed(1).replace(/\.0$/, "")}K`;
  }
  return `${sign}RWF ${abs.toLocaleString("en-US")}`;
}

export function formatCount(value: number | null): string {
  if (value === null) return "—";
  if (!Number.isFinite(value)) return "—";
  return value.toLocaleString("en-US");
}

export function formatRelativeTime(createdAt: string): string {
  const now = new Date();
  const then = new Date(createdAt);
  const diffMs = now.getTime() - then.getTime();
  const diffMin = Math.floor(diffMs / 60000);
  const diffHr = Math.floor(diffMin / 60);
  const diffDay = Math.floor(diffHr / 24);

  if (diffMin < 1) return "just now";
  if (diffMin < 60) return `${diffMin}m ago`;
  if (diffHr < 24) return `${diffHr}h ago`;
  if (diffDay === 1) return "Yesterday";
  if (diffDay < 7) return `${diffDay}d ago`;
  return then.toLocaleDateString("en-US", { month: "short", day: "numeric" });
}

export function formatTone(status: string): "success" | "warning" | "danger" | "info" {
  switch (status) {
    case "completed":
      return "success";
    case "pending":
      return "warning";
    case "cancelled":
      return "danger";
    case "new":
      return "info";
    default:
      return "info";
  }
}

export interface RecentActivityItem {
  id: string;
  type: "booking" | "user" | "provider" | "payment";
  title: string;
  subtitle: string;
  status: "new" | "completed" | "pending" | "cancelled";
  createdAt: string;
}

export interface RevenueChartItem {
  month: string;
  revenue: number;
}

export interface BookingTrendItem {
  day: string;
  bookings: number;
}

export async function fetchRecentActivity(): Promise<RecentActivityItem[]> {
  const [bookingsRes, usersRes, providersRes, paymentsRes] = await Promise.all([
    supabase
      .from("bookings")
      .select(
        "id, created_at, status, service:services(title), provider:service_providers(provider_name), customer:users(full_name)",
      )
      .order("created_at", { ascending: false })
      .limit(20),
    supabase
      .from("users")
      .select("id, created_at, full_name")
      .order("created_at", { ascending: false })
      .limit(20),
    supabase
      .from("service_providers")
      .select("id, created_at, provider_name")
      .order("created_at", { ascending: false })
      .limit(20),
    supabase
      .from("payments")
      .select("id, created_at, amount, status")
      .eq("status", "completed")
      .order("created_at", { ascending: false })
      .limit(20),
  ]);

  const events: RecentActivityItem[] = [];

  for (const b of bookingsRes.data ?? []) {
    const customer = (b as any).customer?.full_name ?? "Customer";
    const service = (b as any).service?.title ?? "a service";
    const provider = (b as any).provider?.provider_name ?? "a provider";
    const status =
      b.status === "completed" ? "completed" : b.status === "cancelled" ? "cancelled" : "pending";
    events.push({
      id: b.id,
      type: "booking",
      title: `${customer} booked ${service} with ${provider}`,
      subtitle: `Booking status: ${b.status}`,
      status,
      createdAt: b.created_at,
    });
  }

  for (const u of usersRes.data ?? []) {
    events.push({
      id: u.id,
      type: "user",
      title: `${u.full_name ?? "User"} registered as new user`,
      subtitle: "New account created",
      status: "new",
      createdAt: u.created_at,
    });
  }

  for (const p of providersRes.data ?? []) {
    events.push({
      id: p.id,
      type: "provider",
      title: `${p.provider_name ?? "Provider"} joined as provider`,
      subtitle: "Provider account created",
      status: "new",
      createdAt: p.created_at,
    });
  }

  for (const pay of paymentsRes.data ?? []) {
    events.push({
      id: pay.id,
      type: "payment",
      title: `Payment of ${formatRwf(Number(pay.amount ?? 0))} completed`,
      subtitle: `Payment ${pay.id.slice(0, 8)}`,
      status: "completed",
      createdAt: pay.created_at,
    });
  }

  events.sort((a, b) => new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime());
  return events.slice(0, 10);
}

export async function fetchRevenueChart(): Promise<RevenueChartItem[]> {
  const { data, error } = await supabase
    .from("payments")
    .select("amount, completed_at, created_at, status")
    .eq("status", "completed");

  if (error || !data) return [];

  const byMonth: Record<string, number> = {};
  for (const p of data) {
    const ts = p.completed_at ?? p.created_at;
    if (!ts) continue;
    const d = new Date(ts);
    const monthKey = `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, "0")}`;
    byMonth[monthKey] = (byMonth[monthKey] ?? 0) + Number(p.amount ?? 0);
  }

  const months: RevenueChartItem[] = [];
  const now = new Date();
  for (let i = 11; i >= 0; i--) {
    const d = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() - i, 1));
    const monthKey = `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, "0")}`;
    const label = d.toLocaleString("en-US", { month: "short" });
    months.push({ month: label, revenue: byMonth[monthKey] ?? 0 });
  }
  return months;
}

export async function fetchBookingTrends(): Promise<BookingTrendItem[]> {
  const thirteenDaysAgo = new Date();
  thirteenDaysAgo.setDate(thirteenDaysAgo.getDate() - 13);
  thirteenDaysAgo.setHours(0, 0, 0, 0);

  const { data, error } = await supabase
    .from("bookings")
    .select("created_at")
    .gte("created_at", thirteenDaysAgo.toISOString());

  if (error || !data) return [];

  const counts: Record<string, number> = {};
  const labels = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
  for (const b of data) {
    const d = new Date(b.created_at);
    const label = labels[d.getDay()];
    counts[label] = (counts[label] ?? 0) + 1;
  }

  const result: BookingTrendItem[] = [];
  for (let i = 13; i >= 0; i--) {
    const d = new Date();
    d.setDate(d.getDate() - i);
    const label = labels[d.getDay()];
    result.push({ day: label, bookings: counts[label] ?? 0 });
  }
  return result;
}

export async function fetchDashboardData(): Promise<{
  metrics: DashboardMetrics;
  revenueChart: RevenueChartItem[];
  bookingTrends: BookingTrendItem[];
  recentActivity: RecentActivityItem[];
}> {
  const [metrics, revenueChart, bookingTrends, recentActivity] = await Promise.all([
    fetchDashboardMetrics(),
    fetchRevenueChart(),
    fetchBookingTrends(),
    fetchRecentActivity(),
  ]);

  return { metrics, revenueChart, bookingTrends, recentActivity };
}
