import { PageHeader } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Button } from "@/components/ui/button";
import { Switch } from "@/components/ui/switch";

function Section({
  title,
  desc,
  children,
}: {
  title: string;
  desc: string;
  children: React.ReactNode;
}) {
  return (
    <Card className="p-6 rounded-2xl border-border/60 shadow-[var(--shadow-soft)]">
      <div className="mb-4">
        <h3 className="font-serif text-lg font-semibold">{title}</h3>
        <p className="text-xs text-muted-foreground">{desc}</p>
      </div>
      <div className="space-y-4">{children}</div>
    </Card>
  );
}

function Field({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div>
      <label className="text-xs font-medium text-muted-foreground">{label}</label>
      <div className="mt-1">{children}</div>
    </div>
  );
}

export function SettingsPage() {
  return (
    <div>
      <PageHeader title="Settings" subtitle="Configure your BELOLI platform." />
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
        <Section title="Branding" desc="App name, logo and colors.">
          <Field label="App name">
            <Input defaultValue="BELOLI" className="rounded-xl" />
          </Field>
          <Field label="Tagline">
            <Input defaultValue="Beauty services at home" className="rounded-xl" />
          </Field>
          <Field label="Primary color">
            <div className="flex items-center gap-2">
              <div
                className="h-10 w-10 rounded-xl border border-border"
                style={{ background: "var(--gradient-primary)" }}
              />
              <Input
                defaultValue="oklch(0.58 0.19 255)"
                className="rounded-xl flex-1 font-mono text-sm"
              />
            </div>
          </Field>
        </Section>

        <Section title="Payments" desc="Mobile money & cards integration.">
          <div className="flex items-center justify-between py-2">
            <div>
              <div className="font-medium text-sm">MTN Mobile Money</div>
              <div className="text-xs text-muted-foreground">Connected</div>
            </div>
            <Switch defaultChecked />
          </div>
          <div className="flex items-center justify-between py-2 border-t border-border">
            <div>
              <div className="font-medium text-sm">Airtel Money</div>
              <div className="text-xs text-muted-foreground">Connected</div>
            </div>
            <Switch defaultChecked />
          </div>
          <div className="flex items-center justify-between py-2 border-t border-border">
            <div>
              <div className="font-medium text-sm">Card payments (Stripe)</div>
              <div className="text-xs text-muted-foreground">Inactive</div>
            </div>
            <Switch />
          </div>
        </Section>

        <Section title="Commission" desc="Platform percentage taken per booking.">
          <Field label="Commission rate (%)">
            <Input type="number" defaultValue="15" className="rounded-xl" />
          </Field>
          <Field label="Minimum payout (RWF)">
            <Input type="number" defaultValue="10000" className="rounded-xl" />
          </Field>
        </Section>

        <Section title="Notifications" desc="Default channels for system messages.">
          <div className="flex items-center justify-between py-2">
            <div>
              <div className="font-medium text-sm">Email notifications</div>
              <div className="text-xs text-muted-foreground">Booking confirmations & receipts</div>
            </div>
            <Switch defaultChecked />
          </div>
          <div className="flex items-center justify-between py-2 border-t border-border">
            <div>
              <div className="font-medium text-sm">SMS notifications</div>
              <div className="text-xs text-muted-foreground">Reminders 1h before booking</div>
            </div>
            <Switch defaultChecked />
          </div>
          <div className="flex items-center justify-between py-2 border-t border-border">
            <div>
              <div className="font-medium text-sm">Push notifications</div>
              <div className="text-xs text-muted-foreground">Promotions & updates</div>
            </div>
            <Switch defaultChecked />
          </div>
        </Section>
      </div>
      <div className="flex justify-end mt-6 gap-2">
        <Button variant="outline" className="rounded-xl">
          Cancel
        </Button>
        <Button
          className="rounded-xl text-primary-foreground"
          style={{ background: "var(--gradient-primary)" }}
        >
          Save changes
        </Button>
      </div>
    </div>
  );
}
