import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { PendingServicesApprovalPage } from "@/components/admin/pages/PendingServicesApproval";
import { AdminRouteGuard } from "@/providers/auth";

function PendingServicesWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <PendingServicesApprovalPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/admin/pending-services")({
  component: PendingServicesWrapper,
});
