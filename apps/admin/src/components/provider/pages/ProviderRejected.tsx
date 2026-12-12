import { PageHeader } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { XCircle } from "lucide-react";
import { Link } from "@tanstack/react-router";
import { Button } from "@/components/ui/button";

interface ProviderRejectedPageProps {
  reason?: string;
}

export function ProviderRejectedPage({ reason }: ProviderRejectedPageProps) {
  return (
    <div className="flex items-center justify-center h-[calc(100vh-8rem)]">
      <Card className="p-8 rounded-2xl border-border/60 shadow-[var(--shadow-soft)] max-w-md text-center">
        <div className="inline-flex items-center justify-center h-12 w-12 rounded-xl bg-destructive/10 text-destructive mb-4">
          <XCircle className="h-6 w-6" />
        </div>
        <h1 className="text-2xl font-serif font-semibold text-foreground mb-2">Account Rejected</h1>
        <p className="text-sm text-muted-foreground mb-4">
          Your provider account has been rejected. Please review the reason below and update your
          profile.
        </p>
        {reason && (
          <div className="bg-muted/60 rounded-xl p-4 text-sm text-left mb-4">
            <p className="font-medium text-foreground mb-1">Rejection Reason</p>
            <p className="text-muted-foreground">{reason}</p>
          </div>
        )}
        <Button asChild className="rounded-xl">
          <Link to="/provider/profile">Edit Profile</Link>
        </Button>
      </Card>
    </div>
  );
}
