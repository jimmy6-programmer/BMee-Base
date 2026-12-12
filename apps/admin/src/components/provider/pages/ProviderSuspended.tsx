import { PageHeader } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { Ban } from "lucide-react";

export function ProviderSuspendedPage() {
  return (
    <div className="flex items-center justify-center h-[calc(100vh-8rem)]">
      <Card className="p-8 rounded-2xl border-border/60 shadow-[var(--shadow-soft)] max-w-md text-center">
        <div className="inline-flex items-center justify-center h-12 w-12 rounded-xl bg-destructive/10 text-destructive mb-4">
          <Ban className="h-6 w-6" />
        </div>
        <h1 className="text-2xl font-serif font-semibold text-foreground mb-2">
          Account Suspended
        </h1>
        <p className="text-sm text-muted-foreground">
          Your provider account has been suspended. Please contact the administrator for more
          information.
        </p>
      </Card>
    </div>
  );
}
