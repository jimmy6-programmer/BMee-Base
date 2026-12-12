import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { ServicesPage } from "@/components/admin/pages/ServicesPage";
import { AdminRouteGuard } from "@/providers/auth";

function ServicesWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <ServicesPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/services")({
  component: ServicesWrapper,
});
