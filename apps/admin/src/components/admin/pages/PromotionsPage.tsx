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

interface Promotion {
  id: string;
  title: string;
  description?: string;
  promo_code?: string;
  discount_value: number;
  discount_type: string;
  start_date?: string;
  end_date?: string;
  is_active: boolean;
  applicable_to: string;
  applicable_ids?: string[];
  usage_limit?: number;
  created_at: string;
  updated_at: string;
}

export function PromotionsPage() {
  const [promotions, setPromotions] = useState<Promotion[]>([]);
  const [loading, setLoading] = useState(true);
  const [editingPromotion, setEditingPromotion] = useState<Promotion | null>(null);
  const [isAddDialogOpen, setIsAddDialogOpen] = useState(false);
  const [isEditDialogOpen, setIsEditDialogOpen] = useState(false);

  // Fetch promotions on component mount
  useEffect(() => {
    fetchPromotions();
  }, []);

  const fetchPromotions = async () => {
    try {
      const { data, error } = await supabase
        .from("promotions")
        .select("*")
        .order("created_at", { ascending: false });

      if (error) {
        console.error("Error fetching promotions:", error);
        toast.error("Failed to load promotions");
      } else {
        setPromotions(data || []);
      }
    } catch (err) {
      console.error("Unexpected error fetching promotions:", err);
      toast.error("Failed to load promotions");
    } finally {
      setLoading(false);
    }
  };

  const handleEdit = (promotion: Promotion) => {
    setEditingPromotion(promotion);
    setIsEditDialogOpen(true);
  };

  const handleToggleActive = async (promotionId: string, currentStatus: boolean) => {
    try {
      console.log(
        `Toggling active status for promotion ${promotionId} from ${currentStatus} to ${!currentStatus}`,
      );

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
        toast.error("Admin access required");
        return;
      }

      console.log("User is authenticated as admin, proceeding with status update...");
      console.log("User ID:", user.id);
      console.log("User role from DB:", userData?.role);

      // Test direct query to see if we can access the promotions table
      const { data: testQuery, error: testError } = await supabase
        .from("promotions")
        .select("*")
        .limit(1);

      console.log("Test query result:", { testQuery, testError });

      const { data, error } = await supabase
        .from("promotions")
        .update({ is_active: !currentStatus })
        .eq("id", promotionId)
        .select();

      console.log("Status update result:", { data, error });

      if (error) {
        console.error("Error updating promotion status:", error);
        toast.error(`Failed to update status: ${error.message}`);
      } else {
        console.log("Promotion status updated successfully:", data);
        toast.success(`Promotion ${!currentStatus ? "activated" : "deactivated"} successfully`);
        await fetchPromotions(); // Refresh the list
      }
    } catch (err) {
      console.error("Unexpected error updating status:", err);
      toast.error("Failed to update promotion status");
    }
  };

  const handleDelete = async (promotionId: string) => {
    if (!confirm("Are you sure you want to delete this promotion?")) {
      return;
    }

    try {
      console.log("Attempting to delete promotion with ID:", promotionId);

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
        toast.error("Admin access required to delete promotions");
        return;
      }

      const { data, error } = await supabase
        .from("promotions")
        .delete()
        .eq("id", promotionId)
        .select();

      console.log("Delete operation result:", { data, error });

      if (error) {
        console.error("Error deleting promotion:", error);
        toast.error(`Failed to delete promotion: ${error.message}`);
      } else {
        console.log("Promotion deleted successfully");
        toast.success("Promotion deleted successfully");
        await fetchPromotions(); // Refresh the list
      }
    } catch (err) {
      console.error("Unexpected error deleting promotion:", err);
      toast.error("Failed to delete promotion");
    }
  };

  const handleSubmit = async (formData: FormData) => {
    try {
      console.log("Creating new promotion...");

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
        toast.error("Admin access required to create promotions");
        return;
      }

      console.log("User is authenticated as admin, proceeding with promotion creation...");

      // Create promotion in database
      const { data, error } = await supabase
        .from("promotions")
        .insert([
          {
            title: formData.get("title"),
            description: formData.get("description"),
            promo_code: formData.get("promo_code") || null,
            discount_value: parseFloat(formData.get("discount_value") as string),
            discount_type: formData.get("discount_type"),
            start_date: formData.get("start_date") || null,
            end_date: formData.get("end_date") || null,
            applicable_to: formData.get("applicable_to"),
            usage_limit: formData.get("usage_limit")
              ? parseInt(formData.get("usage_limit") as string)
              : null,
            is_active: true, // New promotions are active by default
          },
        ])
        .select();

      console.log("Database insert result:", { data, error });

      if (error) {
        console.error("Database insertion error:", error);
        toast.error(`Failed to create promotion: ${error.message}`);
        return;
      }

      console.log("Promotion created successfully:", data);
      toast.success("Promotion created successfully!");
      await fetchPromotions(); // Refresh the list
      setIsAddDialogOpen(false);
    } catch (error) {
      console.error("Unexpected error:", error);
      toast.error("An unexpected error occurred");
    }
  };

  const handleUpdate = async (formData: FormData) => {
    if (!editingPromotion) return;

    try {
      console.log("Updating promotion...");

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
        toast.error("Admin access required to update promotions");
        return;
      }

      // Update promotion in database
      const { data, error } = await supabase
        .from("promotions")
        .update({
          title: formData.get("title"),
          description: formData.get("description"),
          promo_code: formData.get("promo_code") || null,
          discount_value: parseFloat(formData.get("discount_value") as string),
          discount_type: formData.get("discount_type"),
          start_date: formData.get("start_date") || null,
          end_date: formData.get("end_date") || null,
          applicable_to: formData.get("applicable_to"),
          usage_limit: formData.get("usage_limit")
            ? parseInt(formData.get("usage_limit") as string)
            : null,
        })
        .eq("id", editingPromotion.id)
        .select();

      console.log("Database update result:", { data, error });

      if (error) {
        console.error("Database update error:", error);
        toast.error(`Failed to update promotion: ${error.message}`);
        return;
      }

      console.log("Promotion updated successfully:", data);
      toast.success("Promotion updated successfully!");
      await fetchPromotions(); // Refresh the list
      setIsEditDialogOpen(false);
      setEditingPromotion(null);
    } catch (error) {
      console.error("Unexpected error:", error);
      toast.error("An unexpected error occurred");
    }
  };

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-3xl font-bold tracking-tight">Promotions</h1>
          <p className="text-muted-foreground">Manage promotional offers and discounts</p>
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
              Add Promotion
            </Button>
          }
          title="Add New Promotion"
          description="Create a new promotional offer"
          submitLabel="Create Promotion"
          onSubmit={handleSubmit}
        >
          <Field label="Title">
            <Input name="title" placeholder="Promotion Title" required />
          </Field>
          <Field label="Description">
            <Input name="description" placeholder="Promotion Description" />
          </Field>
          <Field label="Promo Code">
            <Input name="promo_code" placeholder="Optional promo code" />
          </Field>
          <div className="grid grid-cols-2 gap-3">
            <Field label="Discount Value">
              <Input name="discount_value" type="number" placeholder="Value" required />
            </Field>
            <Field label="Discount Type">
              <Select name="discount_type">
                <SelectTrigger>
                  <SelectValue placeholder="Select type" />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="percentage">Percentage</SelectItem>
                  <SelectItem value="fixed_amount">Fixed Amount</SelectItem>
                </SelectContent>
              </Select>
            </Field>
          </div>
          <div className="grid grid-cols-2 gap-3">
            <Field label="Start Date">
              <Input name="start_date" type="date" />
            </Field>
            <Field label="End Date">
              <Input name="end_date" type="date" />
            </Field>
          </div>
          <Field label="Applicable To">
            <Select name="applicable_to">
              <SelectTrigger>
                <SelectValue placeholder="Select scope" />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="all">All</SelectItem>
                <SelectItem value="services">Services</SelectItem>
                <SelectItem value="providers">Providers</SelectItem>
              </SelectContent>
            </Select>
          </Field>
          <Field label="Usage Limit">
            <Input name="usage_limit" type="number" placeholder="Max usages" />
          </Field>
        </FormDialog>

        {/* Edit Promotion Dialog */}
        <FormDialog
          open={isEditDialogOpen}
          onOpenChange={(open) => {
            setIsEditDialogOpen(open);
            if (!open) {
              setEditingPromotion(null);
            }
          }}
          trigger={<div />} // Controlled by state
          title="Edit Promotion"
          description="Update promotion information"
          submitLabel="Update Promotion"
          onSubmit={handleUpdate}
        >
          {editingPromotion && (
            <>
              <Field label="Title">
                <Input name="title" defaultValue={editingPromotion.title} required />
              </Field>
              <Field label="Description">
                <Input name="description" defaultValue={editingPromotion.description || ""} />
              </Field>
              <Field label="Promo Code">
                <Input
                  name="promo_code"
                  defaultValue={editingPromotion.promo_code || ""}
                  placeholder="Optional promo code"
                />
              </Field>
              <div className="grid grid-cols-2 gap-3">
                <Field label="Discount Value">
                  <Input
                    name="discount_value"
                    type="number"
                    defaultValue={editingPromotion.discount_value.toString()}
                    required
                  />
                </Field>
                <Field label="Discount Type">
                  <Select name="discount_type" defaultValue={editingPromotion.discount_type}>
                    <SelectTrigger>
                      <SelectValue />
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="percentage">Percentage</SelectItem>
                      <SelectItem value="fixed_amount">Fixed Amount</SelectItem>
                    </SelectContent>
                  </Select>
                </Field>
              </div>
              <div className="grid grid-cols-2 gap-3">
                <Field label="Start Date">
                  <Input
                    name="start_date"
                    type="date"
                    defaultValue={editingPromotion.start_date?.split("T")[0] || ""}
                  />
                </Field>
                <Field label="End Date">
                  <Input
                    name="end_date"
                    type="date"
                    defaultValue={editingPromotion.end_date?.split("T")[0] || ""}
                  />
                </Field>
              </div>
              <Field label="Applicable To">
                <Select name="applicable_to" defaultValue={editingPromotion.applicable_to}>
                  <SelectTrigger>
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="all">All</SelectItem>
                    <SelectItem value="services">Services</SelectItem>
                    <SelectItem value="providers">Providers</SelectItem>
                  </SelectContent>
                </Select>
              </Field>
              <Field label="Usage Limit">
                <Input
                  name="usage_limit"
                  type="number"
                  defaultValue={editingPromotion.usage_limit?.toString() || ""}
                  placeholder="Max usages"
                />
              </Field>
            </>
          )}
        </FormDialog>
      </div>

      <TableShell
        title="All Promotions"
        subtitle="Active and inactive promotional offers"
        headers={[
          "Title",
          "Promo Code",
          "Discount",
          "Type",
          "Valid From",
          "Valid Until",
          "Active",
          "Actions",
        ]}
        rows={
          loading
            ? []
            : promotions.map((promo) => [
                promo.title,
                promo.promo_code || "-",
                promo.discount_value.toString(),
                promo.discount_type === "percentage"
                  ? `${promo.discount_value}%`
                  : `$${promo.discount_value}`,
                promo.start_date ? new Date(promo.start_date).toLocaleDateString() : "-",
                promo.end_date ? new Date(promo.end_date).toLocaleDateString() : "No limit",
                <div className="flex items-center gap-2">
                  <span className={promo.is_active ? "text-green-600 font-medium" : "text-red-600"}>
                    {promo.is_active ? "Active" : "Inactive"}
                  </span>
                  <Button
                    size="sm"
                    variant={promo.is_active ? "outline" : "default"}
                    className={
                      promo.is_active ? "text-orange-600 border-orange-600 hover:bg-orange-50" : ""
                    }
                    onClick={() => handleToggleActive(promo.id, promo.is_active)}
                  >
                    {promo.is_active ? "Deactivate" : "Activate"}
                  </Button>
                </div>,
                <div className="flex gap-2">
                  <Button size="sm" variant="outline" onClick={() => handleEdit(promo)}>
                    Edit
                  </Button>
                  <Button
                    size="sm"
                    variant="outline"
                    className="text-destructive"
                    onClick={() => handleDelete(promo.id)}
                  >
                    Delete
                  </Button>
                </div>,
              ])
        }
        filters={
          loading ? (
            <div className="text-sm text-muted-foreground">Loading promotions...</div>
          ) : undefined
        }
      />
    </div>
  );
}
