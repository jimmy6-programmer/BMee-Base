import { useState, useEffect } from "react";
import { PageHeader, StatusPill } from "@/components/admin/PageHeader";
import { TableShell } from "@/components/admin/DataTable";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { Eye, X, RefreshCw, Loader2 } from "lucide-react";
import { supabase } from "@project/supabase/client";
import { formatDeliveryAddress, formatDeliveryNotes } from "@/lib/deliveryAddress";
import { resolveContactPhone } from "@/lib/contactPhone";
import { toast } from "sonner";
import {
  Sheet,
  SheetContent,
  SheetHeader,
  SheetTitle,
  SheetDescription,
} from "@/components/ui/sheet";

const tone = {
  Pending: "warning",
  Confirmed: "info",
  Completed: "success",
  Cancelled: "danger",
} as const;

interface Booking {
  id: string; // display id like BK-XXXX
  databaseId: string; // actual database UUID
  customer: string;
  provider: string;
  service: string;
  when: string;
  price: number;
  status: string;
}

export function BookingsPage() {
  const [bookings, setBookings] = useState<Booking[] | null>(null);
  const [totalCount, setTotalCount] = useState(0);
  const [currentPage, setCurrentPage] = useState(1);
  const [dateRange, setDateRange] = useState("all");
  const [loading, setLoading] = useState(true);
  const [selectedBooking, setSelectedBooking] = useState<Booking | null>(null);
  const [drawerOpen, setDrawerOpen] = useState(false);
  const [detailLoading, setDetailLoading] = useState(false);
  const [detailError, setDetailError] = useState<string | null>(null);
  const [fullBooking, setFullBooking] = useState<any | null>(null);
  const [customerDetails, setCustomerDetails] = useState<any | null>(null);
  const [statusHistory, setStatusHistory] = useState<any[]>([]);
  const [transitioning, setTransitioning] = useState<string | null>(null);
  const [transitionError, setTransitionError] = useState<string | null>(null);
  const pageSize = 10;

  async function openBookingDetails(booking: any) {
    setSelectedBooking(booking);
    setDrawerOpen(true);
    setDetailLoading(true);
    setDetailError(null);
    setFullBooking(null);
    setCustomerDetails(null);
    try {
      const rawUuid = booking.databaseId || booking.rawId || booking.bookingId || booking.id;
      console.log("[Bookings] detail lookup", { rawUuid, bookingIdType: typeof rawUuid, booking });
      // Must be a proper UUID (contains dashes and is not a display id starting with BK-)
      if (!rawUuid || typeof rawUuid !== "string") {
        setDetailError("Invalid booking identifier");
        setDetailLoading(false);
        return;
      }
      if (rawUuid.startsWith("BK-")) {
        setDetailError("Invalid booking identifier");
        setDetailLoading(false);
        return;
      }
      if (rawUuid.includes("-") === false) {
        setDetailError("Invalid booking identifier");
        setDetailLoading(false);
        return;
      }
      let bookingRes: any = await (supabase as any)
        .from("bookings")
        .select("*")
        .eq("id", rawUuid)
        .maybeSingle();
      if (bookingRes.error || !bookingRes.data) {
        setDetailError((bookingRes.error && bookingRes.error.message) || "Booking not found");
        setDetailLoading(false);
        return;
      }
      const bookingData = bookingRes.data;
      setFullBooking(bookingData);
      let userData: any = null;
      const userId = bookingData.user_id;
      if (userId) {
        const userRes: any = await (supabase as any)
          .from("users")
          .select("id, full_name, email, phone, avatar_url, created_at")
          .eq("id", userId)
          .maybeSingle();
        if (!userRes.error && userRes.data) {
          userData = userRes.data;
        }
      }
      setCustomerDetails(userData);
      setDetailLoading(false);
      await fetchStatusHistory(bookingData.id);
    } catch (e: any) {
      setDetailError(e?.message || "Failed to load booking details");
      setDetailLoading(false);
    }
  }

  async function fetchStatusHistory(bookingId: string) {
    try {
      const { data, error } = await (supabase as any)
        .from("booking_status_history")
        .select("from_status, to_status, reason, changed_by, changed_at")
        .eq("booking_id", bookingId)
        .order("changed_at", { ascending: false });

      if (error) throw error;
      setStatusHistory(
        (data ?? []).map((row: any) => ({
          fromStatus: row.from_status,
          toStatus: row.to_status,
          reason: row.reason,
          changedAt: row.changed_at,
        })),
      );
    } catch (e: any) {
      console.error("Failed to load status history:", e);
      setStatusHistory([]);
    }
  }

  async function handleStatusTransition(newStatus: string, reason: string) {
    if (!fullBooking) return;
    const bookingId = fullBooking.id;
    setTransitioning(bookingId);
    setTransitionError(null);
    try {
      const { error } = await (supabase as any).rpc("update_booking_status", {
        p_booking_id: bookingId,
        p_new_status: newStatus,
        p_reason: reason,
      });
      if (error) throw error;
      toast.success(`Booking ${newStatus.charAt(0).toUpperCase() + newStatus.slice(1)}`);
      setTransitioning(null);
      await openBookingDetails(fullBooking);
      await fetchBookings(currentPage, dateRange);
    } catch (err: any) {
      setTransitionError(err?.message || "Failed to update booking status");
      setTransitioning(null);
      toast.error("Failed to update booking status");
    }
  }

  useEffect(() => {
    let cancelled = false;
    setLoading(true);
    fetchBookings(currentPage, dateRange)
      .then((result) => {
        if (!cancelled) {
          setBookings(result.bookings);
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

  async function fetchBookings(
    page: number,
    range: string,
  ): Promise<{ bookings: Booking[]; totalCount: number }> {
    let query = supabase
      .from("bookings")
      .select(
        `
        id,
        user_id,
        booking_date,
        booking_time,
        created_at,
        status,
        final_price,
        total_price,
        service_name_snapshot,
        provider_name_snapshot
      `,
        { count: "exact" },
      )
      .order("created_at", { ascending: false });

    // Date range filter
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
      console.error("Failed to fetch bookings:", error);
      return { bookings: [], totalCount: 0 };
    }

    const userIds = (data ?? []).map((row: any) => row.user_id).filter(Boolean);
    let userMap = new Map<string, string>();
    if (userIds.length > 0) {
      const { data: userData } = await supabase
        .from("users")
        .select("id, full_name")
        .in("id", userIds);
      userMap = new Map((userData ?? []).map((u: any) => [u.id, u.full_name]));
    }

    const mapped = (data ?? []).map((row: any) => {
      const date = row.booking_date ? new Date(row.booking_date) : null;
      const dateStr = date
        ? date.toLocaleDateString("en-US", { month: "short", day: "numeric" })
        : "—";
      const when = row.booking_time ? `${dateStr} · ${row.booking_time}` : dateStr;

      return {
        id: `BK-${row.id.slice(0, 4).toUpperCase()}`,
        databaseId: row.id,
        customer: row.users?.full_name ?? userMap.get(row.user_id) ?? "—",
        provider: row.provider_name_snapshot ?? "—",
        service: row.service_name_snapshot ?? "—",
        when,
        price: Number(row.final_price ?? 0),
        status: row.status ? row.status.charAt(0).toUpperCase() + row.status.slice(1) : "—",
      };
    });

    return { bookings: mapped, totalCount: count ?? 0 };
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
        title="Bookings"
        subtitle="All scheduled, completed and cancelled appointments."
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
        title="All bookings"
        subtitle={`${totalCount} total appointments`}
        headers={[
          "Booking",
          "Client",
          "Provider",
          "Service",
          "When",
          "Price (RWF)",
          "Status",
          "Actions",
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
                <Skeleton key={`s${i}-1`} className="h-4 w-20" />,
                <Skeleton key={`s${i}-2`} className="h-4 w-24" />,
                <Skeleton key={`s${i}-3`} className="h-4 w-28" />,
                <Skeleton key={`s${i}-4`} className="h-4 w-32" />,
                <Skeleton key={`s${i}-5`} className="h-4 w-28" />,
                <Skeleton key={`s${i}-6`} className="h-4 w-16" />,
                <Skeleton key={`s${i}-7`} className="h-5 w-20 rounded-full" />,
                <div key={`s${i}-8`} className="flex items-center gap-1">
                  <Skeleton className="h-8 w-8 rounded-lg" />
                  <Skeleton className="h-8 w-8 rounded-lg" />
                </div>,
              ])
            : (bookings?.length ?? 0) === 0
              ? [
                  [
                    <div
                      key="empty"
                      className="w-full py-8 text-center text-sm text-muted-foreground"
                    >
                      No bookings yet
                    </div>,
                  ],
                ]
              : (bookings ?? []).map((b) => [
                  <span key="id" className="font-mono text-xs font-semibold text-primary">
                    {b.id}
                  </span>,
                  <span key="customer" className="font-medium">
                    {b.customer}
                  </span>,
                  <span key="provider" className="text-muted-foreground">
                    {b.provider}
                  </span>,
                  <span key="service">{b.service}</span>,
                  <span key="when" className="text-muted-foreground">
                    {b.when}
                  </span>,
                  <span key="price" className="font-semibold">
                    {b.price.toLocaleString("en-US")}
                  </span>,
                  <StatusPill key="status" tone={tone[b.status as keyof typeof tone]}>
                    {b.status}
                  </StatusPill>,
                  <div key="actions" className="flex items-center gap-1">
                    <Button
                      size="icon"
                      variant="ghost"
                      className="h-8 w-8 rounded-lg"
                      title="View details"
                      onClick={(e) => {
                        e.preventDefault();
                        e.stopPropagation();
                        openBookingDetails(b);
                      }}
                    >
                      <Eye className="h-4 w-4" />
                    </Button>
                    <Button
                      size="icon"
                      variant="ghost"
                      className="h-8 w-8 rounded-lg text-destructive"
                    >
                      <X className="h-4 w-4" />
                    </Button>
                  </div>,
                ])
        }
      />
      <Sheet
        open={drawerOpen}
        onOpenChange={(open) => {
          setDrawerOpen(open);
          if (!open) {
            setSelectedBooking(null);
            setFullBooking(null);
            setCustomerDetails(null);
            setDetailError(null);
          }
        }}
      >
        <SheetContent className="overflow-y-auto">
          <SheetHeader>
            <SheetTitle>Booking Details</SheetTitle>
            <SheetDescription>Full booking information.</SheetDescription>
          </SheetHeader>
          <div className="mt-4 space-y-3 text-sm">
            {detailLoading && (
              <div className="space-y-2">
                <Skeleton className="h-4 w-32" />
                <Skeleton className="h-4 w-48" />
                <Skeleton className="h-4 w-40" />
              </div>
            )}
            {detailError && <div className="text-sm text-destructive">{detailError}</div>}
            {!detailLoading && !detailError && fullBooking && (
              <>
                <div>
                  <span className="text-muted-foreground">Booking ID:</span>{" "}
                  <span className="font-mono font-semibold">
                    {selectedBooking?.id || (fullBooking as any)?.id}
                  </span>
                </div>
                <div>
                  <span className="text-muted-foreground">Status:</span>{" "}
                  <StatusPill
                    tone={
                      tone[
                        ((fullBooking?.status || selectedBooking?.status || "")
                          .toString()
                          .charAt(0)
                          .toUpperCase() +
                          (fullBooking?.status || selectedBooking?.status || "")
                            .toString()
                            .slice(1)) as keyof typeof tone
                      ] || "info"
                    }
                  >
                    {(fullBooking?.status || selectedBooking?.status || "")
                      .toString()
                      .charAt(0)
                      .toUpperCase() +
                      (fullBooking?.status || selectedBooking?.status || "").toString().slice(1)}
                  </StatusPill>
                </div>
                <div>
                  <span className="text-muted-foreground">Customer:</span>{" "}
                  {customerDetails?.full_name || selectedBooking?.customer || "-"}
                </div>
                {customerDetails?.email && (
                  <div>
                    <span className="text-muted-foreground">Email:</span> {customerDetails.email}
                  </div>
                )}
                {(() => {
                  const displayPhone = (fullBooking?.contact_phone ?? "").trim();
                  return (
                    <div>
                      <span className="text-muted-foreground">Phone:</span>{" "}
                      {displayPhone || "Not provided"}
                    </div>
                  );
                })()}
                <div>
                  <span className="text-muted-foreground">Provider:</span>{" "}
                  {(fullBooking as any)?.provider_name_snapshot || selectedBooking?.provider || "-"}
                </div>
                <div>
                  <span className="text-muted-foreground">Service:</span>{" "}
                  {(fullBooking as any)?.service_name_snapshot || selectedBooking?.service || "-"}
                </div>
                <div>
                  <span className="text-muted-foreground">Delivery address:</span>{" "}
                  {(fullBooking as any)?.delivery_address?.trim?.() || "No location"}
                </div>
                <div>
                  <span className="text-muted-foreground">Delivery city:</span>{" "}
                  {(fullBooking as any)?.delivery_city?.trim?.() || "Not provided"}
                </div>
                <div>
                  <span className="text-muted-foreground">Delivery notes:</span>{" "}
                  {(fullBooking as any)?.delivery_notes?.trim?.() || "No delivery notes"}
                </div>
                <div>
                  <span className="text-muted-foreground">Date:</span>{" "}
                  {(fullBooking as any)?.booking_date || selectedBooking?.when || "-"}
                </div>
                {(fullBooking as any)?.booking_time && (
                  <div>
                    <span className="text-muted-foreground">Time:</span>{" "}
                    {(fullBooking as any).booking_time}
                  </div>
                )}
                <div>
                  <span className="text-muted-foreground">Price:</span>{" "}
                  {Number(
                    (fullBooking as any)?.final_price ??
                      (fullBooking as any)?.total_price ??
                      selectedBooking?.price ??
                      0,
                  ).toLocaleString("en-US")}{" "}
                  RWF
                </div>
                {(fullBooking as any)?.notes && (
                  <div>
                    <span className="text-muted-foreground">Notes:</span>
                    <div className="mt-1 whitespace-pre-wrap">{(fullBooking as any).notes}</div>
                  </div>
                )}
                <div>
                  <span className="text-muted-foreground">Status transitions:</span>
                </div>
                {transitionError && (
                  <div className="text-sm text-destructive">{transitionError}</div>
                )}
                <div className="flex flex-wrap gap-2">
                  {fullBooking && (
                    <>
                      {fullBooking.status === "pending" && (
                        <>
                          <Button
                            size="sm"
                            onClick={() =>
                              handleStatusTransition("confirmed", "Admin confirmed booking")
                            }
                            disabled={transitioning === fullBooking.id}
                          >
                            {transitioning === fullBooking.id ? (
                              <Loader2 className="h-4 w-4" />
                            ) : (
                              "Confirm"
                            )}
                          </Button>
                          <Button
                            size="sm"
                            variant="destructive"
                            onClick={() =>
                              handleStatusTransition("cancelled", "Admin cancelled booking")
                            }
                            disabled={transitioning === fullBooking.id}
                          >
                            Cancel
                          </Button>
                        </>
                      )}
                      {fullBooking.status === "paid" && (
                        <>
                          <Button
                            size="sm"
                            onClick={() =>
                              handleStatusTransition("confirmed", "Admin confirmed paid booking")
                            }
                            disabled={transitioning === fullBooking.id}
                          >
                            {transitioning === fullBooking.id ? (
                              <Loader2 className="h-4 w-4" />
                            ) : (
                              "Confirm"
                            )}
                          </Button>
                          <Button
                            size="sm"
                            variant="destructive"
                            onClick={() =>
                              handleStatusTransition("cancelled", "Admin cancelled paid booking")
                            }
                            disabled={transitioning === fullBooking.id}
                          >
                            Cancel
                          </Button>
                        </>
                      )}
                      {fullBooking.status === "confirmed" && (
                        <>
                          <Button
                            size="sm"
                            onClick={() =>
                              handleStatusTransition("in_progress", "Admin started service")
                            }
                            disabled={transitioning === fullBooking.id}
                          >
                            {transitioning === fullBooking.id ? (
                              <Loader2 className="h-4 w-4" />
                            ) : (
                              "Start Service"
                            )}
                          </Button>
                          <Button
                            size="sm"
                            variant="destructive"
                            onClick={() =>
                              handleStatusTransition(
                                "cancelled",
                                "Admin cancelled confirmed booking",
                              )
                            }
                            disabled={transitioning === fullBooking.id}
                          >
                            Cancel
                          </Button>
                        </>
                      )}
                      {fullBooking.status === "in_progress" && (
                        <Button
                          size="sm"
                          onClick={() =>
                            handleStatusTransition("completed", "Admin marked service completed")
                          }
                          disabled={transitioning === fullBooking.id}
                        >
                          {transitioning === fullBooking.id ? (
                            <Loader2 className="h-4 w-4" />
                          ) : (
                            "Mark Completed"
                          )}
                        </Button>
                      )}
                    </>
                  )}
                </div>
                {statusHistory.length > 0 && (
                  <div className="mt-4 border-t pt-3">
                    <span className="text-xs font-medium text-muted-foreground block mb-2">
                      Status history
                    </span>
                    <div className="space-y-2">
                      {statusHistory.map((h, i) => (
                        <div key={i} className="text-xs text-muted-foreground">
                          <span className="font-semibold">{h.toStatus}</span>{" "}
                          {h.fromStatus && <span>from {h.fromStatus}</span>}
                          {h.reason && <span>— {h.reason}</span>}
                          <br />
                          <span className="text-[10px] opacity-60">
                            {new Date(h.changedAt).toLocaleString()}
                          </span>
                        </div>
                      ))}
                    </div>
                  </div>
                )}
              </>
            )}
          </div>
        </SheetContent>
      </Sheet>
    </div>
  );
}
