import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { ProductCategoriesPage } from "@/components/admin/pages/ProductCategoriesPage";
import { AdminRouteGuard } from "@/providers/auth";

function ProductCategoriesWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <ProductCategoriesPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/product-categories")({
  component: ProductCategoriesWrapper,
});
