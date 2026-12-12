import { createFileRoute } from "@tanstack/react-router";
import { ProviderNotificationsPage } from "@/components/provider/pages/ProviderNotifications";
import { ProviderAuthGuard } from "@/components/provider/ProviderAuthGuard";
import { ProviderApprovalGuard } from "@/components/provider/ProviderApprovalGuard";
import { ProviderShell } from "@/components/provider/ProviderShell";

function ProviderNotificationsRoute() {
  return (
    <ProviderAuthGuard>
      <ProviderApprovalGuard>
        <ProviderShell>
          <ProviderNotificationsPage />
        </ProviderShell>
      </ProviderApprovalGuard>
    </ProviderAuthGuard>
  );
}

export const Route = createFileRoute("/provider/notifications")({
  component: ProviderNotificationsRoute,
});
