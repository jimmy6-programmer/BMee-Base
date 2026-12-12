import { useState, useEffect } from "react";
import { PageHeader, StatusPill } from "@/components/admin/PageHeader";
import { TableShell } from "@/components/admin/DataTable";
import { Skeleton } from "@/components/ui/skeleton";
import { supabase } from "@project/supabase/client";
import { formatRwf } from "@/lib/metrics";

const tone = {
  Completed: "success",
  Pending: "warning",
  Failed: "danger",
  Cancelled: "danger",
  Expired: "danger",
} as const;

interface Payment {
  id: string;
  reference: string;
  customer: string;
  provider: string;
  amount: number;
  status: string;
  date: string;
  operation: string;
}

export function PaymentsPage() {
  const [payments, setPayments] = useState<Payment[] | null>(null);
  const [totalCount, setTotalCount] = useState(0);
  const [currentPage, setCurrentPage] = useState(1);
  const [dateRange, setDateRange] = useState("all");
  const [loading, setLoading] = useState(true);
  const pageSize = 10;

  useEffect(() => {
    let cancelled = false;
    setLoading(true);
    fetchPayments(currentPage, dateRange)
      .then((result) => {
        if (!cancelled) {
          setPayments(result.payments);
          setTotalCount(result.totalCount);
        }
      })
      .finally(() => {
        if (!cancelled) setLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, [currentPage, dateRange]);

  async function fetchPayments(
    page: number,
    range: string,
  ): Promise<{ payments: Payment[]; totalCount: number }> {
    let query = supabase
      .from("payments")
      .select(
        `
        id,
        provider,
        provider_reference,
        transaction_id,
        amount,
        currency,
        status,
        operation_type,
        created_at,
        booking_id,
        product_order_id,
        bookings ( user_id ),
        product_orders ( user_id )
      `,
        { count: "exact" },
      )
      .order("created_at", { ascending: false });

    if (range !== "all") {
      const { startDate, endDate } = getDateRange(range);
      if (startDate) query = query.gte("created_at", startDate.toISOString());
      if (endDate) query = query.lt("created_at", endDate.toISOString());
    }

    const from = (page - 1) * pageSize;
    const to = from + pageSize - 1;
    query = query.range(from, to);

    const { data, error, count } = await query;

    if (error) {
      console.error("Failed to fetch payments:", error);
      return { payments: [], totalCount: 0 };
    }

    const userIds = new Set<string>();
    for (const row of data ?? []) {
      const uid = (row as any).bookings?.user_id ?? (row as any).product_orders?.user_id;
      if (uid) userIds.add(uid);
    }
    const userIdArr = Array.from(userIds);
    const { data: userData } = await supabase
      .from("users")
      .select("id, full_name")
      .in("id", userIdArr.length > 0 ? userIdArr : ["00000000-0000-0000-0000-000000000000"]);
    const userMap = new Map((userData ?? []).map((u: any) => [u.id, u.full_name]));

    const mapped = (data ?? []).map((row: any) => {
      const userId = row.bookings?.user_id ?? row.product_orders?.user_id;
      return {
        id: `PAY-${row.id.slice(0, 8).toUpperCase()}`,
        reference: row.provider_reference ?? row.transaction_id ?? "—",
        customer: userMap.get(userId) ?? "—",
        provider: row.provider ?? "—",
        amount: Number(row.amount ?? 0),
        status: row.status ? row.status.charAt(0).toUpperCase() + row.status.slice(1) : "—",
        date: row.created_at
          ? new Date(row.created_at).toLocaleDateString("en-US", {
              month: "short",
              day: "numeric",
              year: "numeric",
            })
          : "—",
        operation: row.operation_type
          ? row.operation_type.charAt(0).toUpperCase() + row.operation_type.slice(1)
          : "—",
      };
    });

    return { payments: mapped, totalCount: count ?? 0 };
  }

  function getDateRange(range: string): { startDate: Date | null; endDate: Date | null } {
    const now = new Date();
    const startOfDay = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    const endOfDay = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    endOfDay.setHours(23, 59, 59, 999);

    switch (range) {
      case "today":
        return { startDate: startOfDay, endDate: endOfDay };
      case "last7": {
        const s = new Date(startOfDay);
        s.setDate(s.getDate() - 6);
        return { startDate: s, endDate: endOfDay };
      }
      case "last30": {
        const s = new Date(startOfDay);
        s.setDate(s.getDate() - 29);
        return { startDate: s, endDate: endOfDay };
      }
      case "thisMonth": {
        const s = new Date(now.getFullYear(), now.getMonth(), 1);
        const e = new Date(now.getFullYear(), now.getMonth() + 1, 0);
        e.setHours(23, 59, 59, 999);
        return { startDate: s, endDate: e };
      }
      default:
        return { startDate: null, endDate: null };
    }
  }

  const totalPages = Math.max(1, Math.ceil(totalCount / pageSize));

  return (
    <div>
      <PageHeader
        title="Payments"
        subtitle="All transactions processed through PawaPay."
        actions={
          <select
            className="rounded-xl border border-border bg-muted/60 px-3 py-2 text-sm"
            value={dateRange}
            onChange={(e) => {
              setDateRange(e.target.value);
              setCurrentPage(1);
            }}
          >
            <option value="all">All Time</option>
            <option value="today">Today</option>
            <option value="last7">Last 7 Days</option>
            <option value="last30">Last 30 Days</option>
            <option value="thisMonth">This Month</option>
          </select>
        }
      />
      <TableShell
        title="All payments"
        subtitle={`${totalCount} total transactions`}
        headers={[
          "Payment",
          "Reference",
          "Customer",
          "Provider",
          "Amount",
          "Status",
          "Operation",
          "Date",
        ]}
        pagination={{
          from: (currentPage - 1) * pageSize + 1,
          to: Math.min(currentPage * pageSize, totalCount),
          totalCount,
          currentPage,
          totalPages,
          onPrevious: () => setCurrentPage((p) => Math.max(1, p - 1)),
          onNext: () => setCurrentPage((p) => Math.min(totalPages, p + 1)),
          onGoToPage: (p) => setCurrentPage(p),
        }}
        rows={
          loading
            ? Array.from({ length: 5 }).map((_, i) => [
                <Skeleton key={`s${i}-1`} className="h-4 w-24" />,
                <Skeleton key={`s${i}-2`} className="h-4 w-32" />,
                <Skeleton key={`s${i}-3`} className="h-4 w-28" />,
                <Skeleton key={`s${i}-4`} className="h-4 w-24" />,
                <Skeleton key={`s${i}-5`} className="h-4 w-20" />,
                <Skeleton key={`s${i}-6`} className="h-5 w-20 rounded-full" />,
                <Skeleton key={`s${i}-7`} className="h-4 w-20" />,
                <Skeleton key={`s${i}-8`} className="h-4 w-24" />,
              ])
            : payments && payments.length === 0
              ? [
                  [
                    <div
                      key="empty"
                      className="w-full py-8 text-center text-sm text-muted-foreground"
                    >
                      No payments yet
                    </div>,
                  ],
                ]
              : payments.map((p) => [
                  <span key="id" className="font-mono text-xs font-semibold text-primary">
                    {p.id}
                  </span>,
                  <span key="reference" className="text-muted-foreground">
                    {p.reference}
                  </span>,
                  <span key="customer" className="font-medium">
                    {p.customer}
                  </span>,
                  <span key="provider" className="text-muted-foreground">
                    {p.provider}
                  </span>,
                  <span key="amount" className="font-semibold">
                    {formatRwf(p.amount)}
                  </span>,
                  <StatusPill key="status" tone={tone[p.status as keyof typeof tone]}>
                    {p.status}
                  </StatusPill>,
                  <span key="operation" className="text-muted-foreground">
                    {p.operation}
                  </span>,
                  <span key="date" className="text-muted-foreground">
                    {p.date}
                  </span>,
                ])
        }
      />
    </div>
  );
}
