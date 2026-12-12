import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { NotificationsPage } from "@/components/admin/pages/Notifications";
import { AdminRouteGuard } from "@/providers/auth";

function NotificationsWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <NotificationsPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/notifications")({
  component: NotificationsWrapper,
});
