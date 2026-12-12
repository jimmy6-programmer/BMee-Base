import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { useAuth } from "@/providers/auth";
import { ProviderShell } from "@/components/provider/ProviderShell";
import { ProviderAuthGuard } from "@/components/provider/ProviderAuthGuard";
import { ProviderApprovalGuard } from "@/components/provider/ProviderApprovalGuard";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Label } from "@/components/ui/label";
import { Input } from "@/components/ui/input";
import { Button } from "@/components/ui/button";
import { Settings as SettingsIcon } from "lucide-react";
import { toast } from "sonner";

function ProviderSettingsPage() {
  const { user, signOut } = useAuth();
  const [notifications, setNotifications] = useState(true);
  const [loading, setLoading] = useState(false);

  async function handleSave() {
    setLoading(true);
    try {
      toast.success("Settings saved");
    } finally {
      setLoading(false);
    }
  }

  return (
    <div className="space-y-6">
      <h1 className="text-2xl font-serif font-semibold text-foreground">Settings</h1>
      <p className="text-sm text-muted-foreground">Configure your provider portal settings.</p>
      <Card>
        <CardHeader>
          <CardTitle className="flex items-center gap-2">
            <SettingsIcon className="h-4 w-4" />
            General Settings
          </CardTitle>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="flex items-center justify-between">
            <div>
              <Label>Email Notifications</Label>
              <p className="text-xs text-muted-foreground">
                Receive notifications about bookings and approvals.
              </p>
            </div>
            <Button variant="outline" size="sm" onClick={() => setNotifications(!notifications)}>
              {notifications ? "Enabled" : "Disabled"}
            </Button>
          </div>
          <Button onClick={handleSave} disabled={loading} className="rounded-xl">
            {loading ? "Saving..." : "Save Settings"}
          </Button>
        </CardContent>
      </Card>
    </div>
  );
}

function ProviderSettingsRoute() {
  return (
    <ProviderAuthGuard>
      <ProviderApprovalGuard>
        <ProviderShell>
          <ProviderSettingsPage />
        </ProviderShell>
      </ProviderApprovalGuard>
    </ProviderAuthGuard>
  );
}

export const Route = createFileRoute("/provider/settings")({
  component: ProviderSettingsRoute,
});
