import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { ReviewsPage } from "@/components/admin/pages/Reviews";
import { AdminRouteGuard } from "@/providers/auth";

function ReviewsWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <ReviewsPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/reviews")({
  component: ReviewsWrapper,
});
