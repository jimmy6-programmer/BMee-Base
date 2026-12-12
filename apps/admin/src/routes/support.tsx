import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { SupportPage } from "@/components/admin/pages/Support";
import { AdminRouteGuard } from "@/providers/auth";

function SupportWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <SupportPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/support")({
  component: SupportWrapper,
});
