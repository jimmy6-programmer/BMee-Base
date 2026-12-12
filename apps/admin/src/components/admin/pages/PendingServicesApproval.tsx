import { useState, useEffect } from "react";
import { PageHeader, StatusPill } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { TableShell } from "@/components/admin/DataTable";
import { FormDialog, Field } from "@/components/admin/FormDialog";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { CheckCircle2, XCircle, Eye } from "lucide-react";
import { supabase } from "@project/supabase/client";
import { toast } from "sonner";

interface PendingService {
  id: string;
  title: string;
  description?: string;
  category_id?: string;
  category?: { id: string; name: string };
  duration_minutes: number;
  image_url?: string;
  approval_status: string;
  provider_name: string;
  provider_id: string;
  created_at: string;
}

export function PendingServicesApprovalPage() {
  const [services, setServices] = useState<PendingService[]>([]);
  const [loading, setLoading] = useState(true);
  const [isViewDialogOpen, setIsViewDialogOpen] = useState(false);
  const [selectedService, setSelectedService] = useState<PendingService | null>(null);
  const [rejectionReason, setRejectionReason] = useState("");

  useEffect(() => {
    fetchPendingServices();
  }, []);

  const fetchPendingServices = async () => {
    try {
      setLoading(true);
      const { data, error } = await supabase
        .from("services")
        .select("*, categories(id, name), service_providers(business_name, id)")
        .eq("approval_status", "pending")
        .order("created_at", { ascending: false });

      if (error) throw error;

      setServices(
        (data || []).map(
          (s: {
            id: string;
            title: string;
            description?: string;
            category_id?: string;
            categories?: { id: string; name: string };
            duration_minutes: number;
            image_url?: string;
            approval_status: string;
            service_providers?: { business_name?: string; id: string };
            created_at: string;
          }) => ({
            id: s.id,
            title: s.title,
            description: s.description,
            category_id: s.category_id,
            category: s.categories,
            duration_minutes: s.duration_minutes,
            image_url: s.image_url,
            approval_status: s.approval_status,
            provider_name: s.service_providers?.business_name || "Unknown",
            provider_id: s.service_providers?.id || "",
            created_at: s.created_at,
          }),
        ),
      );
    } catch (err) {
      console.error("Error fetching pending services:", err);
      toast.error("Failed to load pending services");
    } finally {
      setLoading(false);
    }
  };

  const handleApprove = async (serviceId: string) => {
    try {
      const { error } = await supabase
        .from("services")
        .update({ approval_status: "approved" })
        .eq("id", serviceId);

      if (error) throw error;
      toast.success("Service approved");
      await fetchPendingServices();
    } catch (err) {
      console.error("Error approving service:", err);
      toast.error("Failed to approve service");
    }
  };

  const handleReject = async (serviceId: string, reason: string) => {
    try {
      const { error } = await supabase
        .from("services")
        .update({ approval_status: "rejected" })
        .eq("id", serviceId);

      if (error) throw error;
      toast.success("Service rejected");
      setRejectionReason("");
      await fetchPendingServices();
    } catch (err) {
      console.error("Error rejecting service:", err);
      toast.error("Failed to reject service");
    }
  };

  return (
    <div className="space-y-6">
      <PageHeader
        title="Pending Services"
        subtitle="Review and approve service listings from providers."
      />

      {loading ? (
        <div className="flex items-center justify-center py-12">
          <div className="text-center">
            <div className="inline-block w-8 h-8 border-4 border-primary/30 border-t-primary rounded-full animate-spin mb-4" />
            <p className="text-sm text-muted-foreground">Loading services...</p>
          </div>
        </div>
      ) : services.length === 0 ? (
        <Card className="p-12 rounded-2xl border-border/60 text-center">
          <CheckCircle2 className="h-12 w-12 text-success mx-auto mb-4" />
          <h3 className="text-lg font-semibold mb-2">All caught up</h3>
          <p className="text-sm text-muted-foreground">No pending services to review.</p>
        </Card>
      ) : (
        <TableShell
          title="Pending Services"
          subtitle={`${services.length} service(s) awaiting review`}
          headers={["Title", "Provider", "Category", "Duration", "Status", "Actions"]}
          rows={services.map((s) => [
            <span className="font-medium text-sm">{s.title}</span>,
            <span className="text-sm text-muted-foreground">{s.provider_name}</span>,
            <span className="text-sm">{s.category?.name || s.category_id || "-"}</span>,
            <span className="text-sm">{s.duration_minutes} min</span>,
            <StatusPill
              tone={
                s.approval_status === "approved"
                  ? "success"
                  : s.approval_status === "pending"
                    ? "warning"
                    : s.approval_status === "rejected"
                      ? "danger"
                      : "info"
              }
            >
              {s.approval_status}
            </StatusPill>,
            <div className="flex items-center gap-1">
              <Button
                size="sm"
                variant="outline"
                className="rounded-xl"
                onClick={() => {
                  setSelectedService(s);
                  setIsViewDialogOpen(true);
                }}
              >
                <Eye className="h-3.5 w-3.5 mr-1" />
                View
              </Button>
              <Button
                size="sm"
                className="rounded-xl bg-success text-primary-foreground hover:bg-success/90"
                onClick={() => handleApprove(s.id)}
              >
                <CheckCircle2 className="h-3.5 w-3.5" />
              </Button>
              <Button
                size="sm"
                variant="outline"
                className="rounded-xl text-destructive border-destructive/30"
                onClick={() => handleReject(s.id, rejectionReason)}
              >
                <XCircle className="h-3.5 w-3.5" />
              </Button>
            </div>,
          ])}
        />
      )}

      {selectedService && (
        <FormDialog
          open={isViewDialogOpen}
          onOpenChange={(open) => {
            setIsViewDialogOpen(open);
            if (!open) setSelectedService(null);
          }}
          trigger={<div />}
          title="Service Details"
          description={selectedService.title}
          submitLabel="Close"
          onSubmit={async () => {}}
        >
          <div className="space-y-4">
            <div>
              <Label className="text-xs font-medium text-muted-foreground">Provider</Label>
              <p className="text-sm">{selectedService.provider_name}</p>
            </div>
            <div>
              <Label className="text-xs font-medium text-muted-foreground">Description</Label>
              <p className="text-sm">{selectedService.description || "-"}</p>
            </div>
            <div className="grid grid-cols-2 gap-3">
              <div>
                <Label className="text-xs font-medium text-muted-foreground">Category</Label>
                <p className="text-sm">
                  {selectedService.category?.name || selectedService.category_id || "-"}
                </p>
              </div>
              <div>
                <Label className="text-xs font-medium text-muted-foreground">Duration</Label>
                <p className="text-sm">{selectedService.duration_minutes} min</p>
              </div>
            </div>
            {selectedService.image_url && (
              <div>
                <Label className="text-xs font-medium text-muted-foreground">Image</Label>
                <div className="mt-2">
                  <img
                    src={selectedService.image_url}
                    alt="Service"
                    className="w-32 h-32 rounded object-cover border border-border"
                  />
                </div>
              </div>
            )}
            <div>
              <Label className="text-xs font-medium text-muted-foreground">Status</Label>
              <p className="text-sm capitalize">{selectedService.approval_status}</p>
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
