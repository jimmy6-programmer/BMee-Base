import { useState, useEffect } from "react";
import { useAuth } from "@/providers/auth";
import { supabase } from "@project/supabase/client";
import { PageHeader, StatusPill } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { FormDialog, Field } from "@/components/admin/FormDialog";
import { TableShell } from "@/components/admin/DataTable";
import { Textarea } from "@/components/ui/textarea";
import {
  Sparkles,
  Plus,
  Edit,
  Trash2,
  Copy,
  Archive,
  CheckCircle2,
  XCircle,
  Eye,
  Filter,
  Tag,
} from "lucide-react";
import { toast } from "sonner";
import { useNavigate } from "@tanstack/react-router";

type ApprovalStatus = "draft" | "pending" | "approved" | "rejected" | "archived" | "inactive";

interface Category {
  id: string;
  name: string;
}

interface Service {
  id: string;
  title: string;
  description?: string;
  category_id?: string;
  category?: string;
  category_joined?: { id: string; name: string };
  duration_minutes: number;
  image_url?: string;
  is_active: boolean;
  approval_status: ApprovalStatus;
  requirements?: string;
  whats_included?: string;
  whats_excluded?: string;
  cancellation_policy?: string;
  faqs?: string;
  tags?: string[];
  created_at: string;
  updated_at: string;
}

interface ServiceOffering {
  id: string;
  service_id: string;
  provider_id: string;
  price: number;
  currency: string;
  is_available: boolean;
  discount_type: string | null;
  discount_value: number | null;
  promo_code: string | null;
  start_date: string | null;
  end_date: string | null;
  is_discount_active: boolean;
}

export function ProviderServicesPage() {
  const { user } = useAuth();
  const navigate = useNavigate();
  const [services, setServices] = useState<Service[]>([]);
  const [categories, setCategories] = useState<Category[]>([]);
  const [offerings, setOfferings] = useState<ServiceOffering[]>([]);
  const [loading, setLoading] = useState(true);
  const [isAddDialogOpen, setIsAddDialogOpen] = useState(false);
  const [isEditDialogOpen, setIsEditDialogOpen] = useState(false);
  const [editingService, setEditingService] = useState<Service | null>(null);
  const [filterStatus, setFilterStatus] = useState<string>("all");
  const [imageFile, setImageFile] = useState<File | null>(null);

  useEffect(() => {
    fetchServices();
    fetchCategories();
  }, [user]);

  const fetchServices = async () => {
    if (!user) return;
    try {
      setLoading(true);
      const { data: profile } = await supabase
        .from("service_providers")
        .select("id")
        .eq("provider_user_id", user.id)
        .maybeSingle();

      if (!profile) {
        setServices([]);
        setOfferings([]);
        setLoading(false);
        return;
      }

      const providerId = profile.id;

      const { data, error } = await supabase
        .from("services")
        .select("*, categories(id, name)")
        .eq("created_by_provider_id", providerId)
        .order("created_at", { ascending: false });

      if (error) throw error;
      const mapped = (data || []).map(
        (s: {
          id: string;
          title: string;
          description?: string;
          category_id?: string;
          category?: string;
          categories?: { id: string; name: string };
          duration_minutes: number;
          image_url?: string;
          is_active: boolean;
          approval_status: ApprovalStatus;
          requirements?: string;
          whats_included?: string;
          whats_excluded?: string;
          cancellation_policy?: string;
          faqs?: string;
          tags?: string[];
          created_at: string;
          updated_at: string;
        }) => ({
          ...s,
          category_joined: s.categories,
          category: s.category || s.categories?.name || null,
        }),
      );
      setServices(mapped as Service[]);

      const { data: offeringsData, error: offeringsError } = await supabase
        .from("service_provider_services")
        .select("*")
        .eq("provider_id", providerId);

      if (offeringsError) throw offeringsError;
      setOfferings(offeringsData || []);
    } catch (err) {
      console.error("Error fetching services:", err);
      toast.error("Failed to load services");
    } finally {
      setLoading(false);
    }
  };

  const getOfferingForService = (serviceId: string) => {
    return offerings.find((o) => o.service_id === serviceId);
  };

  const handleCreateOffering = (serviceId: string) => {
    navigate({ to: "/provider/service-offerings", search: { serviceId } });
  };

  const fetchCategories = async () => {
    try {
      const { data, error } = await supabase
        .from("categories")
        .select("id, name")
        .eq("is_active", true)
        .order("name");

      if (error) {
        console.error("Error fetching categories:", error);
      } else {
        setCategories(data || []);
      }
    } catch (err) {
      console.error("Unexpected error fetching categories:", err);
    }
  };

  const handleSubmit = async (formData: FormData) => {
    if (!user) return;
    try {
      const { data: profile } = await supabase
        .from("service_providers")
        .select("id")
        .eq("provider_user_id", user.id)
        .maybeSingle();

      if (!profile) {
        toast.error("Provider profile not found");
        return;
      }

      let imageUrl = "";
      if (imageFile) {
        const fileExt = imageFile.name.split(".").pop();
        const fileName = `service-${Date.now()}.${fileExt}`;
        const { data: uploadData, error: uploadError } = await supabase.storage
          .from("service-images")
          .upload(fileName, imageFile);
        if (uploadError) throw uploadError;
        imageUrl = supabase.storage.from("service-images").getPublicUrl(fileName).data.publicUrl;
      }

      const selectedCategoryId = (formData.get("category_id") as string) || null;
      const selectedCategory = categories.find((c) => c.id === selectedCategoryId);

      const serviceData = {
        title: formData.get("title") as string,
        description: (formData.get("description") as string) || "",
        category_id: selectedCategoryId,
        category: selectedCategory?.name || null,
        duration_minutes: parseInt((formData.get("duration_minutes") as string) || "60"),
        approval_status: "pending" as ApprovalStatus,
        created_by_provider_id: profile.id,
        image_url: imageUrl,
        is_active: formData.get("is_active") === "true",
      };

      const { error } = await supabase.from("services").insert([serviceData]);
      if (error) throw error;

      toast.success("Service created successfully");
      setIsAddDialogOpen(false);
      setImageFile(null);
      await fetchServices();
    } catch (err) {
      console.error("Error creating service:", err);
      toast.error("Failed to create service");
    }
  };

  const handleUpdate = async (formData: FormData) => {
    if (!editingService) return;
    try {
      const selectedCategoryId = (formData.get("category_id") as string) || null;
      const selectedCategory = categories.find((c) => c.id === selectedCategoryId);

      const updates: Record<string, string | number | boolean | null> = {
        title: formData.get("title") as string,
        description: (formData.get("description") as string) || "",
        category_id: selectedCategoryId,
        category: selectedCategory?.name || null,
        duration_minutes: parseInt((formData.get("duration_minutes") as string) || "60"),
        is_active: formData.get("is_active") === "true",
      };

      const { error } = await supabase.from("services").update(updates).eq("id", editingService.id);

      if (error) throw error;
      toast.success("Service updated successfully");
      setIsEditDialogOpen(false);
      setEditingService(null);
      await fetchServices();
    } catch (err) {
      console.error("Error updating service:", err);
      toast.error("Failed to update service");
    }
  };

  const handleDelete = async (serviceId: string) => {
    if (!confirm("Are you sure you want to delete this service?")) return;
    try {
      const { error } = await supabase.from("services").delete().eq("id", serviceId);
      if (error) throw error;
      toast.success("Service deleted");
      await fetchServices();
    } catch (err) {
      console.error("Error deleting service:", err);
      toast.error("Failed to delete service");
    }
  };

  const handleDuplicate = async (service: Service) => {
    try {
      const { data: profile } = await supabase
        .from("service_providers")
        .select("id")
        .eq("provider_user_id", user?.id)
        .maybeSingle();

      if (!profile) return;

      const selectedCategory = categories.find((c) => c.id === service.category_id);

      const { error } = await supabase.from("services").insert([
        {
          title: `${service.title} (Copy)`,
          description: service.description || "",
          category_id: service.category_id || null,
          category: selectedCategory?.name || service.category || null,
          duration_minutes: service.duration_minutes,
          approval_status: "draft" as ApprovalStatus,
          created_by_provider_id: profile.id,
          is_active: service.is_active,
        },
      ]);

      if (error) throw error;
      toast.success("Service duplicated");
      await fetchServices();
    } catch (err) {
      console.error("Error duplicating service:", err);
      toast.error("Failed to duplicate service");
    }
  };

  const handleArchive = async (serviceId: string) => {
    try {
      const { error } = await supabase
        .from("services")
        .update({ approval_status: "archived" })
        .eq("id", serviceId);
      if (error) throw error;
      toast.success("Service archived");
      await fetchServices();
    } catch (err) {
      console.error("Error archiving service:", err);
      toast.error("Failed to archive service");
    }
  };

  const handleReactivate = async (serviceId: string) => {
    try {
      const { error } = await supabase
        .from("services")
        .update({ approval_status: "draft" })
        .eq("id", serviceId);
      if (error) throw error;
      toast.success("Service reactivated");
      await fetchServices();
    } catch (err) {
      console.error("Error reactivating service:", err);
      toast.error("Failed to reactivate service");
    }
  };

  const filteredServices =
    filterStatus === "all" ? services : services.filter((s) => s.approval_status === filterStatus);

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-3xl font-serif font-semibold text-foreground">My Services</h1>
          <p className="text-sm text-muted-foreground">
            Create, edit, and manage your service listings.
          </p>
        </div>
        <Button
          className="rounded-xl text-primary-foreground"
          style={{ background: "var(--gradient-primary)" }}
          onClick={() => setIsAddDialogOpen(true)}
        >
          <Plus className="h-4 w-4 mr-1.5" />
          New Service
        </Button>
      </div>

      <Card className="p-4 rounded-2xl border-border/60">
        <div className="flex items-center gap-4">
          <Label htmlFor="status-filter" className="text-sm font-medium">
            Filter:
          </Label>
          <Select value={filterStatus} onValueChange={setFilterStatus}>
            <SelectTrigger className="w-48 rounded-xl">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="all">All Services</SelectItem>
              <SelectItem value="draft">Draft</SelectItem>
              <SelectItem value="pending">Pending Review</SelectItem>
              <SelectItem value="approved">Approved</SelectItem>
              <SelectItem value="rejected">Rejected</SelectItem>
              <SelectItem value="archived">Archived</SelectItem>
              <SelectItem value="inactive">Inactive</SelectItem>
            </SelectContent>
          </Select>
        </div>
      </Card>

      {loading ? (
        <div className="flex items-center justify-center py-12">
          <div className="text-center">
            <div className="inline-block w-8 h-8 border-4 border-primary/30 border-t-primary rounded-full animate-spin mb-4" />
            <p className="text-sm text-muted-foreground">Loading services...</p>
          </div>
        </div>
      ) : (
        <TableShell
          title="Services"
          subtitle={`${filteredServices.length} service(s)`}
          headers={["Title", "Category", "Duration", "Status", "Offering", "Actions"]}
          rows={
            filteredServices.length === 0
              ? []
              : filteredServices.map((s) => {
                  const offering = getOfferingForService(s.id);
                  return [
                    <span className="font-medium text-sm">{s.title}</span>,
                    <span className="text-muted-foreground text-sm">
                      {s.category_joined?.name || s.category_id || s.category || "-"}
                    </span>,
                    <span className="text-sm">{s.duration_minutes} min</span>,
                    <StatusPill
                      tone={
                        s.approval_status === "approved"
                          ? "success"
                          : s.approval_status === "pending"
                            ? "warning"
                            : s.approval_status === "rejected"
                              ? "danger"
                              : s.approval_status === "archived"
                                ? "neutral"
                                : "info"
                      }
                    >
                      {s.approval_status}
                    </StatusPill>,
                    <span className="text-xs">
                      {s.approval_status === "approved" ? (
                        offering ? (
                          offering.is_available ? (
                            <span className="text-green-600 font-medium">Published</span>
                          ) : (
                            <span className="text-muted-foreground">Unpublished</span>
                          )
                        ) : (
                          <span className="text-orange-600 font-medium">Not Created</span>
                        )
                      ) : (
                        <span className="text-muted-foreground">-</span>
                      )}
                    </span>,
                    <div className="flex items-center gap-1">
                      <Button
                        size="icon"
                        variant="ghost"
                        className="h-8 w-8 rounded-lg"
                        title="View"
                      >
                        <Eye className="h-4 w-4" />
                      </Button>
                      <Button
                        size="icon"
                        variant="ghost"
                        className="h-8 w-8 rounded-lg"
                        title="Edit"
                        onClick={() => {
                          setEditingService(s);
                          setIsEditDialogOpen(true);
                        }}
                      >
                        <Edit className="h-4 w-4" />
                      </Button>
                      <Button
                        size="icon"
                        variant="ghost"
                        className="h-8 w-8 rounded-lg"
                        title="Duplicate"
                        onClick={() => handleDuplicate(s)}
                      >
                        <Copy className="h-4 w-4" />
                      </Button>
                      {s.approval_status === "approved" && !offering && (
                        <Button
                          size="sm"
                          variant="outline"
                          className="h-8 rounded-lg text-primary border-primary/30"
                          onClick={() => handleCreateOffering(s.id)}
                        >
                          <Tag className="h-3.5 w-3.5 mr-1" />
                          Create Offering
                        </Button>
                      )}
                      {s.approval_status === "archived" ? (
                        <Button
                          size="icon"
                          variant="ghost"
                          className="h-8 w-8 rounded-lg text-success"
                          title="Reactivate"
                          onClick={() => handleReactivate(s.id)}
                        >
                          <CheckCircle2 className="h-4 w-4" />
                        </Button>
                      ) : (
                        <Button
                          size="icon"
                          variant="ghost"
                          className="h-8 w-8 rounded-lg text-destructive"
                          title="Archive"
                          onClick={() => handleArchive(s.id)}
                        >
                          <Archive className="h-4 w-4" />
                        </Button>
                      )}
                      <Button
                        size="icon"
                        variant="ghost"
                        className="h-8 w-8 rounded-lg text-destructive"
                        title="Delete"
                        onClick={() => handleDelete(s.id)}
                      >
                        <Trash2 className="h-4 w-4" />
                      </Button>
                    </div>,
                  ];
                })
          }
        />
      )}

      <FormDialog
        open={isAddDialogOpen}
        onOpenChange={setIsAddDialogOpen}
        title="Create New Service"
        description="Add a new service to your portfolio"
        submitLabel="Create Service"
        successMessage="Service created successfully"
        onSubmit={handleSubmit}
        trigger={<div />}
      >
        <Field label="Service Title">
          <Input name="title" placeholder="e.g. Hair Braiding" required />
        </Field>
        <Field label="Description">
          <Textarea
            name="description"
            placeholder="Describe your service..."
            className="rounded-xl min-h-[80px]"
          />
        </Field>
        <div className="grid grid-cols-2 gap-3">
          <Field label="Category">
            <Select name="category_id" required>
              <SelectTrigger className="rounded-xl">
                <SelectValue placeholder="Select category" />
              </SelectTrigger>
              <SelectContent>
                {categories.map((cat) => (
                  <SelectItem key={cat.id} value={cat.id}>
                    {cat.name}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </Field>
          <Field label="Duration (minutes)">
            <Input name="duration_minutes" type="number" placeholder="60" required />
          </Field>
        </div>
        <div className="grid grid-cols-2 gap-3">
          <Field label="Status">
            <Select name="is_active" defaultValue="true">
              <SelectTrigger className="rounded-xl">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="true">Active</SelectItem>
                <SelectItem value="false">Inactive</SelectItem>
              </SelectContent>
            </Select>
          </Field>
        </div>
        <Field label="Service Image">
          <Input
            type="file"
            accept="image/*"
            onChange={(e) => setImageFile(e.target.files?.[0] || null)}
          />
        </Field>
      </FormDialog>

      <FormDialog
        open={isEditDialogOpen}
        onOpenChange={(open) => {
          setIsEditDialogOpen(open);
          if (!open) setEditingService(null);
        }}
        trigger={<div />}
        title="Edit Service"
        description="Update your service details"
        submitLabel="Update Service"
        successMessage="Service updated successfully"
        onSubmit={handleUpdate}
      >
        {editingService && (
          <>
            <Field label="Service Title">
              <Input name="title" defaultValue={editingService.title} required />
            </Field>
            <Field label="Description">
              <Textarea
                name="description"
                defaultValue={editingService.description || ""}
                className="rounded-xl min-h-[80px]"
              />
            </Field>
            <div className="grid grid-cols-2 gap-3">
              <Field label="Category">
                <Select
                  name="category_id"
                  defaultValue={editingService.category_joined?.id || editingService.category_id}
                  required
                >
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    {categories.map((cat) => (
                      <SelectItem key={cat.id} value={cat.id}>
                        {cat.name}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
              </Field>
              <Field label="Duration (minutes)">
                <Input
                  name="duration_minutes"
                  type="number"
                  defaultValue={editingService.duration_minutes}
                />
              </Field>
            </div>
            <div className="grid grid-cols-2 gap-3">
              <Field label="Status">
                <Select name="is_active" defaultValue={editingService.is_active ? "true" : "false"}>
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="true">Active</SelectItem>
                    <SelectItem value="false">Inactive</SelectItem>
                  </SelectContent>
                </Select>
              </Field>
            </div>
          </>
        )}
      </FormDialog>
    </div>
  );
}
