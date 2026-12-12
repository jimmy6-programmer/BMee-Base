import { ReactNode, useEffect, useState } from "react";
import { useAuth } from "@/providers/auth";
import { useNavigate } from "@tanstack/react-router";
import { Loader2 } from "lucide-react";
import { supabase } from "@project/supabase/client";
import { toast } from "sonner";

export function ProviderAuthGuard({ children }: { children: ReactNode }) {
  const { user, loading } = useAuth();
  const navigate = useNavigate();

  useEffect(() => {
    if (!loading && !user) {
      console.log("[AUTH_GUARD] No authenticated user, redirecting to /provider/login");
      navigate({ to: "/provider/login" });
    } else if (!loading && user) {
      console.log("[AUTH_GUARD] Authenticated user:", user.id);
    }
  }, [user, loading, navigate]);

  if (loading) {
    return (
      <div className="min-h-screen flex items-center justify-center bg-background">
        <div className="text-center">
          <Loader2 className="w-8 h-8 animate-spin mx-auto mb-4 text-primary" />
          <p className="text-sm text-muted-foreground">Loading...</p>
        </div>
      </div>
    );
  }

  if (!user) {
    return null;
  }

  return <>{children}</>;
}

export function ProviderApprovalGuard({ children }: { children: ReactNode }) {
  const { user, loading } = useAuth();
  const navigate = useNavigate();

  useEffect(() => {
    if (!loading && user) {
      const checkApproval = async () => {
        const { data: profile } = await supabase
          .from("service_providers")
          .select("approval_status")
          .eq("provider_user_id", user.id)
          .maybeSingle();

        if (profile) {
          const status = profile.approval_status as string;
          if (status === "approved") {
            return;
          } else if (status === "rejected") {
            toast.error("Your provider account has been rejected.");
            await supabase.auth.signOut();
            navigate({ to: "/provider/login" });
          } else if (status === "suspended") {
            toast.error("Your account has been suspended.");
            await supabase.auth.signOut();
            navigate({ to: "/provider/login" });
          } else {
            toast.info("Your account is pending admin approval.");
            navigate({ to: "/provider/dashboard" });
          }
        }
      };
      checkApproval();
    }
  }, [user, loading, navigate]);

  if (loading) {
    return (
      <div className="min-h-screen flex items-center justify-center bg-background">
        <Loader2 className="w-8 h-8 animate-spin text-primary" />
      </div>
    );
  }

  return <>{children}</>;
}
