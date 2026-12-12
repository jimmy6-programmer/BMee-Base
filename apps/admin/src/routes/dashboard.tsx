import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { Dashboard } from "@/components/admin/pages/Dashboard";
import { AdminRouteGuard } from "@/providers/auth";

function DashboardWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <Dashboard />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/dashboard")({
  component: DashboardWrapper,
});
