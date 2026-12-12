import { createFileRoute } from "@tanstack/react-router";
import { useEffect } from "react";
import { ProviderShell } from "@/components/provider/ProviderShell";
import { ProviderOfferingsPage } from "@/components/provider/pages/ProviderOfferings";
import { useAuth } from "@/providers/auth";
import { useNavigate } from "@tanstack/react-router";

function ProviderOfferingsRoute() {
  const { user, loading } = useAuth();
  const navigate = useNavigate();

  useEffect(() => {
    if (!loading && !user) {
      navigate({ to: "/" });
    }
  }, [user, loading, navigate]);

  if (loading) {
    return (
      <div className="min-h-screen flex items-center justify-center bg-background">
        <div className="text-center">
          <div className="inline-block w-8 h-8 border-4 border-primary/30 border-t-primary rounded-full animate-spin mb-4" />
          <p className="text-sm text-muted-foreground">Loading...</p>
        </div>
      </div>
    );
  }

  if (!user) {
    return null;
  }

  return (
    <ProviderShell>
      <ProviderOfferingsPage />
    </ProviderShell>
  );
}

export const Route = createFileRoute("/provider/service-offerings")({
  component: ProviderOfferingsRoute,
});
