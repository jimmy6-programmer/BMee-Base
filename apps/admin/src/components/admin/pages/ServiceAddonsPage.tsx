import { useState, useEffect } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Checkbox } from "@/components/ui/checkbox";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { Plus } from "lucide-react";
import { FormDialog, Field } from "@/components/admin/FormDialog";
import { TableShell } from "@/components/admin/DataTable";
import { supabase } from "@project/supabase/client";
import { toast } from "sonner";

interface ServiceAddon {
  id: string;
  service_id: string;
  title: string;
  description?: string;
  price: number;
  currency: string;
  is_required: boolean;
  is_active: boolean;
  image_url?: string;
  created_at: string;
}

interface Service {
  id: string;
  title: string;
  category_id?: string;
  category?: string;
  category_joined?: { id: string; name: string };
}

export function ServiceAddonsPage() {
  const [imageFile, setImageFile] = useState<File | null>(null);
  const [addons, setAddons] = useState<ServiceAddon[]>([]);
  const [services, setServices] = useState<Service[]>([]);
  const [loading, setLoading] = useState(true);
  const [editingAddon, setEditingAddon] = useState<ServiceAddon | null>(null);
  const [isAddDialogOpen, setIsAddDialogOpen] = useState(false);
  const [isEditDialogOpen, setIsEditDialogOpen] = useState(false);

  // Fetch addons and services on component mount
  useEffect(() => {
    fetchAddons();
    fetchServices();
  }, []);

  const fetchServices = async () => {
    try {
      const { data, error } = await supabase
        .from("services")
        .select("id, title, category_id, categories(id, name)")
        .eq("is_active", true)
        .eq("approval_status", "approved")
        .order("title");

      if (error) {
        console.error("Error fetching services:", error);
        toast.error("Failed to load services");
      } else {
        const mapped = (data || []).map(
          (s: {
            id: string;
            title: string;
            category_id?: string;
            category?: string;
            categories?: { id: string; name: string };
          }) => ({
            ...s,
            category_joined: s.categories,
            category: s.category || s.categories?.name || null,
          }),
        );
        setServices(mapped as Service[]);
      }
    } catch (err) {
      console.error("Unexpected error fetching services:", err);
      toast.error("Failed to load services");
    }
  };

  const fetchAddons = async () => {
    try {
      const { data, error } = await supabase
        .from("service_addons")
        .select(
          `
          *,
          services (
            id,
            title,
            category_id,
            categories(id, name)
          )
        `,
        )
        .order("created_at", { ascending: false });

      if (error) {
        console.error("Error fetching addons:", error);
        toast.error("Failed to load service addons");
      } else {
        setAddons(data || []);
      }
    } catch (err) {
      console.error("Unexpected error fetching addons:", err);
      toast.error("Failed to load service addons");
    } finally {
      setLoading(false);
    }
  };

  const handleEdit = (addon: ServiceAddon) => {
    setEditingAddon(addon);
    setIsEditDialogOpen(true);
  };

  const handleDelete = async (addonId: string) => {
    if (!confirm("Are you sure you want to delete this service addon?")) {
      return;
    }

    try {
      console.log("Attempting to delete addon with ID:", addonId);

      // Check if user is authenticated and is admin
      const {
        data: { user },
        error: userError,
      } = await supabase.auth.getUser();
      if (userError || !user) {
        console.error("User not authenticated:", userError);
        toast.error("Authentication required");
        return;
      }

      const { data: userData, error: roleError } = await supabase
        .from("users")
        .select("role")
        .eq("id", user.id)
        .single();

      if (roleError || userData?.role !== "admin") {
        console.error("User is not admin:", userData);
        toast.error("Admin access required to delete addons");
        return;
      }

      const { data, error } = await supabase
        .from("service_addons")
        .delete()
        .eq("id", addonId)
        .select();

      console.log("Delete operation result:", { data, error });

      if (error) {
        console.error("Error deleting addon:", error);
        toast.error(`Failed to delete addon: ${error.message}`);
      } else {
        console.log("Addon deleted successfully");
        toast.success("Addon deleted successfully");
        await fetchAddons(); // Refresh the list
      }
    } catch (err) {
      console.error("Unexpected error deleting addon:", err);
      toast.error("Failed to delete addon");
    }
  };

  const handleSubmit = async (formData: FormData) => {
    try {
      console.log("Creating new service addon...");

      // Check if user is authenticated and is admin
      const {
        data: { user },
        error: userError,
      } = await supabase.auth.getUser();
      if (userError || !user) {
        console.error("User not authenticated:", userError);
        toast.error("Authentication required");
        return;
      }

      const { data: userData, error: roleError } = await supabase
        .from("users")
        .select("role")
        .eq("id", user.id)
        .single();

      if (roleError || userData?.role !== "admin") {
        console.error("User is not admin:", userData);
        toast.error("Admin access required to create addons");
        return;
      }

      console.log("User is authenticated as admin, proceeding with addon creation...");

      let imageUrl = "";
      if (imageFile) {
        const fileExt = imageFile.name.split(".").pop();
        const fileName = `addon-${Date.now()}.${fileExt}`;
        console.log("Uploading image:", fileName);

        const { data, error } = await supabase.storage
          .from("service-images")
          .upload(fileName, imageFile);

        if (error) {
          console.error("Upload error:", error);
          toast.error(`Failed to upload image: ${error.message}`);
          return;
        }
        imageUrl = supabase.storage.from("service-images").getPublicUrl(fileName).data.publicUrl;
        console.log("Image uploaded:", imageUrl);
      }

      // Create addon in database
      const { data, error } = await supabase
        .from("service_addons")
        .insert([
          {
            service_id: formData.get("service_id"),
            title: formData.get("title"),
            description: formData.get("description"),
            price: parseFloat(formData.get("price") as string),
            currency: formData.get("currency") || "RWF",
            is_required: formData.has("is_required"),
            is_active: formData.has("is_active"),
            image_url: imageUrl,
          },
        ])
        .select();

      console.log("Database insert result:", { data, error });

      if (error) {
        console.error("Database insertion error:", error);
        toast.error(`Failed to create addon: ${error.message}`);
        return;
      }

      console.log("Addon created successfully:", data);
      toast.success("Addon created successfully!");
      await fetchAddons(); // Refresh the list
      setIsAddDialogOpen(false);
      setImageFile(null);
    } catch (error) {
      console.error("Unexpected error:", error);
      toast.error("An unexpected error occurred");
    }
  };

  const handleUpdate = async (formData: FormData) => {
    if (!editingAddon) return;

    try {
      console.log("Updating addon...");

      // Check if user is authenticated and is admin
      const {
        data: { user },
        error: userError,
      } = await supabase.auth.getUser();
      if (userError || !user) {
        console.error("User not authenticated:", userError);
        toast.error("Authentication required");
        return;
      }

      const { data: userData, error: roleError } = await supabase
        .from("users")
        .select("role")
        .eq("id", user.id)
        .single();

      if (roleError || userData?.role !== "admin") {
        console.error("User is not admin:", userData);
        toast.error("Admin access required to update addons");
        return;
      }

      let imageUrl = editingAddon.image_url;
      if (imageFile) {
        const fileExt = imageFile.name.split(".").pop();
        const fileName = `addon-${Date.now()}.${fileExt}`;
        console.log("Uploading new image:", fileName);

        const { data, error } = await supabase.storage
          .from("service-images")
          .upload(fileName, imageFile);

        if (error) {
          console.error("Upload error:", error);
          toast.error(`Failed to upload image: ${error.message}`);
          return;
        }
        imageUrl = supabase.storage.from("service-images").getPublicUrl(fileName).data.publicUrl;
        console.log("New image uploaded:", imageUrl);
      }

      // Update addon in database
      const { data, error } = await supabase
        .from("service_addons")
        .update({
          service_id: formData.get("service_id"),
          title: formData.get("title"),
          description: formData.get("description"),
          price: parseFloat(formData.get("price") as string),
          currency: formData.get("currency") || "RWF",
          is_required: formData.has("is_required"),
          is_active: formData.has("is_active"),
          image_url: imageUrl,
        })
        .eq("id", editingAddon.id)
        .select();

      console.log("Database update result:", { data, error });

      if (error) {
        console.error("Database update error:", error);
        toast.error(`Failed to update addon: ${error.message}`);
        return;
      }

      console.log("Addon updated successfully:", data);
      toast.success("Addon updated successfully!");
      await fetchAddons(); // Refresh the list
      setIsEditDialogOpen(false);
      setEditingAddon(null);
      setImageFile(null);
    } catch (error) {
      console.error("Unexpected error:", error);
      toast.error("An unexpected error occurred");
    }
  };

  const getServiceDisplayName = (serviceId: string) => {
    const service = services.find((s) => s.id === serviceId);
    if (!service) return "Unknown Service";
    const categoryName = service.category_joined?.name || service.category || "Uncategorized";
    return `${service.title} (${categoryName})`;
  };

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-3xl font-bold tracking-tight">Service Add-ons</h1>
          <p className="text-muted-foreground">
            Manage optional add-ons and materials for services
          </p>
        </div>
        <FormDialog
          open={isAddDialogOpen}
          onOpenChange={setIsAddDialogOpen}
          trigger={
            <Button
              className="rounded-xl text-primary-foreground"
              style={{ background: "var(--gradient-primary)" }}
            >
              <Plus className="h-4 w-4 mr-2" />
              Add Add-on
            </Button>
          }
          title="Add New Service Add-on"
          description="Create a new optional add-on for a service"
          submitLabel="Create Add-on"
          onSubmit={handleSubmit}
        >
          <Field label="Service">
            <Select name="service_id">
              <SelectTrigger className="rounded-xl">
                <SelectValue placeholder="Select service" />
              </SelectTrigger>
              <SelectContent>
                {services.map((service) => (
                  <SelectItem key={service.id} value={service.id}>
                    {service.title}{" "}
                    {service.category_joined?.name ? `(${service.category_joined.name})` : ""}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </Field>
          <Field label="Title">
            <Input name="title" placeholder="Add-on Title" required />
          </Field>
          <Field label="Description">
            <Input name="description" placeholder="Add-on Description" />
          </Field>
          <Field label="Price">
            <Input name="price" type="number" step="0.01" placeholder="0.00" required />
          </Field>
          <Field label="Currency">
            <Select name="currency" defaultValue="RWF">
              <SelectTrigger className="rounded-xl">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="RWF">RWF</SelectItem>
                <SelectItem value="USD">USD</SelectItem>
                <SelectItem value="EUR">EUR</SelectItem>
              </SelectContent>
            </Select>
          </Field>
          <Field label="Required?">
            <div className="flex items-center space-x-2">
              <Checkbox name="is_required" />
              <label className="text-sm text-muted-foreground">
                Customers must select this add-on
              </label>
            </div>
          </Field>
          <Field label="Status">
            <div className="flex items-center space-x-2">
              <Checkbox name="is_active" defaultChecked />
              <label className="text-sm text-muted-foreground">Active (visible to customers)</label>
            </div>
          </Field>
          <Field label="Image">
            <Input
              type="file"
              accept="image/*"
              onChange={(e) => setImageFile(e.target.files?.[0] || null)}
            />
          </Field>
        </FormDialog>

        {/* Edit Add-on Dialog */}
        <FormDialog
          open={isEditDialogOpen}
          onOpenChange={(open) => {
            setIsEditDialogOpen(open);
            if (!open) {
              setEditingAddon(null);
              setImageFile(null);
            }
          }}
          trigger={<div />} // Controlled by state
          title="Edit Service Add-on"
          description="Update add-on information"
          submitLabel="Update Add-on"
          onSubmit={handleUpdate}
        >
          {editingAddon && (
            <>
              <Field label="Service">
                <Select name="service_id" defaultValue={editingAddon.service_id}>
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    {services.map((service) => (
                      <SelectItem key={service.id} value={service.id}>
                        {service.title}{" "}
                        {service.category_joined?.name ? `(${service.category_joined.name})` : ""}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
              </Field>
              <Field label="Title">
                <Input name="title" defaultValue={editingAddon.title} required />
              </Field>
              <Field label="Description">
                <Input name="description" defaultValue={editingAddon.description || ""} />
              </Field>
              <Field label="Price">
                <Input
                  name="price"
                  type="number"
                  step="0.01"
                  defaultValue={editingAddon.price.toString()}
                  required
                />
              </Field>
              <Field label="Currency">
                <Select name="currency" defaultValue={editingAddon.currency}>
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="RWF">RWF</SelectItem>
                    <SelectItem value="USD">USD</SelectItem>
                    <SelectItem value="EUR">EUR</SelectItem>
                  </SelectContent>
                </Select>
              </Field>
              <Field label="Required?">
                <div className="flex items-center space-x-2">
                  <Checkbox name="is_required" defaultChecked={editingAddon.is_required} />
                  <label className="text-sm text-muted-foreground">
                    Customers must select this add-on
                  </label>
                </div>
              </Field>
              <Field label="Status">
                <div className="flex items-center space-x-2">
                  <Checkbox name="is_active" defaultChecked={editingAddon.is_active} />
                  <label className="text-sm text-muted-foreground">
                    Active (visible to customers)
                  </label>
                </div>
              </Field>
              <Field label="Image">
                <Input
                  type="file"
                  accept="image/*"
                  onChange={(e) => setImageFile(e.target.files?.[0] || null)}
                />
                {editingAddon.image_url && (
                  <p className="text-sm text-muted-foreground mt-1">
                    Leave empty to keep current image
                  </p>
                )}
              </Field>
            </>
          )}
        </FormDialog>
      </div>

      <TableShell
        title="All Service Add-ons"
        subtitle="Optional add-ons and materials for services"
        headers={["Image", "Title", "Service", "Price", "Required", "Active", "Actions"]}
        rows={
          loading
            ? []
            : addons.map((addon) => [
                addon.image_url ? (
                  <img
                    src={addon.image_url}
                    alt="Add-on"
                    className="w-10 h-10 rounded object-cover"
                  />
                ) : (
                  <div className="w-10 h-10 rounded bg-muted flex items-center justify-center text-xs text-muted-foreground">
                    No Image
                  </div>
                ),
                addon.title,
                getServiceDisplayName(addon.service_id),
                `${addon.currency} ${addon.price.toFixed(2)}`,
                addon.is_required ? "Yes" : "No",
                addon.is_active ? "Yes" : "No",
                <div className="flex gap-2">
                  <Button size="sm" variant="outline" onClick={() => handleEdit(addon)}>
                    Edit
                  </Button>
                  <Button
                    size="sm"
                    variant="outline"
                    className="text-destructive"
                    onClick={() => handleDelete(addon.id)}
                  >
                    Delete
                  </Button>
                </div>,
              ])
        }
        filters={
          loading ? (
            <div className="text-sm text-muted-foreground">Loading add-ons...</div>
          ) : undefined
        }
      />
    </div>
  );
}
