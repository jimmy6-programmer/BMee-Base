import { useCallback, useEffect, useState } from "react";
import { useAuth } from "@/providers/auth";
import { supabase } from "@project/supabase/client";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { Bell, Check, Trash2, AlertTriangle } from "lucide-react";
import { toast } from "sonner";

interface Notification {
  id: string;
  title: string;
  message: string | null;
  type: "booking" | "review" | "approval" | "system" | "admin";
  read: boolean;
  created_at: string;
}

type NotificationQueryError = {
  code?: string | null;
  message?: string | null;
  details?: string | null;
  hint?: string | null;
};

export function ProviderNotificationsPage() {
  const { user } = useAuth();
  const [notifications, setNotifications] = useState<Notification[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [queryError, setQueryError] = useState<NotificationQueryError | null>(null);
  const [filterType, setFilterType] = useState<string>("all");

  const fetchNotifications = useCallback(async () => {
    if (!user) {
      setLoading(false);
      return;
    }
    try {
      setLoading(true);
      setError(null);
      setQueryError(null);

      // Authoritative provider identity: portal auth/claim flows use provider_user_id.
      const { data: profile, error: profileError } = await supabase
        .from("service_providers")
        .select("id")
        .eq("provider_user_id", user.id)
        .maybeSingle();

      if (profileError) {
        setQueryError({
          code: profileError.code,
          message: profileError.message,
          details: profileError.details,
          hint: profileError.hint,
        });
        throw profileError;
      }
      if (!profile?.id) {
        setNotifications([]);
        setError("No provider profile is linked to this account.");
        return;
      }

      const { data, error: fetchError } = await supabase
        .from("provider_notifications")
        .select("id,title,message,type,read,created_at")
        .eq("provider_id", profile.id)
        .order("created_at", { ascending: false });

      if (fetchError) {
        setQueryError({
          code: fetchError.code,
          message: fetchError.message,
          details: fetchError.details,
          hint: fetchError.hint,
        });
        throw fetchError;
      }
      setNotifications((data || []) as Notification[]);
    } catch (err) {
      console.error("Error fetching notifications:", err);
      setError("Failed to load notifications. Please try again.");
      setNotifications([]);
    } finally {
      setLoading(false);
    }
  }, [user]);

  useEffect(() => {
    void fetchNotifications();
  }, [fetchNotifications]);

  const handleMarkRead = async (notificationId: string) => {
    try {
      const { error: updateError } = await supabase
        .from("provider_notifications")
        .update({ read: true })
        .eq("id", notificationId);
      if (updateError) throw updateError;
      setNotifications((prev) =>
        prev.map((n) => (n.id === notificationId ? { ...n, read: true } : n)),
      );
    } catch (err) {
      console.error("Error marking notification:", err);
      toast.error("Failed to update notification");
    }
  };

  const handleMarkAllRead = async () => {
    try {
      const unreadIds = notifications.filter((n) => !n.read).map((n) => n.id);
      if (unreadIds.length === 0) return;
      const { error: updateError } = await supabase
        .from("provider_notifications")
        .update({ read: true })
        .in("id", unreadIds);
      if (updateError) throw updateError;
      setNotifications((prev) => prev.map((n) => ({ ...n, read: true })));
      toast.success("All notifications marked as read");
    } catch (err) {
      console.error("Error marking all notifications:", err);
      toast.error("Failed to update notifications");
    }
  };

  const handleDelete = async (notificationId: string) => {
    try {
      const { error: deleteError } = await supabase
        .from("provider_notifications")
        .delete()
        .eq("id", notificationId);
      if (deleteError) throw deleteError;
      setNotifications((prev) => prev.filter((n) => n.id !== notificationId));
      toast.success("Notification deleted");
    } catch (err) {
      console.error("Error deleting notification:", err);
      toast.error("Failed to delete notification");
    }
  };

  const unreadCount = notifications.filter((n) => !n.read).length;
  const filteredNotifications =
    filterType === "all" ? notifications : notifications.filter((n) => n.type === filterType);

  const formatCreatedAt = (value: string) => {
    const d = new Date(value);
    if (Number.isNaN(d.getTime())) return value;
    return d.toLocaleString();
  };

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between flex-wrap gap-3">
        <div>
          <h1 className="text-3xl font-serif font-semibold text-foreground">Notifications</h1>
          <p className="text-sm text-muted-foreground">
            {unreadCount > 0 ? `${unreadCount} unread` : "All caught up"}
          </p>
        </div>
        <div className="flex items-center gap-2">
          {unreadCount > 0 && (
            <Button variant="outline" className="rounded-xl" onClick={handleMarkAllRead}>
              <Check className="h-4 w-4 mr-1.5" />
              Mark all read
            </Button>
          )}
        </div>
      </div>

      <Card className="p-4 rounded-2xl border-border/60">
        <div className="flex items-center gap-4">
          <Select value={filterType} onValueChange={setFilterType}>
            <SelectTrigger className="w-40 rounded-xl">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="all">All Types</SelectItem>
              <SelectItem value="booking">Bookings</SelectItem>
              <SelectItem value="review">Reviews</SelectItem>
              <SelectItem value="approval">Approvals</SelectItem>
              <SelectItem value="system">System</SelectItem>
              <SelectItem value="admin">Admin</SelectItem>
            </SelectContent>
          </Select>
        </div>
      </Card>

      {loading ? (
        <div className="flex items-center justify-center py-12">
          <div className="text-center">
            <div className="inline-block w-8 h-8 border-4 border-primary/30 border-t-primary rounded-full animate-spin mb-4" />
            <p className="text-sm text-muted-foreground">Loading notifications...</p>
          </div>
        </div>
) : error ? (
        <Card className="p-6 rounded-2xl border-border/60">
          <div className="flex items-start gap-3">
            <AlertTriangle className="h-5 w-5 text-destructive mt-0.5 shrink-0" />
            <div className="flex-1">
              <p className="text-sm text-destructive mb-4">{error}</p>
              {import.meta.env.DEV && queryError && (
                <div className="mb-4 p-3 rounded-xl bg-muted/60 border border-border/60 text-xs font-mono text-muted-foreground">
                  <div>Supabase error code: <span className="text-foreground">{queryError.code ?? "n/a"}</span></div>
                  <div>Message: <span className="text-foreground">{queryError.message ?? "n/a"}</span></div>
                  {queryError.details ? <div>Details: <span className="text-foreground">{queryError.details}</span></div> : null}
                  {queryError.hint ? <div>Hint: <span className="text-foreground">{queryError.hint}</span></div> : null}
                </div>
              )}
              <Button variant="outline" className="rounded-xl" onClick={() => void fetchNotifications()}>
                Retry
              </Button>
            </div>
          </div>
        </Card>
      ) : filteredNotifications.length === 0 ? (
        <Card className="p-12 rounded-2xl border-border/60 text-center">
          <Bell className="h-12 w-12 text-muted-foreground mx-auto mb-4" />
          <h3 className="text-lg font-semibold mb-2">No notifications</h3>
          <p className="text-sm text-muted-foreground">
            {filterType === "all" ? "You're all caught up!" : "No notifications match this filter."}
          </p>
        </Card>
      ) : (
        <div className="space-y-3">
          {filteredNotifications.map((n) => (
            <Card
              key={n.id}
              className={`p-4 rounded-2xl border-border/60 shadow-[var(--shadow-soft)] hover:shadow-[var(--shadow-elegant)] transition-all ${n.read ? "" : "border-l-4 border-l-primary"}`}
            >
              <div className="flex items-start gap-4">
                <div className="h-10 w-10 rounded-xl bg-primary/10 text-primary flex items-center justify-center shrink-0">
                  <Bell className="h-5 w-5" />
                </div>
                <div className="flex-1 min-w-0">
                  <div className="flex items-center gap-2">
                    <span className="font-medium text-sm">{n.title}</span>
                    {!n.read && <div className="w-2 h-2 rounded-full bg-primary shrink-0" />}
                  </div>
                  {n.message ? <p className="text-sm text-muted-foreground mt-1">{n.message}</p> : null}
                  <div className="flex items-center gap-3 mt-2">
                    <span className="text-xs text-muted-foreground">{formatCreatedAt(n.created_at)}</span>
                    <Badge variant="outline" className="text-xs capitalize">
                      {n.type}
                    </Badge>
                  </div>
                </div>
                <div className="flex items-center gap-1 shrink-0">
                  {!n.read && (
                    <Button
                      size="icon"
                      variant="ghost"
                      className="h-8 w-8 rounded-lg"
                      onClick={() => handleMarkRead(n.id)}
                      title="Mark as read"
                    >
                      <Check className="h-4 w-4" />
                    </Button>
                  )}
                  <Button
                    size="icon"
                    variant="ghost"
                    className="h-8 w-8 rounded-lg text-destructive"
                    onClick={() => handleDelete(n.id)}
                    title="Delete notification"
                  >
                    <Trash2 className="h-4 w-4" />
                  </Button>
                </div>
              </div>
            </Card>
          ))}
        </div>
      )}
    </div>
  );
}
