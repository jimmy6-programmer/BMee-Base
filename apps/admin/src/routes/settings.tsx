import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { SettingsPage } from "@/components/admin/pages/Settings";
import { AdminRouteGuard } from "@/providers/auth";

function SettingsWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <SettingsPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/settings")({
  component: SettingsWrapper,
});
