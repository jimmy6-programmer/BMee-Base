import { useState, useEffect } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { Plus, Image as ImageIcon, X } from "lucide-react";
import { FormDialog, Field } from "@/components/admin/FormDialog";
import { TableShell } from "@/components/admin/DataTable";
import { supabase } from "@project/supabase/client";
import { toast } from "sonner";

interface Category {
  id: string;
  name: string;
  description?: string;
  image_url?: string;
  is_active: boolean;
  created_at: string;
  updated_at?: string;
}

export function CategoriesPage() {
  const [imageFile, setImageFile] = useState<File | null>(null);
  const [previewUrl, setPreviewUrl] = useState<string | null>(null);
  const [categories, setCategories] = useState<Category[]>([]);
  const [loading, setLoading] = useState(true);
  const [editingCategory, setEditingCategory] = useState<Category | null>(null);
  const [isAddDialogOpen, setIsAddDialogOpen] = useState(false);
  const [isEditDialogOpen, setIsEditDialogOpen] = useState(false);

  useEffect(() => {
    fetchCategories();
  }, []);

  const fetchCategories = async () => {
    try {
      const { data, error } = await supabase
        .from("categories")
        .select("*")
        .order("created_at", { ascending: false });

      if (error) {
        console.error("Error fetching categories:", error);
        toast.error("Failed to load categories");
      } else {
        setCategories(data || []);
      }
    } catch (err) {
      console.error("Unexpected error fetching categories:", err);
      toast.error("Failed to load categories");
    } finally {
      setLoading(false);
    }
  };

  const handleEdit = (category: Category) => {
    setEditingCategory(category);
    setPreviewUrl(category.image_url || null);
    setIsEditDialogOpen(true);
  };

  const handleDelete = async (categoryId: string) => {
    if (!confirm("Are you sure you want to delete this category?")) {
      return;
    }

    try {
      const {
        data: { user },
        error: userError,
      } = await supabase.auth.getUser();
      if (userError || !user) {
        toast.error("Authentication required");
        return;
      }

      const { data: userData, error: roleError } = await supabase
        .from("users")
        .select("role")
        .eq("id", user.id)
        .single();

      if (roleError || userData?.role !== "admin") {
        toast.error("Admin access required to delete categories");
        return;
      }

      // Check if category is assigned to any services
      const { data: assignedServices, error: checkError } = await supabase
        .from("services")
        .select("id", { count: "exact" })
        .eq("category_id", categoryId);

      if (checkError) {
        toast.error(`Failed to check category assignment: ${checkError.message}`);
        return;
      }

      if (assignedServices && assignedServices.length > 0) {
        toast.error("This category is currently assigned to services and cannot be deleted.");
        return;
      }

      const { error } = await supabase.from("categories").delete().eq("id", categoryId);

      if (error) {
        toast.error(`Failed to delete category: ${error.message}`);
      } else {
        toast.success("Category deleted successfully");
        await fetchCategories();
      }
    } catch (err) {
      console.error("Unexpected error deleting category:", err);
      toast.error("Failed to delete category");
    }
  };

  const handleSubmit = async (formData: FormData) => {
    try {
      const {
        data: { user },
        error: userError,
      } = await supabase.auth.getUser();
      if (userError || !user) {
        toast.error("Authentication required");
        return;
      }

      const { data: userData, error: roleError } = await supabase
        .from("users")
        .select("role")
        .eq("id", user.id)
        .single();

      if (roleError || userData?.role !== "admin") {
        toast.error("Admin access required to create categories");
        return;
      }

      let imageUrl = "";
      if (imageFile) {
        const fileExt = imageFile.name.split(".").pop();
        const fileName = `category-${Date.now()}.${fileExt}`;

        const { error: uploadError } = await supabase.storage
          .from("categories")
          .upload(fileName, imageFile);

        if (uploadError) {
          toast.error(`Failed to upload image: ${uploadError.message}`);
          return;
        }
        imageUrl = supabase.storage.from("categories").getPublicUrl(fileName).data.publicUrl;
      }

      const { error } = await supabase.from("categories").insert([
        {
          name: formData.get("name"),
          description: formData.get("description"),
          image_url: imageUrl,
          is_active: true,
        },
      ]);

      if (error) {
        throw new Error(error.message);
      }

      await fetchCategories();
      setIsAddDialogOpen(false);
      setImageFile(null);
      setPreviewUrl(null);
    } catch (error) {
      if (error instanceof Error) {
        throw error;
      }
      throw new Error("An unexpected error occurred");
    }
  };

  const handleUpdate = async (formData: FormData) => {
    if (!editingCategory) return;

    try {
      const {
        data: { user },
        error: userError,
      } = await supabase.auth.getUser();
      if (userError || !user) {
        toast.error("Authentication required");
        return;
      }

      const { data: userData, error: roleError } = await supabase
        .from("users")
        .select("role")
        .eq("id", user.id)
        .single();

      if (roleError || userData?.role !== "admin") {
        toast.error("Admin access required to update categories");
        return;
      }

      let imageUrl = editingCategory.image_url;
      if (imageFile) {
        const fileExt = imageFile.name.split(".").pop();
        const fileName = `category-${Date.now()}.${fileExt}`;

        const { error: uploadError } = await supabase.storage
          .from("categories")
          .upload(fileName, imageFile);

        if (uploadError) {
          toast.error(`Failed to upload image: ${uploadError.message}`);
          return;
        }
        imageUrl = supabase.storage.from("categories").getPublicUrl(fileName).data.publicUrl;
      }

      const { error } = await supabase
        .from("categories")
        .update({
          name: formData.get("name"),
          description: formData.get("description"),
          image_url: imageUrl,
          is_active: formData.get("is_active") === "true",
        })
        .eq("id", editingCategory.id);

      if (error) {
        throw new Error(error.message);
      }

      await fetchCategories();
      setIsEditDialogOpen(false);
      setEditingCategory(null);
      setImageFile(null);
      setPreviewUrl(null);
    } catch (error) {
      if (error instanceof Error) {
        throw error;
      }
      throw new Error("An unexpected error occurred");
    }
  };

  const handleImageChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (file) {
      setImageFile(file);
      const url = URL.createObjectURL(file);
      setPreviewUrl(url);
    }
  };

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-3xl font-bold tracking-tight">Categories</h1>
          <p className="text-muted-foreground">Manage service categories for the mobile app</p>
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
              Add Category
            </Button>
          }
          title="Add New Category"
          description="Create a new service category"
          submitLabel="Create Category"
          successMessage="Category created successfully"
          onSubmit={handleSubmit}
        >
          <Field label="Name">
            <Input name="name" placeholder="e.g. Hair Braiding" required />
          </Field>
          <Field label="Description">
            <Textarea
              name="description"
              placeholder="Brief description of this category"
              className="rounded-xl min-h-[90px]"
            />
          </Field>
          <Field label="Category Image">
            <Input type="file" accept="image/*" onChange={handleImageChange} />
            {!previewUrl && editingCategory?.image_url && (
              <div className="relative mt-2 inline-block">
                <img
                  src={editingCategory.image_url}
                  alt="Current"
                  className="w-20 h-20 rounded-lg object-cover"
                />
                <p className="text-sm text-muted-foreground mt-1">
                  Leave empty to keep current image
                </p>
              </div>
            )}
          </Field>
        </FormDialog>
      </div>

      <TableShell
        title="All Categories"
        subtitle="Service categories displayed in the mobile app"
        headers={["Image", "Name", "Description", "Active", "Actions"]}
        rows={
          loading
            ? []
            : categories.map((category) => [
                category.image_url ? (
                  <img
                    src={category.image_url}
                    alt="Category"
                    className="w-12 h-12 rounded-lg object-cover"
                  />
                ) : (
                  <div className="w-12 h-12 rounded-lg bg-muted flex items-center justify-center">
                    <ImageIcon className="h-6 w-6 text-muted-foreground" />
                  </div>
                ),
                category.name,
                category.description || "-",
                category.is_active ? "Yes" : "No",
                <div className="flex gap-2">
                  <Button size="sm" variant="outline" onClick={() => handleEdit(category)}>
                    Edit
                  </Button>
                  <Button
                    size="sm"
                    variant="outline"
                    className="text-destructive"
                    onClick={() => handleDelete(category.id)}
                  >
                    Delete
                  </Button>
                </div>,
              ])
        }
        filters={
          loading ? (
            <div className="text-sm text-muted-foreground">Loading categories...</div>
          ) : undefined
        }
      />

      <FormDialog
        open={isEditDialogOpen}
        onOpenChange={(open) => {
          setIsEditDialogOpen(open);
          if (!open) {
            setEditingCategory(null);
            setImageFile(null);
            setPreviewUrl(null);
          }
        }}
        trigger={<div />}
        title="Edit Category"
        description="Update category information"
        submitLabel="Update Category"
        successMessage="Category updated successfully"
        onSubmit={handleUpdate}
      >
        {editingCategory && (
          <>
            <Field label="Name">
              <Input name="name" defaultValue={editingCategory.name} required />
            </Field>
            <Field label="Description">
              <Textarea
                name="description"
                defaultValue={editingCategory.description || ""}
                className="rounded-xl min-h-[90px]"
              />
            </Field>
            <Field label="Active Status">
              <Select name="is_active" defaultValue={editingCategory.is_active.toString()}>
                <SelectTrigger className="rounded-xl">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="true">Active</SelectItem>
                  <SelectItem value="false">Inactive</SelectItem>
                </SelectContent>
              </Select>
            </Field>
            <Field label="Category Image">
              <Input type="file" accept="image/*" onChange={handleImageChange} />
              {previewUrl ? (
                <div className="relative mt-2 inline-block">
                  <img
                    src={previewUrl}
                    alt="Preview"
                    className="w-20 h-20 rounded-lg object-cover"
                  />
                  <Button
                    type="button"
                    size="icon"
                    variant="ghost"
                    className="absolute -top-2 -right-2 h-6 w-6 rounded-full"
                    onClick={() => {
                      setImageFile(null);
                      setPreviewUrl(null);
                    }}
                  >
                    <X className="h-3 w-3" />
                  </Button>
                </div>
              ) : editingCategory?.image_url ? (
                <div className="relative mt-2 inline-block">
                  <img
                    src={editingCategory.image_url}
                    alt="Current"
                    className="w-20 h-20 rounded-lg object-cover"
                  />
                  <p className="text-sm text-muted-foreground mt-1">
                    Leave empty to keep current image
                  </p>
                </div>
              ) : null}
            </Field>
          </>
        )}
      </FormDialog>
    </div>
  );
}
