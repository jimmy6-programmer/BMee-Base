import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { ProviderApprovalPage } from "@/components/admin/pages/ProviderApproval";
import { AdminRouteGuard } from "@/providers/auth";

function ProviderApprovalWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <ProviderApprovalPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/admin/provider-approval")({
  component: ProviderApprovalWrapper,
});
