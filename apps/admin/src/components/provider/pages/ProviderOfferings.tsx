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
import { Checkbox } from "@/components/ui/checkbox";
import { FormDialog, Field } from "@/components/admin/FormDialog";
import { Textarea } from "@/components/ui/textarea";
import { Switch } from "@/components/ui/switch";
import { Sparkles, Plus, Edit, Trash2, DollarSign, Tag, Calendar } from "lucide-react";
import { toast } from "sonner";
import { useNavigate } from "@tanstack/react-router";

type ApprovalStatus = "draft" | "pending" | "approved" | "rejected" | "archived" | "inactive";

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

interface Category {
  id: string;
  name: string;
}

export function ProviderOfferingsPage() {
  const { user } = useAuth();
  const navigate = useNavigate();
  const [services, setServices] = useState<Service[]>([]);
  const [offerings, setOfferings] = useState<ServiceOffering[]>([]);
  const [categories, setCategories] = useState<Category[]>([]);
  const [loading, setLoading] = useState(true);
  const [isCreateDialogOpen, setIsCreateDialogOpen] = useState(false);
  const [isEditDialogOpen, setIsEditDialogOpen] = useState(false);
  const [selectedService, setSelectedService] = useState<Service | null>(null);
  const [editingOffering, setEditingOffering] = useState<ServiceOffering | null>(null);
  const [hasDiscount, setHasDiscount] = useState(false);
  const [discountType, setDiscountType] = useState<"percentage" | "fixed_amount">("percentage");
  const [currency, setCurrency] = useState<"RWF" | "XAF">("RWF");
  const [isAvailable, setIsAvailable] = useState(true);

  useEffect(() => {
    fetchData();
    fetchCategories();
  }, [user]);

  const fetchData = async () => {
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

      const { data: servicesData, error: servicesError } = await supabase
        .from("services")
        .select("*, categories(id, name)")
        .eq("created_by_provider_id", providerId)
        .eq("approval_status", "approved")
        .order("created_at", { ascending: false });

      if (servicesError) throw servicesError;

      const mappedServices = (servicesData || []).map(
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

      const { data: offeringsData, error: offeringsError } = await supabase
        .from("service_provider_services")
        .select("*")
        .eq("provider_id", providerId);

      if (offeringsError) throw offeringsError;

      setServices(mappedServices as Service[]);
      setOfferings(offeringsData || []);
    } catch (err) {
      console.error("Error fetching data:", err);
      toast.error("Failed to load data");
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

  const getOfferingForService = (serviceId: string) => {
    return offerings.find((o) => o.service_id === serviceId);
  };

  const handleCreateOffering = async (formData: FormData) => {
    if (!user || !selectedService) return;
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

      const price = parseFloat(formData.get("price") as string);
      const isDiscountActive = hasDiscount;
      const discountTypeValue = hasDiscount ? discountType : null;
      const discountValue = hasDiscount
        ? parseFloat(formData.get("discount_value") as string)
        : null;
      const promoCode = hasDiscount ? (formData.get("promo_code") as string) || null : null;
      const startDate = hasDiscount ? (formData.get("start_date") as string) || null : null;
      const endDate = hasDiscount ? (formData.get("end_date") as string) || null : null;

      const offeringData = {
        service_id: selectedService.id,
        provider_id: profile.id,
        price,
        currency: currency,
        is_available: isAvailable,
        discount_type: discountTypeValue,
        discount_value: discountValue,
        promo_code: promoCode,
        start_date: startDate,
        end_date: endDate,
        is_discount_active: isDiscountActive,
      };

      const { error } = await supabase.from("service_provider_services").insert([offeringData]);
      if (error) throw error;

      toast.success("Offering created successfully");
      setIsCreateDialogOpen(false);
      setSelectedService(null);
      setHasDiscount(false);
      await fetchData();
    } catch (err) {
      console.error("Error creating offering:", err);
      toast.error("Failed to create offering");
    }
  };

  const handleUpdateOffering = async (formData: FormData) => {
    if (!editingOffering) return;
    try {
      const price = parseFloat(formData.get("price") as string);
      const isDiscountActive = hasDiscount;
      const discountTypeValue = hasDiscount ? discountType : null;
      const discountValue = hasDiscount
        ? parseFloat(formData.get("discount_value") as string)
        : null;
      const promoCode = hasDiscount ? (formData.get("promo_code") as string) || null : null;
      const startDate = hasDiscount ? (formData.get("start_date") as string) || null : null;
      const endDate = hasDiscount ? (formData.get("end_date") as string) || null : null;

      const updates = {
        price,
        currency: currency,
        is_available: isAvailable,
        discount_type: discountTypeValue,
        discount_value: discountValue,
        promo_code: promoCode,
        start_date: startDate,
        end_date: endDate,
        is_discount_active: isDiscountActive,
      };

      const { error } = await supabase
        .from("service_provider_services")
        .update(updates)
        .eq("id", editingOffering.id);

      if (error) throw error;

      toast.success("Offering updated successfully");
      setIsEditDialogOpen(false);
      setEditingOffering(null);
      setHasDiscount(false);
      await fetchData();
    } catch (err) {
      console.error("Error updating offering:", err);
      toast.error("Failed to update offering");
    }
  };

  const handleDeleteOffering = async (offeringId: string) => {
    if (
      !confirm("Are you sure you want to delete this offering? The service definition will remain.")
    )
      return;
    try {
      const { error } = await supabase
        .from("service_provider_services")
        .delete()
        .eq("id", offeringId);

      if (error) throw error;
      toast.success("Offering deleted");
      await fetchData();
    } catch (err) {
      console.error("Error deleting offering:", err);
      toast.error("Failed to delete offering");
    }
  };

  const openCreateDialog = (service: Service) => {
    setSelectedService(service);
    setCurrency("RWF");
    setHasDiscount(false);
    setIsAvailable(true);
    setIsCreateDialogOpen(true);
  };

  const openEditDialog = (offering: ServiceOffering) => {
    setEditingOffering(offering);
    setCurrency(offering.currency as "RWF" | "XAF");
    setHasDiscount(offering.is_discount_active && offering.discount_type != null);
    setDiscountType(offering.discount_type === "fixed_amount" ? "fixed_amount" : "percentage");
    setIsAvailable(offering.is_available);
    setIsEditDialogOpen(true);
  };

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-3xl font-serif font-semibold text-foreground">Service Offerings</h1>
          <p className="text-sm text-muted-foreground">
            Configure pricing, availability, and discounts for your approved services.
          </p>
        </div>
      </div>

      {loading ? (
        <div className="flex items-center justify-center py-12">
          <div className="text-center">
            <div className="inline-block w-8 h-8 border-4 border-primary/30 border-t-primary rounded-full animate-spin mb-4" />
            <p className="text-sm text-muted-foreground">Loading offerings...</p>
          </div>
        </div>
      ) : services.length === 0 ? (
        <Card className="p-12 rounded-2xl border-border/60 text-center">
          <Sparkles className="h-12 w-12 text-muted-foreground mx-auto mb-4" />
          <h3 className="text-lg font-semibold mb-2">No approved services yet</h3>
          <p className="text-sm text-muted-foreground">
            Create and get your services approved first, then configure offerings here.
          </p>
        </Card>
      ) : (
        <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4">
          {services.map((service) => {
            const offering = getOfferingForService(service.id);
            return (
              <Card
                key={service.id}
                className="p-5 rounded-2xl border-border/60 shadow-[var(--shadow-soft)]"
              >
                <div className="flex items-start justify-between mb-3">
                  <div>
                    <h3 className="font-medium text-sm">{service.title}</h3>
                    <p className="text-xs text-muted-foreground">
                      {service.category_joined?.name || service.category || "Uncategorized"}
                    </p>
                  </div>
                  <StatusPill
                    tone={
                      service.approval_status === "approved"
                        ? "success"
                        : service.approval_status === "pending"
                          ? "warning"
                          : "info"
                    }
                  >
                    {service.approval_status}
                  </StatusPill>
                </div>

                <div className="space-y-2 mb-4">
                  <div className="flex items-center justify-between">
                    <span className="text-xs text-muted-foreground">Offering</span>
                    <span className="text-xs font-medium">
                      {offering ? "Published" : "Not Created"}
                    </span>
                  </div>
                  {offering && (
                    <>
                      <div className="flex items-center justify-between">
                        <span className="text-xs text-muted-foreground">Price</span>
                        <span className="text-xs font-semibold">
                          {offering.currency} {offering.price.toLocaleString()}
                        </span>
                      </div>
                      <div className="flex items-center justify-between">
                        <span className="text-xs text-muted-foreground">Available</span>
                        <span className="text-xs">{offering.is_available ? "Yes" : "No"}</span>
                      </div>
                      {offering.is_discount_active && offering.discount_type && (
                        <div className="flex items-center justify-between">
                          <span className="text-xs text-muted-foreground">Discount</span>
                          <span className="text-xs font-medium text-green-600">
                            {offering.discount_value}
                            {offering.discount_type === "percentage"
                              ? "%"
                              : ` ${offering.currency}`}
                          </span>
                        </div>
                      )}
                      {offering.promo_code && (
                        <div className="flex items-center justify-between">
                          <span className="text-xs text-muted-foreground">Promo</span>
                          <span className="text-xs font-medium">{offering.promo_code}</span>
                        </div>
                      )}
                    </>
                  )}
                </div>

                <div className="flex items-center gap-2 pt-3 border-t border-border">
                  {!offering ? (
                    <Button
                      size="sm"
                      className="rounded-xl flex-1"
                      onClick={() => openCreateDialog(service)}
                    >
                      <Plus className="h-3.5 w-3.5 mr-1" />
                      Create Offering
                    </Button>
                  ) : (
                    <>
                      <Button
                        size="sm"
                        variant="outline"
                        className="rounded-xl flex-1"
                        onClick={() => openEditDialog(offering)}
                      >
                        <Edit className="h-3.5 w-3.5 mr-1" />
                        Edit Offering
                      </Button>
                      <Button
                        size="sm"
                        variant="outline"
                        className="rounded-xl text-destructive border-destructive/30"
                        onClick={() => handleDeleteOffering(offering.id)}
                      >
                        <Trash2 className="h-3.5 w-3.5" />
                      </Button>
                    </>
                  )}
                </div>
              </Card>
            );
          })}
        </div>
      )}

      <FormDialog
        open={isCreateDialogOpen}
        onOpenChange={setIsCreateDialogOpen}
        trigger={<div />}
        title="Create Offering"
        description={selectedService ? `Configure offering for "${selectedService.title}"` : ""}
        submitLabel="Create Offering"
        successMessage="Offering created successfully"
        onSubmit={handleCreateOffering}
      >
        {selectedService && (
          <>
            <div className="grid grid-cols-2 gap-3">
              <Field label="Price (required)">
                <Input name="price" type="number" placeholder="8000" required />
              </Field>
              <Field label="Currency">
                <Select
                  name="currency"
                  value={currency}
                  onValueChange={(v: "RWF" | "XAF") => setCurrency(v)}
                >
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="RWF">RWF</SelectItem>
                    <SelectItem value="XAF">XAF</SelectItem>
                  </SelectContent>
                </Select>
              </Field>
            </div>
            <div className="flex items-center space-x-2">
              <Switch
                id="is-available"
                checked={isAvailable}
                onCheckedChange={(checked) => setIsAvailable(checked === true)}
              />
              <Label htmlFor="is-available" className="text-sm font-medium">
                Available (visible to customers)
              </Label>
            </div>
            <div className="space-y-3">
              <div className="flex items-center space-x-2">
                <Checkbox
                  id="has-discount"
                  name="has-discount"
                  checked={hasDiscount}
                  onCheckedChange={(checked) => setHasDiscount(checked as boolean)}
                />
                <Label htmlFor="has-discount" className="text-sm font-medium">
                  Enable discount
                </Label>
              </div>
              {hasDiscount && (
                <div className="grid grid-cols-2 gap-3">
                  <Field label="Discount type">
                    <Select
                      name="discount-type"
                      value={discountType}
                      onValueChange={(v: "percentage" | "fixed_amount") => setDiscountType(v)}
                    >
                      <SelectTrigger className="rounded-xl">
                        <SelectValue />
                      </SelectTrigger>
                      <SelectContent>
                        <SelectItem value="percentage">Percentage</SelectItem>
                        <SelectItem value="fixed_amount">Fixed amount</SelectItem>
                      </SelectContent>
                    </Select>
                  </Field>
                  <Field
                    label={`Discount value ${discountType === "percentage" ? "(%)" : `(${currency})`}`}
                  >
                    <Input
                      name="discount_value"
                      type="number"
                      placeholder={discountType === "percentage" ? "10" : "1000"}
                    />
                  </Field>
                </div>
              )}
              {hasDiscount && (
                <>
                  <Field label="Promo code">
                    <Input name="promo_code" placeholder="SUMMER10" />
                  </Field>
                  <div className="grid grid-cols-2 gap-3">
                    <Field label="Start date">
                      <Input name="start_date" type="date" />
                    </Field>
                    <Field label="End date">
                      <Input name="end_date" type="date" />
                    </Field>
                  </div>
                </>
              )}
            </div>
          </>
        )}
      </FormDialog>

      <FormDialog
        open={isEditDialogOpen}
        onOpenChange={(open) => {
          setIsEditDialogOpen(open);
          if (!open) {
            setEditingOffering(null);
            setHasDiscount(false);
          }
        }}
        trigger={<div />}
        title="Edit Offering"
        description={editingOffering ? "Update your service offering" : ""}
        submitLabel="Update Offering"
        successMessage="Offering updated successfully"
        onSubmit={handleUpdateOffering}
      >
        {editingOffering && (
          <>
            <div className="grid grid-cols-2 gap-3">
              <Field label="Price (required)">
                <Input
                  name="price"
                  type="number"
                  defaultValue={editingOffering.price.toString()}
                  required
                />
              </Field>
              <Field label="Currency">
                <Select
                  name="currency"
                  value={currency}
                  onValueChange={(v: "RWF" | "XAF") => setCurrency(v)}
                >
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="RWF">RWF</SelectItem>
                    <SelectItem value="XAF">XAF</SelectItem>
                  </SelectContent>
                </Select>
              </Field>
            </div>
            <div className="flex items-center space-x-2">
              <Switch
                id="is-available-edit"
                checked={isAvailable}
                onCheckedChange={(checked) => setIsAvailable(checked === true)}
              />
              <Label htmlFor="is-available-edit" className="text-sm font-medium">
                Available (visible to customers)
              </Label>
            </div>
            <div className="space-y-3">
              <div className="flex items-center space-x-2">
                <Checkbox
                  id="has-discount-edit"
                  name="has-discount"
                  checked={hasDiscount}
                  onCheckedChange={(checked) => setHasDiscount(checked as boolean)}
                />
                <Label htmlFor="has-discount-edit" className="text-sm font-medium">
                  Enable discount
                </Label>
              </div>
              {hasDiscount && (
                <div className="grid grid-cols-2 gap-3">
                  <Field label="Discount type">
                    <Select
                      name="discount-type"
                      value={discountType}
                      onValueChange={(v: "percentage" | "fixed_amount") => setDiscountType(v)}
                    >
                      <SelectTrigger className="rounded-xl">
                        <SelectValue />
                      </SelectTrigger>
                      <SelectContent>
                        <SelectItem value="percentage">Percentage</SelectItem>
                        <SelectItem value="fixed_amount">Fixed amount</SelectItem>
                      </SelectContent>
                    </Select>
                  </Field>
                  <Field
                    label={`Discount value ${discountType === "percentage" ? "(%)" : `(${currency})`}`}
                  >
                    <Input
                      name="discount_value"
                      type="number"
                      defaultValue={editingOffering.discount_value?.toString() || ""}
                    />
                  </Field>
                </div>
              )}
              {hasDiscount && (
                <>
                  <Field label="Promo code">
                    <Input name="promo_code" defaultValue={editingOffering.promo_code || ""} />
                  </Field>
                  <div className="grid grid-cols-2 gap-3">
                    <Field label="Start date">
                      <Input
                        name="start_date"
                        type="date"
                        defaultValue={editingOffering.start_date || ""}
                      />
                    </Field>
                    <Field label="End date">
                      <Input
                        name="end_date"
                        type="date"
                        defaultValue={editingOffering.end_date || ""}
                      />
                    </Field>
                  </div>
                </>
              )}
            </div>
          </>
        )}
      </FormDialog>
    </div>
  );
}
