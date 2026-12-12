import { useState, useEffect } from "react";
import { PageHeader, StatusPill } from "@/components/admin/PageHeader";
import { TableShell } from "@/components/admin/DataTable";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import {
  Sheet,
  SheetTrigger,
  SheetContent,
  SheetHeader,
  SheetTitle,
  SheetDescription,
} from "@/components/ui/sheet";
import { supabase } from "@project/supabase/client";
import { formatDeliveryAddress, formatDeliveryNotes } from "@/lib/deliveryAddress";
import { resolveContactPhone } from "@/lib/contactPhone";
import { formatRwf } from "@/lib/metrics";
import { Loader2 } from "lucide-react";
import { toast } from "sonner";

const fulfillmentTone = {
  Pending: "warning",
  Processing: "info",
  Shipped: "info",
  Delivered: "success",
  Cancelled: "danger",
  Paid: "success",
  Refunded: "warning",
} as const;

const paymentTone = {
  Pending: "warning",
  Paid: "success",
  Failed: "danger",
  Refunded: "warning",
} as const;

interface ProductOrder {
  id: string;
  databaseId: string;
  customer: string;
  customerPhone: string | null;
  product: string;
  qty: number;
  total: number;
  payment: string;
  paymentMethod: string;
  paymentStatus: string;
  status: string;
  date: string;
  deliveryAddress: string | null;
  deliveryCity: string | null;
  deliveryNotes: string | null;
  fullOrder: any | null;
}

export function ProductOrdersPage() {
  const [orders, setOrders] = useState<ProductOrder[] | null>(null);
  const [totalCount, setTotalCount] = useState(0);
  const [currentPage, setCurrentPage] = useState(1);
  const [dateRange, setDateRange] = useState("all");
  const [loading, setLoading] = useState(true);
  const [selectedOrder, setSelectedOrder] = useState<ProductOrder | null>(null);
  const [fullOrder, setFullOrder] = useState<any | null>(null);
  const [drawerOpen, setDrawerOpen] = useState(false);
  const [detailLoading, setDetailLoading] = useState(false);
  const [detailError, setDetailError] = useState<string | null>(null);
  const pageSize = 10;
  const [transitioning, setTransitioning] = useState<string | null>(null);
  const [transitionError, setTransitionError] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    setLoading(true);
    fetchOrders(currentPage, dateRange)
      .then((result) => {
        if (!cancelled) {
          setOrders(result.orders);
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

  async function fetchOrders(
    page: number,
    range: string,
  ): Promise<{ orders: ProductOrder[]; totalCount: number }> {
    let query = supabase
      .from("product_orders")
      .select(
        `
        id,
        total_amount,
        payment_method,
        payment_status,
        status,
        created_at,
        applied_promo_code,
        discount_amount,
        user_id,
        delivery_address,
        delivery_city,
        delivery_notes,
        product_order_items (
          quantity,
          unit_price,
          products!product_order_items_product_id_fkey (
            name
          )
        )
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
      console.error("Failed to fetch product orders:", error);
      return { orders: [], totalCount: 0 };
    }

    const userIds = (data ?? []).map((row: any) => row.user_id).filter(Boolean);
    const { data: userData } = await supabase
      .from("users")
      .select("id, full_name, phone")
      .in("id", userIds.length > 0 ? userIds : ["00000000-0000-0000-0000-000000000000"]);
    const userMap = new Map((userData ?? []).map((u: any) => [u.id, u.full_name]));
    const phoneMap = new Map((userData ?? []).map((u: any) => [u.id, u.phone]));

    const mapped = (data ?? []).map((row: any) => {
      const items = row.product_order_items ?? [];
      const firstProduct = items[0]?.products?.name ?? "—";
      const extraCount = Math.max(0, items.length - 1);
      const productLabel = extraCount > 0 ? `${firstProduct} +${extraCount} more` : firstProduct;
      const qty = items.reduce((s: number, it: any) => s + Number(it.quantity ?? 0), 0);

      return {
        id: `PO-${row.id.slice(0, 8).toUpperCase()}`,
        databaseId: row.id,
        customer: userMap.get(row.user_id) ?? "—",
        customerPhone: phoneMap.get(row.user_id) ?? null,
        product: productLabel,
        qty,
        total: Number(row.total_amount ?? 0),
        payment:
          row.payment_method === "mobile_money"
            ? "Mobile Money"
            : row.payment_method === "cash"
              ? "Cash"
              : (row.payment_method ?? "—"),
        paymentMethod: row.payment_method ?? "mobile_money",
        paymentStatus: row.payment_status ?? "pending",
        status: row.status ? row.status.charAt(0).toUpperCase() + row.status.slice(1) : "—",
        date: row.created_at
          ? new Date(row.created_at).toLocaleDateString("en-US", {
              month: "short",
              day: "numeric",
              year: "numeric",
            })
          : "—",
        deliveryAddress:
          row.delivery_address && String(row.delivery_address).trim()
            ? String(row.delivery_address).trim()
            : "No location",
        deliveryCity: row.delivery_city ?? null,
        deliveryNotes: row.delivery_notes ?? null,
        fullOrder: row,
      };
    });

    return { orders: mapped, totalCount: count ?? 0 };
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
        return { startDate: null, endDate: null };
      }
      default:
        return { startDate: null, endDate: null };
    }
  }

  const totalPages = Math.max(1, Math.ceil(totalCount / pageSize));

  async function openOrderDetails(order: ProductOrder) {
    setSelectedOrder(order);
    setDrawerOpen(true);
    setDetailLoading(true);
    setDetailError(null);
    setFullOrder(null);
    try {
      const { data, error } = await (supabase as any)
        .from("product_orders")
        .select("*")
        .eq("id", order.databaseId)
        .maybeSingle();
      if (error || !data) {
        setDetailError((error && error.message) || "Order not found");
        setDetailLoading(false);
        return;
      }
      setFullOrder(data);
      setDetailLoading(false);
    } catch (e: any) {
      setDetailError(e?.message || "Failed to load order details");
      setDetailLoading(false);
    }
  }

  async function handleStatusTransition(newStatus: string, reason: string) {
    if (!selectedOrder) return;
    const orderId = selectedOrder.databaseId;
    setTransitioning(orderId);
    setTransitionError(null);
    try {
      const { error } = await (supabase as any).rpc("update_product_order_status", {
        p_order_id: orderId,
        p_new_status: newStatus,
        p_reason: reason,
      });
      if (error) throw error;
      toast.success(`Order ${newStatus.charAt(0).toUpperCase() + newStatus.slice(1)}`);
      setTransitioning(null);
      await fetchOrders(currentPage, dateRange);
      // Refresh selected order
      const updated = orders?.find((o) => o.databaseId === orderId);
      if (updated) setSelectedOrder(updated);
    } catch (err: any) {
      setTransitionError(err?.message || "Failed to update order status");
      setTransitioning(null);
      toast.error(err?.message || "Failed to update order status");
    }
  }

  async function handleRecordCashPayment() {
    if (!selectedOrder) return;
    const orderId = selectedOrder.databaseId;
    setTransitioning(orderId);
    setTransitionError(null);
    try {
      const { error } = await (supabase as any).rpc("record_cash_product_order_payment", {
        p_order_id: orderId,
        p_reason: "Admin recorded cash payment received",
      });
      if (error) throw error;
      toast.success("Cash payment recorded");
      setTransitioning(null);
      await fetchOrders(currentPage, dateRange);
    } catch (err: any) {
      setTransitionError(err?.message || "Failed to record cash payment");
      setTransitioning(null);
      toast.error(err?.message || "Failed to record cash payment");
    }
  }

  const isMobileMoney = (order: ProductOrder) => order.paymentMethod === "mobile_money";
  const isCash = (order: ProductOrder) => order.paymentMethod === "cash";

  return (
    <div>
      <PageHeader
        title="Product Orders"
        subtitle="Manage customer product purchases"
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
        title="Product orders"
        subtitle={`${totalCount} total orders`}
        headers={[
          "Order ID",
          "Customer",
          "Product",
          "Qty",
          "Total",
          "Payment",
          "Pay Status",
          "Status",
          "Date",
          "Actions",
        ]}
        pagination={{
          from: (currentPage - 1) * pageSize + 1,
          to: Math.min(currentPage * pageSize, totalCount),
          totalCount,
          currentPage,
          totalPages,
          onPrevious: () => setCurrentPage((p) => Math.max(1, p - 1)),
          onNext: () => setCurrentPage((p) => Math.min(totalPages, p)),
          onGoToPage: (p) => setCurrentPage(p),
        }}
        rows={
          loading
            ? Array.from({ length: 5 }).map(
                (_, i) =>
                  [
                    <Skeleton key={`s${i}-1`} className="h-4 w-24" />,
                    <Skeleton key={`s${i}-2`} className="h-4 w-28" />,
                    <Skeleton key={`s${i}-3`} className="h-4 w-40" />,
                    <Skeleton key={`s${i}-4`} className="h-4 w-8" />,
                    <Skeleton key={`s${i}-5`} className="h-4 w-20" />,
                    <Skeleton key={`s${i}-6`} className="h-4 w-24" />,
                    <Skeleton key={`s${i}-7`} className="h-5 w-20 rounded-full" />,
                    <Skeleton key={`s${i}-8`} className="h-5 w-20 rounded-full" />,
                    <Skeleton key={`s${i}-9`} className="h-4 w-24" />,
                    <div key={`s${i}-10`} className="flex items-center gap-1">
                      <Skeleton className="h-8 w-16 rounded-lg" />
                    </div>,
                  ] as any,
              )
            : orders && orders.length === 0
              ? [
                  [
                    <div
                      key="empty"
                      className="w-full py-8 text-center text-sm text-muted-foreground"
                    >
                      No product orders yet.
                    </div>,
                  ],
                ]
              : ((orders || []) as any[]).map((o: ProductOrder) => [
                  <span key="id" className="font-mono text-xs font-semibold text-primary">
                    {o.id}
                  </span>,
                  <span key="customer" className="font-medium">
                    {o.customer}
                  </span>,
                  <span key="product" className="text-muted-foreground">
                    {o.product}
                  </span>,
                  <span key="qty">{o.qty}</span>,
                  <span key="total" className="font-semibold">
                    {formatRwf(o.total)}
                  </span>,
                  <span key="payment" className="text-muted-foreground">
                    {o.payment}
                  </span>,
                  <StatusPill
                    key="payStatus"
                    tone={paymentTone[o.paymentStatus.charAt(0).toUpperCase() + o.paymentStatus.slice(1) as keyof typeof paymentTone] ?? "warning"}
                  >
                    {o.paymentStatus.charAt(0).toUpperCase() + o.paymentStatus.slice(1)}
                  </StatusPill>,
                  <StatusPill
                    key="status"
                    tone={fulfillmentTone[o.status as keyof typeof fulfillmentTone] ?? "warning"}
                  >
                    {o.status}
                  </StatusPill>,
                  <span key="date" className="text-muted-foreground">
                    {o.date}
                  </span>,
                  <div key="actions" className="flex items-center gap-1">
                    <Button
                      size="sm"
                      variant="ghost"
                      className="h-8 rounded-lg text-xs"
                      onClick={() => openOrderDetails(o)}
                    >
                      View
                    </Button>
                    {o.status === "Pending" && isMobileMoney(o) && o.paymentStatus === "paid" && (
                      <Button
                        size="sm"
                        onClick={() => handleStatusTransition("processing", "Admin started processing")}
                        disabled={transitioning === o.databaseId}
                      >
                        {transitioning === o.databaseId ? <Loader2 className="h-3 w-3" /> : "Process"}
                      </Button>
                    )}
                    {o.status === "Pending" && isCash(o) && (
                      <>
                        <Button
                          size="sm"
                          onClick={() => handleStatusTransition("processing", "Admin started processing")}
                          disabled={transitioning === o.databaseId}
                        >
                          {transitioning === o.databaseId ? <Loader2 className="h-3 w-3" /> : "Process"}
                        </Button>
                        <Button
                          size="sm"
                          variant="destructive"
                          onClick={() => handleStatusTransition("cancelled", "Admin cancelled before shipment")}
                          disabled={transitioning === o.databaseId}
                        >
                          Cancel
                        </Button>
                      </>
                    )}
                    {o.status === "Pending" && isMobileMoney(o) && o.paymentStatus !== "paid" && (
                      <Button
                        size="sm"
                        variant="destructive"
                        onClick={() => handleStatusTransition("cancelled", "Admin cancelled before shipment")}
                        disabled={transitioning === o.databaseId}
                      >
                        Cancel
                      </Button>
                    )}
                    {o.status === "Paid" && (
                      <>
                        <Button
                          size="sm"
                          onClick={() => handleStatusTransition("processing", "Admin started processing")}
                          disabled={transitioning === o.databaseId}
                        >
                          {transitioning === o.databaseId ? <Loader2 className="h-3 w-3" /> : "Process"}
                        </Button>
                        <Button
                          size="sm"
                          variant="destructive"
                          onClick={() => handleStatusTransition("cancelled", "Admin cancelled before shipment")}
                          disabled={transitioning === o.databaseId}
                        >
                          Cancel
                        </Button>
                      </>
                    )}
                    {o.status === "Processing" && (
                      <>
                        <Button
                          size="sm"
                          onClick={() => handleStatusTransition("shipped", "Admin shipped order")}
                          disabled={transitioning === o.databaseId}
                        >
                          {transitioning === o.databaseId ? <Loader2 className="h-3 w-3" /> : "Ship"}
                        </Button>
                        <Button
                          size="sm"
                          variant="destructive"
                          onClick={() => handleStatusTransition("cancelled", "Admin cancelled before shipment")}
                          disabled={transitioning === o.databaseId}
                        >
                          Cancel
                        </Button>
                      </>
                    )}
                    {o.status === "Shipped" && (
                      <Button
                        size="sm"
                        onClick={() => handleStatusTransition("delivered", "Admin marked delivered")}
                        disabled={transitioning === o.databaseId}
                      >
                        {transitioning === o.databaseId ? <Loader2 className="h-3 w-3" /> : "Deliver"}
                      </Button>
                    )}
                  </div>,
                ])
        }
      />
      <Sheet open={drawerOpen} onOpenChange={setDrawerOpen}>
        <SheetContent>
          {selectedOrder && (
            <>
              <SheetHeader>
                <SheetTitle>Order Details</SheetTitle>
                <SheetDescription>Product order information.</SheetDescription>
              </SheetHeader>
              <div className="space-y-3 mt-4 text-sm">
                <div>
                  <span className="text-muted-foreground">Order ID:</span>{" "}
                  <span className="font-mono font-semibold">{selectedOrder.id}</span>
                </div>
                <div>
                  <span className="text-muted-foreground">Customer:</span> {selectedOrder.customer}
                </div>
                <div>
                  <span className="text-muted-foreground">Customer Contact Information:</span>{" "}
                  {fullOrder?.contact_phone || selectedOrder.customerPhone || "Not provided"}
                </div>
                <div>
                  <span className="text-muted-foreground">Payment Method:</span> {selectedOrder.payment}
                </div>
                <div>
                  <span className="text-muted-foreground">Payment Status:</span>{" "}
                  <StatusPill tone={paymentTone[selectedOrder.paymentStatus.charAt(0).toUpperCase() + selectedOrder.paymentStatus.slice(1) as keyof typeof paymentTone] ?? "warning"}>
                    {selectedOrder.paymentStatus.charAt(0).toUpperCase() + selectedOrder.paymentStatus.slice(1)}
                  </StatusPill>
                </div>
                <div>
                  <span className="text-muted-foreground">Fulfillment Status:</span>{" "}
                  <StatusPill tone={fulfillmentTone[selectedOrder.status as keyof typeof fulfillmentTone] ?? "warning"}>
                    {selectedOrder.status}
                  </StatusPill>
                </div>
                <div>
                  <span className="text-muted-foreground">Product:</span> {selectedOrder.product}
                </div>
                <div>
                  <span className="text-muted-foreground">Qty:</span> {selectedOrder.qty}
                </div>
                <div>
                  <span className="text-muted-foreground">Total:</span>{" "}
                  {formatRwf(selectedOrder.total)}
                </div>
                <div>
                  <span className="text-muted-foreground">Date:</span> {selectedOrder.date}
                </div>
                {transitionError && (
                  <div className="text-sm text-destructive">{transitionError}</div>
                )}
                <div className="flex flex-wrap gap-2 mt-2">
                  {selectedOrder.status === "Pending" && isMobileMoney(selectedOrder) && selectedOrder.paymentStatus === "paid" && (
                    <Button
                      size="sm"
                      onClick={() => handleStatusTransition("processing", "Admin started processing")}
                      disabled={transitioning === selectedOrder.databaseId}
                      className="w-full"
                    >
                      {transitioning === selectedOrder.databaseId ? <Loader2 className="h-3 w-3" /> : "Process"}
                    </Button>
                  )}
                  {selectedOrder.status === "Pending" && isCash(selectedOrder) && (
                    <Button
                      size="sm"
                      onClick={() => handleStatusTransition("processing", "Admin started processing")}
                      disabled={transitioning === selectedOrder.databaseId}
                      className="w-full"
                    >
                      {transitioning === selectedOrder.databaseId ? <Loader2 className="h-3 w-3" /> : "Process"}
                    </Button>
                  )}
                  {selectedOrder.status === "Pending" && (
                    <Button
                      size="sm"
                      variant="destructive"
                      onClick={() => handleStatusTransition("cancelled", "Admin cancelled before shipment")}
                      disabled={transitioning === selectedOrder.databaseId}
                      className="w-full"
                    >
                      Cancel
                    </Button>
                  )}
                  {selectedOrder.status === "Paid" && (
                    <>
                      <Button
                        size="sm"
                        onClick={() => handleStatusTransition("processing", "Admin started processing")}
                        disabled={transitioning === selectedOrder.databaseId}
                        className="w-full"
                      >
                        {transitioning === selectedOrder.databaseId ? <Loader2 className="h-3 w-3" /> : "Process"}
                      </Button>
                      <Button
                        size="sm"
                        variant="destructive"
                        onClick={() => handleStatusTransition("cancelled", "Admin cancelled before shipment")}
                        disabled={transitioning === selectedOrder.databaseId}
                        className="w-full"
                      >
                        Cancel
                      </Button>
                    </>
                  )}
                  {selectedOrder.status === "Processing" && (
                    <>
                      <Button
                        size="sm"
                        onClick={() => handleStatusTransition("shipped", "Admin shipped order")}
                        disabled={transitioning === selectedOrder.databaseId}
                        className="w-full"
                      >
                        {transitioning === selectedOrder.databaseId ? <Loader2 className="h-3 w-3" /> : "Ship"}
                      </Button>
                      <Button
                        size="sm"
                        variant="destructive"
                        onClick={() => handleStatusTransition("cancelled", "Admin cancelled before shipment")}
                        disabled={transitioning === selectedOrder.databaseId}
                        className="w-full"
                      >
                        Cancel
                      </Button>
                    </>
                  )}
                  {selectedOrder.status === "Shipped" && (
                    <Button
                      size="sm"
                      onClick={() => handleStatusTransition("delivered", "Admin marked delivered")}
                      disabled={transitioning === selectedOrder.databaseId}
                      className="w-full"
                    >
                      {transitioning === selectedOrder.databaseId ? <Loader2 className="h-3 w-3" /> : "Deliver"}
                    </Button>
                  )}
                  {isCash(selectedOrder) && selectedOrder.status === "Delivered" && selectedOrder.paymentStatus !== "paid" && (
                    <Button
                      size="sm"
                      onClick={handleRecordCashPayment}
                      disabled={transitioning === selectedOrder.databaseId}
                      className="w-full"
                    >
                      {transitioning === selectedOrder.databaseId ? <Loader2 className="h-3 w-3" /> : "Mark Payment Received"}
                    </Button>
                  )}
                </div>
              </div>
            </>
          )}
        </SheetContent>
      </Sheet>
    </div>
  );
}
