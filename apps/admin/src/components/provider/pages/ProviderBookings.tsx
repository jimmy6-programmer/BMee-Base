import { useState, useEffect } from "react";
import { useAuth } from "@/providers/auth";
import { supabase } from "@project/supabase/client";
import { PageHeader, StatusPill } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { FormDialog, Field } from "@/components/admin/FormDialog";
import { TableShell } from "@/components/admin/DataTable";
import { Textarea } from "@/components/ui/textarea";
import {
  CalendarCheck,
  Clock,
  DollarSign,
  Eye,
  MessageSquare,
  Phone,
  Filter,
  Search,
  CheckCircle2,
  XCircle,
  Loader2,
  Send,
} from "lucide-react";
import { toast } from "sonner";

type BookingStatus = "pending" | "paid" | "confirmed" | "in_progress" | "completed" | "cancelled";

interface Booking {
  id: string;
  customer_name: string;
  contact_phone: string | null;
  customer_email: string;
  service_title: string;
  service_duration: number;
  addons: string[];
  notes: string;
  total_amount: number;
  currency: string;
  payment_status: string;
  status: BookingStatus;
  booking_date: string;
  start_time: string;
  end_time: string;
  created_at: string;
}

export function ProviderBookingsPage() {
  const { user } = useAuth();
  const [bookings, setBookings] = useState<Booking[]>([]);
  const [loading, setLoading] = useState(true);
  const [filterStatus, setFilterStatus] = useState<string>("all");
  const [searchQuery, setSearchQuery] = useState("");
  const [isDetailOpen, setIsDetailOpen] = useState(false);
  const [selectedBooking, setSelectedBooking] = useState<Booking | null>(null);
  const [transitioning, setTransitioning] = useState<string | null>(null);

  useEffect(() => {
    fetchBookings();
  }, [user]);

  const fetchBookings = async () => {
    if (!user) return;
    try {
      setLoading(true);
      const { data: profile } = await supabase
        .from("service_providers")
        .select("id")
        .eq("provider_user_id", user.id)
        .maybeSingle();

      if (!profile) {
        setBookings([]);
        setLoading(false);
        return;
      }

      const { data, error } = await supabase
        .from("bookings")
        .select("*")
        .eq("provider_id", profile.id)
        .order("created_at", { ascending: false });

      if (error) throw error;
      setBookings((data || []) as Booking[]);
    } catch (err) {
      console.error("Error fetching bookings:", err);
      toast.error("Failed to load bookings");
    } finally {
      setLoading(false);
    }
  };

  const handleStatusUpdate = async (bookingId: string, newStatus: BookingStatus) => {
    setTransitioning(bookingId);
    try {
      const { error } = await supabase.rpc("update_booking_status", {
        p_booking_id: bookingId,
        p_new_status: newStatus,
        p_reason: `Provider updated status to ${newStatus}`,
      });

      if (error) throw error;
      toast.success(`Booking ${newStatus.replace("_", " ")}`);
      setTransitioning(null);
      await fetchBookings();
    } catch (err) {
      console.error("Error updating booking:", err);
      toast.error("Failed to update booking");
      setTransitioning(null);
    }
  };

  const filteredBookings = bookings.filter((b) => {
    const statusMatch = filterStatus === "all" || b.status === filterStatus;
    const searchMatch =
      searchQuery === "" ||
      b.customer_name.toLowerCase().includes(searchQuery.toLowerCase()) ||
      b.service_title.toLowerCase().includes(searchQuery.toLowerCase()) ||
      b.id.toLowerCase().includes(searchQuery.toLowerCase());
    return statusMatch && searchMatch;
  });

  const toneMap: Record<string, "success" | "warning" | "danger" | "info" | "neutral"> = {
    pending: "warning",
    paid: "info",
    confirmed: "info",
    in_progress: "warning",
    completed: "success",
    cancelled: "danger",
  };

  return (
    <div className="space-y-6">
      <PageHeader title="My Bookings" subtitle="View and manage your bookings." />

      <Card className="p-4 rounded-2xl border-border/60">
        <div className="flex flex-col sm:flex-row items-start sm:items-center gap-4">
          <div className="relative flex-1 max-w-md">
            <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-muted-foreground" />
            <Input
              placeholder="Search by customer, service, or ID..."
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              className="pl-9 rounded-xl"
            />
          </div>
          <Select value={filterStatus} onValueChange={setFilterStatus}>
            <SelectTrigger className="w-48 rounded-xl">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="all">All Status</SelectItem>
              <SelectItem value="pending">Pending</SelectItem>
              <SelectItem value="paid">Paid</SelectItem>
              <SelectItem value="confirmed">Confirmed</SelectItem>
              <SelectItem value="in_progress">In Progress</SelectItem>
              <SelectItem value="completed">Completed</SelectItem>
              <SelectItem value="cancelled">Cancelled</SelectItem>
            </SelectContent>
          </Select>
        </div>
      </Card>

      {loading ? (
        <div className="flex items-center justify-center py-12">
          <div className="text-center">
            <div className="inline-block w-8 h-8 border-4 border-primary/30 border-t-primary rounded-full animate-spin mb-4" />
            <p className="text-sm text-muted-foreground">Loading bookings...</p>
          </div>
        </div>
      ) : (
        <TableShell
          title="Bookings"
          subtitle={`${filteredBookings.length} booking(s)`}
          headers={["ID", "Customer", "Service", "Amount", "Status", "Actions"]}
          rows={
            filteredBookings.length === 0
              ? []
              : filteredBookings.map((b) => [
                  <span className="font-mono text-xs font-semibold text-primary">{b.id}</span>,
                  <div>
                    <div className="font-medium text-sm">{b.customer_name}</div>
                    <div className="text-xs text-muted-foreground flex items-center gap-1">
                      <Phone className="h-3 w-3" />
                      {b.contact_phone || "No phone"}
                    </div>
                  </div>,
                  <span className="text-sm">{b.service_title}</span>,
                  <span className="font-semibold text-sm">
                    {b.currency || "RWF"} {b.total_amount?.toLocaleString()}
                  </span>,
                  <StatusPill tone={toneMap[b.status] || "neutral"}>{b.status}</StatusPill>,
                  <div className="flex items-center gap-1">
                    <Button
                      size="sm"
                      variant="outline"
                      className="rounded-xl"
                      onClick={() => {
                        setSelectedBooking(b);
                        setIsDetailOpen(true);
                      }}
                    >
                      <Eye className="h-4 w-4 mr-1" />
                      Details
                    </Button>
                    {b.status === "pending" && (
                      <Button
                        size="sm"
                        className="rounded-xl bg-success text-primary-foreground hover:bg-success/90"
                        onClick={() => handleStatusUpdate(b.id, "confirmed")}
                        disabled={transitioning === b.id}
                      >
                        {transitioning === b.id ? (
                          <Loader2 className="h-4 w-4" />
                        ) : (
                          <CheckCircle2 className="h-4 w-4" />
                        )}
                        Confirm
                      </Button>
                    )}
                    {b.status === "paid" && (
                      <Button
                        size="sm"
                        className="rounded-xl bg-success text-primary-foreground hover:bg-success/90"
                        onClick={() => handleStatusUpdate(b.id, "confirmed")}
                        disabled={transitioning === b.id}
                      >
                        {transitioning === b.id ? (
                          <Loader2 className="h-4 w-4" />
                        ) : (
                          <CheckCircle2 className="h-4 w-4" />
                        )}
                        Confirm
                      </Button>
                    )}
                    {b.status === "confirmed" && (
                      <Button
                        size="sm"
                        className="rounded-xl"
                        onClick={() => handleStatusUpdate(b.id, "in_progress")}
                        disabled={transitioning === b.id}
                      >
                        {transitioning === b.id ? (
                          <Loader2 className="h-4 w-4" />
                        ) : (
                          <Loader2 className="h-4 w-4 mr-1" />
                        )}
                        Start
                      </Button>
                    )}
                  </div>,
                ])
          }
        />
      )}

      {selectedBooking && (
        <FormDialog
          open={isDetailOpen}
          onOpenChange={(open) => {
            setIsDetailOpen(open);
            if (!open) setSelectedBooking(null);
          }}
          trigger={<div />}
          title="Booking Details"
          description={`Booking ${selectedBooking.id}`}
          submitLabel="Close"
          onSubmit={async () => {}}
        >
          <div className="space-y-4">
            <div className="grid grid-cols-2 gap-3">
              <div>
                <Label className="text-xs font-medium text-muted-foreground">Customer</Label>
                <p className="text-sm font-medium">{selectedBooking.customer_name}</p>
              </div>
              <div>
                <Label className="text-xs font-medium text-muted-foreground">Phone</Label>
                <p className="text-sm">{selectedBooking.contact_phone || "-"}</p>
              </div>
            </div>
            <div className="grid grid-cols-2 gap-3">
              <div>
                <Label className="text-xs font-medium text-muted-foreground">Service</Label>
                <p className="text-sm">{selectedBooking.service_title}</p>
              </div>
              <div>
                <Label className="text-xs font-medium text-muted-foreground">Duration</Label>
                <p className="text-sm">{selectedBooking.service_duration} min</p>
              </div>
            </div>
            <div className="grid grid-cols-2 gap-3">
              <div>
                <Label className="text-xs font-medium text-muted-foreground">Amount</Label>
                <p className="text-sm font-semibold">
                  {selectedBooking.currency || "RWF"}{" "}
                  {selectedBooking.total_amount?.toLocaleString()}
                </p>
              </div>
              <div>
                <Label className="text-xs font-medium text-muted-foreground">Payment Status</Label>
                <p className="text-sm">{selectedBooking.payment_status}</p>
              </div>
            </div>
            {selectedBooking.notes && (
              <div>
                <Label className="text-xs font-medium text-muted-foreground">Notes</Label>
                <p className="text-sm">{selectedBooking.notes}</p>
              </div>
            )}
            {selectedBooking.addons && selectedBooking.addons.length > 0 && (
              <div>
                <Label className="text-xs font-medium text-muted-foreground">Add-ons</Label>
                <p className="text-sm">{selectedBooking.addons.join(", ")}</p>
              </div>
            )}
            <div className="flex items-center gap-2 pt-2">
              <Button size="sm" variant="outline" className="rounded-xl" onClick={() => {}}>
                <MessageSquare className="h-4 w-4 mr-1" />
                Contact Customer
              </Button>
              <Button size="sm" variant="outline" className="rounded-xl" onClick={() => {}}>
                <Phone className="h-4 w-4 mr-1" />
                Call
              </Button>
            </div>
          </div>
        </FormDialog>
      )}
    </div>
  );
}
