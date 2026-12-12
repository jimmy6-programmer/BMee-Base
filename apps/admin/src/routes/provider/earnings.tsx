import { createFileRoute } from "@tanstack/react-router";
import { ProviderEarningsPage } from "@/components/provider/pages/ProviderEarnings";
import { ProviderAuthGuard } from "@/components/provider/ProviderAuthGuard";
import { ProviderApprovalGuard } from "@/components/provider/ProviderApprovalGuard";
import { ProviderShell } from "@/components/provider/ProviderShell";

function ProviderEarningsRoute() {
  return (
    <ProviderAuthGuard>
      <ProviderApprovalGuard>
        <ProviderShell>
          <ProviderEarningsPage />
        </ProviderShell>
      </ProviderApprovalGuard>
    </ProviderAuthGuard>
  );
}

export const Route = createFileRoute("/provider/earnings")({
  component: ProviderEarningsRoute,
});
