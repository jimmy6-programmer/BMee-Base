import { createFileRoute } from "@tanstack/react-router";
import { ProviderRejectedPage } from "@/components/provider/pages/ProviderRejected";
import { ProviderAuthGuard } from "@/components/provider/ProviderAuthGuard";

function ProviderRejectedRoute() {
  return (
    <ProviderAuthGuard>
      <ProviderRejectedPage />
    </ProviderAuthGuard>
  );
}

export const Route = createFileRoute("/provider/rejected")({
  component: ProviderRejectedRoute,
});
