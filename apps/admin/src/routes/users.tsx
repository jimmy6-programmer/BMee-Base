import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { UsersPage } from "@/components/admin/pages/UsersPage";
import { AdminRouteGuard } from "@/providers/auth";

function UsersWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <UsersPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/users")({
  component: UsersWrapper,
});
