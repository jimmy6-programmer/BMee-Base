import { PageHeader, StatusPill } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import {
  Plus,
  Edit,
  Trash2,
  Scissors,
  Hand,
  Heart,
  Brush,
  Flower2,
  Sparkles,
  DollarSign,
  Percent,
  Tag,
  Link as LinkIcon,
} from "lucide-react";
import { FormDialog, Field } from "@/components/admin/FormDialog";
import { Input } from "@/components/ui/input";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { Switch } from "@/components/ui/switch";
import { useState, useEffect } from "react";
import { supabase } from "@project/supabase/client";
import { toast } from "sonner";
import {
  getCurrenciesForCountry,
  getCurrencyPrecision,
  getMarketCurrencyError,
} from "@/lib/markets";

const serviceIcons = {
  hair: Scissors,
  nails: Hand,
  skin: Flower2,
  makeup: Brush,
  wellness: Heart,
  default: Sparkles,
};

type ProviderRecord = {
  id: string;
  business_name: string;
  country?: string | null;
};

type ServiceRecord = {
  id: string;
  title: string;
};

type ProviderServiceRecord = {
  id: string;
  provider_id: string;
  service_id: string;
  currency: string;
  price: number;
  is_discount_active?: boolean;
  discount_type?: "percentage" | "fixed_amount" | null;
  discount_value?: number | null;
  promo_code?: string | null;
  start_date?: string | null;
  end_date?: string | null;
  services?: { category?: string; title?: string };
  service_providers?: { business_name?: string };
};

function ProviderServiceForm({
  providersData,
  servicesData,
  initialOffering,
}: {
  providersData: ProviderRecord[];
  servicesData: ServiceRecord[];
  initialOffering?: ProviderServiceRecord | null;
}) {
  const [providerId, setProviderId] = useState(initialOffering?.provider_id || "");
  const initialProvider = providersData.find((provider) => provider.id === providerId);
  const initialCurrency =
    initialOffering?.currency || getCurrenciesForCountry(initialProvider?.country)[0] || "";
  const [currency, setCurrency] = useState(initialCurrency);
  const [hasDiscount, setHasDiscount] = useState(initialOffering?.is_discount_active || false);
  const [discountType, setDiscountType] = useState<"percentage" | "fixed_amount">(
    initialOffering?.discount_type || "percentage",
  );
  const selectedProvider = providersData.find((provider) => provider.id === providerId);
  const currencies = getCurrenciesForCountry(selectedProvider?.country);
  const currencyError = providerId
    ? getMarketCurrencyError(selectedProvider?.country, currency)
    : "Select a provider to choose its market currency.";

  return (
    <div className="space-y-4">
      <div className="grid grid-cols-2 gap-3">
        <Field label="Provider">
          <Select
            name="provider"
            required
            value={providerId}
            onValueChange={(value) => {
              const nextProviderId = value ?? "";
              const nextProvider = providersData.find((provider) => provider.id === nextProviderId);
              setProviderId(nextProviderId);
              setCurrency(getCurrenciesForCountry(nextProvider?.country)[0] || "");
            }}
          >
            <SelectTrigger className="rounded-xl">
              <SelectValue placeholder="Select provider" />
            </SelectTrigger>
            <SelectContent>
              {providersData.map((provider) => (
                <SelectItem key={provider.id} value={provider.id}>
                  {provider.business_name}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
        </Field>
        <Field label="Service">
          <Select name="service" required defaultValue={initialOffering?.service_id}>
            <SelectTrigger className="rounded-xl">
              <SelectValue placeholder="Select service" />
            </SelectTrigger>
            <SelectContent>
              {servicesData.map((service) => (
                <SelectItem key={service.id} value={service.id}>
                  {service.title}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
        </Field>
        <Field label="Currency">
          <Select
            name="currency"
            value={currency}
            onValueChange={(value) => setCurrency(value ?? "")}
            disabled={currencies.length === 0}
          >
            <SelectTrigger className="rounded-xl">
              <SelectValue
                placeholder={providerId ? "Select currency" : "Select a provider first"}
              />
            </SelectTrigger>
            <SelectContent>
              {currencies.map((currencyOption) => (
                <SelectItem key={currencyOption} value={currencyOption}>
                  {currencyOption}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
          {currencyError && (
            <p role="alert" className="text-xs text-destructive">
              {currencyError}
            </p>
          )}
          <p className="text-xs text-muted-foreground">
            Currency options follow the selected provider’s registered country.
          </p>
        </Field>
      </div>

      <Field label={`Price (${currency})`}>
        <Input
          name="price"
          required
          type="number"
          step={getCurrencyPrecision(currency) === 2 ? "0.01" : "1"}
          defaultValue={initialOffering?.price}
          placeholder={currency === "RWF" ? "8000" : "15000"}
          className="rounded-xl"
        />
      </Field>

      <div className="space-y-3">
        <div className="flex items-center space-x-2">
          <Switch
            id="has-discount"
            name="has-discount"
            checked={hasDiscount}
            onCheckedChange={setHasDiscount}
          />
          <label htmlFor="has-discount" className="text-sm font-medium">
            Enable discount
          </label>
        </div>

        {hasDiscount && (
          <div className="grid grid-cols-2 gap-3">
            <Field label="Discount type">
              <Select
                name="discount-type"
                value={discountType}
                onValueChange={(value: "percentage" | "fixed_amount") => setDiscountType(value)}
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
                name="discount-value"
                type="number"
                step={
                  discountType === "percentage" || getCurrencyPrecision(currency) === 2
                    ? "0.01"
                    : "1"
                }
                defaultValue={initialOffering?.discount_value ?? ""}
                placeholder={
                  discountType === "percentage" ? "10" : currency === "RWF" ? "1000" : "1500"
                }
                className="rounded-xl"
              />
            </Field>
          </div>
        )}

        {hasDiscount && (
          <>
            <Field label="Promo code (optional)">
              <Input
                name="promo-code"
                placeholder="SUMMER10"
                defaultValue={initialOffering?.promo_code || ""}
                className="rounded-xl"
              />
            </Field>
            <div className="grid grid-cols-2 gap-3">
              <Field label="Start date">
                <Input
                  name="start-date"
                  type="date"
                  defaultValue={initialOffering?.start_date?.slice(0, 10) || ""}
                  className="rounded-xl"
                />
              </Field>
              <Field label="End date">
                <Input
                  name="end-date"
                  type="date"
                  defaultValue={initialOffering?.end_date?.slice(0, 10) || ""}
                  className="rounded-xl"
                />
              </Field>
            </div>
          </>
        )}
      </div>
    </div>
  );
}

export function ProviderServicesPage() {
  const [selectedProvider, setSelectedProvider] = useState<string>("all");
  const [providerServicesData, setProviderServicesData] = useState<ProviderServiceRecord[]>([]);
  const [servicesData, setServicesData] = useState<ServiceRecord[]>([]);
  const [providersData, setProvidersData] = useState<ProviderRecord[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [isAddDialogOpen, setIsAddDialogOpen] = useState(false);
  const [createFormKey, setCreateFormKey] = useState(0);
  const [editingOffering, setEditingOffering] = useState<ProviderServiceRecord | null>(null);

  const fetchData = async () => {
    try {
      setLoading(true);
      setError(null);

      // Fetch provider services with joined data
      const { data: psData, error: psError } = await supabase
        .from("service_provider_services")
        .select(
          `
          *,
          services:service_id (
            id,
            title,
            category
          ),
          service_providers:provider_id (
            id,
            business_name
          )
        `,
        )
        .eq("is_available", true);

      if (psError) throw psError;

      // Fetch all services
      const { data: sData, error: sError } = await supabase
        .from("services")
        .select("*")
        .eq("is_active", true);

      if (sError) throw sError;

      // Fetch all providers
      const { data: pData, error: pError } = await supabase
        .from("service_providers")
        .select("id, business_name, country");

      if (pError) throw pError;

      setProviderServicesData((psData || []) as ProviderServiceRecord[]);
      setServicesData((sData || []) as ServiceRecord[]);
      setProvidersData((pData || []) as ProviderRecord[]);
    } catch (error) {
      console.error("Error fetching provider services data:", error);
      setError(error instanceof Error ? error.message : "Failed to load data");
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    fetchData();
  }, []);

  const filteredServices =
    selectedProvider === "all"
      ? providerServicesData
      : providerServicesData.filter((ps) => ps.provider_id === selectedProvider);

  const saveOffering = async (formData: FormData, offeringId?: string) => {
    try {
      const providerId = String(formData.get("provider") || "");
      const provider = providersData.find((item) => item.id === providerId);
      if (!provider) throw new Error("Select a provider with a supported market before saving.");

      const currency = String(formData.get("currency") || "");
      const currencyError = getMarketCurrencyError(provider.country, currency);
      if (currencyError) throw new Error(currencyError);

      const price = Number(formData.get("price"));
      if (!Number.isFinite(price)) throw new Error("Enter a valid price in the selected currency.");

      const hasDiscount = formData.get("has-discount") === "on";
      const data = {
        service_id: String(formData.get("service") || ""),
        provider_id: providerId,
        currency,
        price,
        discount_type: hasDiscount
          ? (formData.get("discount-type") as "percentage" | "fixed_amount")
          : null,
        discount_value: hasDiscount ? Number(formData.get("discount-value")) : null,
        promo_code: hasDiscount ? String(formData.get("promo-code") || "") || null : null,
        start_date: hasDiscount ? String(formData.get("start-date") || "") || null : null,
        end_date: hasDiscount ? String(formData.get("end-date") || "") || null : null,
        is_discount_active: hasDiscount,
        is_available: true,
      };

      const result = offeringId
        ? await supabase.from("service_provider_services").update(data).eq("id", offeringId)
        : await supabase.from("service_provider_services").insert([data]);

      if (result.error) throw result.error;

      await fetchData();
    } catch (saveError) {
      const message =
        saveError instanceof Error ? saveError.message : "Unable to save this provider offering.";
      console.error("Error saving provider service offering:", saveError);
      toast.error(`Failed to save provider offering: ${message}`);
      throw saveError;
    }
  };

  return (
    <div>
      <PageHeader
        title="Provider Service Offerings"
        subtitle="Manage provider-specific offerings: pricing, discounts, availability, and promotions for generic services."
        actions={
          <FormDialog
            open={isAddDialogOpen}
            onOpenChange={(open) => {
              setIsAddDialogOpen(open);
              if (open) setCreateFormKey((key) => key + 1);
            }}
            title="Add Provider Service Offering"
            description="Configure pricing, discounts, and availability for a provider's service offering."
            submitLabel="Add offering"
            successMessage="Provider service offering added"
            onSubmit={(formData) => saveOffering(formData)}
            trigger={
              <Button
                className="rounded-xl text-primary-foreground"
                style={{ background: "var(--gradient-primary)" }}
              >
                <Plus className="h-4 w-4 mr-1.5" />
                Add provider offering
              </Button>
            }
          >
            <ProviderServiceForm
              key={createFormKey}
              providersData={providersData}
              servicesData={servicesData}
            />
          </FormDialog>
        }
      />

      <FormDialog
        open={!!editingOffering}
        onOpenChange={(open) => {
          if (!open) setEditingOffering(null);
        }}
        trigger={<div />}
        title="Edit Provider Service Offering"
        description="Update this provider's offering and pricing in its market currency."
        submitLabel="Save changes"
        successMessage="Provider service offering updated"
        onSubmit={(formData) =>
          editingOffering ? saveOffering(formData, editingOffering.id) : undefined
        }
      >
        {editingOffering && (
          <ProviderServiceForm
            key={editingOffering.id}
            providersData={providersData}
            servicesData={servicesData}
            initialOffering={editingOffering}
          />
        )}
      </FormDialog>

      {/* Provider filter */}
      <Card className="p-4 mb-6 rounded-2xl">
        <div className="flex items-center gap-4">
          <label className="text-sm font-medium">Filter by provider:</label>
          <Select value={selectedProvider} onValueChange={setSelectedProvider}>
            <SelectTrigger className="w-48 rounded-xl">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="all">All providers</SelectItem>
              {providersData.map((provider) => (
                <SelectItem key={provider.id} value={provider.id}>
                  {provider.business_name}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
        </div>
      </Card>

      {loading ? (
        <div className="flex items-center justify-center py-12">
          <div className="text-center">
            <div className="inline-block w-8 h-8 border-4 border-primary/30 border-t-primary rounded-full animate-spin mb-4" />
            <p className="text-sm text-muted-foreground">Loading provider services...</p>
          </div>
        </div>
      ) : error ? (
        <div className="flex items-center justify-center py-12">
          <div className="text-center max-w-md">
            <div className="inline-block w-12 h-12 bg-destructive/10 rounded-full flex items-center justify-center mb-4">
              <svg
                xmlns="http://www.w3.org/2000/svg"
                className="h-6 w-6 text-destructive"
                fill="none"
                viewBox="0 0 24 24"
                stroke="currentColor"
                strokeWidth={2}
              >
                <path
                  strokeLinecap="round"
                  strokeLinejoin="round"
                  d="M12 9v3m0 4h.01m-6.938 4h13.856c1.54 0 2.502-1.667 1.732-2.5L13.732 4c-.77-.833-1.964-.833-2.732 0L4.082 16.5c-.77.833.192 2.5 1.732 2.5z"
                />
              </svg>
            </div>
            <h3 className="text-lg font-semibold mb-2">Failed to load data</h3>
            <p className="text-sm text-muted-foreground mb-4">{error}</p>
            <Button onClick={fetchData} className="rounded-xl">
              Try again
            </Button>
          </div>
        </div>
      ) : filteredServices.length === 0 ? (
        <div className="flex items-center justify-center py-12">
          <div className="text-center max-w-md">
            <div className="inline-block w-12 h-12 bg-muted rounded-full flex items-center justify-center mb-4">
              <LinkIcon className="h-6 w-6 text-muted-foreground" />
            </div>
            <h3 className="text-lg font-semibold mb-2">No provider services yet</h3>
            <p className="text-sm text-muted-foreground mb-4">
              No providers have been assigned services yet. Start by adding service offerings to
              providers.
            </p>
          </div>
        </div>
      ) : (
        <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4">
          {filteredServices.map((ps) => {
            const Icon =
              serviceIcons[ps.services?.category as keyof typeof serviceIcons] ||
              serviceIcons.default;

            return (
              <Card
                key={ps.id}
                className="p-5 rounded-2xl border-border/60 shadow-[var(--shadow-soft)] hover:shadow-[var(--shadow-elegant)] transition-all"
              >
                <div className="flex items-start justify-between mb-3">
                  <div className="flex items-center gap-3">
                    <Avatar className="h-10 w-10">
                      <AvatarFallback>
                        {ps.service_providers?.business_name
                          ?.split(" ")
                          .map((n: string) => n[0])
                          .join("") || "SP"}
                      </AvatarFallback>
                    </Avatar>
                    <div>
                      <div className="font-medium text-sm">
                        {ps.service_providers?.business_name}
                      </div>
                      <div className="text-xs text-muted-foreground">{ps.services?.title}</div>
                    </div>
                  </div>
                  <Badge variant="outline" className="text-xs">
                    {ps.services?.category}
                  </Badge>
                </div>

                <div className="space-y-2 mb-4">
                  <div className="flex items-center justify-between">
                    <span className="text-sm text-muted-foreground">Price</span>
                    <span className="font-semibold">
                      {ps.currency || "RWF"} {ps.price?.toLocaleString()}
                    </span>
                  </div>

                  {ps.is_discount_active && ps.discount_type && (
                    <div className="flex items-center justify-between">
                      <span className="text-sm text-muted-foreground">Discount</span>
                      <div className="flex items-center gap-1">
                        {ps.discount_type === "percentage" ? (
                          <Percent className="h-3 w-3 text-green-600" />
                        ) : (
                          <DollarSign className="h-3 w-3 text-green-600" />
                        )}
                        <span className="text-sm font-medium text-green-600">
                          {ps.discount_value}
                          {ps.discount_type === "percentage" ? "%" : ` ${ps.currency || "RWF"}`}
                        </span>
                      </div>
                    </div>
                  )}

                  {ps.promo_code && (
                    <div className="flex items-center justify-between">
                      <span className="text-sm text-muted-foreground">Promo code</span>
                      <Badge variant="secondary" className="text-xs">
                        <Tag className="h-3 w-3 mr-1" />
                        {ps.promo_code}
                      </Badge>
                    </div>
                  )}
                </div>

                <div className="flex items-center gap-2 pt-3 border-t border-border">
                  <Button
                    size="sm"
                    variant="outline"
                    className="rounded-xl flex-1"
                    onClick={() => setEditingOffering(ps)}
                  >
                    <Edit className="h-3.5 w-3.5 mr-1" />
                    Edit
                  </Button>
                  <Button
                    size="sm"
                    variant="outline"
                    className="rounded-xl text-destructive border-destructive/30"
                  >
                    <Trash2 className="h-3.5 w-3.5" />
                  </Button>
                </div>
              </Card>
            );
          })}
        </div>
      )}
    </div>
  );
}
