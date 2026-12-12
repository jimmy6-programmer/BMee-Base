import { createFileRoute } from "@tanstack/react-router";
import { ProviderBookingsPage } from "@/components/provider/pages/ProviderBookings";
import { ProviderAuthGuard } from "@/components/provider/ProviderAuthGuard";
import { ProviderApprovalGuard } from "@/components/provider/ProviderApprovalGuard";
import { ProviderShell } from "@/components/provider/ProviderShell";

function ProviderBookingsRoute() {
  return (
    <ProviderAuthGuard>
      <ProviderApprovalGuard>
        <ProviderShell>
          <ProviderBookingsPage />
        </ProviderShell>
      </ProviderApprovalGuard>
    </ProviderAuthGuard>
  );
}

export const Route = createFileRoute("/provider/bookings")({
  component: ProviderBookingsRoute,
});
