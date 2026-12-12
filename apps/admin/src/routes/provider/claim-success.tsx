import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { CheckCircle2 } from "lucide-react";
import { Link, createFileRoute } from "@tanstack/react-router";

function ProviderClaimSuccessPage() {
  return (
    <div className="min-h-screen bg-background flex items-center justify-center px-4">
      <Card className="w-full max-w-md border-border/60">
        <CardContent className="pt-6">
          <div className="text-center">
            <div className="inline-flex items-center justify-center h-12 w-12 rounded-xl bg-green-500/10 text-green-600 mb-4">
              <CheckCircle2 className="h-6 w-6" />
            </div>
            <h1 className="text-2xl font-serif font-semibold text-foreground mb-2">
              Account Claimed!
            </h1>
            <p className="text-sm text-muted-foreground mb-4">
              Your provider account has been claimed successfully. Your account is now pending admin
              approval. You will be able to access the dashboard once an admin approves your
              account.
            </p>
            <Button asChild className="rounded-xl">
              <Link to="/provider/pending-approval">Go to Pending Approval</Link>
            </Button>
          </div>
        </CardContent>
      </Card>
    </div>
  );
}

export const Route = createFileRoute("/provider/claim-success")({
  component: ProviderClaimSuccessPage,
});
