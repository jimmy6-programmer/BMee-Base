import { PageHeader, StatusPill } from "@/components/admin/PageHeader";
import { TableShell } from "@/components/admin/DataTable";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Eye, Ban, Trash2, Plus } from "lucide-react";
import { FormDialog, Field } from "@/components/admin/FormDialog";
import { Input } from "@/components/ui/input";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";

const users = [
  {
    name: "Aline Kayitesi",
    email: "aline.k@gmail.com",
    phone: "+250 788 123 456",
    status: "active",
    joined: "Aug 12, 2025",
  },
  {
    name: "Eric Nshuti",
    email: "eric.n@beloli.com",
    phone: "+250 783 998 211",
    status: "active",
    joined: "Aug 09, 2025",
  },
  {
    name: "Sarah Bizimana",
    email: "s.bizimana@yahoo.com",
    phone: "+250 781 442 109",
    status: "inactive",
    joined: "Jul 30, 2025",
  },
  {
    name: "Diane Mukamana",
    email: "diane.m@gmail.com",
    phone: "+250 788 220 117",
    status: "active",
    joined: "Jul 28, 2025",
  },
  {
    name: "Kevin Habimana",
    email: "kevin.h@outlook.com",
    phone: "+250 789 100 332",
    status: "suspended",
    joined: "Jul 19, 2025",
  },
  {
    name: "Joy Uwase",
    email: "joy.uwase@gmail.com",
    phone: "+250 788 561 003",
    status: "active",
    joined: "Jul 14, 2025",
  },
];

export function UsersPage() {
  return (
    <div>
      <PageHeader
        title="Users"
        subtitle="Manage all client accounts on BELOLI."
        actions={
          <FormDialog
            title="Invite user"
            description="Send an invitation email to a new client."
            submitLabel="Send invite"
            successMessage="Invitation sent"
            trigger={
              <Button
                className="rounded-xl text-primary-foreground"
                style={{ background: "var(--gradient-primary)" }}
              >
                <Plus className="h-4 w-4 mr-1.5" />
                Invite user
              </Button>
            }
          >
            <div className="grid grid-cols-2 gap-3">
              <Field label="First name">
                <Input required placeholder="Aline" className="rounded-xl" />
              </Field>
              <Field label="Last name">
                <Input required placeholder="Kayitesi" className="rounded-xl" />
              </Field>
            </div>
            <Field label="Email address">
              <Input required type="email" placeholder="user@example.com" className="rounded-xl" />
            </Field>
            <Field label="Phone number">
              <Input type="tel" placeholder="+250 788 000 000" className="rounded-xl" />
            </Field>
            <Field label="Role">
              <Select defaultValue="client">
                <SelectTrigger className="rounded-xl">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="client">Client</SelectItem>
                  <SelectItem value="admin">Admin</SelectItem>
                  <SelectItem value="support">Support agent</SelectItem>
                </SelectContent>
              </Select>
            </Field>
          </FormDialog>
        }
      />
      <TableShell
        title="All users"
        subtitle="12,840 total accounts"
        headers={["User", "Phone", "Status", "Joined", "Actions"]}
        rows={users.map((u) => [
          <div className="flex items-center gap-3">
            <Avatar className="h-9 w-9">
              <AvatarFallback className="bg-accent text-accent-foreground text-xs font-semibold">
                {u.name
                  .split(" ")
                  .map((s) => s[0])
                  .join("")}
              </AvatarFallback>
            </Avatar>
            <div>
              <div className="font-medium">{u.name}</div>
              <div className="text-xs text-muted-foreground">{u.email}</div>
            </div>
          </div>,
          <span className="text-muted-foreground">{u.phone}</span>,
          <StatusPill
            tone={
              u.status === "active" ? "success" : u.status === "suspended" ? "danger" : "neutral"
            }
          >
            {u.status}
          </StatusPill>,
          <span className="text-muted-foreground">{u.joined}</span>,
          <div className="flex items-center gap-1">
            <Button size="icon" variant="ghost" className="h-8 w-8 rounded-lg">
              <Eye className="h-4 w-4" />
            </Button>
            <Button size="icon" variant="ghost" className="h-8 w-8 rounded-lg text-warning">
              <Ban className="h-4 w-4" />
            </Button>
            <Button size="icon" variant="ghost" className="h-8 w-8 rounded-lg text-destructive">
              <Trash2 className="h-4 w-4" />
            </Button>
          </div>,
        ])}
      />
    </div>
  );
}
