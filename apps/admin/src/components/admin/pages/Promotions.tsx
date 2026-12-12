import { PageHeader, StatusPill } from "@/components/admin/PageHeader";
import { TableShell } from "@/components/admin/DataTable";
import { Button } from "@/components/ui/button";
import { Plus, Edit } from "lucide-react";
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

const promos = [
  {
    code: "BELOLI20",
    type: "20% off",
    scope: "All services",
    validity: "Aug 1 – Aug 31",
    uses: "421/1000",
    status: "active",
  },
  {
    code: "BRIDAL10K",
    type: "RWF 10,000 off",
    scope: "Bridal Makeup",
    validity: "Aug 10 – Sep 10",
    uses: "38/200",
    status: "active",
  },
  {
    code: "FIRSTGLOW",
    type: "30% off",
    scope: "First booking",
    validity: "Ongoing",
    uses: "1,204/∞",
    status: "active",
  },
  {
    code: "WINTER25",
    type: "25% off",
    scope: "Massage",
    validity: "Jul 1 – Jul 31",
    uses: "612/612",
    status: "expired",
  },
];

export function PromotionsPage() {
  return (
    <div>
      <PageHeader
        title="Promotions & Discounts"
        subtitle="Drive bookings with limited-time offers."
        actions={
          <FormDialog
            title="New promotion"
            description="Create a discount code to drive more bookings."
            submitLabel="Create promotion"
            successMessage="Promotion created"
            trigger={
              <Button
                className="rounded-xl text-primary-foreground"
                style={{ background: "var(--gradient-primary)" }}
              >
                <Plus className="h-4 w-4 mr-1.5" />
                New promotion
              </Button>
            }
          >
            <div className="grid grid-cols-2 gap-3">
              <Field label="Promo code">
                <Input required placeholder="SUMMER25" className="rounded-xl uppercase" />
              </Field>
              <Field label="Discount type">
                <Select defaultValue="percent">
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="percent">Percentage (%)</SelectItem>
                    <SelectItem value="fixed">Fixed (RWF)</SelectItem>
                  </SelectContent>
                </Select>
              </Field>
            </div>
            <div className="grid grid-cols-2 gap-3">
              <Field label="Discount value">
                <Input required type="number" placeholder="20" className="rounded-xl" />
              </Field>
              <Field label="Applies to">
                <Select defaultValue="all">
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="all">All services</SelectItem>
                    <SelectItem value="hair">Hair</SelectItem>
                    <SelectItem value="nails">Nails</SelectItem>
                    <SelectItem value="makeup">Makeup</SelectItem>
                    <SelectItem value="wellness">Wellness</SelectItem>
                  </SelectContent>
                </Select>
              </Field>
            </div>
            <div className="grid grid-cols-2 gap-3">
              <Field label="Start date">
                <Input required type="date" className="rounded-xl" />
              </Field>
              <Field label="End date">
                <Input required type="date" className="rounded-xl" />
              </Field>
            </div>
            <Field label="Usage limit">
              <Input type="number" placeholder="1000" className="rounded-xl" />
            </Field>
            <Field label="Description (optional)">
              <Textarea placeholder="Internal notes about this promotion…" className="rounded-xl" />
            </Field>
          </FormDialog>
        }
      />
      <TableShell
        title="All promo codes"
        subtitle="4 currently active"
        headers={["Code", "Discount", "Applies to", "Validity", "Uses", "Status", "Actions"]}
        rows={promos.map((p) => [
          <span className="font-mono font-semibold text-primary">{p.code}</span>,
          <span className="font-medium">{p.type}</span>,
          <span className="text-muted-foreground">{p.scope}</span>,
          <span className="text-muted-foreground">{p.validity}</span>,
          p.uses,
          <StatusPill tone={p.status === "active" ? "success" : "neutral"}>{p.status}</StatusPill>,
          <Button size="icon" variant="ghost" className="h-8 w-8 rounded-lg">
            <Edit className="h-4 w-4" />
          </Button>,
        ])}
      />
    </div>
  );
}
