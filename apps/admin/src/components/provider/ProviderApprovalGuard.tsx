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
      navigate({ to: "/provider/login" });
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
        console.log("[APPROVAL_GUARD] Checking approval for user:", user.id);

        const { data: profile } = await supabase
          .from("service_providers")
          .select("approval_status, provider_user_id, business_name")
          .eq("provider_user_id", user.id)
          .maybeSingle();

        console.log("[APPROVAL_GUARD] Profile query result:", profile);
        console.log("[APPROVAL_GUARD] Profile found:", !!profile);

        if (!profile) {
          toast.error("Your provider profile could not be found.");
          console.log("[APPROVAL_GUARD] No profile, redirecting to /provider/register");
          navigate({ to: "/provider/register" });
          return;
        }

        const status = profile.approval_status as string;
        console.log("[APPROVAL_GUARD] approval_status:", status);

        if (status === "approved") {
          console.log("[APPROVAL_GUARD] Approved, rendering children");
          return;
        } else if (status === "rejected") {
          toast.error("Your provider account has been rejected.");
          console.log("[APPROVAL_GUARD] Rejected, redirecting to /provider/rejected");
          navigate({ to: "/provider/rejected" });
        } else if (status === "suspended") {
          toast.error("Your account has been suspended.");
          console.log("[APPROVAL_GUARD] Suspended, redirecting to /provider/suspended");
          navigate({ to: "/provider/suspended" });
        } else {
          toast.info("Your account is pending admin approval.");
          console.log("[APPROVAL_GUARD] Pending, redirecting to /provider/pending-approval");
          navigate({ to: "/provider/pending-approval" });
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
