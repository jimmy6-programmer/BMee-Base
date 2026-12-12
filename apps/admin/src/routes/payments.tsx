import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { PaymentsPage } from "@/components/admin/pages/Payments";
import { AdminRouteGuard } from "@/providers/auth";

function PaymentsWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <PaymentsPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/payments")({
  component: PaymentsWrapper,
});
