import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { ServiceAddonsPage } from "@/components/admin/pages/ServiceAddonsPage";
import { AdminRouteGuard } from "@/providers/auth";

function ServiceAddonsWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <ServiceAddonsPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/service-addons")({
  component: ServiceAddonsWrapper,
});
