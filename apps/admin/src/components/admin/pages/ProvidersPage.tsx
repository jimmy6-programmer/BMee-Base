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
import { Plus, Copy, Mail, XCircle, CheckCircle2, Clock } from "lucide-react";
import { FormDialog, Field } from "@/components/admin/FormDialog";
import { TableShell } from "@/components/admin/DataTable";
import { supabase } from "@project/supabase/client";
import { toast } from "sonner";
import { useAuth } from "@/providers/auth";
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogDescription,
} from "@/components/ui/dialog";
import { getMarket, MARKETS } from "@/lib/markets";

const getCountryFlag = (countryCode: string): string => {
  return getMarket(countryCode)?.countryFlag || "🏳️";
};

const getCountryName = (countryCode: string): string => {
  return getMarket(countryCode)?.countryName || countryCode;
};

const toCountryCode = (value: string | null | undefined): string => {
  if (!value) return "RW";
  const normalizedValue = value.trim().toLocaleLowerCase();
  const market = MARKETS.find(
    ({ countryCode, countryName }) =>
      countryCode.toLocaleLowerCase() === normalizedValue ||
      countryName.toLocaleLowerCase() === normalizedValue,
  );
  if (market) return market.countryCode;
  return value.toUpperCase();
};

interface Provider {
  id: string;
  business_name: string;
  description?: string;
  category: string;
  location: string;
  country?: string;
  rating: number;
  is_verified: boolean;
  image_url?: string;
  created_at: string;
  approval_status?: string;
  provider_user_id?: string | null;
  provider_claim_token?: string | null;
  provider_claim_expires_at?: string | null;
  provider_claim_used_at?: string | null;
}

type ClaimState = "not_invited" | "invitation_sent" | "claimed" | "approved";

function getClaimState(provider: Provider): ClaimState {
  if (provider.provider_user_id) {
    if (provider.approval_status === "approved") return "approved";
    return "claimed";
  }
  if (
    provider.provider_claim_token &&
    !provider.provider_claim_used_at &&
    provider.provider_claim_expires_at &&
    new Date(provider.provider_claim_expires_at) > new Date()
  ) {
    return "invitation_sent";
  }
  return "not_invited";
}

function getClaimBadge(state: ClaimState) {
  switch (state) {
    case "not_invited":
      return <span className="text-xs text-muted-foreground">Not Invited</span>;
    case "invitation_sent":
      return <span className="text-xs text-orange-600 font-medium">Invitation Sent</span>;
    case "claimed":
      return <span className="text-xs text-blue-600 font-medium">Claimed</span>;
    case "approved":
      return <span className="text-xs text-green-600 font-medium">Approved</span>;
  }
}

export function ProvidersPage() {
  const [imageFile, setImageFile] = useState<File | null>(null);
  const [providers, setProviders] = useState<Provider[]>([]);
  const [loading, setLoading] = useState(true);
  const [editingProvider, setEditingProvider] = useState<Provider | null>(null);
  const [isAddDialogOpen, setIsAddDialogOpen] = useState(false);
  const [isEditDialogOpen, setIsEditDialogOpen] = useState(false);
  const [claimDialogOpen, setClaimDialogOpen] = useState(false);
  const [selectedProviderForClaim, setSelectedProviderForClaim] = useState<Provider | null>(null);
  const [claimUrl, setClaimUrl] = useState("");
  const [generatingClaim, setGeneratingClaim] = useState(false);
  const { user } = useAuth();

  // Fetch providers on component mount
  useEffect(() => {
    fetchProviders();
  }, []);

  const fetchProviders = async () => {
    try {
      const { data, error } = await supabase
        .from("service_providers")
        .select("*")
        .order("created_at", { ascending: false });

      if (error) {
        console.error("Error fetching providers:", error);
        toast.error("Failed to load providers");
      } else {
        setProviders(data || []);
      }
    } catch (err) {
      console.error("Unexpected error fetching providers:", err);
      toast.error("Failed to load providers");
    } finally {
      setLoading(false);
    }
  };

  const handleEdit = (provider: Provider) => {
    setEditingProvider(provider);
    setIsEditDialogOpen(true);
  };

  const handleToggleVerified = async (providerId: string, currentStatus: boolean) => {
    try {
      console.log(
        `Toggling verification status for provider ${providerId} from ${currentStatus} to ${!currentStatus}`,
      );

      const { data, error } = await supabase
        .from("service_providers")
        .update({ is_verified: !currentStatus })
        .eq("id", providerId)
        .select();

      if (error) {
        console.error("Error updating provider verification:", error);
        toast.error(`Failed to update verification: ${error.message}`);
      } else {
        console.log("Provider verification updated successfully:", data);
        toast.success(`Provider ${!currentStatus ? "verified" : "unverified"} successfully`);
        await fetchProviders(); // Refresh the list
      }
    } catch (err) {
      console.error("Unexpected error updating verification:", err);
      toast.error("Failed to update provider verification");
    }
  };

  const generateClaimToken = (): string => {
    const chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
    const random = Array.from(crypto.getRandomValues(new Uint8Array(12)))
      .map((byte) => chars[byte % chars.length])
      .join("");
    return random;
  };

  const handleGenerateInvitation = async (provider: Provider) => {
    setGeneratingClaim(true);
    try {
      const claimToken = generateClaimToken();
      const expiresAt = new Date();
      expiresAt.setDate(expiresAt.getDate() + 7);

      const { error } = await supabase
        .from("service_providers")
        .update({
          provider_claim_token: claimToken,
          provider_claim_expires_at: expiresAt.toISOString(),
          provider_claim_used_at: null,
        })
        .eq("id", provider.id);

      if (error) {
        toast.error(`Failed to generate invitation: ${error.message}`);
        return;
      }

      const baseUrl = window.location.origin;
      const url = `${baseUrl}/provider/claim?token=${claimToken}`;
      setClaimUrl(url);
      setSelectedProviderForClaim(provider);
      setClaimDialogOpen(true);
      await fetchProviders();
    } catch (err) {
      toast.error("Failed to generate invitation");
    } finally {
      setGeneratingClaim(false);
    }
  };

  const handleResendInvitation = async (provider: Provider) => {
    setGeneratingClaim(true);
    try {
      const claimToken = generateClaimToken();
      const expiresAt = new Date();
      expiresAt.setDate(expiresAt.getDate() + 7);

      const { error } = await supabase
        .from("service_providers")
        .update({
          provider_claim_token: claimToken,
          provider_claim_expires_at: expiresAt.toISOString(),
          provider_claim_used_at: null,
        })
        .eq("id", provider.id)
        .is("provider_claim_used_at", null);

      if (error) {
        toast.error(`Failed to resend invitation: ${error.message}`);
        return;
      }

      const baseUrl = window.location.origin;
      const url = `${baseUrl}/provider/claim?token=${claimToken}`;
      setClaimUrl(url);
      setSelectedProviderForClaim(provider);
      setClaimDialogOpen(true);
      await fetchProviders();
    } catch (err) {
      toast.error("Failed to resend invitation");
    } finally {
      setGeneratingClaim(false);
    }
  };

  const handleInvalidateInvitation = async (providerId: string) => {
    if (!confirm("Are you sure you want to invalidate this invitation?")) {
      return;
    }

    const { error } = await supabase
      .from("service_providers")
      .update({
        provider_claim_token: null,
        provider_claim_expires_at: null,
      })
      .eq("id", providerId);

    if (error) {
      toast.error(`Failed to invalidate invitation: ${error.message}`);
    } else {
      toast.success("Invitation invalidated");
      await fetchProviders();
    }
  };

  const handleCopyClaimUrl = () => {
    navigator.clipboard.writeText(claimUrl);
    toast.success("Claim URL copied to clipboard");
  };

  const handleDelete = async (providerId: string) => {
    if (
      !confirm(
        "Suspend Provider?\nThis will suspend the provider without deleting its record or existing bookings. Historical bookings, reviews, and provider offerings will be preserved. Continue?",
      )
    ) {
      return;
    }

    console.log("Attempting to suspend provider with ID:", providerId);

    try {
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

      console.log("User is authenticated as admin, proceeding with suspend...");

      // First check if the provider exists
      const { data: existingProvider, error: fetchError } = await supabase
        .from("service_providers")
        .select("*")
        .eq("id", providerId)
        .single();

      console.log("Existing provider:", existingProvider, "Fetch error:", fetchError);

      if (fetchError) {
        console.error("Provider not found or access denied:", fetchError);
        toast.error("Provider not found or access denied");
        return;
      }

      const { data, error } = await supabase
        .from("service_providers")
        .update({ approval_status: "suspended" })
        .eq("id", providerId)
        .select();

      console.log("Suspend operation result:", { data, error });

      if (error) {
        console.error("Error suspending provider:", error);
        toast.error(`Failed to suspend provider: ${error.message}`);
      } else {
        console.log("Provider suspended successfully");
        toast.success("Provider suspended successfully");
        await fetchProviders(); // Refresh the list
      }
    } catch (err) {
      console.error("Unexpected error suspending provider:", err);
      toast.error("Failed to suspend provider");
    }
  };

  const handleUpdate = async (formData: FormData) => {
    if (!editingProvider) return;

    try {
      console.log("Updating provider...");

      // Handle image upload if new image is selected
      let imageUrl = editingProvider.image_url;
      if (imageFile) {
        const fileExt = imageFile.name.split(".").pop();
        const fileName = `provider-${Date.now()}.${fileExt}`;
        console.log("Uploading new image file:", fileName);

        const { data, error } = await supabase.storage
          .from("service-images")
          .upload(fileName, imageFile);

        if (error) {
          toast.error(`Failed to upload image: ${error.message}`);
          return;
        }
        imageUrl = supabase.storage.from("service-images").getPublicUrl(fileName).data.publicUrl;
        console.log("New image URL:", imageUrl);
      }

      // Update provider in database
      const { data, error } = await supabase
        .from("service_providers")
        .update({
          business_name: formData.get("business_name"),
          description: formData.get("description"),
          category: formData.get("category"),
          country: toCountryCode(formData.get("country") as string | null),
          location: formData.get("location"),
          image_url: imageUrl,
        })
        .eq("id", editingProvider.id)
        .select();

      if (error) {
        console.error("Database update error:", error);
        toast.error(`Failed to update provider: ${error.message}`);
        return;
      }

      console.log("Provider updated successfully:", data);
      toast.success("Provider updated successfully!");
      await fetchProviders(); // Refresh the list
      setIsEditDialogOpen(false);
      setEditingProvider(null);
      setImageFile(null);
    } catch (error) {
      console.error("Unexpected error:", error);
      toast.error("An unexpected error occurred");
    }
  };

  const handleSubmit = async (formData: FormData) => {
    if (!user) {
      toast.error("Not authenticated");
      return;
    }
    let imageUrl = "";
    if (imageFile) {
      const fileExt = imageFile.name.split(".").pop();
      const fileName = `provider-${Date.now()}.${fileExt}`;
      console.log("Uploading file:", fileName, "to bucket: service-images");
      const { data, error } = await supabase.storage
        .from("service-images")
        .upload(fileName, imageFile);
      console.log("Upload result:", data, error);
      if (error) {
        toast.error(`Failed to upload image: ${error.message}`);
        return;
      }
      imageUrl = supabase.storage.from("service-images").getPublicUrl(fileName).data.publicUrl;
      console.log("Image URL:", imageUrl);
    }

    // Prepare data for API
    const providerData = {
      business_name: formData.get("business_name"),
      description: formData.get("description"),
      category: formData.get("category"),
      country: toCountryCode(formData.get("country") as string | null),
      location: formData.get("location"),
      image_url: imageUrl,
    };

    try {
      console.log("Inserting provider directly into Supabase...");

      // Get current user to verify admin status
      const {
        data: { user },
        error: userError,
      } = await supabase.auth.getUser();
      if (userError || !user) {
        toast.error("Authentication required");
        return;
      }

      // Check if user is admin (this will be enforced by RLS policy)
      const { data: userData, error: roleError } = await supabase
        .from("users")
        .select("role")
        .eq("id", user.id)
        .single();

      if (roleError || userData?.role !== "admin") {
        toast.error("Admin access required to create providers");
        return;
      }

      // Insert provider directly into database
      const { data, error } = await supabase
        .from("service_providers")
        .insert([
          {
            business_name: providerData.business_name,
            description: providerData.description,
            category: providerData.category,
            country: formData.get("country"),
            location: providerData.location,
            image_url: providerData.image_url,
            user_id: user.id, // Admin user ID
            approval_status: "pending",
          },
        ])
        .select();

      if (error) {
        console.error("Database insertion error:", error);
        toast.error(`Failed to create provider: ${error.message}`);
        return;
      }

      console.log("Provider created successfully in database:", data);
      toast.success("Provider created successfully!");

      // Refresh the providers list
      await fetchProviders();
    } catch (error) {
      console.error("Unexpected error:", error);
      toast.error("An unexpected error occurred");
    }
  };

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-3xl font-bold tracking-tight">Service Providers</h1>
          <p className="text-muted-foreground">Manage service providers and their profiles</p>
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
              Add Provider
            </Button>
          }
          title="Add New Provider"
          description="Register a new service provider on the platform"
          submitLabel="Create Provider"
          onSubmit={handleSubmit}
        >
          <Field label="Business Name">
            <Input name="business_name" placeholder="Business Name" required />
          </Field>
          <Field label="Description">
            <Input name="description" placeholder="Business Description" />
          </Field>
          <Field label="Category">
            <Input name="category" placeholder="e.g., Beauty, Wellness" required />
          </Field>
          <Field label="Country">
            <Select name="country" required>
              <SelectTrigger className="rounded-xl">
                <SelectValue placeholder="Select country" />
              </SelectTrigger>
              <SelectContent>
                {MARKETS.map((market) => (
                  <SelectItem key={market.countryCode} value={market.countryCode}>
                    {market.countryFlag} {market.countryName}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </Field>
          <Field label="Location">
            <Input name="location" placeholder="City" required />
          </Field>
          <Field label="Image">
            <Input
              type="file"
              accept="image/*"
              onChange={(e) => setImageFile(e.target.files?.[0] || null)}
            />
          </Field>
        </FormDialog>

        {/* Edit Provider Dialog */}
        <FormDialog
          open={isEditDialogOpen}
          onOpenChange={(open) => {
            setIsEditDialogOpen(open);
            if (!open) {
              setEditingProvider(null);
              setImageFile(null);
            }
          }}
          trigger={<div />} // Controlled by state
          title="Edit Provider"
          description="Update service provider information"
          submitLabel="Update Provider"
          onSubmit={handleUpdate}
        >
          {editingProvider && (
            <>
              <Field label="Business Name">
                <Input name="business_name" defaultValue={editingProvider.business_name} required />
              </Field>
              <Field label="Description">
                <Input name="description" defaultValue={editingProvider.description || ""} />
              </Field>
              <Field label="Category">
                <Input name="category" defaultValue={editingProvider.category} required />
              </Field>
              <Field label="Country">
                <Select name="country" defaultValue={toCountryCode(editingProvider.country)}>
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    {MARKETS.map((market) => (
                      <SelectItem key={market.countryCode} value={market.countryCode}>
                        {market.countryFlag} {market.countryName}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
              </Field>
              <Field label="Location">
                <Input name="location" defaultValue={editingProvider.location} required />
              </Field>
              <Field label="Image">
                <Input
                  type="file"
                  accept="image/*"
                  onChange={(e) => setImageFile(e.target.files?.[0] || null)}
                />
                {editingProvider.image_url && (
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
        title="All Providers"
        subtitle="Registered service providers"
        headers={[
          "Image",
          "Business Name",
          "Category",
          "Country",
          "Location",
          "Rating",
          "Verified",
          "Claim Status",
          "Actions",
        ]}
        rows={
          loading
            ? []
            : providers.map((provider) => {
                const claimState = getClaimState(provider);
                return [
                  provider.image_url ? (
                    <img
                      src={provider.image_url}
                      alt="Provider"
                      className="w-10 h-10 rounded-full object-cover"
                    />
                  ) : (
                    <div className="w-10 h-10 rounded-full bg-muted flex items-center justify-center text-xs text-muted-foreground">
                      No Image
                    </div>
                  ),
                  provider.business_name,
                  provider.category,
                  provider.country
                    ? getCountryFlag(provider.country) + " " + getCountryName(provider.country)
                    : "Not specified",
                  provider.location,
                  provider.rating.toString(),
                  <div className="flex items-center gap-2">
                    <span
                      className={
                        provider.is_verified ? "text-green-600 font-medium" : "text-red-600"
                      }
                    >
                      {provider.is_verified ? "Verified" : "Unverified"}
                    </span>
                    <Button
                      size="sm"
                      variant={provider.is_verified ? "outline" : "default"}
                      className={
                        provider.is_verified
                          ? "text-orange-600 border-orange-600 hover:bg-orange-50"
                          : ""
                      }
                      onClick={() => handleToggleVerified(provider.id, provider.is_verified)}
                    >
                      {provider.is_verified ? "Unverify" : "Verify"}
                    </Button>
                  </div>,
                  <div className="space-y-1">
                    {getClaimBadge(claimState)}
                    {claimState === "claimed" && provider.provider_claim_used_at && (
                      <p className="text-xs text-muted-foreground">
                        Claimed {new Date(provider.provider_claim_used_at).toLocaleDateString()}
                      </p>
                    )}
                  </div>,
                  <div className="flex flex-wrap gap-2">
                    <Button size="sm" variant="outline" onClick={() => handleEdit(provider)}>
                      Edit
                    </Button>
                    {claimState === "not_invited" && (
                      <Button
                        size="sm"
                        onClick={() => handleGenerateInvitation(provider)}
                        disabled={generatingClaim}
                      >
                        <Mail className="h-4 w-4 mr-1" />
                        Invite
                      </Button>
                    )}
                    {claimState === "invitation_sent" && (
                      <>
                        <Button
                          size="sm"
                          variant="outline"
                          onClick={() => handleResendInvitation(provider)}
                          disabled={generatingClaim}
                        >
                          <Mail className="h-4 w-4 mr-1" />
                          Resend
                        </Button>
                        <Button
                          size="sm"
                          variant="outline"
                          className="text-destructive"
                          onClick={() => handleInvalidateInvitation(provider.id)}
                        >
                          <XCircle className="h-4 w-4 mr-1" />
                          Invalidate
                        </Button>
                      </>
                    )}
                    {claimState === "claimed" && (
                      <span className="text-xs text-muted-foreground flex items-center">
                        <CheckCircle2 className="h-4 w-4 mr-1 text-green-600" />
                        Claimed
                      </span>
                    )}
                    <Button
                      size="sm"
                      variant="outline"
                      className="text-warning"
                      onClick={() => handleDelete(provider.id)}
                    >
                      Suspend
                    </Button>
                  </div>,
                ];
              })
        }
        filters={
          loading ? (
            <div className="text-sm text-muted-foreground">Loading providers...</div>
          ) : undefined
        }
      />
      <Dialog open={claimDialogOpen} onOpenChange={setClaimDialogOpen}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Provider Invitation</DialogTitle>
            <DialogDescription>
              Share this secure link with {selectedProviderForClaim?.business_name}. The link will
              expire in 7 days and can only be used once.
            </DialogDescription>
          </DialogHeader>
          <div className="space-y-4">
            <div className="bg-muted/60 rounded-xl p-3">
              <p className="text-xs text-muted-foreground mb-1">Claim URL</p>
              <p className="text-sm font-mono break-all">{claimUrl}</p>
            </div>
            <div className="flex gap-2">
              <Button onClick={handleCopyClaimUrl} className="flex-1 rounded-xl">
                <Copy className="h-4 w-4 mr-2" />
                Copy Link
              </Button>
              <Button
                variant="outline"
                onClick={() => setClaimDialogOpen(false)}
                className="flex-1 rounded-xl"
              >
                Close
              </Button>
            </div>
          </div>
        </DialogContent>
      </Dialog>
    </div>
  );
}
