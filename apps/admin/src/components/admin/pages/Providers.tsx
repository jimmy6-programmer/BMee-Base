import { PageHeader, StatusPill } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Star, CheckCircle2, XCircle, FileText, Plus } from "lucide-react";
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

const providers = [
  { name: "Grace Mukasine", category: "Hair stylist", rating: 4.9, jobs: 142, status: "approved" },
  { name: "Joy Uwase", category: "Manicurist", rating: 4.8, jobs: 98, status: "pending" },
  {
    name: "Linda Iradukunda",
    category: "Makeup artist",
    rating: 4.7,
    jobs: 76,
    status: "approved",
  },
  {
    name: "Patricia Mutoni",
    category: "Massage therapist",
    rating: 4.9,
    jobs: 211,
    status: "approved",
  },
  { name: "Carine Ineza", category: "Hair stylist", rating: 4.6, jobs: 54, status: "pending" },
  { name: "Sandra Keza", category: "Makeup artist", rating: 4.8, jobs: 88, status: "suspended" },
];

export function ProvidersPage() {
  return (
    <div>
      <PageHeader
        title="Service Providers"
        subtitle="Approve, manage and review all beauty professionals."
        actions={
          <FormDialog
            title="Add service provider"
            description="Onboard a new beauty professional to BELOLI."
            submitLabel="Add provider"
            successMessage="Provider added"
            trigger={
              <Button
                className="rounded-xl text-primary-foreground"
                style={{ background: "var(--gradient-primary)" }}
              >
                <Plus className="h-4 w-4 mr-1.5" />
                Add provider
              </Button>
            }
          >
            <div className="grid grid-cols-2 gap-3">
              <Field label="Full name">
                <Input required placeholder="Grace Mukasine" className="rounded-xl" />
              </Field>
              <Field label="Category">
                <Select defaultValue="hair">
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="hair">Hair stylist</SelectItem>
                    <SelectItem value="nails">Manicurist</SelectItem>
                    <SelectItem value="makeup">Makeup artist</SelectItem>
                    <SelectItem value="massage">Massage therapist</SelectItem>
                    <SelectItem value="skin">Skin specialist</SelectItem>
                  </SelectContent>
                </Select>
              </Field>
            </div>
            <div className="grid grid-cols-2 gap-3">
              <Field label="Email">
                <Input
                  required
                  type="email"
                  placeholder="provider@example.com"
                  className="rounded-xl"
                />
              </Field>
              <Field label="Phone">
                <Input required type="tel" placeholder="+250 788 000 000" className="rounded-xl" />
              </Field>
            </div>
            <div className="grid grid-cols-2 gap-3">
              <Field label="Years of experience">
                <Input type="number" placeholder="5" className="rounded-xl" />
              </Field>
              <Field label="Initial status">
                <Select defaultValue="pending">
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="pending">Pending review</SelectItem>
                    <SelectItem value="approved">Approved</SelectItem>
                  </SelectContent>
                </Select>
              </Field>
            </div>
            <Field label="Bio / specialties">
              <Textarea
                placeholder="Short description of skills and experience…"
                className="rounded-xl min-h-[80px]"
              />
            </Field>
            <Field label="Profile image / logo">
              <Input type="file" accept="image/*" className="rounded-xl" />
            </Field>
          </FormDialog>
        }
      />
      <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-3 gap-4">
        {providers.map((p) => (
          <Card
            key={p.name}
            className="p-5 rounded-2xl border-border/60 shadow-[var(--shadow-soft)] hover:shadow-[var(--shadow-elegant)] transition-all"
          >
            <div className="flex items-start gap-4">
              <Avatar className="h-14 w-14 ring-2 ring-primary/15">
                <AvatarFallback className="bg-accent text-accent-foreground font-semibold">
                  {p.name
                    .split(" ")
                    .map((s) => s[0])
                    .join("")}
                </AvatarFallback>
              </Avatar>
              <div className="flex-1 min-w-0">
                <div className="flex items-center gap-2 justify-between">
                  <div className="font-semibold truncate">{p.name}</div>
                  <StatusPill
                    tone={
                      p.status === "approved"
                        ? "success"
                        : p.status === "pending"
                          ? "warning"
                          : "danger"
                    }
                  >
                    {p.status}
                  </StatusPill>
                </div>
                <div className="text-xs text-muted-foreground">{p.category}</div>
                <div className="flex items-center gap-3 mt-2 text-xs">
                  <span className="inline-flex items-center gap-1 font-medium">
                    <Star className="h-3.5 w-3.5 fill-warning text-warning" />
                    {p.rating}
                  </span>
                  <span className="text-muted-foreground">{p.jobs} jobs</span>
                </div>
              </div>
            </div>
            <div className="mt-4 pt-4 border-t border-border flex items-center gap-2">
              <Button size="sm" variant="outline" className="rounded-xl flex-1">
                <FileText className="h-3.5 w-3.5 mr-1" />
                Documents
              </Button>
              {p.status === "pending" ? (
                <>
                  <Button
                    size="sm"
                    className="rounded-xl bg-success text-primary-foreground hover:bg-success/90"
                  >
                    <CheckCircle2 className="h-3.5 w-3.5" />
                  </Button>
                  <Button
                    size="sm"
                    variant="outline"
                    className="rounded-xl text-destructive border-destructive/30"
                  >
                    <XCircle className="h-3.5 w-3.5" />
                  </Button>
                </>
              ) : (
                <Button size="sm" variant="ghost" className="rounded-xl">
                  View
                </Button>
              )}
            </div>
          </Card>
        ))}
      </div>
    </div>
  );
}
