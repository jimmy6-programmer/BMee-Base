import { useState, useEffect, useCallback } from "react";
import { PageHeader } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { Send, Bell, Users, UserCheck, UserX } from "lucide-react";
import { supabase } from "@project/supabase/client";
import { toast } from "sonner";
import { API_BASE_URL } from "@project/config";

interface SentNotification {
  id: string;
  title: string;
  message?: string;
  type: string;
  created_at: string;
  recipient_count?: number;
}

interface NotificationForm {
  audience: string;
  title: string;
  message: string;
  type: string;
}

function generateIdempotencyKey(): string {
  // Generate a UUID v4 for idempotency
  return crypto.randomUUID();
}

async function getAuthHeaders(): Promise<Record<string, string>> {
  const { data: { session } } = await supabase.auth.getSession();
  const headers: Record<string, string> = {
    "Content-Type": "application/json",
  };
  if (session?.access_token) {
    headers["Authorization"] = `Bearer ${session.access_token}`;
  }
  return headers;
}

export function NotificationsPage() {
  const [sentNotifications, setSentNotifications] = useState<SentNotification[]>([]);
  const [loading, setLoading] = useState(true);
  const [sending, setSending] = useState(false);
  const [formData, setFormData] = useState<NotificationForm>({
    audience: "all",
    title: "",
    message: "",
    type: "promotion",
  });

  console.log("NotificationsPage rendered");
  console.log("Sent History tab rendered");

  // Fetch sent notifications on component mount
  useEffect(() => {
    console.log("useEffect fired - calling fetchSentNotifications");
    fetchSentNotifications();
  }, []);

  const fetchSentNotifications = useCallback(async () => {
    console.log("Starting notification history fetch");
    try {
      console.log("About to query notification history via API");
      const headers = await getAuthHeaders();
      const response = await fetch(`${API_BASE_URL}/notifications/history`, { headers });
      const result = await response.json();

      console.log("API response status:", response.status);
      console.log("API response data:", result);

      if (!response.ok) {
        console.error("Error fetching notifications:", result.error);
        toast.error(`Failed to load notifications: ${result.error}`);
        return;
      }

      const grouped = result || [];
      console.log("Grouped result:", grouped);
      setSentNotifications(grouped);
      console.log("History count:", grouped.length);
    } catch (error) {
      console.error("Notification history error:", error);
      toast.error("Failed to load notifications");
    } finally {
      setLoading(false);
    }
  }, []);

  const handleSendNotification = async () => {
    if (!formData.title.trim()) {
      toast.error("Please enter a notification title");
      return;
    }

    setSending(true);

    try {
      console.log("Audience:", formData.audience);

      const headers = await getAuthHeaders();
      const idempotencyKey = generateIdempotencyKey();

      const response = await fetch(`${API_BASE_URL}/notifications/send`, {
        method: "POST",
        headers,
        body: JSON.stringify({
          audience: formData.audience,
          title: formData.title,
          message: formData.message,
          type: formData.type,
          idempotency_key: idempotencyKey,
        }),
      });

      const result = await response.json();

      if (!response.ok) {
        console.error("Error sending notifications:", result.error);
        toast.error(`Failed to send notifications: ${result.error}`);
        return;
      }

      console.log("Notifications sent successfully:", result);
      if (result.idempotent) {
        toast.info(`Notification was already sent (idempotent retry)`);
      } else {
        toast.success(`Notification sent successfully!`);
      }

      // Reset form
      setFormData({
        audience: "all",
        title: "",
        message: "",
        type: "promotion",
      });

      // Refresh the sent notifications list
      await fetchSentNotifications();
    } catch (error) {
      console.error("Unexpected error sending notification:", error);
      toast.error("Failed to send notification");
    } finally {
      setSending(false);
    }
  };

  const formatDate = (dateString: string) => {
    const date = new Date(dateString);
    const now = new Date();
    const diffInHours = Math.floor((now.getTime() - date.getTime()) / (1000 * 60 * 60));

    if (diffInHours < 24) {
      if (diffInHours < 1) return "Just now";
      return `${diffInHours}h ago`;
    } else if (diffInHours < 48) {
      return "Yesterday";
    } else {
      return date.toLocaleDateString();
    }
  };

  return (
    <div>
      <PageHeader title="Notifications" subtitle="Send push notifications and manage templates." />
      <div className="grid grid-cols-1 lg:grid-cols-3 gap-4">
        <Card className="p-6 rounded-2xl border-border/60 shadow-[var(--shadow-soft)] lg:col-span-1">
          <h3 className="font-serif text-lg font-semibold mb-4">Compose</h3>
          <div className="space-y-4">
            <div>
              <label className="text-xs font-medium text-muted-foreground">Audience</label>
              <Select
                value={formData.audience}
                onValueChange={(value) => setFormData((prev) => ({ ...prev, audience: value }))}
              >
                <SelectTrigger className="mt-1 rounded-xl">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="all">
                    <div className="flex items-center gap-2">
                      <Users className="h-4 w-4" />
                      All users
                    </div>
                  </SelectItem>
                  <SelectItem value="active">
                    <div className="flex items-center gap-2">
                      <UserCheck className="h-4 w-4" />
                      Active users (booked recently)
                    </div>
                  </SelectItem>
                  <SelectItem value="inactive">
                    <div className="flex items-center gap-2">
                      <UserX className="h-4 w-4" />
                      Inactive users
                    </div>
                  </SelectItem>
                </SelectContent>
              </Select>
            </div>

            <div>
              <label className="text-xs font-medium text-muted-foreground">Type</label>
              <Select
                value={formData.type}
                onValueChange={(value) => setFormData((prev) => ({ ...prev, type: value }))}
              >
                <SelectTrigger className="mt-1 rounded-xl">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="promotion">Promotion</SelectItem>
                  <SelectItem value="booking">Booking</SelectItem>
                  <SelectItem value="payment">Payment</SelectItem>
                  <SelectItem value="system">System</SelectItem>
                  <SelectItem value="review">Review</SelectItem>
                </SelectContent>
              </Select>
            </div>

            <div>
              <label className="text-xs font-medium text-muted-foreground">Title</label>
              <Input
                placeholder="✨ Special offer just for you"
                className="mt-1 rounded-xl"
                value={formData.title}
                onChange={(e) => setFormData((prev) => ({ ...prev, title: e.target.value }))}
              />
            </div>

            <div>
              <label className="text-xs font-medium text-muted-foreground">Message</label>
              <Textarea
                placeholder="Get 20% off your next BELOLI booking…"
                className="mt-1 rounded-xl min-h-[120px]"
                value={formData.message}
                onChange={(e) => setFormData((prev) => ({ ...prev, message: e.target.value }))}
              />
            </div>

            <Button
              className="w-full rounded-xl text-primary-foreground"
              style={{ background: "var(--gradient-primary)" }}
              onClick={handleSendNotification}
              disabled={sending || !formData.title.trim()}
            >
              <Send className="h-4 w-4 mr-1.5" />
              {sending ? "Sending..." : "Send notification"}
            </Button>
          </div>
        </Card>

        <Card className="rounded-2xl border-border/60 shadow-[var(--shadow-soft)] lg:col-span-2 overflow-hidden">
          <div className="p-5 border-b border-border">
            <h3 className="font-serif text-lg font-semibold">Sent history</h3>
            <p className="text-xs text-muted-foreground">Recent notifications sent to users</p>
          </div>
          <div className="divide-y divide-border max-h-[600px] overflow-y-auto">
            {loading ? (
              <div className="p-8 text-center text-muted-foreground">
                <Bell className="h-8 w-8 mx-auto mb-2 opacity-50" />
                Loading notifications...
              </div>
            ) : sentNotifications.length === 0 ? (
              <div className="p-8 text-center text-muted-foreground">
                <Bell className="h-8 w-8 mx-auto mb-2 opacity-50" />
                No notification history yet
              </div>
            ) : (
              sentNotifications.map((notification) => (
                <div key={notification.id} className="p-5 flex items-start gap-4 hover:bg-muted/40">
                  <div className="h-10 w-10 rounded-xl bg-primary/10 text-primary flex items-center justify-center">
                    <Bell className="h-5 w-5" />
                  </div>
                  <div className="flex-1">
                    <div className="font-medium">{notification.title}</div>
                    {notification.message && (
                      <div className="text-sm text-muted-foreground mt-1 line-clamp-2">
                        {notification.message}
                      </div>
                    )}
                    <div className="flex items-center gap-4 mt-2 text-xs text-muted-foreground">
                      <span>Recipients: {notification.recipient_count}</span>
                      <span>
                        Type:{" "}
                        {notification.type.charAt(0).toUpperCase() + notification.type.slice(1)}
                      </span>
                      <span>Sent: {formatDate(notification.created_at)}</span>
                    </div>
                  </div>
                </div>
              ))
            )}
          </div>
        </Card>
      </div>
    </div>
  );
}
