import { supabase } from "@project/supabase/client";

export interface AdminNotification {
  id: string;
  admin_id: string;
  type: "booking" | "user" | "provider" | "review";
  title: string;
  created_at: string;
  is_read: boolean;
  read_at: string | null;
}

export async function fetchAdminNotifications(
  adminId: string,
  limit = 20,
): Promise<AdminNotification[]> {
  const { data, error } = await supabase
    .from("admin_notifications")
    .select("id, admin_id, type, title, created_at, is_read, read_at")
    .eq("admin_id", adminId)
    .order("created_at", { ascending: false })
    .limit(limit);

  if (error) {
    console.error("Failed to fetch admin notifications:", error);
    return [];
  }
  return (data ?? []) as AdminNotification[];
}

export async function markNotificationRead(adminId: string, notificationId: string): Promise<void> {
  await supabase
    .from("admin_notifications")
    .update({ is_read: true, read_at: new Date().toISOString() })
    .eq("admin_id", adminId)
    .eq("id", notificationId);
}

export async function markAllNotificationsRead(adminId: string): Promise<void> {
  await supabase
    .from("admin_notifications")
    .update({ is_read: true, read_at: new Date().toISOString() })
    .eq("admin_id", adminId)
    .eq("is_read", false);
}

export function getNotificationIcon(type: AdminNotification["type"]) {
  switch (type) {
    case "booking":
      return "📅";
    case "user":
      return "👤";
    case "provider":
      return "🏢";
    case "review":
      return "⭐";
    default:
      return "🔔";
  }
}

export function getNotificationColor(type: AdminNotification["type"]) {
  switch (type) {
    case "booking":
      return "bg-primary/10 text-primary";
    case "user":
      return "bg-success/15 text-success";
    case "provider":
      return "bg-warning/20 text-foreground";
    case "review":
      return "bg-pink-40/40 text-pink-foreground";
    default:
      return "bg-muted text-muted-foreground";
  }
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
