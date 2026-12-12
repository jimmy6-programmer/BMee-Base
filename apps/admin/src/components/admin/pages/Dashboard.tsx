import { useState, useEffect } from "react";
import { PageHeader, StatusPill } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Skeleton } from "@/components/ui/skeleton";
import {
  Users,
  UserCog,
  CalendarCheck,
  Wallet,
  TrendingUp,
  Plus,
  CheckCircle2,
  Gift,
} from "lucide-react";
import {
  ResponsiveContainer,
  AreaChart,
  Area,
  XAxis,
  YAxis,
  Tooltip,
  CartesianGrid,
  BarChart,
  Bar,
} from "recharts";
import {
  fetchDashboardData,
  formatCount,
  formatRwf,
  formatRelativeTime,
  formatTone,
} from "@/lib/metrics";
import {
  fetchRecentBookings,
  formatBookingId,
  formatBookingDateTime,
  statusBadgeTone,
  statusLabel,
} from "@/lib/bookings";

const kpiConfig = [
  { label: "Total Users", key: "totalUsers", icon: Users, tone: "primary" },
  { label: "Active Providers", key: "activeProviders", icon: UserCog, tone: "pink" },
  { label: "Total Bookings", key: "totalBookings", icon: CalendarCheck, tone: "warning" },
  { label: "Total Revenue", key: "totalRevenue", icon: Wallet, tone: "success", format: formatRwf },
] as const;

const toneBg = {
  primary: "bg-primary/10 text-primary",
  pink: "bg-pink/40 text-pink-foreground",
  warning: "bg-warning/20 text-foreground",
  success: "bg-success/15 text-success",
} as const;

export function Dashboard() {
  const [metrics, setMetrics] = useState<{
    totalUsers: number | null;
    activeProviders: number | null;
    totalBookings: number | null;
    totalRevenue: number | null;
  } | null>(null);
  const [revenueChart, setRevenueChart] = useState<{ month: string; revenue: number }[] | null>(
    null,
  );
  const [bookingTrends, setBookingTrends] = useState<{ day: string; bookings: number }[] | null>(
    null,
  );
  const [recentActivity, setRecentActivity] = useState<
    | {
        id: string;
        type: string;
        title: string;
        subtitle: string;
        status: string;
        createdAt: string;
      }[]
    | null
  >(null);
  const [bookings, setBookings] = useState<
    | {
        id: string;
        booking_date: string;
        booking_time: string;
        status: string;
        final_price: number;
        service_name_snapshot: string | null;
        provider_name_snapshot: string | null;
        customer_name: string | null;
      }[]
    | null
  >(null);
  const [bookingsLoading, setBookingsLoading] = useState(true);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let cancelled = false;
    setLoading(true);
    fetchDashboardData()
      .then((data) => {
        if (!cancelled) {
          setMetrics(data.metrics);
          setRevenueChart(data.revenueChart);
          setBookingTrends(data.bookingTrends);
          setRecentActivity(data.recentActivity);
        }
      })
      .finally(() => {
        if (!cancelled) setLoading(false);
      });

    fetchRecentBookings(10)
      .then((data) => {
        if (!cancelled) setBookings(data);
      })
      .finally(() => {
        if (!cancelled) setBookingsLoading(false);
      });

    return () => {
      cancelled = true;
    };
  }, []);

  const renderValue = (label: string, value: number | null | undefined) => {
    if (value === null || value === undefined) return "—";
    if (label === "Total Revenue") return formatRwf(value);
    return formatCount(value);
  };

  return (
    <div>
      <PageHeader
        title="Welcome back, Admin ✨"
        subtitle="Here's what's happening with BMe today."
      />

      {/* KPIs */}
      <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4 mb-6">
        {kpiConfig.map((k) => {
          const Icon = k.icon;
          const value = metrics?.[k.key];
          return (
            <Card
              key={k.label}
              className="p-5 rounded-2xl border-border/60 shadow-[var(--shadow-soft)] hover:shadow-[var(--shadow-elegant)] transition-shadow"
            >
              <div className="flex items-start justify-between mb-4">
                <div
                  className={`h-11 w-11 rounded-xl flex items-center justify-center ${toneBg[k.tone]}`}
                >
                  <Icon className="h-5 w-5" />
                </div>
              </div>
              {loading ? (
                <Skeleton className="h-8 w-24 mb-1" />
              ) : (
                <div className="text-3xl font-serif font-semibold tracking-tight">
                  {renderValue(k.label, value)}
                </div>
              )}
              <div className="text-sm text-muted-foreground mt-1">{k.label}</div>
            </Card>
          );
        })}
      </div>

      {/* Charts */}
      <div className="grid grid-cols-1 xl:grid-cols-3 gap-4 mb-6">
        <Card className="p-6 rounded-2xl xl:col-span-2 border-border/60 shadow-[var(--shadow-soft)]">
          <div className="flex items-center justify-between mb-6">
            <div>
              <h3 className="font-serif text-xl font-semibold">Booking trends</h3>
              <p className="text-sm text-muted-foreground">Last 7 days</p>
            </div>
            <StatusPill tone="success">
              <TrendingUp className="h-3 w-3" />
              {bookingTrends && bookingTrends.length >= 14
                ? (() => {
                    const current = bookingTrends.slice(7).reduce((s, b) => s + b.bookings, 0);
                    const previous = bookingTrends.slice(0, 7).reduce((s, b) => s + b.bookings, 0);
                    const pct =
                      previous === 0 ? 100 : Math.round(((current - previous) / previous) * 100);
                    return `${pct >= 0 ? "+" : ""}${pct}%`;
                  })()
                : "+0%"}
            </StatusPill>
          </div>
          <div className="h-[280px]">
            <ResponsiveContainer width="100%" height="100%">
              <AreaChart data={(bookingTrends ?? []).slice(7)}>
                <defs>
                  <linearGradient id="g1" x1="0" y1="0" x2="0" y2="1">
                    <stop offset="0%" stopColor="oklch(0.58 0.19 255)" stopOpacity={0.45} />
                    <stop offset="100%" stopColor="oklch(0.58 0.19 255)" stopOpacity={0} />
                  </linearGradient>
                </defs>
                <CartesianGrid
                  strokeDasharray="3 3"
                  stroke="oklch(0.92 0.015 240)"
                  vertical={false}
                />
                <XAxis
                  dataKey="day"
                  stroke="oklch(0.5 0.03 250)"
                  fontSize={12}
                  tickLine={false}
                  axisLine={false}
                />
                <YAxis
                  stroke="oklch(0.5 0.03 250)"
                  fontSize={12}
                  tickLine={false}
                  axisLine={false}
                />
                <Tooltip
                  contentStyle={{
                    borderRadius: 12,
                    border: "1px solid oklch(0.92 0.015 240)",
                    boxShadow: "var(--shadow-soft)",
                  }}
                />
                <Area
                  type="monotone"
                  dataKey="bookings"
                  stroke="oklch(0.58 0.19 255)"
                  strokeWidth={2.5}
                  fill="url(#g1)"
                />
              </AreaChart>
            </ResponsiveContainer>
          </div>
        </Card>

        <Card className="p-6 rounded-2xl border-border/60 shadow-[var(--shadow-soft)]">
          <div className="mb-6">
            <h3 className="font-serif text-xl font-semibold">Revenue</h3>
            <p className="text-sm text-muted-foreground">Monthly (RWF)</p>
          </div>
          <div className="h-[280px]">
            <ResponsiveContainer width="100%" height="100%">
              <BarChart data={revenueChart ?? []}>
                <CartesianGrid
                  strokeDasharray="3 3"
                  stroke="oklch(0.92 0.015 240)"
                  vertical={false}
                />
                <XAxis
                  dataKey="month"
                  stroke="oklch(0.5 0.03 250)"
                  fontSize={11}
                  tickLine={false}
                  axisLine={false}
                />
                <YAxis
                  stroke="oklch(0.5 0.03 250)"
                  fontSize={11}
                  tickLine={false}
                  axisLine={false}
                />
                <Tooltip
                  contentStyle={{ borderRadius: 12, border: "1px solid oklch(0.92 0.015 240)" }}
                />
                <Bar dataKey="revenue" fill="oklch(0.72 0.16 235)" radius={[8, 8, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </Card>
      </div>

      {/* Bookings table */}
      <Card className="rounded-2xl border-border/60 shadow-[var(--shadow-soft)] overflow-hidden mb-6">
        <div className="p-6 border-b border-border flex items-center justify-between">
          <div>
            <h3 className="font-serif text-xl font-semibold">Bookings</h3>
            <p className="text-sm text-muted-foreground">Latest 10 bookings</p>
          </div>
          <Button variant="ghost" className="text-primary">
            View all
          </Button>
        </div>
        <div className="overflow-x-auto">
          {bookingsLoading ? (
            <div className="p-6 space-y-3">
              {Array.from({ length: 5 }).map((_, i) => (
                <div key={i} className="flex items-center gap-4">
                  <Skeleton className="h-8 w-24" />
                  <Skeleton className="h-8 w-32" />
                  <Skeleton className="h-8 w-40" />
                  <Skeleton className="h-8 w-28" />
                  <Skeleton className="h-6 w-20 rounded-full" />
                </div>
              ))}
            </div>
          ) : bookings && bookings.length > 0 ? (
            <table className="w-full text-sm">
              <thead>
                <tr className="text-left text-muted-foreground border-b border-border">
                  <th className="px-6 py-3 font-medium">Booking ID</th>
                  <th className="px-6 py-3 font-medium">Customer</th>
                  <th className="px-6 py-3 font-medium">Service</th>
                  <th className="px-6 py-3 font-medium">Provider</th>
                  <th className="px-6 py-3 font-medium">Date &amp; Time</th>
                  <th className="px-6 py-3 font-medium">Amount</th>
                  <th className="px-6 py-3 font-medium">Status</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-border">
                {bookings.map((b) => (
                  <tr key={b.id} className="hover:bg-muted/40 transition-colors">
                    <td className="px-6 py-3 font-mono text-xs">{formatBookingId(b.id)}</td>
                    <td className="px-6 py-3">
                      <div className="flex items-center gap-2">
                        <Avatar className="h-7 w-7">
                          <AvatarFallback className="bg-accent text-accent-foreground text-xs font-semibold">
                            {(b.customer_name ?? "U")
                              .split(" ")
                              .map((s) => s[0])
                              .join("")}
                          </AvatarFallback>
                        </Avatar>
                        <span className="font-medium">{b.customer_name ?? "—"}</span>
                      </div>
                    </td>
                    <td className="px-6 py-3 text-muted-foreground">
                      {b.service_name_snapshot ?? "—"}
                    </td>
                    <td className="px-6 py-3 text-muted-foreground">
                      {b.provider_name_snapshot ?? "—"}
                    </td>
                    <td className="px-6 py-3 text-muted-foreground">
                      {formatBookingDateTime(b.booking_date, b.booking_time)}
                    </td>
                    <td className="px-6 py-3 font-medium">{formatRwf(b.final_price)}</td>
                    <td className="px-6 py-3">
                      <StatusPill tone={statusBadgeTone(b.status)}>
                        {statusLabel(b.status)}
                      </StatusPill>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          ) : (
            <div className="px-6 py-8 text-center text-sm text-muted-foreground">
              No bookings yet
            </div>
          )}
        </div>
      </Card>

      {/* Activity feed */}
      <Card className="rounded-2xl border-border/60 shadow-[var(--shadow-soft)] overflow-hidden">
        <div className="p-6 border-b border-border flex items-center justify-between">
          <div>
            <h3 className="font-serif text-xl font-semibold">Recent activity</h3>
            <p className="text-sm text-muted-foreground">Live feed across the platform</p>
          </div>
          <Button variant="ghost" className="text-primary">
            View all
          </Button>
        </div>
        <div className="divide-y divide-border">
          {(recentActivity ?? []).map((a, i) => (
            <div
              key={a.id ?? i}
              className="flex items-center gap-4 px-6 py-4 hover:bg-muted/40 transition-colors"
            >
              <Avatar className="h-10 w-10">
                <AvatarFallback className="bg-accent text-accent-foreground text-sm font-semibold">
                  {a.title
                    .split(" ")
                    .map((s) => s[0])
                    .join("")}
                </AvatarFallback>
              </Avatar>
              <div className="flex-1 min-w-0">
                <div className="text-sm">
                  <span className="font-semibold">{a.title}</span>
                  {a.subtitle ? (
                    <>
                      {" "}
                      <span className="text-muted-foreground">{a.subtitle}</span>
                    </>
                  ) : null}
                </div>
                <div className="text-xs text-muted-foreground mt-0.5">
                  {formatRelativeTime(a.createdAt)}
                </div>
              </div>
              <StatusPill tone={formatTone(a.status)}>
                {a.status === "success"
                  ? "new"
                  : a.status === "warning"
                    ? "review"
                    : a.status === "danger"
                      ? "cancelled"
                      : "update"}
              </StatusPill>
            </div>
          ))}
          {(recentActivity ?? []).length === 0 && (
            <div className="px-6 py-8 text-center text-sm text-muted-foreground">
              No recent activity
            </div>
          )}
        </div>
      </Card>
    </div>
  );
}
