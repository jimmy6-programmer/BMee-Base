import { createFileRoute, Link } from "@tanstack/react-router";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Mail, ArrowRight } from "lucide-react";

function ProviderRegisterPage() {
  return (
    <div className="min-h-screen bg-background relative overflow-hidden flex items-center justify-center px-4">
      <div className="w-full max-w-lg">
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
            Claim your provider account using the invitation link sent to you by the administrator.
          </p>
        </div>

        <Card className="border-border/60" style={{ background: "oklch(1 0 0 / 0.8)" }}>
          <CardHeader>
            <CardTitle className="text-xl font-serif">How to get started</CardTitle>
          </CardHeader>
          <CardContent className="space-y-4">
            <div className="flex items-start gap-3">
              <div className="inline-flex items-center justify-center h-8 w-8 rounded-lg bg-primary/10 text-primary shrink-0">
                <span className="text-sm font-bold">1</span>
              </div>
              <div>
                <p className="text-sm font-medium text-foreground">Receive invitation</p>
                <p className="text-xs text-muted-foreground">
                  Your administrator will send you a secure claim link via email or message.
                </p>
              </div>
            </div>
            <div className="flex items-start gap-3">
              <div className="inline-flex items-center justify-center h-8 w-8 rounded-lg bg-primary/10 text-primary shrink-0">
                <span className="text-sm font-bold">2</span>
              </div>
              <div>
                <p className="text-sm font-medium text-foreground">Open the link</p>
                <p className="text-xs text-muted-foreground">
                  Click the invitation link to open the provider claim page.
                </p>
              </div>
            </div>
            <div className="flex items-start gap-3">
              <div className="inline-flex items-center justify-center h-8 w-8 rounded-lg bg-primary/10 text-primary shrink-0">
                <span className="text-sm font-bold">3</span>
              </div>
              <div>
                <p className="text-sm font-medium text-foreground">Create your password</p>
                <p className="text-xs text-muted-foreground">
                  Set your account password and gain access to the Provider Portal.
                </p>
              </div>
            </div>

            <div className="bg-muted/60 rounded-xl p-4 mt-4">
              <div className="flex items-center gap-2 mb-2">
                <Mail className="h-4 w-4 text-primary" />
                <p className="text-sm font-medium text-foreground">Have an invitation link?</p>
              </div>
              <p className="text-xs text-muted-foreground mb-3">
                If you received a claim link from your administrator, click below to proceed.
              </p>
              <Button asChild className="w-full rounded-xl">
                <Link to="/provider/login">
                  I have a claim link
                  <ArrowRight className="h-4 w-4 ml-2" />
                </Link>
              </Button>
            </div>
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

export const Route = createFileRoute("/provider/register")({
  component: ProviderRegisterPage,
});
