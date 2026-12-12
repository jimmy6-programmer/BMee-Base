import { useState, useEffect, useCallback } from "react";
import { Bell, CheckCheck } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Popover, PopoverTrigger, PopoverContent } from "@/components/ui/popover";
import { useAuth } from "@/providers/auth";
import {
  fetchAdminNotifications,
  markNotificationRead,
  markAllNotificationsRead,
  getNotificationIcon,
  getNotificationColor,
  formatRelativeTime,
} from "@/lib/admin_notifications";

export function NotificationBell() {
  const { user } = useAuth();
  const [notifications, setNotifications] = useState<
    Array<{
      id: string;
      type: string;
      title: string;
      created_at: string;
      is_read: boolean;
    }>
  >([]);
  const [unreadCount, setUnreadCount] = useState(0);
  const [open, setOpen] = useState(false);

  const load = useCallback(async () => {
    if (!user?.id) return;
    const data = await fetchAdminNotifications(user.id, 20);
    setNotifications(data);
    setUnreadCount(data.filter((n) => !n.is_read).length);
  }, [user?.id]);

  useEffect(() => {
    load();
  }, [load]);

  // Opening the bell does NOT mark anything as read.
  const handleOpen = (next: boolean) => {
    setOpen(next);
  };

  // Clicking a single notification marks only that one as read.
  const handleNotificationClick = async (id: string) => {
    if (!user?.id) return;
    await markNotificationRead(user.id, id);
    setNotifications((prev) => prev.map((n) => (n.id === id ? { ...n, is_read: true } : n)));
    setUnreadCount((prev) => Math.max(0, prev - 1));
  };

  // Explicit "Mark all as read" button.
  const handleMarkAllRead = async () => {
    if (!user?.id) return;
    await markAllNotificationsRead(user.id);
    setNotifications((prev) => prev.map((n) => ({ ...n, is_read: true })));
    setUnreadCount(0);
  };

  return (
    <Popover open={open} onOpenChange={handleOpen}>
      <PopoverTrigger asChild>
        <Button variant="ghost" size="icon" className="relative h-9 w-9 rounded-xl">
          <Bell className="h-5 w-5" />
          {unreadCount > 0 && (
            <Badge
              variant="destructive"
              className="absolute -top-1 -right-1 h-5 min-w-5 px-1.5 text-[10px] font-bold"
            >
              {unreadCount > 99 ? "99+" : unreadCount}
            </Badge>
          )}
        </Button>
      </PopoverTrigger>
      <PopoverContent align="end" sideOffset={8} className="w-[360px] p-0">
        <div className="flex items-center justify-between px-4 py-3 border-b border-border">
          <h3 className="font-serif text-lg font-semibold">Notifications</h3>
          <div className="flex items-center gap-2">
            <span className="text-xs text-muted-foreground">{unreadCount} unread</span>
            {unreadCount > 0 && (
              <Button
                variant="ghost"
                size="sm"
                className="h-7 px-2 text-xs text-primary hover:text-primary/80"
                onClick={handleMarkAllRead}
              >
                <CheckCheck className="h-3.5 w-3.5 mr-1" />
                Mark all read
              </Button>
            )}
          </div>
        </div>
        <div className="max-h-[420px] overflow-y-auto">
          {notifications.length === 0 ? (
            <div className="px-4 py-8 text-center text-sm text-muted-foreground">
              No recent activity
            </div>
          ) : (
            notifications.slice(0, 10).map((n) => (
              <div
                key={n.id}
                className={`flex items-start gap-3 px-4 py-3 border-b border-border last:border-b-0 cursor-pointer hover:bg-muted/40 transition-colors ${
                  !n.is_read ? "bg-primary/5" : ""
                }`}
                onClick={() => handleNotificationClick(n.id)}
              >
                <div
                  className={`h-8 w-8 rounded-lg flex items-center justify-center text-base ${getNotificationColor(
                    n.type as any,
                  )}`}
                >
                  {getNotificationIcon(n.type as any)}
                </div>
                <div className="flex-1 min-w-0">
                  <p className={`text-sm leading-snug ${!n.is_read ? "font-bold" : "font-medium"}`}>
                    {n.title}
                  </p>
                  <p className="text-xs text-muted-foreground mt-0.5">
                    {formatRelativeTime(n.created_at)}
                  </p>
                </div>
                {!n.is_read && <span className="h-2 w-2 rounded-full bg-primary mt-1.5" />}
              </div>
            ))
          )}
        </div>
        <div className="px-4 py-2 border-t border-border">
          <Button variant="ghost" size="sm" className="w-full text-xs text-primary">
            View all
          </Button>
        </div>
      </PopoverContent>
    </Popover>
  );
}
