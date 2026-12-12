import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { ProductsPage } from "@/components/admin/pages/ProductsPage";
import { AdminRouteGuard } from "@/providers/auth";

function ProductsWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <ProductsPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/products")({
  component: ProductsWrapper,
});
