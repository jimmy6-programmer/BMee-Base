import { createFileRoute } from "@tanstack/react-router";
import { AdminShell } from "@/components/admin/AdminShell";
import { ProductOrdersPage } from "@/components/admin/pages/ProductOrders";
import { AdminRouteGuard } from "@/providers/auth";

function ProductOrdersWrapper() {
  return (
    <AdminRouteGuard>
      <AdminShell>
        <ProductOrdersPage />
      </AdminShell>
    </AdminRouteGuard>
  );
}

export const Route = createFileRoute("/product-orders")({
  component: ProductOrdersWrapper,
});
