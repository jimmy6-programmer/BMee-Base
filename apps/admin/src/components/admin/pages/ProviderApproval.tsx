import { useState, useEffect } from "react";
import { PageHeader, StatusPill } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { TableShell } from "@/components/admin/DataTable";
import { FormDialog, Field } from "@/components/admin/FormDialog";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { CheckCircle2, XCircle, Eye, FileText, MessageSquare } from "lucide-react";
import { supabase } from "@project/supabase/client";
import { toast } from "sonner";
import { useAuth } from "@/providers/auth";

interface PendingProvider {
  id: string;
  business_name: string;
  provider_name: string;
  description: string;
  category: string;
  location: string;
  country: string;
  phone: string;
  approval_status: string;
  created_at: string;
  provider_claim_used_at?: string | null;
  approved_at?: string | null;
  rejected_at?: string | null;
  rejection_reason?: string | null;
  profile_photo_url?: string;
  national_id?: string;
  business_registration?: string;
  tax_number?: string;
}

export function ProviderApprovalPage() {
  const { user } = useAuth();
  const [providers, setProviders] = useState<PendingProvider[]>([]);
  const [loading, setLoading] = useState(true);
  const [selectedProvider, setSelectedProvider] = useState<PendingProvider | null>(null);
  const [isViewDialogOpen, setIsViewDialogOpen] = useState(false);
  const [rejectionReason, setRejectionReason] = useState("");

  useEffect(() => {
    fetchPendingProviders();
  }, []);

  const fetchPendingProviders = async () => {
    try {
      setLoading(true);
      const { data, error } = await supabase
        .from("service_providers")
        .select("*")
        .eq("approval_status", "pending")
        .order("created_at", { ascending: false });

      if (error) throw error;
      setProviders((data || []) as PendingProvider[]);
    } catch (err) {
      console.error("Error fetching pending providers:", err);
      toast.error("Failed to load pending providers");
    } finally {
      setLoading(false);
    }
  };

  const handleApprove = async (providerId: string) => {
    try {
      const { error } = await supabase
        .from("service_providers")
        .update({
          approval_status: "approved",
          approved_at: new Date().toISOString(),
          rejection_reason: null,
        })
        .eq("id", providerId);

      if (error) throw error;
      toast.success("Provider approved");
      await fetchPendingProviders();
    } catch (err) {
      console.error("Error approving provider:", err);
      toast.error("Failed to approve provider");
    }
  };

  const handleReject = async (providerId: string, reason: string) => {
    try {
      const { error } = await supabase
        .from("service_providers")
        .update({
          approval_status: "rejected",
          rejected_at: new Date().toISOString(),
          rejection_reason: reason || "No reason provided",
        })
        .eq("id", providerId);

      if (error) throw error;
      toast.success("Provider rejected");
      setRejectionReason("");
      await fetchPendingProviders();
    } catch (err) {
      console.error("Error rejecting provider:", err);
      toast.error("Failed to reject provider");
    }
  };

  const handleViewDocuments = (provider: PendingProvider) => {
    setSelectedProvider(provider);
    setIsViewDialogOpen(true);
  };

  return (
    <div className="space-y-6">
      <PageHeader
        title="Pending Providers"
        subtitle="Review and approve new provider registrations."
      />

      {loading ? (
        <div className="flex items-center justify-center py-12">
          <div className="text-center">
            <div className="inline-block w-8 h-8 border-4 border-primary/30 border-t-primary rounded-full animate-spin mb-4" />
            <p className="text-sm text-muted-foreground">Loading providers...</p>
          </div>
        </div>
      ) : providers.length === 0 ? (
        <Card className="p-12 rounded-2xl border-border/60 text-center">
          <CheckCircle2 className="h-12 w-12 text-success mx-auto mb-4" />
          <h3 className="text-lg font-semibold mb-2">All caught up</h3>
          <p className="text-sm text-muted-foreground">No pending providers to review.</p>
        </Card>
      ) : (
        <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4">
          {providers.map((p) => (
            <Card
              key={p.id}
              className="p-5 rounded-2xl border-border/60 shadow-[var(--shadow-soft)]"
            >
              <div className="flex items-start gap-4">
                <Avatar className="h-14 w-14 ring-2 ring-primary/15">
                  <AvatarFallback className="bg-accent text-accent-foreground font-semibold">
                    {p.business_name
                      ?.split(" ")
                      .map((n) => n[0])
                      .join("") || "P"}
                  </AvatarFallback>
                </Avatar>
                <div className="flex-1 min-w-0">
                  <div className="font-semibold truncate">{p.business_name}</div>
                  <div className="text-xs text-muted-foreground">
                    {p.provider_name || p.business_name}
                  </div>
                  <div className="flex items-center gap-3 mt-2 text-xs">
                    <span className="text-muted-foreground">{p.country}</span>
                    <span className="text-muted-foreground">{p.phone || "No phone"}</span>
                  </div>
                </div>
              </div>
              <div className="mt-4 pt-4 border-t border-border flex items-center gap-2">
                <Button
                  size="sm"
                  variant="outline"
                  className="rounded-xl flex-1"
                  onClick={() => handleViewDocuments(p)}
                >
                  <FileText className="h-3.5 w-3.5 mr-1" />
                  Documents
                </Button>
                <Button
                  size="sm"
                  className="rounded-xl bg-success text-primary-foreground hover:bg-success/90"
                  onClick={() => handleApprove(p.id)}
                >
                  <CheckCircle2 className="h-3.5 w-3.5" />
                </Button>
                <Button
                  size="sm"
                  variant="outline"
                  className="rounded-xl text-destructive border-destructive/30"
                  onClick={() => handleReject(p.id, rejectionReason)}
                >
                  <XCircle className="h-3.5 w-3.5" />
                </Button>
              </div>
            </Card>
          ))}
        </div>
      )}

      {selectedProvider && (
        <FormDialog
          open={isViewDialogOpen}
          onOpenChange={(open) => {
            setIsViewDialogOpen(open);
            if (!open) setSelectedProvider(null);
          }}
          trigger={<div />}
          title="Provider Documents"
          description={selectedProvider.business_name}
          submitLabel="Close"
          onSubmit={async () => {}}
        >
          <div className="space-y-4">
            <div className="grid grid-cols-2 gap-3">
              <div>
                <Label className="text-xs font-medium text-muted-foreground">Business Name</Label>
                <p className="text-sm">{selectedProvider.business_name}</p>
              </div>
              <div>
                <Label className="text-xs font-medium text-muted-foreground">Provider Name</Label>
                <p className="text-sm">{selectedProvider.provider_name || "-"}</p>
              </div>
            </div>
            <div className="grid grid-cols-2 gap-3">
              <div>
                <Label className="text-xs font-medium text-muted-foreground">Country</Label>
                <p className="text-sm">{selectedProvider.country}</p>
              </div>
              <div>
                <Label className="text-xs font-medium text-muted-foreground">Phone</Label>
                <p className="text-sm">{selectedProvider.phone || "-"}</p>
              </div>
            </div>
            <div>
              <Label className="text-xs font-medium text-muted-foreground">Description</Label>
              <p className="text-sm">{selectedProvider.description || "-"}</p>
            </div>
            <div className="grid grid-cols-2 gap-3">
              <div>
                <Label className="text-xs font-medium text-muted-foreground">National ID</Label>
                <p className="text-sm">{selectedProvider.national_id || "-"}</p>
              </div>
              <div>
                <Label className="text-xs font-medium text-muted-foreground">
                  Business Registration
                </Label>
                <p className="text-sm">{selectedProvider.business_registration || "-"}</p>
              </div>
            </div>
            <div>
              <Label className="text-xs font-medium text-muted-foreground">Tax Number</Label>
              <p className="text-sm">{selectedProvider.tax_number || "-"}</p>
            </div>
            <div>
              <Label className="text-xs font-medium text-muted-foreground">Rejection Reason</Label>
              <Textarea
                value={rejectionReason}
                onChange={(e) => setRejectionReason(e.target.value)}
                placeholder="Enter reason for rejection..."
                className="rounded-xl min-h-[60px]"
              />
            </div>
          </div>
        </FormDialog>
      )}
    </div>
  );
}
