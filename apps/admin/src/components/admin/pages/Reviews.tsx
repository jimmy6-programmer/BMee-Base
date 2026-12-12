import { PageHeader } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Star, Trash2 } from "lucide-react";

const reviews = [
  {
    user: "Aline K.",
    provider: "Grace M.",
    service: "Hair Braiding",
    rating: 5,
    comment: "Grace was amazing — so gentle and professional. Best braids I've ever had!",
    time: "2h ago",
  },
  {
    user: "Diane M.",
    provider: "Joy U.",
    service: "Manicure",
    rating: 5,
    comment: "Joy is talented and so kind. Will definitely book again.",
    time: "5h ago",
  },
  {
    user: "Eric N.",
    provider: "Patricia M.",
    service: "Massage",
    rating: 4,
    comment: "Very relaxing experience, arrived right on time.",
    time: "1d ago",
  },
  {
    user: "Sarah B.",
    provider: "Linda I.",
    service: "Bridal Makeup",
    rating: 2,
    comment: "The look did not match what we agreed on. Disappointing.",
    time: "2d ago",
  },
];

export function ReviewsPage() {
  return (
    <div>
      <PageHeader
        title="Reviews & Ratings"
        subtitle="Average platform rating: 4.7 ★ across 1,842 reviews."
      />
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
        {reviews.map((r, i) => (
          <Card key={i} className="p-5 rounded-2xl border-border/60 shadow-[var(--shadow-soft)]">
            <div className="flex items-start gap-3">
              <Avatar className="h-10 w-10">
                <AvatarFallback className="bg-accent text-accent-foreground text-xs font-semibold">
                  {r.user
                    .split(" ")
                    .map((s) => s[0])
                    .join("")}
                </AvatarFallback>
              </Avatar>
              <div className="flex-1">
                <div className="flex items-center justify-between gap-2">
                  <div>
                    <div className="font-semibold text-sm">
                      {r.user}{" "}
                      <span className="text-muted-foreground font-normal">→ {r.provider}</span>
                    </div>
                    <div className="text-xs text-muted-foreground">
                      {r.service} · {r.time}
                    </div>
                  </div>
                  <div className="flex items-center gap-0.5">
                    {Array.from({ length: 5 }).map((_, k) => (
                      <Star
                        key={k}
                        className={`h-4 w-4 ${k < r.rating ? "fill-warning text-warning" : "text-border"}`}
                      />
                    ))}
                  </div>
                </div>
                <p className="text-sm text-foreground/80 mt-2 leading-relaxed">"{r.comment}"</p>
                <div className="flex justify-end mt-3">
                  <Button size="sm" variant="ghost" className="rounded-lg text-destructive h-8">
                    <Trash2 className="h-3.5 w-3.5 mr-1" />
                    Remove
                  </Button>
                </div>
              </div>
            </div>
          </Card>
        ))}
      </div>
    </div>
  );
}
