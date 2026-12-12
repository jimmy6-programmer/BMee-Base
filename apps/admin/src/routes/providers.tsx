import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { ProvidersPage } from "@/components/admin/pages/ProvidersPage";
import { AdminRouteGuard } from "@/providers/auth";

function ProvidersWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <ProvidersPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/providers")({
  component: ProvidersWrapper,
});
