import { supabase } from "@project/supabase/client";

export interface BookingRow {
  id: string;
  booking_date: string;
  booking_time: string;
  status: string;
  final_price: number;
  service_name_snapshot: string | null;
  provider_name_snapshot: string | null;
  customer_name: string | null;
}

export async function fetchRecentBookings(limit = 10): Promise<BookingRow[]> {
  const { data, error } = await supabase
    .from("bookings")
    .select(
      `
      id,
      booking_date,
      booking_time,
      status,
      final_price,
      service_name_snapshot,
      provider_name_snapshot,
      users!bookings_user_id_fkey (
        full_name
      )
    `,
    )
    .order("created_at", { ascending: false })
    .limit(limit);

  if (error) {
    console.error("Failed to fetch recent bookings:", error);
    return [];
  }

  return (data ?? []).map((row: any) => ({
    id: row.id,
    booking_date: row.booking_date,
    booking_time: row.booking_time,
    status: row.status,
    final_price: Number(row.final_price ?? 0),
    service_name_snapshot: row.service_name_snapshot,
    provider_name_snapshot: row.provider_name_snapshot,
    customer_name: row.users?.full_name ?? null,
  }));
}

export function formatBookingId(id: string): string {
  if (!id) return "—";
  return `BK-${id.slice(0, 8).toUpperCase()}`;
}

export function formatBookingDateTime(date: string, time: string): string {
  if (!date) return "—";
  const d = new Date(date);
  const dateStr = d.toLocaleDateString("en-US", {
    month: "short",
    day: "numeric",
    year: "numeric",
  });
  return time ? `${dateStr} ${time}` : dateStr;
}

export function statusBadgeTone(
  status: string,
): "success" | "warning" | "info" | "danger" | "neutral" {
  switch (status) {
    case "completed":
      return "success";
    case "confirmed":
      return "info";
    case "pending":
      return "warning";
    case "cancelled":
      return "danger";
    default:
      return "neutral";
  }
}

export function statusLabel(status: string): string {
  switch (status) {
    case "completed":
      return "Completed";
    case "confirmed":
      return "Confirmed";
    case "pending":
      return "Pending";
    case "cancelled":
      return "Cancelled";
    default:
      return status || "Unknown";
  }
}
