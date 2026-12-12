import { createFileRoute } from "@tanstack/react-router";
import { ProviderSuspendedPage } from "@/components/provider/pages/ProviderSuspended";
import { ProviderAuthGuard } from "@/components/provider/ProviderAuthGuard";

function ProviderSuspendedRoute() {
  return (
    <ProviderAuthGuard>
      <ProviderSuspendedPage />
    </ProviderAuthGuard>
  );
}

export const Route = createFileRoute("/provider/suspended")({
  component: ProviderSuspendedRoute,
});
