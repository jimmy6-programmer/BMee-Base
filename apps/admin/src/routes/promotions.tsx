import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { PromotionsPage } from "@/components/admin/pages/PromotionsPage";
import { AdminRouteGuard } from "@/providers/auth";

function PromotionsWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <PromotionsPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/promotions")({
  component: PromotionsWrapper,
});
