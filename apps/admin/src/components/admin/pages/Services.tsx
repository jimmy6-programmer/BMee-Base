import { PageHeader } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import {
  Plus,
  Edit,
  Trash2,
  Sparkles,
  Scissors,
  Hand,
  Heart,
  Brush,
  Flower2,
  X,
} from "lucide-react";
import { FormDialog, Field } from "@/components/admin/FormDialog";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { useState } from "react";

const services = [
  {
    name: "Hair Braiding",
    category: "Hair",
    icon: Scissors,
    color: "bg-pink/40 text-pink-foreground",
  },
  {
    name: "Manicure & Pedicure",
    category: "Nails",
    icon: Hand,
    color: "bg-accent/60 text-accent-foreground",
  },
  {
    name: "Facial Treatment",
    category: "Skin",
    icon: Flower2,
    color: "bg-primary/15 text-primary",
  },
  {
    name: "Bridal Makeup",
    category: "Makeup",
    icon: Brush,
    color: "bg-warning/25 text-foreground",
  },
  {
    name: "Relaxing Massage",
    category: "Wellness",
    icon: Heart,
    color: "bg-success/15 text-success",
  },
  {
    name: "Hair Coloring",
    category: "Hair",
    icon: Sparkles,
    color: "bg-chart-5/15 text-chart-5",
  },
];

function AddOnsField() {
  const [addOns, setAddOns] = useState<{ name: string }[]>([{ name: "" }]);
  const update = (i: number, key: "name", value: string) =>
    setAddOns((prev) => prev.map((a, idx) => (idx === i ? { ...a, [key]: value } : a)));
  const remove = (i: number) => setAddOns((prev) => prev.filter((_, idx) => idx !== i));
  const add = () => setAddOns((prev) => [...prev, { name: "" }]);

  return (
    <div className="space-y-1.5">
      <div className="flex items-center justify-between">
        <label className="text-xs font-medium text-foreground">Add-ons / materials</label>
        <Button
          type="button"
          size="sm"
          variant="ghost"
          className="h-7 rounded-lg text-xs text-primary"
          onClick={add}
        >
          <Plus className="h-3.5 w-3.5 mr-1" />
          Add another
        </Button>
      </div>
      <div className="space-y-2">
        {addOns.map((a, i) => (
          <div key={i} className="flex items-center gap-2">
            <Input
              placeholder="Add-on name (e.g. Premium kit)"
              className="rounded-xl flex-1"
              value={a.name}
              onChange={(e) => update(i, "name", e.target.value)}
            />
            <Button
              type="button"
              size="icon"
              variant="ghost"
              className="h-9 w-9 rounded-lg text-destructive shrink-0"
              onClick={() => remove(i)}
              disabled={addOns.length === 1}
              aria-label="Remove add-on"
            >
              <X className="h-4 w-4" />
            </Button>
          </div>
        ))}
      </div>
    </div>
  );
}

export function ServicesPage() {
  return (
    <div>
      <PageHeader
        title="Services"
        subtitle="Generic catalog of beauty services. Pricing and provider offerings are managed separately."
        actions={
          <FormDialog
            title="Add Generic Service"
            description="Create a new generic beauty service. Providers will set their own pricing and availability."
            submitLabel="Add service"
            successMessage="Generic service added"
            trigger={
              <Button
                className="rounded-xl text-primary-foreground"
                style={{ background: "var(--gradient-primary)" }}
              >
                <Plus className="h-4 w-4 mr-1.5" />
                Add service
              </Button>
            }
          >
            <Field label="Service title">
              <Input required placeholder="Bridal Makeup" className="rounded-xl" />
            </Field>
            <div className="grid grid-cols-2 gap-3">
              <Field label="Category">
                <Select defaultValue="hair">
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="hair">Hair</SelectItem>
                    <SelectItem value="nails">Nails</SelectItem>
                    <SelectItem value="skin">Skin</SelectItem>
                    <SelectItem value="makeup">Makeup</SelectItem>
                    <SelectItem value="wellness">Wellness</SelectItem>
                  </SelectContent>
                </Select>
              </Field>
              <Field label="Duration (minutes)">
                <Input type="number" placeholder="60" className="rounded-xl" />
              </Field>
            </div>
            <Field label="Description">
              <Textarea
                required
                placeholder="Describe what's included…"
                className="rounded-xl min-h-[90px]"
              />
            </Field>
            <AddOnsField />
            <Field label="Service image">
              <Input type="file" accept="image/*" className="rounded-xl" />
            </Field>
          </FormDialog>
        }
      />
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4 gap-4">
        {services.map((s) => {
          const Icon = s.icon;
          return (
            <Card
              key={s.name}
              className="p-5 rounded-2xl border-border/60 shadow-[var(--shadow-soft)] hover:shadow-[var(--shadow-elegant)] transition-all group"
            >
              <div className={`h-32 rounded-xl ${s.color} flex items-center justify-center mb-4`}>
                <Icon className="h-12 w-12" strokeWidth={1.5} />
              </div>
              <div className="flex items-start justify-between gap-2">
                <div>
                  <div className="font-serif text-lg font-semibold">{s.name}</div>
                  <div className="text-xs text-muted-foreground">{s.category}</div>
                </div>
                <div className="text-right">
                  <div className="text-xs text-muted-foreground">Generic Service</div>
                  <div className="text-xs text-primary">Prices set by providers</div>
                </div>
              </div>
              <div className="mt-4 pt-4 border-t border-border flex items-center gap-2 opacity-0 group-hover:opacity-100 transition-opacity">
                <Button size="sm" variant="outline" className="rounded-xl flex-1">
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
    </div>
  );
}
