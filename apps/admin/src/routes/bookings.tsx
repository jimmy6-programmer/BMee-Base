import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { BookingsPage } from "@/components/admin/pages/Bookings";
import { AdminRouteGuard } from "@/providers/auth";

function BookingsWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <BookingsPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/bookings")({
  component: BookingsWrapper,
});
