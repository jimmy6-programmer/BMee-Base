import { useCallback, useEffect, useMemo, useState } from "react";
import { useAuth } from "@/providers/auth";
import { supabase } from "@project/supabase/client";
import { PageHeader } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import {
  ResponsiveContainer,
  AreaChart,
  Area,
  BarChart,
  Bar,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
} from "recharts";
import { Sparkles, Clock, CalendarCheck, DollarSign, Star, TrendingUp } from "lucide-react";
import {
  buildBookingTrend,
  buildEarningsTrend,
  countBookingsByStatus,
  formatMoneyAmount,
  reviewStats,
  sumEligibleEarnings,
  type BookingLike,
  type PaymentLike,
  type ReviewLike,
} from "@/lib/providerAnalytics";

type Range = "7d" | "30d" | "12m";

export function ProviderDashboardPage() {
  const { user } = useAuth();
  const [range, setRange] = useState<Range>("30d");
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [providerId, setProviderId] = useState<string | null>(null);
  const [services, setServices] = useState<{ approval_status: string | null }[]>([]);
  const [bookings, setBookings] = useState<BookingLike[]>([]);
  const [payments, setPayments] = useState<PaymentLike[]>([]);
  const [reviews, setReviews] = useState<ReviewLike[]>([]);

  const fetchDashboardData = useCallback(async () => {
    if (!user) {
      setLoading(false);
      return;
    }
    setLoading(true);
    setError(null);
    try {
      // Authoritative provider identity: service_providers.provider_user_id is the
      // provider-portal auth linkage used by existing provider auth/claim flows and RLS.
      const { data: profile, error: profileError } = await supabase
        .from("service_providers")
        .select("id")
        .eq("provider_user_id", user.id)
        .maybeSingle();

      if (profileError) throw profileError;
      if (!profile?.id) {
        setProviderId(null);
        setServices([]);
        setBookings([]);
        setPayments([]);
        setReviews([]);
        setError("No provider profile is linked to this account.");
        return;
      }

      const pid = profile.id as string;
      setProviderId(pid);

      const [servicesRes, bookingsRes, paymentsRes, reviewsRes] = await Promise.all([
        supabase
          .from("services")
          .select("approval_status")
          .eq("created_by_provider_id", pid),
        supabase
          .from("bookings")
          .select("id,status,created_at,booking_date")
          .eq("provider_id", pid),
        supabase
          .from("payments")
          .select("amount,status,operation_type,currency,created_at,completed_at")
          .eq("provider_id", pid),
        supabase.from("reviews").select("rating").eq("provider_id", pid),
      ]);

      const errors = [servicesRes.error, bookingsRes.error, paymentsRes.error, reviewsRes.error].filter(
        Boolean,
      );
      if (errors.length > 0) throw errors[0];

      setServices((servicesRes.data ?? []) as { approval_status: string | null }[]);
      setBookings((bookingsRes.data ?? []) as BookingLike[]);
      setPayments((paymentsRes.data ?? []) as PaymentLike[]);
      setReviews((reviewsRes.data ?? []) as ReviewLike[]);
    } catch (err) {
      console.error("Error fetching provider dashboard data:", err);
      setError("Failed to load provider analytics. Please try again.");
      setServices([]);
      setBookings([]);
      setPayments([]);
      setReviews([]);
    } finally {
      setLoading(false);
    }
  }, [user]);

  useEffect(() => {
    void fetchDashboardData();
  }, [fetchDashboardData]);

  const serviceStats = useMemo(() => {
    const total = services.length;
    const approved = services.filter((s) => (s.approval_status ?? "").toLowerCase() === "approved").length;
    const pending = services.filter((s) => (s.approval_status ?? "").toLowerCase() === "pending").length;
    return { total, approved, pending };
  }, [services]);

  const bookingStats = useMemo(() => countBookingsByStatus(bookings), [bookings]);
  const earningsTotal = useMemo(() => sumEligibleEarnings(payments), [payments]);
  const rating = useMemo(() => reviewStats(reviews), [reviews]);
  const earningsTrend = useMemo(() => buildEarningsTrend(payments, range), [payments, range]);
  const bookingTrend = useMemo(() => buildBookingTrend(bookings, range), [bookings, range]);

  const earningsCurrencies = useMemo(() => {
    const set = new Set<string>();
    for (const p of payments) {
      if ((p.status ?? "").toLowerCase() === "completed" && (p.operation_type ?? "deposit") === "deposit") {
        const c = (p.currency ?? "").trim().toUpperCase();
        if (c) set.add(c);
      }
    }
    return Array.from(set);
  }, [payments]);

  const earningsCurrency = earningsCurrencies.length === 1 ? earningsCurrencies[0] : null;

  const formatEarnings = (amount: number) => {
    if (earningsCurrency) return formatMoneyAmount(amount, earningsCurrency);
    // Mixed/unknown currencies across eligible payments: show numeric amount without assuming currency.
    return amount.toLocaleString("en-US", { maximumFractionDigits: 2 });
  };

  const kpiCards = [
    {
      label: "Total Services",
      value: serviceStats.total,
      delta: `${serviceStats.approved} approved`,
      icon: Sparkles,
    },
    {
      label: "Pending Services",
      value: serviceStats.pending,
      delta: "Awaiting review",
      icon: Clock,
    },
    {
      label: "Pending Bookings",
      value: bookingStats.pending,
      delta: `${bookingStats.total} total`,
      icon: CalendarCheck,
    },
    {
      label: "Total Earnings",
      value: formatEarnings(earningsTotal),
      delta:
        earningsCurrency
          ? "Completed deposit payments"
          : earningsCurrencies.length > 1
            ? "Multiple currencies (see records)"
            : "Completed deposit payments",
      icon: DollarSign,
    },
    {
      label: "Reviews",
      value: rating.count,
      delta: rating.average != null ? `${rating.average.toFixed(1)} avg rating` : "No ratings yet",
      icon: Star,
    },
  ];

  if (loading) {
    return (
      <div className="flex items-center justify-center h-96">
        <div className="text-center">
          <div className="inline-block w-8 h-8 border-4 border-primary/30 border-t-primary rounded-full animate-spin mb-4" />
          <p className="text-sm text-muted-foreground">Loading provider analytics...</p>
        </div>
      </div>
    );
  }

  if (error) {
    return (
      <div className="space-y-6">
        <PageHeader title="Provider Dashboard" subtitle="Overview of your services, bookings, and earnings." />
        <Card className="p-6 rounded-2xl border-border/60">
          <p className="text-sm text-destructive mb-4">{error}</p>
          <Button variant="outline" className="rounded-xl" onClick={() => void fetchDashboardData()}>
            Retry
          </Button>
        </Card>
      </div>
    );
  }

  const noData = !providerId || (services.length === 0 && bookings.length === 0 && payments.length === 0 && reviews.length === 0);

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between gap-4 flex-wrap">
        <PageHeader title="Provider Dashboard" subtitle="Overview of your services, bookings, and earnings." />
        <div className="flex items-center gap-2">
          <span className="text-sm text-muted-foreground">Range</span>
          <Select value={range} onValueChange={(v) => setRange(v as Range)}>
            <SelectTrigger className="w-40 rounded-xl">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="7d">Last 7 days</SelectItem>
              <SelectItem value="30d">Last 30 days</SelectItem>
              <SelectItem value="12m">Last 12 months</SelectItem>
            </SelectContent>
          </Select>
        </div>
      </div>

      <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-5 gap-4">
        {kpiCards.map((k) => {
          const Icon = k.icon;
          return (
            <Card key={k.label} className="p-5 rounded-2xl border-border/60 shadow-[var(--shadow-soft)]">
              <div className="flex items-start justify-between mb-3">
                <div className="h-10 w-10 rounded-xl flex items-center justify-center bg-primary/10 text-primary">
                  <Icon className="h-5 w-5" />
                </div>
              </div>
              <div className="text-2xl font-serif font-semibold">{k.value}</div>
              <div className="text-sm text-muted-foreground mt-1">{k.label}</div>
              <div className="text-xs text-muted-foreground mt-1">{k.delta}</div>
            </Card>
          );
        })}
      </div>

      {noData && (
        <Card className="p-6 rounded-2xl border-border/60">
          <p className="text-sm text-muted-foreground">
            No activity yet. Services, bookings, earnings, and reviews for this provider will appear here once available.
          </p>
        </Card>
      )}

      <div className="grid grid-cols-1 xl:grid-cols-2 gap-4">
        <Card className="p-6 rounded-2xl border-border/60 shadow-[var(--shadow-soft)]">
          <div className="flex items-center justify-between mb-4">
            <div>
              <h3 className="font-serif text-lg font-semibold">Bookings Trend</h3>
              <p className="text-sm text-muted-foreground">
                {range === "12m" ? "Monthly bookings (last 12 months)" : `Daily bookings (last ${range === "30d" ? "30" : "7"} days)`}
              </p>
            </div>
            <Badge variant="outline" className="text-xs">
              <TrendingUp className="h-3 w-3 mr-1" />
              Live
            </Badge>
          </div>
          {bookingTrend.every((p) => p.value === 0) ? (
            <div className="h-[260px] flex items-center justify-center text-sm text-muted-foreground">
              No bookings in this period.
            </div>
          ) : (
            <div className="h-[260px]">
              <ResponsiveContainer width="100%" height="100%">
                <BarChart data={bookingTrend}>
                  <CartesianGrid strokeDasharray="3 3" stroke="oklch(0.92 0.015 240)" vertical={false} />
                  <XAxis dataKey="label" stroke="oklch(0.5 0.03 250)" fontSize={11} tickLine={false} axisLine={false} interval={range === "30d" ? 4 : "preserveStartEnd"} />
                  <YAxis stroke="oklch(0.5 0.03 250)" fontSize={11} tickLine={false} axisLine={false} allowDecimals={false} />
                  <Tooltip contentStyle={{ borderRadius: 12, border: "1px solid oklch(0.92 0.015 240)" }} />
                  <Bar dataKey="value" name="Bookings" fill="oklch(0.58 0.19 255)" radius={[8, 8, 0, 0]} />
                </BarChart>
              </ResponsiveContainer>
            </div>
          )}
        </Card>

        <Card className="p-6 rounded-2xl border-border/60 shadow-[var(--shadow-soft)]">
          <div className="mb-4">
            <h3 className="font-serif text-lg font-semibold">Earnings Trend</h3>
            <p className="text-sm text-muted-foreground">
              Completed deposit payments only{earningsCurrency ? ` (${earningsCurrency})` : ""}
              {earningsCurrencies.length > 1 ? " — multiple currencies present" : ""}.{" "}
              {range === "12m" ? "Last 12 months" : `Last ${range === "30d" ? "30" : "7"} days`}
            </p>
          </div>
          {earningsTrend.every((p) => p.value === 0) ? (
            <div className="h-[260px] flex items-center justify-center text-sm text-muted-foreground">
              No eligible earnings in this period.
            </div>
          ) : (
            <div className="h-[260px]">
              <ResponsiveContainer width="100%" height="100%">
                <AreaChart data={earningsTrend}>
                  <defs>
                    <linearGradient id="provEarnGrad" x1="0" y1="0" x2="0" y2="1">
                      <stop offset="0%" stopColor="oklch(0.58 0.19 255)" stopOpacity={0.4} />
                      <stop offset="100%" stopColor="oklch(0.58 0.19 255)" stopOpacity={0} />
                    </linearGradient>
                  </defs>
                  <CartesianGrid strokeDasharray="3 3" stroke="oklch(0.92 0.015 240)" vertical={false} />
                  <XAxis dataKey="label" stroke="oklch(0.5 0.03 250)" fontSize={11} tickLine={false} axisLine={false} interval={range === "30d" ? 4 : "preserveStartEnd"} />
                  <YAxis stroke="oklch(0.5 0.03 250)" fontSize={11} tickLine={false} axisLine={false} />
                  <Tooltip
                    formatter={(value) => [formatEarnings(Number(value)), "Earnings"]}
                    contentStyle={{ borderRadius: 12, border: "1px solid oklch(0.92 0.015 240)" }}
                  />
                  <Area type="monotone" dataKey="value" name="Earnings" stroke="oklch(0.58 0.19 255)" strokeWidth={2.5} fill="url(#provEarnGrad)" />
                </AreaChart>
              </ResponsiveContainer>
            </div>
          )}
        </Card>
      </div>

      <Card className="p-5 rounded-2xl border-border/60">
        <p className="text-xs text-muted-foreground">
          Earnings shown are gross completed deposit payments for this provider (status: completed, operation: deposit). Pending, failed, cancelled, expired, and refund records are excluded. Net earnings/payouts and platform commissions are not shown because no reliable provider-level commission or payout fields were identified in the current schema.
        </p>
      </Card>
    </div>
  );
}
