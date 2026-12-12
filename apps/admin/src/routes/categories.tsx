import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { CategoriesPage } from "@/components/admin/pages/CategoriesPage";
import { AdminRouteGuard } from "@/providers/auth";

function CategoriesWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <CategoriesPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/categories")({
  component: CategoriesWrapper,
});
