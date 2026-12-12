import { useState, useEffect } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Plus, Image as ImageIcon, X, Loader2 } from "lucide-react";
import { TableShell } from "@/components/admin/DataTable";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogDescription, DialogFooter } from "@/components/ui/dialog";
import { supabase } from "@project/supabase/client";
import { toast } from "sonner";
import { Field } from "@/components/admin/FormDialog";

export function ProductCategoriesPage() {
  const [imageFile, setImageFile] = useState<any>(null);
  const [previewUrl, setPreviewUrl] = useState<string | null>(null);
  const [categories, setCategories] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [editingCategory, setEditingCategory] = useState<any>(null);
  const [isAddDialogOpen, setIsAddDialogOpen] = useState(false);
  const [isEditDialogOpen, setIsEditDialogOpen] = useState(false);
  const [isSaving, setIsSaving] = useState(false);
  const [isUpdating, setIsUpdating] = useState(false);

  useEffect(() => {
    console.log("ADD_CATEGORY_DIALOG_OPEN:", isAddDialogOpen);
  }, [isAddDialogOpen]);

  useEffect(() => {
    fetchCategories();
  }, []);

  const fetchCategories = async () => {
    try {
      const { data, error } = await supabase
        .from("product_categories")
        .select("*")
        .order("sort_order", { ascending: true })
        .order("created_at", { ascending: false });
      if (error) {
        toast.error("Failed to load product categories: " + error.message);
      } else {
        setCategories(data || []);
      }
    } catch (err) {
      toast.error("Failed to load product categories");
    } finally {
      setLoading(false);
    }
  };

  const generateSlug = (name: string) => {
    if (!name) return "";
    return name.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/(^-|-$)/g, "");
  };

  const handleEdit = (category: any) => {
    setEditingCategory(category);
    setPreviewUrl(category.image_url || category.image || null);
    setImageFile(null);
    setIsEditDialogOpen(true);
  };

  const handleToggleStatus = async (category: any) => {
    try {
      const currentActive = category.status === "active" || category.is_active !== false;
      const newStatus = !currentActive;
      const { error } = await supabase
        .from("product_categories")
        .update({ status: newStatus ? "active" : "inactive", is_active: newStatus })
        .eq("id", category.id);
      if (error) {
        toast.error("Failed to update status: " + error.message);
      } else {
        toast.success(newStatus ? "Category activated" : "Category deactivated");
        await fetchCategories();
      }
    } catch (err) {
      toast.error("Failed to update status");
    }
  };

  const handleAddSubmit = async (e: any) => {
    e.preventDefault();
    if (isSaving) return;
    setIsSaving(true);
    try {
      const formData = new FormData(e.currentTarget);
      const name = formData.get("name");
      if (!name || String(name).trim() === "") throw new Error("Category name is required");
      let imageUrl = "";
      if (imageFile) {
        const fileExt = (imageFile.name as string).split(".").pop();
        const fileName = "product-category-" + Date.now() + "." + fileExt;
        const { error: uploadError } = await supabase.storage.from("categories").upload(fileName, imageFile);
        if (uploadError) throw new Error(uploadError.message);
        imageUrl = supabase.storage.from("categories").getPublicUrl(fileName).data.publicUrl;
      }
      const slugInput = formData.get("slug");
      const slug = slugInput && String(slugInput).trim() !== "" ? generateSlug(String(slugInput)) : generateSlug(String(name));
      const status = (formData.get("status") as string) || "active";
      const sortOrder = parseInt(formData.get("sort_order") as string) || 0;
      const { error } = await supabase.from("product_categories").insert([{
        name: String(name).trim(),
        slug,
        description: formData.get("description") || "",
        image_url: imageUrl || null,
        image: imageUrl || null,
        sort_order: sortOrder,
        status,
        is_active: status === "active",
      }]);
      if (error) throw error;
      await fetchCategories();
      setIsAddDialogOpen(false);
      setImageFile(null);
      setPreviewUrl(null);
      toast.success("Product category created successfully");
    } catch (error: any) {
      if (error instanceof Error) toast.error(error.message);
      else toast.error("An unexpected error occurred");
    } finally {
      setIsSaving(false);
    }
  };

  const handleUpdateSubmit = async (e: any) => {
    e.preventDefault();
    if (isUpdating || !editingCategory) return;
    setIsUpdating(true);
    try {
      const formData = new FormData(e.currentTarget);
      const name = formData.get("name");
      if (!name || String(name).trim() === "") throw new Error("Category name is required");
      let imageUrl = editingCategory.image_url || editingCategory.image || "";
      if (imageFile) {
        const fileExt = (imageFile.name as string).split(".").pop();
        const fileName = "product-category-" + Date.now() + "." + fileExt;
        const { error: uploadError } = await supabase.storage.from("categories").upload(fileName, imageFile);
        if (uploadError) throw new Error(uploadError.message);
        imageUrl = supabase.storage.from("categories").getPublicUrl(fileName).data.publicUrl;
      }
      const slugInput = formData.get("slug");
      const slug = slugInput && String(slugInput).trim() !== "" ? generateSlug(String(slugInput)) : generateSlug(String(name));
      const status = (formData.get("status") as string) || (editingCategory.status === "inactive" || editingCategory.is_active === false ? "inactive" : "active");
      const sortOrder = parseInt(formData.get("sort_order") as string) || 0;
      const { error } = await supabase.from("product_categories").update({
        name: String(name).trim(),
        slug,
        description: formData.get("description") || "",
        image_url: imageUrl || null,
        image: imageUrl || null,
        sort_order: sortOrder,
        status,
        is_active: status === "active",
      }).eq("id", editingCategory.id);
      if (error) throw error;
      await fetchCategories();
      setIsEditDialogOpen(false);
      setEditingCategory(null);
      setImageFile(null);
      setPreviewUrl(null);
      toast.success("Product category updated successfully");
    } catch (error: any) {
      if (error instanceof Error) toast.error(error.message);
      else toast.error("An unexpected error occurred");
    } finally {
      setIsUpdating(false);
    }
  };

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-3xl font-bold tracking-tight">Product Categories</h1>
          <p className="text-muted-foreground">Manage product categories for the storefront</p>
        </div>
        <Button type="button" className="rounded-xl text-primary-foreground" style={{ background: "var(--gradient-primary)" }} onClick={(e) => { e.preventDefault(); e.stopPropagation(); console.log("ADD_CATEGORY_CLICK"); setIsAddDialogOpen(true); }}>
          <Plus className="h-4 w-4 mr-2" />Add Category
        </Button>
      </div>

      <Dialog open={isAddDialogOpen} onOpenChange={(open) => { console.log("DIALOG_ONCHANGE", open); setIsAddDialogOpen(open); if (!open) { setImageFile(null); setPreviewUrl(null); } }}>
        <DialogContent className="sm:max-w-[520px] rounded-2xl">
          <DialogHeader>
            <DialogTitle className="font-serif text-2xl">Add Product Category</DialogTitle>
            <DialogDescription>Create a new product category</DialogDescription>
          </DialogHeader>
          <form onSubmit={handleAddSubmit}>
            <div className="max-h-[60vh] overflow-y-auto">
              <div className="space-y-4 py-2">
                <Field label="Category Name"><Input name="name" placeholder="e.g., Skincare" required /></Field>
                <Field label="Slug"><Input name="slug" placeholder="auto-generated from name" /></Field>
                <Field label="Description"><Textarea name="description" placeholder="Category description" /></Field>
                <Field label="Sort Order"><Input name="sort_order" type="number" placeholder="0" defaultValue="0" /></Field>
                <Field label="Status">
                  <Select name="status" defaultValue="active">
                    <SelectTrigger className="rounded-xl"><SelectValue /></SelectTrigger>
                    <SelectContent>
                      <SelectItem value="active">Active</SelectItem>
                      <SelectItem value="inactive">Inactive</SelectItem>
                    </SelectContent>
                  </Select>
                </Field>
                <Field label="Category Image">
                  <div className="space-y-3">
                    {previewUrl && (
                      <div className="relative w-32 h-32 rounded-lg overflow-hidden border">
                        <img src={previewUrl} alt="Preview" className="w-full h-full object-cover" />
                        <button type="button" onClick={() => { setPreviewUrl(null); setImageFile(null); }} className="absolute top-1 right-1 bg-red-500 text-white rounded-full p-1"><X className="h-3 w-3" /></button>
                      </div>
                    )}
                    <Input type="file" accept="image/*" onChange={(e: any) => { const f = e.target.files?.[0]; if (f) { setImageFile(f); setPreviewUrl(URL.createObjectURL(f)); } }} />
                  </div>
                </Field>
              </div>
            </div>
            <DialogFooter className="pt-4 border-t mt-4">
              <Button type="button" variant="outline" className="rounded-xl" onClick={() => setIsAddDialogOpen(false)} disabled={isSaving}>Cancel</Button>
              <Button type="submit" className="rounded-xl text-primary-foreground" style={{ background: "var(--gradient-primary)" }} disabled={isSaving}>
                {isSaving && <Loader2 className="h-4 w-4 mr-2 animate-spin" />}{isSaving ? "Saving..." : "Save Category"}
              </Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>

      <Dialog open={isEditDialogOpen} onOpenChange={(open) => { setIsEditDialogOpen(open); if (!open) { setEditingCategory(null); setImageFile(null); setPreviewUrl(null); } }}>
        <DialogContent className="sm:max-w-[520px] rounded-2xl">
          <DialogHeader>
            <DialogTitle className="font-serif text-2xl">Edit Product Category</DialogTitle>
            <DialogDescription>Update category information</DialogDescription>
          </DialogHeader>
          <form onSubmit={handleUpdateSubmit}>
            <div className="max-h-[60vh] overflow-y-auto">
              <div className="space-y-4 py-2">
                <Field label="Category Name"><Input name="name" defaultValue={editingCategory?.name} required /></Field>
                <Field label="Slug"><Input name="slug" defaultValue={editingCategory?.slug || ""} /></Field>
                <Field label="Description"><Textarea name="description" defaultValue={editingCategory?.description || ""} /></Field>
                <Field label="Sort Order"><Input name="sort_order" type="number" defaultValue={editingCategory?.sort_order?.toString() || "0"} /></Field>
                <Field label="Status">
                  <Select name="status" defaultValue={(editingCategory?.status === "inactive" || editingCategory?.is_active === false) ? "inactive" : "active"}>
                    <SelectTrigger className="rounded-xl"><SelectValue /></SelectTrigger>
                    <SelectContent>
                      <SelectItem value="active">Active</SelectItem>
                      <SelectItem value="inactive">Inactive</SelectItem>
                    </SelectContent>
                  </Select>
                </Field>
                <Field label="Category Image">
                  <div className="space-y-3">
                    {previewUrl && (
                      <div className="relative w-32 h-32 rounded-lg overflow-hidden border">
                        <img src={previewUrl} alt="Preview" className="w-full h-full object-cover" />
                        <button type="button" onClick={() => { setPreviewUrl(null); setImageFile(null); }} className="absolute top-1 right-1 bg-red-500 text-white rounded-full p-1"><X className="h-3 w-3" /></button>
                      </div>
                    )}
                    <Input type="file" accept="image/*" onChange={(e: any) => { const f = e.target.files?.[0]; if (f) { setImageFile(f); setPreviewUrl(URL.createObjectURL(f)); } }} />
                  </div>
                </Field>
              </div>
            </div>
            <DialogFooter className="pt-4 border-t mt-4">
              <Button type="button" variant="outline" className="rounded-xl" onClick={() => setIsEditDialogOpen(false)} disabled={isUpdating}>Cancel</Button>
              <Button type="submit" className="rounded-xl text-primary-foreground" style={{ background: "var(--gradient-primary)" }} disabled={isUpdating}>
                {isUpdating && <Loader2 className="h-4 w-4 mr-2 animate-spin" />}{isUpdating ? "Saving..." : "Update Category"}
              </Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>

      <TableShell
        title="All Product Categories"
        subtitle={categories.length + " categories"}
        headers={["Image", "Name", "Description", "Sort Order", "Status", "Actions"]}
        rows={loading ? [] : categories.map((category: any) => [
          (category.image_url || category.image) ? (
            <img src={category.image_url || category.image} alt={category.name} className="w-10 h-10 rounded object-cover" />
          ) : (
            <div className="w-10 h-10 rounded bg-muted flex items-center justify-center"><ImageIcon className="h-4 w-4" /></div>
          ),
          <div>
            <div className="font-medium">{category.name}</div>
            {category.slug && <div className="text-xs text-muted-foreground">/{category.slug}</div>}
          </div>,
          <div className="max-w-xs truncate">{category.description || "-"}</div>,
          category.sort_order || 0,
          <Button size="sm" variant={(category.status === "active" || category.is_active !== false) ? "default" : "outline"} onClick={() => handleToggleStatus(category)}>
            {(category.status === "active" || category.is_active !== false) ? "Active" : "Inactive"}
          </Button>,
          <div className="flex gap-2">
            <Button size="sm" variant="outline" onClick={() => handleEdit(category)}>Edit</Button>
          </div>,
        ])}
      />
    </div>
  );
}
