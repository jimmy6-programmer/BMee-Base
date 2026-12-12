import { createFileRoute } from "@tanstack/react-router";
import { ProviderReviewsPage } from "@/components/provider/pages/ProviderReviews";
import { ProviderAuthGuard } from "@/components/provider/ProviderAuthGuard";
import { ProviderApprovalGuard } from "@/components/provider/ProviderApprovalGuard";
import { ProviderShell } from "@/components/provider/ProviderShell";

function ProviderReviewsRoute() {
  return (
    <ProviderAuthGuard>
      <ProviderApprovalGuard>
        <ProviderShell>
          <ProviderReviewsPage />
        </ProviderShell>
      </ProviderApprovalGuard>
    </ProviderAuthGuard>
  );
}

export const Route = createFileRoute("/provider/reviews")({
  component: ProviderReviewsRoute,
});
