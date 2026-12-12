import { createFileRoute, Link } from "@tanstack/react-router";
import { useState, useEffect } from "react";
import { useAuth } from "@/providers/auth";
import { useNavigate } from "@tanstack/react-router";
import { toast } from "sonner";
import { Label } from "@/components/ui/label";
import { Input } from "@/components/ui/input";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Loader2, AlertCircle } from "lucide-react";
import { supabase } from "@project/supabase/client";

type ProviderProfile = {
  approval_status: string | null;
  provider_user_id: string | null;
  business_name: string | null;
};

function ProviderLoginPage() {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [loading, setLoading] = useState(false);
  const [checkingProvider, setCheckingProvider] = useState(false);
  const [providerState, setProviderState] = useState<"none" | "no_profile" | "unknown">("none");
  const { user, loading: authLoading, signOut } = useAuth();
  const navigate = useNavigate();

  const routeByStatus = (status: string | null | undefined) => {
    if (status === "approved") {
      navigate({ to: "/provider/dashboard" });
      return true;
    }
    if (status === "pending") {
      navigate({ to: "/provider/pending-approval" });
      return true;
    }
    if (status === "rejected") {
      navigate({ to: "/provider/rejected" });
      return true;
    }
    if (status === "suspended") {
      navigate({ to: "/provider/suspended" });
      return true;
    }
    return false;
  };

  const checkProviderForUser = async (userId: string) => {
    setCheckingProvider(true);
    try {
      const { data: profile, error } = await supabase
        .from("service_providers")
        .select("approval_status, provider_user_id, business_name")
        .eq("provider_user_id", userId)
        .maybeSingle<ProviderProfile>();

      if (error) {
        console.error("[LOGIN] Provider profile lookup failed:", error);
        setProviderState("unknown");
        return;
      }

      if (profile) {
        const routed = routeByStatus(profile.approval_status);
        if (!routed) {
          setProviderState("unknown");
        }
        return;
      }

      setProviderState("no_profile");
    } finally {
      setCheckingProvider(false);
    }
  };

  useEffect(() => {
    if (!authLoading && user) {
      void checkProviderForUser(user.id);
    } else if (!authLoading && !user) {
      setProviderState("none");
    }
  }, [user, authLoading]);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setLoading(true);
    setProviderState("none");

    try {
      const { data, error } = await supabase.auth.signInWithPassword({
        email,
        password,
      });

      if (error) {
        toast.error(error.message);
        return;
      }

      if (data.user) {
        const { data: profile, error: profileError } = await supabase
          .from("service_providers")
          .select("approval_status, provider_user_id, business_name")
          .eq("provider_user_id", data.user.id)
          .maybeSingle<ProviderProfile>();

        if (profileError) {
          toast.error("Unable to verify provider account status. Please try again.");
          setProviderState("unknown");
          return;
        }

        if (profile) {
          const status = profile.approval_status;
          if (status === "approved") {
            toast.success("Welcome back!");
          } else if (status === "pending") {
            toast.info("Your account is pending approval.");
          } else if (status === "rejected") {
            toast.error("Your provider account has been rejected.");
          } else if (status === "suspended") {
            toast.error("Your account has been suspended.");
          }
          const routed = routeByStatus(status);
          if (!routed) setProviderState("unknown");
          return;
        }

        setProviderState("no_profile");
      }
    } catch {
      toast.error("Login failed");
    } finally {
      setLoading(false);
    }
  };

  const handleSignOut = async () => {
    await signOut();
    setProviderState("none");
    toast.success("Signed out");
  };

  const showAccountNotice = !!user && (providerState === "no_profile" || providerState === "unknown");

  return (
    <div className="min-h-screen bg-background relative overflow-hidden flex items-center justify-center px-4">
      <div className="w-full max-w-md">
        <div className="text-center mb-8">
          <div
            className="inline-flex items-center justify-center h-16 w-16 rounded-2xl mb-4"
            style={{ background: "var(--gradient-primary)", boxShadow: "var(--shadow-glow)" }}
          >
            <span className="text-primary-foreground font-bold text-2xl">P</span>
          </div>
          <h1 className="text-3xl font-serif font-semibold tracking-tight text-foreground mb-2">
            Provider Portal
          </h1>
          <p className="text-sm text-muted-foreground">
            Sign in to manage your services and bookings
          </p>
        </div>

        <Card className="border border-border/60" style={{ background: "oklch(1 0 0 / 0.8)" }}>
          <CardHeader>
            <CardTitle className="text-xl font-serif">
              {showAccountNotice ? "Provider access" : "Welcome back"}
            </CardTitle>
          </CardHeader>
          <CardContent>
            {authLoading || checkingProvider ? (
              <div className="flex items-center justify-center py-8">
                <div className="text-center">
                  <Loader2 className="w-6 h-6 animate-spin mx-auto mb-3 text-primary" />
                  <p className="text-sm text-muted-foreground">Checking provider access...</p>
                </div>
              </div>
            ) : showAccountNotice ? (
              <div className="space-y-4">
                <Alert>
                  <AlertCircle className="h-4 w-4" />
                  <AlertDescription>
                    {providerState === "no_profile"
                      ? "You're signed in, but this account does not have a provider profile yet. If you were invited to join a provider team, complete the claim/invitation flow from the link you received while signed in with the invited email. If you need to become a provider, follow the onboarding instructions for your business. Customer accounts cannot access the provider portal."
                      : "You're signed in, but we couldn't confirm your provider access right now. Please try again or sign out and use the correct provider account."}
                  </AlertDescription>
                </Alert>
                <div className="text-sm text-muted-foreground">
                  Signed in as <span className="font-medium text-foreground">{user?.email}</span>
                </div>
                <div className="flex flex-col gap-2">
                  {providerState === "unknown" && (
                    <Button
                      type="button"
                      className="w-full h-11 rounded-xl"
                      onClick={() => user && void checkProviderForUser(user.id)}
                    >
                      Try again
                    </Button>
                  )}
                  <Button type="button" variant="outline" className="w-full h-11 rounded-xl" onClick={handleSignOut}>
                    Sign out
                  </Button>
                  <Link to="/provider/register" className="w-full">
                    <Button type="button" variant="ghost" className="w-full h-11 rounded-xl">
                      View provider onboarding info
                    </Button>
                  </Link>
                </div>
              </div>
            ) : (
              <>
                <form onSubmit={handleSubmit} className="space-y-4">
                  <div className="space-y-2">
                    <Label htmlFor="email">Email Address</Label>
                    <Input
                      id="email"
                      type="email"
                      value={email}
                      onChange={(e) => setEmail(e.target.value)}
                      required
                      className="h-11 rounded-xl"
                      placeholder="provider@beloli.com"
                    />
                  </div>
                  <div className="space-y-2">
                    <Label htmlFor="password">Password</Label>
                    <Input
                      id="password"
                      type="password"
                      value={password}
                      onChange={(e) => setPassword(e.target.value)}
                      required
                      className="h-11 rounded-xl"
                    />
                  </div>
                  <Button
                    type="submit"
                    disabled={loading}
                    className="w-full h-11 rounded-xl text-primary-foreground font-medium"
                    style={{ background: "var(--gradient-primary)" }}
                  >
                    {loading ? (
                      <div className="flex items-center gap-2">
                        <Loader2 className="w-4 h-4 animate-spin" />
                        Signing in...
                      </div>
                    ) : (
                      "Sign In"
                    )}
                  </Button>
                </form>
              </>
            )}
          </CardContent>
        </Card>

        {!showAccountNotice && (
          <div className="mt-6 text-center">
            <p className="text-sm text-muted-foreground">
              Don't have a provider account?{" "}
              <Link to="/provider/register" className="text-primary font-medium hover:underline">
                Register
              </Link>
            </p>
          </div>
        )}
      </div>
    </div>
  );
}

export const Route = createFileRoute("/provider/login")({
  component: ProviderLoginPage,
});
