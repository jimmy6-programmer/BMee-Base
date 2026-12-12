import { createFileRoute } from "@tanstack/react-router";
import { ProviderPendingApprovalPage } from "@/components/provider/pages/ProviderPendingApproval";
import { ProviderAuthGuard } from "@/components/provider/ProviderAuthGuard";

function ProviderPendingApprovalRoute() {
  return (
    <ProviderAuthGuard>
      <ProviderPendingApprovalPage />
    </ProviderAuthGuard>
  );
}

export const Route = createFileRoute("/provider/pending-approval")({
  component: ProviderPendingApprovalRoute,
});
