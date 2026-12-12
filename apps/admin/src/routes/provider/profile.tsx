import { createFileRoute } from "@tanstack/react-router";
import { ProviderProfilePage } from "@/components/provider/pages/ProviderProfile";
import { ProviderAuthGuard } from "@/components/provider/ProviderAuthGuard";
import { ProviderApprovalGuard } from "@/components/provider/ProviderApprovalGuard";
import { ProviderShell } from "@/components/provider/ProviderShell";

function ProviderProfileRoute() {
  return (
    <ProviderAuthGuard>
      <ProviderApprovalGuard>
        <ProviderShell>
          <ProviderProfilePage />
        </ProviderShell>
      </ProviderApprovalGuard>
    </ProviderAuthGuard>
  );
}

export const Route = createFileRoute("/provider/profile")({
  component: ProviderProfileRoute,
});
