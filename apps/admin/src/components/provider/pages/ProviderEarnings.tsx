import { useCallback, useEffect, useMemo, useState } from "react";
import { useAuth } from "@/providers/auth";
import { supabase } from "@project/supabase/client";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { DollarSign, Download, Clock, CheckCircle2, XCircle, AlertCircle } from "lucide-react";
import {
  ResponsiveContainer,
  AreaChart,
  Area,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
} from "recharts";
import { toast } from "sonner";
import {
  buildEarningsTrend,
  countBookingsByStatus,
  formatMoneyAmount,
  sumEligibleEarnings,
  type BookingLike,
  type PaymentLike,
} from "@/lib/providerAnalytics";

type Range = "7d" | "30d" | "12m";

export function ProviderEarningsPage() {
  const { user } = useAuth();
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [timeRange, setTimeRange] = useState<Range>("12m");
  const [payments, setPayments] = useState<PaymentLike[]>([]);
  const [bookings, setBookings] = useState<BookingLike[]>([]);

  const fetchEarnings = useCallback(async () => {
    if (!user) {
      setLoading(false);
      return;
    }
    try {
      setLoading(true);
      setError(null);

      // Authoritative provider identity: portal auth/claim flows use provider_user_id.
      const { data: profile, error: profileError } = await supabase
        .from("service_providers")
        .select("id")
        .eq("provider_user_id", user.id)
        .maybeSingle();

      if (profileError) throw profileError;
      if (!profile?.id) {
        setPayments([]);
        setBookings([]);
        setError("No provider profile is linked to this account.");
        return;
      }

      const pid = profile.id as string;
      const [paymentsRes, bookingsRes] = await Promise.all([
        supabase
          .from("payments")
          .select("amount,status,operation_type,currency,created_at,completed_at")
          .eq("provider_id", pid),
        supabase.from("bookings").select("id,status,created_at,booking_date").eq("provider_id", pid),
      ]);

      if (paymentsRes.error) throw paymentsRes.error;
      if (bookingsRes.error) throw bookingsRes.error;

      setPayments((paymentsRes.data ?? []) as PaymentLike[]);
      setBookings((bookingsRes.data ?? []) as BookingLike[]);
    } catch (err) {
      console.error("Error fetching earnings:", err);
      setError("Failed to load earnings. Please try again.");
      setPayments([]);
      setBookings([]);
    } finally {
      setLoading(false);
    }
  }, [user]);

  useEffect(() => {
    void fetchEarnings();
  }, [fetchEarnings]);

  const bookingStats = useMemo(() => countBookingsByStatus(bookings), [bookings]);
  const totalRevenue = useMemo(() => sumEligibleEarnings(payments), [payments]);
  const pendingPayouts = useMemo(
    () =>
      payments.reduce((sum, p) => {
        const status = (p.status ?? "").toLowerCase();
        const op = (p.operation_type ?? "deposit").toLowerCase();
        if (status !== "pending" || op !== "deposit") return sum;
        const amount = Number(p.amount ?? 0);
        return sum + (Number.isFinite(amount) ? amount : 0);
      }, 0),
    [payments],
  );
  const refundsCount = useMemo(
    () => payments.filter((p) => (p.operation_type ?? "").toLowerCase() === "refund").length,
    [payments],
  );
  const cancelledBookings = useMemo(
    () => bookings.filter((b) => (b.status ?? "").toLowerCase() === "cancelled").length,
    [bookings],
  );
  const chartData = useMemo(() => buildEarningsTrend(payments, timeRange), [payments, timeRange]);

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
    return amount.toLocaleString("en-US", { maximumFractionDigits: 2 });
  };

  const handleExportCSV = () => {
    if (chartData.length === 0) {
      toast.info("No earnings data to export for the selected period.");
      return;
    }
    const csvRows = [["Period", `Revenue${earningsCurrency ? ` (${earningsCurrency})` : ""}`], ...chartData.map((r) => [r.label, String(r.value)])];
    const csvContent = csvRows.map((row) => row.join(",")).join("\n");
    const blob = new Blob([csvContent], { type: "text/csv" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `earnings-${timeRange}.csv`;
    a.click();
    URL.revokeObjectURL(url);
    toast.success("CSV exported");
  };

  if (loading) {
    return (
      <div className="flex items-center justify-center h-96">
        <div className="text-center">
          <div className="inline-block w-8 h-8 border-4 border-primary/30 border-t-primary rounded-full animate-spin mb-4" />
          <p className="text-sm text-muted-foreground">Loading earnings...</p>
        </div>
      </div>
    );
  }

  if (error) {
    return (
      <div className="space-y-6">
        <div>
          <h1 className="text-3xl font-serif font-semibold text-foreground">Earnings</h1>
          <p className="text-sm text-muted-foreground">Track your revenue and payouts.</p>
        </div>
        <Card className="p-6 rounded-2xl border-border/60">
          <p className="text-sm text-destructive mb-4">{error}</p>
          <Button variant="outline" className="rounded-xl" onClick={() => void fetchEarnings()}>
            Retry
          </Button>
        </Card>
      </div>
    );
  }

  const kpiCards = [
    { label: "Total Earnings (Gross)", value: formatEarnings(totalRevenue), icon: DollarSign, tone: "success" as const },
    { label: "Pending Deposits", value: formatEarnings(pendingPayouts), icon: Clock, tone: "warning" as const },
    { label: "Completed Bookings", value: String(bookingStats.completed), icon: CheckCircle2, tone: "primary" as const },
    { label: "Cancelled Bookings", value: String(cancelledBookings), icon: XCircle, tone: "danger" as const },
    { label: "Refund Records", value: String(refundsCount), icon: AlertCircle, tone: "neutral" as const },
  ];

  const noData = payments.length === 0 && bookings.length === 0;

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between flex-wrap gap-3">
        <div>
          <h1 className="text-3xl font-serif font-semibold text-foreground">Earnings</h1>
          <p className="text-sm text-muted-foreground">Track your revenue and payouts.</p>
        </div>
        <div className="flex items-center gap-2">
          <Select value={timeRange} onValueChange={(v) => setTimeRange(v as Range)}>
            <SelectTrigger className="w-40 rounded-xl">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="7d">Last 7 days</SelectItem>
              <SelectItem value="30d">Last 30 days</SelectItem>
              <SelectItem value="12m">Last 12 months</SelectItem>
            </SelectContent>
          </Select>
          <Button variant="outline" className="rounded-xl" onClick={handleExportCSV}>
            <Download className="h-4 w-4 mr-1.5" />
            Export CSV
          </Button>
        </div>
      </div>

      <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-5 gap-4">
        {kpiCards.map((k) => {
          const Icon = k.icon;
          return (
            <Card key={k.label} className="p-5 rounded-2xl border-border/60 shadow-[var(--shadow-soft)]">
              <div className="flex items-center gap-3">
                <div
                  className={`h-10 w-10 rounded-xl flex items-center justify-center ${k.tone === "success" ? "bg-success/15 text-success" : k.tone === "warning" ? "bg-warning/20 text-foreground" : k.tone === "primary" ? "bg-primary/10 text-primary" : k.tone === "danger" ? "bg-destructive/10 text-destructive" : "bg-muted text-muted-foreground"}`}
                >
                  <Icon className="h-5 w-5" />
                </div>
                <div>
                  <div className="text-2xl font-serif font-semibold">{k.value}</div>
                  <div className="text-xs text-muted-foreground">{k.label}</div>
                </div>
              </div>
            </Card>
          );
        })}
      </div>

      {noData && (
        <Card className="p-6 rounded-2xl border-border/60">
          <p className="text-sm text-muted-foreground">No earnings or bookings recorded for this provider yet.</p>
        </Card>
      )}

      <Card className="p-6 rounded-2xl border-border/60 shadow-[var(--shadow-soft)]">
        <div className="mb-4">
          <h3 className="font-serif text-xl font-semibold">Earnings Trend</h3>
          <p className="text-sm text-muted-foreground">
            Completed deposit payments only{earningsCurrency ? ` (${earningsCurrency})` : ""}
            {earningsCurrencies.length > 1 ? " — multiple currencies present" : ""}. Pending, failed, cancelled, expired, and refund records excluded.
          </p>
        </div>
        {chartData.every((p) => p.value === 0) ? (
          <div className="h-[300px] flex items-center justify-center text-sm text-muted-foreground">
            No eligible earnings in this period.
          </div>
        ) : (
          <div className="h-[300px]">
            <ResponsiveContainer width="100%" height="100%">
              <AreaChart data={chartData}>
                <defs>
                  <linearGradient id="earningsGrad" x1="0" y1="0" x2="0" y2="1">
                    <stop offset="0%" stopColor="oklch(0.58 0.19 255)" stopOpacity={0.4} />
                    <stop offset="100%" stopColor="oklch(0.58 0.19 255)" stopOpacity={0} />
                  </linearGradient>
                </defs>
                <CartesianGrid strokeDasharray="3 3" stroke="oklch(0.92 0.015 240)" vertical={false} />
                <XAxis dataKey="label" stroke="oklch(0.5 0.03 250)" fontSize={12} tickLine={false} axisLine={false} interval={timeRange === "30d" ? 4 : "preserveStartEnd"} />
                <YAxis stroke="oklch(0.5 0.03 250)" fontSize={12} tickLine={false} axisLine={false} />
                <Tooltip
                  formatter={(value) => [formatEarnings(Number(value)), "Earnings"]}
                  contentStyle={{ borderRadius: 12, border: "1px solid oklch(0.92 0.015 240)" }}
                />
                <Area type="monotone" dataKey="value" name="Earnings" stroke="oklch(0.58 0.19 255)" strokeWidth={2.5} fill="url(#earningsGrad)" />
              </AreaChart>
            </ResponsiveContainer>
          </div>
        )}
      </Card>

      <Card className="p-5 rounded-2xl border-border/60">
        <p className="text-xs text-muted-foreground">
          Gross earnings are calculated as the sum of completed deposit payments for this provider. Net earnings, payouts, and platform commissions are not shown because no reliable provider-level commission or payout fields were identified in the current schema. Refund records are counted separately and are not treated as earnings.
        </p>
      </Card>
    </div>
  );
}
