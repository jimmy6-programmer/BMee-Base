import { PageHeader, StatusPill } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Send } from "lucide-react";

const tickets = [
  {
    id: "TK-118",
    user: "Aline K.",
    subject: "Provider didn't show up",
    status: "open",
    time: "12m",
  },
  {
    id: "TK-117",
    user: "Eric N.",
    subject: "Refund request — booking BK-2942",
    status: "open",
    time: "1h",
  },
  {
    id: "TK-116",
    user: "Diane M.",
    subject: "Cannot update profile picture",
    status: "open",
    time: "3h",
  },
  {
    id: "TK-115",
    user: "Joy U.",
    subject: "Promo code not applying",
    status: "closed",
    time: "1d",
  },
  {
    id: "TK-114",
    user: "Sarah B.",
    subject: "Question about pricing",
    status: "closed",
    time: "2d",
  },
];

export function SupportPage() {
  return (
    <div>
      <PageHeader title="Support / Tickets" subtitle="3 open tickets need your attention." />
      <div className="grid grid-cols-1 lg:grid-cols-3 gap-4">
        <Card className="rounded-2xl border-border/60 shadow-[var(--shadow-soft)] overflow-hidden lg:col-span-1">
          <div className="p-4 border-b border-border font-semibold">Inbox</div>
          <div className="divide-y divide-border max-h-[600px] overflow-y-auto">
            {tickets.map((t, i) => (
              <button
                key={t.id}
                className={`w-full text-left p-4 hover:bg-muted/50 transition-colors ${i === 0 ? "bg-primary/5 border-l-2 border-l-primary" : ""}`}
              >
                <div className="flex items-center justify-between gap-2 mb-1">
                  <span className="font-mono text-xs text-primary font-semibold">{t.id}</span>
                  <StatusPill tone={t.status === "open" ? "warning" : "neutral"}>
                    {t.status}
                  </StatusPill>
                </div>
                <div className="font-medium text-sm truncate">{t.subject}</div>
                <div className="text-xs text-muted-foreground mt-0.5">
                  {t.user} · {t.time} ago
                </div>
              </button>
            ))}
          </div>
        </Card>
        <Card className="rounded-2xl border-border/60 shadow-[var(--shadow-soft)] lg:col-span-2 flex flex-col min-h-[600px]">
          <div className="p-5 border-b border-border flex items-center justify-between">
            <div>
              <div className="font-serif text-lg font-semibold">Provider didn't show up</div>
              <div className="text-xs text-muted-foreground">
                TK-118 · Aline K. · aline.k@gmail.com
              </div>
            </div>
            <Button variant="outline" className="rounded-xl">
              Close ticket
            </Button>
          </div>
          <div className="flex-1 p-5 space-y-4 overflow-y-auto">
            <div className="flex gap-3">
              <Avatar className="h-9 w-9">
                <AvatarFallback className="bg-accent text-accent-foreground text-xs">
                  AK
                </AvatarFallback>
              </Avatar>
              <div className="bg-muted/60 rounded-2xl rounded-tl-sm p-4 max-w-md">
                <p className="text-sm">
                  Hi, I booked Grace M. for hair braiding at 14:00 today and she never arrived. I
                  waited an hour. Please help.
                </p>
                <div className="text-xs text-muted-foreground mt-2">12 minutes ago</div>
              </div>
            </div>
            <div className="flex gap-3 flex-row-reverse">
              <Avatar className="h-9 w-9">
                <AvatarFallback className="bg-primary text-primary-foreground text-xs">
                  AM
                </AvatarFallback>
              </Avatar>
              <div
                className="rounded-2xl rounded-tr-sm p-4 max-w-md text-primary-foreground"
                style={{ background: "var(--gradient-primary)" }}
              >
                <p className="text-sm">
                  So sorry to hear that, Aline. We're looking into it right now and will issue a
                  full refund + a 30% off voucher for your next booking.
                </p>
                <div className="text-xs text-primary-foreground/80 mt-2">8 minutes ago</div>
              </div>
            </div>
          </div>
          <div className="p-4 border-t border-border flex items-center gap-2">
            <Input placeholder="Type a reply…" className="rounded-xl" />
            <Button
              className="rounded-xl text-primary-foreground"
              style={{ background: "var(--gradient-primary)" }}
            >
              <Send className="h-4 w-4" />
            </Button>
          </div>
        </Card>
      </div>
    </div>
  );
}
