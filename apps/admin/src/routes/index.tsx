import { createFileRoute, useNavigate } from "@tanstack/react-router";
import { useState, useEffect } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { useAuth } from "@/providers/auth";
import { toast } from "sonner";
import { consumeAdminDenialReason, clearAdminDenialReason } from "@/lib/adminAccess";

function LoginPage() {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [submitting, setSubmitting] = useState(false);
  const [deniedMessage, setDeniedMessage] = useState<string | null>(null);
  const {
    signIn,
    user,
    isAdmin,
    loading: authLoading,
    adminCheckLoading,
    accessDeniedReason,
    clearAccessDenied,
    verifyAdmin,
  } = useAuth();
  const navigate = useNavigate();

  // Preserve denial reason across full-page redirects (e.g. guarded route -> /)
  useEffect(() => {
    const stored = consumeAdminDenialReason();
    if (stored) {
      setDeniedMessage(stored);
    }
  }, []);

  useEffect(() => {
    if (accessDeniedReason) {
      setDeniedMessage(accessDeniedReason);
    }
  }, [accessDeniedReason]);

  // Verify any already-authenticated session (and fail closed for non-admin/missing/error)
  useEffect(() => {
    if (!authLoading && user && !isAdmin) {
      void verifyAdmin(user.id, { force: true, reason: "initial" });
    }
  }, [authLoading, isAdmin, user, verifyAdmin]);

  // Redirect already-authenticated administrators
  useEffect(() => {
    if (!authLoading && isAdmin) {
      clearAdminDenialReason();
      navigate({ to: "/dashboard" });
    }
  }, [isAdmin, authLoading, navigate]);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setSubmitting(true);
    setDeniedMessage(null);
    clearAdminDenialReason();
    clearAccessDenied();

    try {
      const result = await signIn(email, password);
      if (result.error) {
        toast.error(result.error.message);
        return;
      }
      if (!result.authorized) {
        const reason =
          result.reason ?? "Access denied. This portal is restricted to administrators.";
        // Display authoritative reason; consume stored copy so it does not reappear later.
        setDeniedMessage(reason);
        consumeAdminDenialReason();
        return;
      }
      clearAdminDenialReason();
      toast.success("Welcome back, Admin! 👋");
      navigate({ to: "/dashboard" });
    } catch {
      toast.error("Login failed");
    } finally {
      setSubmitting(false);
    }
  };

  // While verifying an existing session/role, avoid flashing the form or dashboard
  if (authLoading || adminCheckLoading || (user && !isAdmin)) {
    return (
      <div className="min-h-screen flex items-center justify-center bg-background">
        <div className="text-center">
          <div className="inline-block w-8 h-8 border-4 border-primary/30 border-t-primary rounded-full animate-spin mb-4" />
          <p className="text-sm text-muted-foreground">Verifying access...</p>
        </div>
      </div>
    );
  }

  if (isAdmin) {
    return null;
  }

  return (
    <div className="min-h-screen bg-background relative overflow-hidden">
      {/* Background Pattern */}
      <div
        className="absolute inset-0 opacity-5"
        style={{
          backgroundImage: `url("data:image/svg+xml,%3Csvg width='60' height='60' viewBox='0 0 60 60' xmlns='http://www.w3.org/2000/svg'%3E%3Cg fill='none' fill-rule='evenodd'%3E%3Cg fill='%239C92AC' fill-opacity='0.1'%3E%3Ccircle cx='30' cy='30' r='1.5'/%3E%3C/g%3E%3C/g%3E%3C/svg%3E")`,
        }}
      />

      {/* Gradient Overlay */}
      <div
        className="absolute inset-0"
        style={{
          background:
            "linear-gradient(135deg, oklch(0.98 0.01 240) 0%, oklch(0.96 0.02 250) 100%)",
        }}
      />

      <div className="relative z-10 flex items-center justify-center min-h-screen px-4">
        <div className="w-full max-w-md">
          {/* Logo/Branding */}
          <div className="text-center mb-8">
            <div className="inline-flex items-center justify-center h-16 w-16 rounded-2xl mb-4 shadow-[var(--shadow-glow)]">
              <div
                className="h-12 w-12 rounded-xl flex items-center justify-center text-primary-foreground font-bold text-xl"
                style={{ background: "var(--gradient-primary)" }}
              >
                B
              </div>
            </div>
            <h1 className="text-4xl font-serif font-semibold tracking-tight text-foreground mb-2">
              BMe
            </h1>
            <p className="text-sm uppercase tracking-widest text-muted-foreground">Admin Portal</p>
          </div>

          {/* Login Form */}
          <div
            className="rounded-2xl p-8 shadow-[var(--shadow-elegant)] border border-border/60"
            style={{ background: "oklch(1 0 0 / 0.8)" }}
          >
            <div className="text-center mb-6">
              <h2 className="text-2xl font-serif font-semibold text-foreground mb-2">
                Welcome back
              </h2>
              <p className="text-sm text-muted-foreground">
                Sign in to manage your beauty services platform
              </p>
            </div>

            {deniedMessage ? (
              <div
                className="mb-5 rounded-xl border border-destructive/30 bg-destructive/10 px-4 py-3 text-sm text-destructive"
                role="alert"
              >
                {deniedMessage}
              </div>
            ) : null}

            <form onSubmit={handleSubmit} className="space-y-5">
              <div className="space-y-2">
                <Label htmlFor="email" className="text-sm font-medium text-foreground">
                  Email address
                </Label>
                <Input
                  id="email"
                  type="email"
                  placeholder="admin@bme.com"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  required
                  className="h-11 rounded-xl bg-muted/60 border-transparent focus:border-primary/50 transition-colors"
                />
              </div>

              <div className="space-y-2">
                <Label htmlFor="password" className="text-sm font-medium text-foreground">
                  Password
                </Label>
                <Input
                  id="password"
                  type="password"
                  placeholder="Enter your password"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  required
                  className="h-11 rounded-xl bg-muted/60 border-transparent focus:border-primary/50 transition-colors"
                />
              </div>

              <Button
                type="submit"
                disabled={submitting || authLoading}
                className="w-full h-11 rounded-xl text-primary-foreground font-medium shadow-[var(--shadow-soft)] hover:shadow-[var(--shadow-elegant)] transition-all duration-200"
                style={{ background: "var(--gradient-primary)" }}
              >
                {submitting ? (
                  <div className="flex items-center gap-2">
                    <div className="w-4 h-4 border-2 border-primary-foreground/30 border-t-primary-foreground rounded-full animate-spin" />
                    Signing in...
                  </div>
                ) : (
                  "Sign In"
                )}
              </Button>
            </form>

            {/* Footer */}
            <div className="mt-6 text-center">
              <p className="text-xs text-muted-foreground">
                Secure admin access • BMe Beauty Services
              </p>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}

export const Route = createFileRoute("/")({
  component: LoginPage,
});
