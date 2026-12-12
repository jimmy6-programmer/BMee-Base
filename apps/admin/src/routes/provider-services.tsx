import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { ProviderServicesPage } from "@/components/admin/pages/ProviderServices";
import { AdminRouteGuard } from "@/providers/auth";

function ProviderServicesWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <ProviderServicesPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/provider-services")({
  component: ProviderServicesWrapper,
});
