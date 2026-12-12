import { useState, useEffect } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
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
  created_at: string;
}

interface Category {
  id: string;
  name: string;
}

export function ServicesPage() {
  const [imageFile, setImageFile] = useState<File | null>(null);
  const [services, setServices] = useState<Service[]>([]);
  const [categories, setCategories] = useState<Category[]>([]);
  const [loading, setLoading] = useState(true);
  const [editingService, setEditingService] = useState<Service | null>(null);
  const [isAddDialogOpen, setIsAddDialogOpen] = useState(false);
  const [isEditDialogOpen, setIsEditDialogOpen] = useState(false);

  useEffect(() => {
    fetchServices();
    fetchCategories();
  }, []);

  const fetchServices = async () => {
    try {
      const { data, error } = await supabase
        .from("services")
        .select("*, categories(id, name)")
        .order("created_at", { ascending: false });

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
    } finally {
      setLoading(false);
    }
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

  const handleEdit = (service: Service) => {
    setEditingService(service);
    setIsEditDialogOpen(true);
  };

  const handleDelete = async (serviceId: string) => {
    if (
      !confirm(
        "Deactivate Service?\nThis will deactivate the service without deleting its record or existing bookings. Continue?",
      )
    ) {
      return;
    }

    try {
      console.log("Attempting to deactivate service with ID:", serviceId);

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
        toast.error("Admin access required to deactivate services");
        return;
      }

      const { data, error } = await supabase
        .from("services")
        .update({ is_active: false })
        .eq("id", serviceId);

      console.log("Deactivate operation result:", { data, error });

      if (error) {
        console.error("Error deactivating service:", error);
        toast.error(`Failed to deactivate service: ${error.message}`);
      } else {
        console.log("Service deactivated successfully");
        toast.success("Service deactivated successfully");
        await fetchServices(); // Refresh the list
      }
    } catch (err) {
      console.error("Unexpected error deactivating service:", err);
      toast.error("Failed to deactivate service");
    }
  };

  const handleSubmit = async (formData: FormData) => {
    try {
      console.log("Creating new service...");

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
        toast.error("Admin access required to create services");
        return;
      }

      console.log("User is authenticated as admin, proceeding with service creation...");

      let imageUrl = "";
      if (imageFile) {
        const fileExt = imageFile.name.split(".").pop();
        const fileName = `service-${Date.now()}.${fileExt}`;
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

      // Create service in database
      const selectedCategoryId = formData.get("category_id") as string;
      const selectedCategory = categories.find((c) => c.id === selectedCategoryId);

      const { data, error } = await supabase
        .from("services")
        .insert([
          {
            title: formData.get("title"),
            description: formData.get("description"),
            category_id: selectedCategoryId || null,
            category: selectedCategory?.name || null,
            duration_minutes: parseInt(formData.get("duration_minutes") as string),
            image_url: imageUrl,
            is_active: true,
            approval_status: "approved",
          },
        ])
        .select();

      console.log("Database insert result:", { data, error });

      if (error) {
        throw new Error(error.message);
      }

      console.log("Service created successfully:", data);
      await fetchServices(); // Refresh the list
      setIsAddDialogOpen(false);
      setImageFile(null);
    } catch (error) {
      if (error instanceof Error) {
        throw error;
      }
      throw new Error("An unexpected error occurred");
    }
  };

  const handleUpdate = async (formData: FormData) => {
    if (!editingService) return;

    try {
      console.log("Updating service...");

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
        toast.error("Admin access required to update services");
        return;
      }

      let imageUrl = editingService.image_url;
      if (imageFile) {
        const fileExt = imageFile.name.split(".").pop();
        const fileName = `service-${Date.now()}.${fileExt}`;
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

      const selectedCategoryId = formData.get("category_id") as string;
      const selectedCategory = categories.find((c) => c.id === selectedCategoryId);

      // Update service in database
      const { data, error } = await supabase
        .from("services")
        .update({
          title: formData.get("title"),
          description: formData.get("description"),
          category_id: selectedCategoryId || null,
          category: selectedCategory?.name || null,
          duration_minutes: parseInt(formData.get("duration_minutes") as string),
          image_url: imageUrl,
          approval_status: "approved",
        })
        .eq("id", editingService.id)
        .select();

      if (error) {
        throw new Error(error.message);
      }

      await fetchServices();
      setIsEditDialogOpen(false);
      setEditingService(null);
      setImageFile(null);
    } catch (error) {
      if (error instanceof Error) {
        throw error;
      }
      throw new Error("An unexpected error occurred");
    }
  };

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-3xl font-bold tracking-tight">Generic Services</h1>
          <p className="text-muted-foreground">
            Manage generic service templates that providers can offer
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
              Add Service
            </Button>
          }
          title="Add New Service"
          description="Create a new service offering"
          submitLabel="Create Service"
          successMessage="Service created successfully"
          onSubmit={handleSubmit}
        >
          <Field label="Title">
            <Input name="title" placeholder="Service Title" required />
          </Field>
          <Field label="Description">
            <Input name="description" placeholder="Service Description" />
          </Field>
          <Field label="Category">
            <Select name="category_id">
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
            <Input
              name="duration_minutes"
              type="number"
              placeholder="Duration in minutes"
              required
            />
          </Field>
          <Field label="Image">
            <Input
              type="file"
              accept="image/*"
              onChange={(e) => setImageFile(e.target.files?.[0] || null)}
            />
          </Field>
        </FormDialog>

        {/* Edit Service Dialog */}
        <FormDialog
          open={isEditDialogOpen}
          onOpenChange={(open) => {
            setIsEditDialogOpen(open);
            if (!open) {
              setEditingService(null);
              setImageFile(null);
            }
          }}
          trigger={<div />} // Controlled by state
          title="Edit Service"
          description="Update service information"
          submitLabel="Update Service"
          successMessage="Service updated successfully"
          onSubmit={handleUpdate}
        >
          {editingService && (
            <>
              <Field label="Title">
                <Input name="title" defaultValue={editingService.title} required />
              </Field>
              <Field label="Description">
                <Input name="description" defaultValue={editingService.description || ""} />
              </Field>
              <Field label="Category">
                <Select
                  name="category_id"
                  defaultValue={editingService.category_joined?.id || editingService.category_id}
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
                  defaultValue={editingService.duration_minutes.toString()}
                  required
                />
              </Field>
              <Field label="Image">
                <Input
                  type="file"
                  accept="image/*"
                  onChange={(e) => setImageFile(e.target.files?.[0] || null)}
                />
                {editingService.image_url && (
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
        title="All Generic Services"
        subtitle="Service templates available for providers"
        headers={["Image", "Title", "Category", "Duration", "Active", "Actions"]}
        rows={
          loading
            ? []
            : services.map((service) => [
                service.image_url ? (
                  <img
                    src={service.image_url}
                    alt="Service"
                    className="w-10 h-10 rounded object-cover"
                  />
                ) : (
                  <div className="w-10 h-10 rounded bg-muted flex items-center justify-center text-xs text-muted-foreground">
                    No Image
                  </div>
                ),
                service.title,
                service.category_joined?.name || service.category_id || service.category || "-",
                `${service.duration_minutes} min`,
                service.is_active ? "Yes" : "No",
                <div className="flex gap-2">
                  <Button size="sm" variant="outline" onClick={() => handleEdit(service)}>
                    Edit
                  </Button>
                  <Button
                    size="sm"
                    variant="outline"
                    className="text-warning"
                    onClick={() => handleDelete(service.id)}
                  >
                    Deactivate
                  </Button>
                </div>,
              ])
        }
        filters={
          loading ? (
            <div className="text-sm text-muted-foreground">Loading services...</div>
          ) : undefined
        }
      />
    </div>
  );
}
