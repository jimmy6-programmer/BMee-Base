import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Label } from "@/components/ui/label";
import { Input } from "@/components/ui/input";
import { Button } from "@/components/ui/button";
import { Loader2, CheckCircle2 } from "lucide-react";
import { Link, useNavigate, useSearch, createFileRoute } from "@tanstack/react-router";
import { useState, useEffect } from "react";
import { supabase } from "@project/supabase/client";
import { toast } from "sonner";

type ProviderClaimInvitation = {
  business_name: string;
  provider_name: string | null;
  is_claimed: boolean;
};

function isProviderClaimInvitation(value: unknown): value is ProviderClaimInvitation {
  return (
    typeof value === "object" &&
    value !== null &&
    "business_name" in value &&
    typeof value.business_name === "string" &&
    "provider_name" in value &&
    (typeof value.provider_name === "string" || value.provider_name === null) &&
    "is_claimed" in value &&
    typeof value.is_claimed === "boolean"
  );
}

function ProviderClaimPage() {
  const navigate = useNavigate();
  const search = useSearch({ from: "/provider/claim" });
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [loading, setLoading] = useState(false);
  const [validating, setValidating] = useState(true);
  const [provider, setProvider] = useState<ProviderClaimInvitation | null>(null);
  const [error, setError] = useState<string | null>(null);

  const claimToken = search.token || "";

  useEffect(() => {
    const validateToken = async () => {
      if (!claimToken) {
        setError("Missing claim token. Please use the link from your invitation.");
        setValidating(false);
        return;
      }

      const { data, error } = await supabase
        .rpc("validate_provider_claim_invitation", {
          p_claim_token: claimToken,
        })
        .maybeSingle();

      if (error || !isProviderClaimInvitation(data)) {
        setError("Invalid or expired invitation link. Please contact the administrator.");
      } else if (data.is_claimed) {
        setError("This provider has already been claimed. Please sign in instead.");
      } else {
        setProvider(data);
      }
      setValidating(false);
    };

    validateToken();
  }, [claimToken]);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);

    if (!claimToken) {
      setError("Missing claim token.");
      return;
    }

    if (!email || !password || !confirmPassword) {
      setError("Please fill in all fields.");
      return;
    }

    if (password.length < 6) {
      setError("Password must be at least 6 characters.");
      return;
    }

    if (password !== confirmPassword) {
      setError("Passwords do not match.");
      return;
    }

    setLoading(true);

    try {
      const { data: authData, error: authError } = await supabase.auth.signUp({
        email,
        password,
        options: {
          data: {
            full_name: provider?.provider_name || provider?.business_name,
            role: "provider",
          },
        },
      });

      if (authError) {
        if (authError.message.includes("already registered")) {
          setError("This email is already registered. Please sign in instead.");
        } else {
          setError(authError.message);
        }
        setLoading(false);
        return;
      }

      if (!authData.user) {
        setError("Failed to create account. Please try again.");
        setLoading(false);
        return;
      }

      console.log("[CLAIM] Auth user created:", authData.user.id);

      const { data, error } = await supabase
        .from("service_providers")
        .update({
          provider_user_id: authData.user.id,
          provider_claim_used_at: new Date().toISOString(),
        })
        .eq("provider_claim_token", claimToken)
        .is("provider_claim_used_at", null)
        .select()
        .single();

      console.log("[CLAIM] UPDATE response:", { data, error });

      if (error) {
        console.error("[CLAIM] UPDATE error:", error);
        setError(`Failed to claim provider account: ${error.message}`);
        setLoading(false);
        return;
      }

      if (!data) {
        console.error("[CLAIM] UPDATE returned no data");
        setError(
          "Failed to claim provider account. The invitation may have been used already or expired.",
        );
        setLoading(false);
        return;
      }

      const userIdMatch = data.provider_user_id === authData.user.id;
      const claimedMatch = data.provider_claim_used_at !== null;

      console.log("[CLAIM] Verification checks:", {
        userIdMatch,
        claimedMatch,
        approval_status: data.approval_status,
        provider_user_id: data.provider_user_id,
        provider_claim_used_at: data.provider_claim_used_at,
      });

      if (!userIdMatch || !claimedMatch) {
        console.error("[CLAIM] Verification failed - data mismatch");
        setError(
          "Failed to verify provider claim. The provider_user_id or provider_claim_used_at was not set correctly. Please contact support.",
        );
        setLoading(false);
        return;
      }

      console.log("[CLAIM] Claim verified successfully, redirecting to success");
      navigate({ to: "/provider/claim-success" });
    } catch (err) {
      console.error("[CLAIM] Unexpected error:", err);
      setError("An unexpected error occurred. Please try again.");
    } finally {
      setLoading(false);
    }
  };

  if (validating) {
    return (
      <div className="min-h-screen bg-background flex items-center justify-center px-4">
        <div className="text-center">
          <Loader2 className="w-8 h-8 animate-spin text-primary mx-auto mb-4" />
          <p className="text-sm text-muted-foreground">Validating invitation...</p>
        </div>
      </div>
    );
  }

  if (error || !provider) {
    return (
      <div className="min-h-screen bg-background flex items-center justify-center px-4">
        <Card className="w-full max-w-md border-border/60">
          <CardContent className="pt-6">
            <div className="text-center">
              <div className="inline-flex items-center justify-center h-12 w-12 rounded-xl bg-destructive/10 text-destructive mb-4">
                <CheckCircle2 className="h-6 w-6" />
              </div>
              <h1 className="text-2xl font-serif font-semibold text-foreground mb-2">
                Invalid Invitation
              </h1>
              <p className="text-sm text-muted-foreground mb-4">
                {error || "This invitation link is invalid or has expired."}
              </p>
              <Button asChild className="rounded-xl">
                <Link to="/provider/login">Go to Login</Link>
              </Button>
            </div>
          </CardContent>
        </Card>
      </div>
    );
  }

  return (
    <div className="min-h-screen bg-background flex items-center justify-center px-4">
      <div className="w-full max-w-md">
        <div className="text-center mb-8">
          <div
            className="inline-flex items-center justify-center h-16 w-16 rounded-2xl mb-4"
            style={{ background: "var(--gradient-primary)", boxShadow: "var(--shadow-glow)" }}
          >
            <span className="text-primary-foreground font-bold text-2xl">P</span>
          </div>
          <h1 className="text-3xl font-serif font-semibold tracking-tight text-foreground mb-2">
            Claim Your Provider Account
          </h1>
          <p className="text-sm text-muted-foreground">
            You are claiming <strong>{provider.business_name}</strong>
          </p>
        </div>

        <Card className="border-border/60" style={{ background: "oklch(1 0 0 / 0.8)" }}>
          <CardHeader>
            <CardTitle className="text-xl font-serif">Create your account</CardTitle>
          </CardHeader>
          <CardContent>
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
                  placeholder="provider@example.com"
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
                  minLength={6}
                />
              </div>
              <div className="space-y-2">
                <Label htmlFor="confirmPassword">Confirm Password</Label>
                <Input
                  id="confirmPassword"
                  type="password"
                  value={confirmPassword}
                  onChange={(e) => setConfirmPassword(e.target.value)}
                  required
                  className="h-11 rounded-xl"
                />
              </div>
              {error && <p className="text-sm text-destructive">{error}</p>}
              <Button
                type="submit"
                disabled={loading}
                className="w-full h-11 rounded-xl text-primary-foreground font-medium"
                style={{ background: "var(--gradient-primary)" }}
              >
                {loading ? (
                  <div className="flex items-center gap-2">
                    <Loader2 className="w-4 h-4 animate-spin" />
                    Claiming account...
                  </div>
                ) : (
                  "Claim Account"
                )}
              </Button>
            </form>
          </CardContent>
        </Card>

        <div className="mt-6 text-center">
          <p className="text-sm text-muted-foreground">
            Already have an account?{" "}
            <Link to="/provider/login" className="text-primary font-medium hover:underline">
              Sign in
            </Link>
          </p>
        </div>
      </div>
    </div>
  );
}

export const Route = createFileRoute("/provider/claim")({
  validateSearch: (search: Record<string, unknown>) => {
    return {
      token: (search.token as string) || "",
    };
  },
  component: ProviderClaimPage,
});
