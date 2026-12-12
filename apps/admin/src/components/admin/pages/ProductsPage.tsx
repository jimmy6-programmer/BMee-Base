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
import { Plus, X, ArrowUp, ArrowDown } from "lucide-react";
import { FormDialog, Field } from "@/components/admin/FormDialog";
import { TableShell } from "@/components/admin/DataTable";
import { supabase } from "@project/supabase/client";
import { toast } from "sonner";
import {
  getCurrenciesForCountry,
  getCurrencyPrecision,
  getMarketCurrencyError,
  MARKETS,
} from "@/lib/markets";

interface Product {
  id: string;
  name: string;
  description?: string;
  ingredients?: string;
  usage_instructions?: string;
  image_url?: string;
  image_urls?: string[];
  price: number;
  original_price: number;
  stock_quantity: number;
  is_active: boolean;
  country: string;
  currency: string;
  created_at: string;
  updated_at: string;
  is_discount_active?: boolean;
  discount_type?: string;
  discount_value?: number;
  promo_code?: string;
  start_date?: string;
  end_date?: string;
}

export function ProductsPage() {
  const [imageFiles, setImageFiles] = useState<File[]>([]);
  const [imagePreviews, setImagePreviews] = useState<string[]>([]);
  const [products, setProducts] = useState<Product[]>([]);
  const [loading, setLoading] = useState(true);
  const [editingProduct, setEditingProduct] = useState<Product | null>(null);
  const [isAddDialogOpen, setIsAddDialogOpen] = useState(false);
  const [createCountry, setCreateCountry] = useState("RW");
  const [createCurrency, setCreateCurrency] = useState("RWF");
  const [isEditDialogOpen, setIsEditDialogOpen] = useState(false);
  const [editCountry, setEditCountry] = useState("RW");
  const [editCurrency, setEditCurrency] = useState("RWF");
  const [editImageUrls, setEditImageUrls] = useState<string[]>([]);
  const [togglingIds, setTogglingIds] = useState<Set<string>>(new Set());
  const [categories, setCategories] = useState<any[]>([]);
  const [selectedCategoryId, setSelectedCategoryId] = useState<string>('');
  const [editSelectedCategoryId, setEditSelectedCategoryId] = useState<string>('');

  const [hasDiscount, setHasDiscount] = useState(false);
  const [discountType, setDiscountType] = useState("percentage");
  const [discountValue, setDiscountValue] = useState("");
  const [promoCode, setPromoCode] = useState("");
  const [startDate, setStartDate] = useState("");
  const [endDate, setEndDate] = useState("");

  useEffect(() => {
    fetchProducts();
    fetchCategories();
  }, []);

  const fetchCategories = async () => {
    try {
      const { data } = await supabase.from('product_categories').select('*').order('sort_order');
      setCategories(data || []);
    } catch (e) {
      console.error(e);
    }
  };

  // Keep the edit form's country in sync with the product being edited.
  useEffect(() => {
    setEditCountry(editingProduct?.country || "RW");
    setEditCurrency(
      editingProduct?.currency ||
        getCurrenciesForCountry(editingProduct?.country || "RW")[0] ||
        "RWF",
    );
  }, [editingProduct]);

  const fetchProducts = async () => {
    try {
      const { data, error } = await supabase
        .from("products")
        .select("*")
        .order("created_at", { ascending: false });

      if (error) {
        console.error("Error fetching products:", error);
        toast.error("Failed to load products");
      } else {
        setProducts(data || []);
      }
    } catch (err) {
      console.error("Unexpected error fetching products:", err);
      toast.error("Failed to load products");
    } finally {
      setLoading(false);
    }
  };

  const handleEdit = (product: Product) => {
    setEditingProduct(product);
    setEditCountry(product.country);
    const existingImages =
      product.image_urls && product.image_urls.length > 0
        ? product.image_urls
        : product.image_url
          ? [product.image_url]
          : [];
    setEditImageUrls(existingImages);
    setImageFiles([]);
    setHasDiscount(product.is_discount_active || false);
    setDiscountType(product.discount_type === "fixed_amount" ? "fixed_amount" : "percentage");
    setDiscountValue(product.discount_value?.toString() || "");
    setPromoCode(product.promo_code || "");
    setStartDate(product.start_date ? product.start_date.slice(0, 16) : "");
    setEndDate(product.end_date ? product.end_date.slice(0, 16) : "");
    setEditSelectedCategoryId((product as any).category_id || '');
    setIsEditDialogOpen(true);
  };

  const handleDelete = async (productId: string) => {
    if (!confirm("Are you sure you want to delete this product?")) {
      return;
    }

    try {
      console.log("Attempting to delete product with ID:", productId);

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
        toast.error("Admin access required to delete products");
        return;
      }

      const { data, error } = await supabase.from("products").delete().eq("id", productId).select();

      console.log("Delete operation result:", { data, error });

      if (error) {
        console.error("Error deleting product:", error);
        toast.error(`Failed to delete product: ${error.message}`);
      } else {
        console.log("Product deleted successfully");
        toast.success("Product deleted successfully");
        await fetchProducts();
      }
    } catch (err) {
      console.error("Unexpected error deleting product:", err);
      toast.error("Failed to delete product");
    }
  };

  const handleSubmit = async (formData: FormData) => {
    try {
      const country = String(formData.get("country") || "RW");
      const currency = String(formData.get("currency") || "RWF");
      const currencyError = getMarketCurrencyError(country, currency);
      if (currencyError) throw new Error(currencyError);

      console.log("Creating new product...");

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
        toast.error("Admin access required to create products");
        return;
      }

      console.log("User is authenticated as admin, proceeding with product creation...");

      const imageUrls: string[] = [];
      if (imageFiles && imageFiles.length > 0) {
        for (let i = 0; i < imageFiles.length; i++) {
          const file = imageFiles[i];
          const fileExt = file.name.split(".").pop();
          const fileName = `product-${Date.now()}-${i}.${fileExt}`;
          const { error } = await supabase.storage.from("service-images").upload(fileName, file);
          if (error) {
            console.error("Upload error:", error);
            toast.error(`Failed to upload image: ${error.message}`);
            return;
          }
          const publicUrl = supabase.storage.from("service-images").getPublicUrl(fileName)
            .data.publicUrl;
          imageUrls.push(publicUrl);
        }
      }
      const imageUrl = imageUrls.length > 0 ? imageUrls[0] : "";

      const { data, error } = await supabase
        .from("products")
        .insert([
          {
            name: formData.get("name"),
            description: formData.get("description"),
            ingredients: formData.get("ingredients"),
            usage_instructions: formData.get("usage_instructions"),
            price: parseFloat(formData.get("price") as string),
            original_price: parseFloat(formData.get("original_price") as string) || 0,
            stock_quantity: parseInt(formData.get("stock_quantity") as string),
            image_url: imageUrl,
            image_urls: imageUrls,
            is_active: true,
            country,
            currency,
            is_discount_active: hasDiscount,
            discount_type: hasDiscount ? discountType : null,
            discount_value: hasDiscount && discountValue ? parseFloat(discountValue) : null,
            promo_code: hasDiscount && promoCode ? promoCode.toUpperCase() : null,
            start_date: hasDiscount && startDate ? new Date(startDate).toISOString() : null,
            end_date: hasDiscount && endDate ? new Date(endDate).toISOString() : null,
            category_id: selectedCategoryId || null,
          },
        ])
        .select();

      console.log("Database insert result:", { data, error });

      if (error) {
        throw new Error(error.message);
      }

      console.log("Product created successfully:", data);
      await fetchProducts();
      setIsAddDialogOpen(false);
      setImageFiles([]);
      setImagePreviews([]);
      toast.success("Product created successfully");
    } catch (error) {
      if (error instanceof Error) {
        toast.error(`Failed to create product: ${error.message}`);
      } else {
        toast.error("An unexpected error occurred");
      }
      throw error;
    }
  };

  const handleUpdate = async (formData: FormData) => {
    if (!editingProduct) return;

    try {
      const country = String(formData.get("country") || "RW");
      const currency = String(formData.get("currency") || "RWF");
      const currencyError = getMarketCurrencyError(country, currency);
      if (currencyError) throw new Error(currencyError);

      console.log("Updating product...");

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
        toast.error("Admin access required to update products");
        return;
      }

      const imageUrls = [...editImageUrls];
      if (imageFiles && imageFiles.length > 0) {
        for (let i = 0; i < imageFiles.length; i++) {
          const file = imageFiles[i];
          const fileExt = file.name.split(".").pop();
          const fileName = `product-${Date.now()}-${i}.${fileExt}`;
          const { error } = await supabase.storage.from("service-images").upload(fileName, file);
          if (error) {
            console.error("Upload error:", error);
            toast.error(`Failed to upload image: ${error.message}`);
            return;
          }
          const publicUrl = supabase.storage.from("service-images").getPublicUrl(fileName)
            .data.publicUrl;
          imageUrls.push(publicUrl);
        }
      }
      const imageUrl = imageUrls.length > 0 ? imageUrls[0] : editingProduct.image_url || "";
      const { data, error } = await supabase
        .from("products")
        .update({
          name: formData.get("name"),
          description: formData.get("description"),
          ingredients: formData.get("ingredients"),
          usage_instructions: formData.get("usage_instructions"),
          price: parseFloat(formData.get("price") as string),
          original_price: parseFloat(formData.get("original_price") as string) || 0,
          stock_quantity: parseInt(formData.get("stock_quantity") as string),
          image_url: imageUrl,
          image_urls: imageUrls,
          is_active: formData.get("is_active") === "true",
          country,
          currency,
          is_discount_active: hasDiscount,
          discount_type: hasDiscount ? discountType : null,
          discount_value: hasDiscount && discountValue ? parseFloat(discountValue) : null,
          promo_code: hasDiscount && promoCode ? promoCode.toUpperCase() : null,
          start_date: hasDiscount && startDate ? new Date(startDate).toISOString() : null,
          end_date: hasDiscount && endDate ? new Date(endDate).toISOString() : null,
          category_id: editSelectedCategoryId || null,
        })
        .eq("id", editingProduct.id)
        .select();

      if (error) {
        throw new Error(error.message);
      }

      await fetchProducts();
      setIsEditDialogOpen(false);
      setEditingProduct(null);
      setImageFiles([]);
      setImagePreviews([]);
      toast.success("Product updated successfully");
    } catch (error) {
      if (error instanceof Error) {
        toast.error(`Failed to update product: ${error.message}`);
      } else {
        toast.error("An unexpected error occurred");
      }
      throw error;
    }
  };

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-3xl font-bold tracking-tight">Products</h1>
          <p className="text-muted-foreground">
            Manage the product catalog available in the mobile app.
          </p>
        </div>
        <FormDialog
          open={isAddDialogOpen}
          onOpenChange={(open) => {
            if (open) {
              setCreateCountry("RW");
              setCreateCurrency("RWF");
              setImageFiles([]);
              setImagePreviews([]);
            }
            setIsAddDialogOpen(open);
          }}
          trigger={
            <Button
              className="rounded-xl text-primary-foreground"
              style={{ background: "var(--gradient-primary)" }}
            >
              <Plus className="h-4 w-4 mr-2" />
              Add Product
            </Button>
          }
          title="Add New Product"
          description="Create a new product for the storefront"
          submitLabel="Create Product"
          successMessage="Product created successfully"
          onSubmit={handleSubmit}
        >
          <Field label="Product Name">
            <Input name="name" placeholder="Product name" required />
          </Field>
          <Field label="Description">
            <Input name="description" placeholder="Product description" />
          </Field>
          <Field label="Ingredients">
            <Input name="ingredients" placeholder="Ingredients" />
          </Field>
          <Field label="Usage Instructions">
            <Input name="usage_instructions" placeholder="How to use" />
          </Field>
          <div className="grid grid-cols-2 gap-3">
            <Field label={`Price (${createCurrency})`}>
              <Input
                name="price"
                type="number"
                step={getCurrencyPrecision(createCurrency) === 2 ? "0.01" : "1"}
                placeholder="0"
                required
              />
            </Field>
            <Field label={`Original Price (${createCurrency})`}>
              <Input
                name="original_price"
                type="number"
                step={getCurrencyPrecision(createCurrency) === 2 ? "0.01" : "1"}
                placeholder="0"
              />
            </Field>
          </div>
          <Field label="Stock Quantity">
            <Input name="stock_quantity" type="number" placeholder="0" required />
          </Field>
          <Field label="Country">
            <Select
              name="country"
              value={createCountry}
              onValueChange={(value) => {
                const country = value ?? "RW";
                setCreateCountry(country);
                setCreateCurrency(getCurrenciesForCountry(country)[0] || "");
              }}
            >
              <SelectTrigger className="rounded-xl">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {MARKETS.map((market) => (
                  <SelectItem key={market.countryCode} value={market.countryCode}>
                    {market.countryName}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </Field>
          <Field label="Category">
            <Select name="category_id" value={selectedCategoryId} onValueChange={setSelectedCategoryId}>
              <SelectTrigger className="rounded-xl"><SelectValue placeholder="Select category" /></SelectTrigger>
              <SelectContent>
                                {categories.map((cat: any) => (<SelectItem key={cat.id} value={cat.id}>{cat.name}</SelectItem>))}
              </SelectContent>
            </Select>
          </Field>
          {getCurrenciesForCountry(createCountry).length > 1 ? (
            <Field label="Currency">
              <Select
                name="currency"
                value={createCurrency}
                onValueChange={(value) => setCreateCurrency(value ?? "")}
              >
                <SelectTrigger className="rounded-xl">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  {getCurrenciesForCountry(createCountry).map((currency) => (
                    <SelectItem key={currency} value={currency}>
                      {currency}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </Field>
          ) : (
            <input type="hidden" name="currency" value={createCurrency} />
          )}
          <Field label="Images">
            <Input
              type="file"
              accept="image/*"
              multiple
              onChange={(e) => {
                const files = Array.from(e.target.files || []);
                setImageFiles(files);
                const previews = files.map((f) => URL.createObjectURL(f));
                setImagePreviews(previews);
              }}
            />
            {imagePreviews.length > 0 && (
              <div className="flex flex-wrap gap-2 mt-2">
                {imagePreviews.map((url, idx) => (
                  <img
                    key={idx}
                    src={url}
                    alt={`preview-${idx}`}
                    className="w-16 h-16 object-cover rounded"
                  />
                ))}
              </div>
            )}
          </Field>
          <div className="space-y-3 rounded-xl border p-4">
            <div className="flex items-center justify-between">
              <span className="text-sm font-medium">Promotion</span>
              <input
                type="checkbox"
                checked={hasDiscount}
                onChange={(e) => setHasDiscount(e.target.checked)}
                className="h-4 w-4"
              />
            </div>
            {hasDiscount && (
              <>
                <div className="grid grid-cols-2 gap-3">
                  <Field label="Discount Type">
                    <Select
                      name="discount_type"
                      value={discountType}
                      onValueChange={setDiscountType}
                    >
                      <SelectTrigger className="rounded-xl">
                        <SelectValue />
                      </SelectTrigger>
                      <SelectContent>
                        <SelectItem value="percentage">Percentage</SelectItem>
                        <SelectItem value="fixed_amount">Fixed Amount</SelectItem>
                      </SelectContent>
                    </Select>
                  </Field>
                  <Field label="Discount Value">
                    <Input
                      name="discount_value"
                      type="number"
                      step={getCurrencyPrecision(createCurrency) === 2 ? "0.01" : "1"}
                      placeholder={discountType === "percentage" ? "10" : "1000"}
                      value={discountValue}
                      onChange={(e) => setDiscountValue(e.target.value)}
                    />
                  </Field>
                </div>
                <Field label="Promo Code">
                  <Input
                    name="promo_code"
                    placeholder="SUMMER10"
                    value={promoCode}
                    onChange={(e) => setPromoCode(e.target.value.toUpperCase())}
                  />
                </Field>
                <div className="grid grid-cols-2 gap-3">
                  <Field label="Start Date">
                    <Input
                      name="start_date"
                      type="datetime-local"
                      value={startDate}
                      onChange={(e) => setStartDate(e.target.value)}
                    />
                  </Field>
                  <Field label="End Date">
                    <Input
                      name="end_date"
                      type="datetime-local"
                      value={endDate}
                      onChange={(e) => setEndDate(e.target.value)}
                    />
                  </Field>
                </div>
              </>
            )}
          </div>
        </FormDialog>

        <FormDialog
          open={isEditDialogOpen}
          onOpenChange={(open) => {
            setIsEditDialogOpen(open);
            if (!open) {
              setEditingProduct(null);
              setImageFiles([]);
              setImagePreviews([]);
              setEditImageUrls([]);
              setHasDiscount(false);
              setDiscountType("percentage");
              setDiscountValue("");
              setPromoCode("");
              setStartDate("");
              setEndDate("");
              setEditSelectedCategoryId('');
            }
          }}
          trigger={<div />}
          title="Edit Product"
          description="Update product information"
          submitLabel="Update Product"
          successMessage="Product updated successfully"
          onSubmit={handleUpdate}
        >
          {editingProduct && (
            <>
              <Field label="Product Name">
                <Input name="name" defaultValue={editingProduct.name} required />
              </Field>
              <Field label="Description">
                <Input name="description" defaultValue={editingProduct.description || ""} />
              </Field>
              <Field label="Ingredients">
                <Input name="ingredients" defaultValue={editingProduct.ingredients || ""} />
              </Field>
              <Field label="Usage Instructions">
                <Input
                  name="usage_instructions"
                  defaultValue={editingProduct.usage_instructions || ""}
                />
              </Field>
              <div className="grid grid-cols-2 gap-3">
                <Field label={`Price (${editCurrency})`}>
                  <Input
                    name="price"
                    type="number"
                    step={getCurrencyPrecision(editCurrency) === 2 ? "0.01" : "1"}
                    defaultValue={editingProduct.price.toString()}
                    required
                  />
                </Field>
                <Field label={`Original Price (${editCurrency})`}>
                  <Input
                    name="original_price"
                    type="number"
                    step={getCurrencyPrecision(editCurrency) === 2 ? "0.01" : "1"}
                    defaultValue={editingProduct.original_price.toString()}
                  />
                </Field>
              </div>
              <Field label="Stock Quantity">
                <Input
                  name="stock_quantity"
                  type="number"
                  defaultValue={editingProduct.stock_quantity.toString()}
                  required
                />
              </Field>
              <Field label="Country">
                <Select
                  name="country"
                  value={editCountry}
                  onValueChange={(value) => {
                    const country = value ?? editingProduct.country;
                    setEditCountry(country);
                    setEditCurrency(getCurrenciesForCountry(country)[0] || "");
                  }}
                >
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    {MARKETS.map((market) => (
                      <SelectItem key={market.countryCode} value={market.countryCode}>
                        {market.countryName}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
              </Field>
              <Field label="Category">
                <Select
                  value={editSelectedCategoryId}
                  onValueChange={setEditSelectedCategoryId}
                >
                  <SelectTrigger className="rounded-xl">
                    <SelectValue placeholder="Select category" />
                  </SelectTrigger>
                  <SelectContent>
                    {categories.map((cat: any) => (
                      <SelectItem key={cat.id} value={cat.id}>
                        {cat.name}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
              </Field>
              <Field label="Currency">
                <Select
                  name="currency"
                  value={editCurrency}
                  onValueChange={(value) => setEditCurrency(value ?? "")}
                >
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    {getCurrenciesForCountry(editCountry).map((currency) => (
                      <SelectItem key={currency} value={currency}>
                        {currency}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
                {getMarketCurrencyError(editCountry, editCurrency) && (
                  <p role="alert" className="text-xs text-destructive">
                    {getMarketCurrencyError(editCountry, editCurrency)}
                  </p>
                )}
              </Field>
              <Field label="Status">
                <Select name="is_active" defaultValue={editingProduct.is_active ? "true" : "false"}>
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="true">Active</SelectItem>
                    <SelectItem value="false">Inactive</SelectItem>
                  </SelectContent>
                </Select>
              </Field>
              <Field label="Images">
                <div className="space-y-2">
                  <Input
                    type="file"
                    accept="image/*"
                    multiple
                    onChange={(e) => {
                      const files = Array.from(e.target.files || []);
                      setImageFiles(files);
                      const previews = files.map((f) => URL.createObjectURL(f));
                      setImagePreviews(previews);
                    }}
                  />
                  {editImageUrls.length > 0 && (
                    <div className="flex flex-wrap gap-2 mt-2">
                      {editImageUrls.map((url, idx) => (
                        <div key={idx} className="relative">
                          <img
                            src={url}
                            alt={`img-${idx}`}
                            className="w-20 h-20 object-cover rounded"
                          />
                          <Button
                            type="button"
                            size="sm"
                            variant="destructive"
                            className="absolute -top-2 -right-2 h-5 w-5 p-0 rounded-full"
                            onClick={() => {
                              const updated = editImageUrls.filter((_, i) => i !== idx);
                              setEditImageUrls(updated);
                            }}
                          >
                            <X className="h-3 w-3" />
                          </Button>
                          {idx > 0 && (
                            <Button
                              type="button"
                              size="sm"
                              variant="outline"
                              className="absolute -bottom-2 left-0 h-5 w-5 p-0"
                              onClick={() => {
                                const updated = [...editImageUrls];
                                [updated[idx - 1], updated[idx]] = [updated[idx], updated[idx - 1]];
                                setEditImageUrls(updated);
                              }}
                            >
                              <ArrowUp className="h-3 w-3" />
                            </Button>
                          )}
                          {idx < editImageUrls.length - 1 && (
                            <Button
                              type="button"
                              size="sm"
                              variant="outline"
                              className="absolute -bottom-2 right-0 h-5 w-5 p-0"
                              onClick={() => {
                                const updated = [...editImageUrls];
                                [updated[idx], updated[idx + 1]] = [updated[idx + 1], updated[idx]];
                                setEditImageUrls(updated);
                              }}
                            >
                              <ArrowDown className="h-3 w-3" />
                            </Button>
                          )}
                        </div>
                      ))}
                    </div>
                  )}
                  {imagePreviews.length > 0 && (
                    <div className="flex flex-wrap gap-2 mt-2">
                      {imagePreviews.map((url, idx) => (
                        <div key={idx} className="relative">
                          <img
                            src={url}
                            alt={`new-${idx}`}
                            className="w-20 h-20 object-cover rounded border"
                          />
                          <div className="absolute -top-2 left-2 bg-primary text-primary-foreground text-xs px-1 rounded">
                            New
                          </div>
                        </div>
                      ))}
                    </div>
                  )}
                </div>
              </Field>
              <div className="space-y-3 rounded-xl border p-4">
                <div className="flex items-center justify-between">
                  <span className="text-sm font-medium">Promotion</span>
                  <input
                    type="checkbox"
                    checked={hasDiscount}
                    onChange={(e) => setHasDiscount(e.target.checked)}
                    className="h-4 w-4"
                  />
                </div>
                {hasDiscount && (
                  <>
                    <div className="grid grid-cols-2 gap-3">
                      <Field label="Discount Type">
                        <Select
                          name="discount_type"
                          value={discountType}
                          onValueChange={setDiscountType}
                        >
                          <SelectTrigger className="rounded-xl">
                            <SelectValue />
                          </SelectTrigger>
                          <SelectContent>
                            <SelectItem value="percentage">Percentage</SelectItem>
                            <SelectItem value="fixed_amount">Fixed Amount</SelectItem>
                          </SelectContent>
                        </Select>
                      </Field>
                      <Field label="Discount Value">
                        <Input
                          name="discount_value"
                          type="number"
                          step={getCurrencyPrecision(editCurrency) === 2 ? "0.01" : "1"}
                          placeholder={discountType === "percentage" ? "10" : "1000"}
                          value={discountValue}
                          onChange={(e) => setDiscountValue(e.target.value)}
                        />
                      </Field>
                    </div>
                    <Field label="Promo Code">
                      <Input
                        name="promo_code"
                        placeholder="SUMMER10"
                        value={promoCode}
                        onChange={(e) => setPromoCode(e.target.value.toUpperCase())}
                      />
                    </Field>
                    <div className="grid grid-cols-2 gap-3">
                      <Field label="Start Date">
                        <Input
                          name="start_date"
                          type="datetime-local"
                          value={startDate}
                          onChange={(e) => setStartDate(e.target.value)}
                        />
                      </Field>
                      <Field label="End Date">
                        <Input
                          name="end_date"
                          type="datetime-local"
                          value={endDate}
                          onChange={(e) => setEndDate(e.target.value)}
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

      <TableShell
        title="All Products"
        subtitle="Product catalog for the mobile storefront"
        headers={["Image", "Name", "Price", "Stock", "Active", "Promo", "Actions"]}
        rows={
          loading
            ? []
            : products.map((product) => [
                product.image_url ? (
                  <img
                    src={product.image_url}
                    alt={product.name}
                    className="w-10 h-10 rounded object-cover"
                  />
                ) : (
                  <div className="w-10 h-10 rounded bg-muted flex items-center justify-center text-xs text-muted-foreground">
                    No Image
                  </div>
                ),
                product.name,
                `${product.currency} ${product.price.toLocaleString()}`,
                product.stock_quantity.toString(),
                <Button
                  size="sm"
                  variant={product.is_active ? "default" : "outline"}
                  disabled={togglingIds.has(product.id)}
                  onClick={async () => {
                    if (togglingIds.has(product.id)) return;
                    const prev = product.is_active;
                    const next = !prev;
                    setTogglingIds((s) => new Set(s).add(product.id));
                    setProducts((ps) =>
                      ps.map((p) => (p.id === product.id ? { ...p, is_active: next } : p)),
                    );
                    try {
                      const {
                        data: { user },
                        error: userError,
                      } = await supabase.auth.getUser();
                      if (userError || !user) throw new Error("Authentication required");
                      const { data: userData, error: roleError } = await supabase
                        .from("users")
                        .select("role")
                        .eq("id", user.id)
                        .single();
                      if (roleError || userData?.role !== "admin")
                        throw new Error("Admin access required");
                      const { error } = await supabase
                        .from("products")
                        .update({ is_active: next })
                        .eq("id", product.id);
                      if (error) throw error;
                      toast.success(next ? "Product activated" : "Product deactivated");
                    } catch (e) {
                      setProducts((ps) =>
                        ps.map((p) => (p.id === product.id ? { ...p, is_active: prev } : p)),
                      );
                      toast.error(e instanceof Error ? e.message : "Failed to update status");
                    } finally {
                      setTogglingIds((s) => {
                        const n = new Set(s);
                        n.delete(product.id);
                        return n;
                      });
                    }
                  }}
                >
                  {product.is_active ? "Active" : "Inactive"}
                </Button>,
                product.is_discount_active && product.promo_code ? (
                  <span className="text-xs font-medium">
                    {product.discount_type === "percentage"
                      ? `${product.discount_value}%`
                      : `${product.currency} ${product.discount_value}`}{" "}
                    ({product.promo_code})
                  </span>
                ) : (
                  <span className="text-xs text-muted-foreground">-</span>
                ),
                <div className="flex gap-2">
                  <Button size="sm" variant="outline" onClick={() => handleEdit(product)}>
                    Edit
                  </Button>
                  <Button
                    size="sm"
                    variant="outline"
                    className="text-destructive"
                    onClick={() => handleDelete(product.id)}
                  >
                    Delete
                  </Button>
                </div>,
              ])
        }
        filters={
          loading ? (
            <div className="text-sm text-muted-foreground">Loading products...</div>
          ) : undefined
        }
      />
    </div>
  );
}
