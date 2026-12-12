import { useState, useEffect } from "react";
import { useAuth } from "@/providers/auth";
import { supabase } from "@project/supabase/client";
import { PageHeader, StatusPill } from "@/components/admin/PageHeader";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { TableShell } from "@/components/admin/DataTable";
import { Star, MessageSquare, Flag, Search, Filter } from "lucide-react";
import { toast } from "sonner";

interface Review {
  id: string;
  customer_name: string;
  customer_email: string;
  rating: number;
  comment: string;
  service_title: string;
  status: "active" | "reported" | "hidden";
  created_at: string;
  reply?: string;
}

export function ProviderReviewsPage() {
  const { user } = useAuth();
  const [reviews, setReviews] = useState<Review[]>([]);
  const [loading, setLoading] = useState(true);
  const [searchQuery, setSearchQuery] = useState("");
  const [filterRating, setFilterRating] = useState<string>("all");
  const [isReplyOpen, setIsReplyOpen] = useState(false);
  const [selectedReview, setSelectedReview] = useState<Review | null>(null);
  const [replyText, setReplyText] = useState("");

  useEffect(() => {
    fetchReviews();
  }, [user]);

  const fetchReviews = async () => {
    if (!user) return;
    try {
      setLoading(true);
      const { data: profile } = await supabase
        .from("service_providers")
        .select("id")
        .eq("provider_user_id", user.id)
        .maybeSingle();

      if (!profile) {
        setReviews([]);
        setLoading(false);
        return;
      }

      const { data, error } = await supabase
        .from("reviews")
        .select("*")
        .eq("provider_id", profile.id)
        .order("created_at", { ascending: false });

      if (error) throw error;
      setReviews((data || []) as Review[]);
    } catch (err) {
      console.error("Error fetching reviews:", err);
      toast.error("Failed to load reviews");
    } finally {
      setLoading(false);
    }
  };

  const handleReply = async () => {
    if (!selectedReview || !replyText.trim()) return;
    try {
      const { error } = await supabase
        .from("reviews")
        .update({ reply: replyText })
        .eq("id", selectedReview.id);

      if (error) throw error;
      toast.success("Reply posted");
      setReplyText("");
      setIsReplyOpen(false);
      await fetchReviews();
    } catch (err) {
      console.error("Error posting reply:", err);
      toast.error("Failed to post reply");
    }
  };

  const handleReport = async (reviewId: string) => {
    try {
      const { error } = await supabase
        .from("reviews")
        .update({ status: "reported" })
        .eq("id", reviewId);

      if (error) throw error;
      toast.success("Review reported");
      await fetchReviews();
    } catch (err) {
      console.error("Error reporting review:", err);
      toast.error("Failed to report review");
    }
  };

  const avgRating =
    reviews.length > 0 ? reviews.reduce((sum, r) => sum + (r.rating || 0), 0) / reviews.length : 0;

  const ratingBreakdown = [5, 4, 3, 2, 1].map((star) => ({
    star,
    count: reviews.filter((r) => r.rating === star).length,
  }));

  const filteredReviews = reviews.filter((r) => {
    const ratingMatch = filterRating === "all" || r.rating === parseInt(filterRating);
    const searchMatch =
      searchQuery === "" ||
      r.customer_name.toLowerCase().includes(searchQuery.toLowerCase()) ||
      r.comment.toLowerCase().includes(searchQuery.toLowerCase()) ||
      r.service_title.toLowerCase().includes(searchQuery.toLowerCase());
    return ratingMatch && searchMatch;
  });

  return (
    <div className="space-y-6">
      <PageHeader title="Reviews" subtitle="Customer reviews for your services." />

      <div className="grid grid-cols-1 sm:grid-cols-3 gap-4">
        <Card className="p-5 rounded-2xl border-border/60 text-center">
          <div className="text-4xl font-serif font-semibold">{avgRating.toFixed(1)}</div>
          <div className="text-sm text-muted-foreground mt-1">Average Rating</div>
          <div className="flex items-center justify-center gap-0.5 mt-2">
            {[1, 2, 3, 4, 5].map((s) => (
              <Star
                key={s}
                className={`h-4 w-4 ${s <= Math.round(avgRating) ? "fill-warning text-warning" : "text-border"}`}
              />
            ))}
          </div>
        </Card>
        <Card className="p-5 rounded-2xl border-border/60 text-center">
          <div className="text-4xl font-serif font-semibold">{reviews.length}</div>
          <div className="text-sm text-muted-foreground mt-1">Total Reviews</div>
        </Card>
        <Card className="p-5 rounded-2xl border-border/60 text-center">
          <div className="text-4xl font-serif font-semibold">
            {reviews.filter((r) => r.status === "reported").length}
          </div>
          <div className="text-sm text-muted-foreground mt-1">Reported</div>
        </Card>
      </div>

      <Card className="p-4 rounded-2xl border-border/60">
        <div className="flex items-center gap-4">
          <div className="relative flex-1 max-w-md">
            <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-muted-foreground" />
            <Input
              placeholder="Search reviews..."
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              className="pl-9 rounded-xl"
            />
          </div>
          <Select value={filterRating} onValueChange={setFilterRating}>
            <SelectTrigger className="w-32 rounded-xl">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="all">All Ratings</SelectItem>
              <SelectItem value="5">5 Stars</SelectItem>
              <SelectItem value="4">4 Stars</SelectItem>
              <SelectItem value="3">3 Stars</SelectItem>
              <SelectItem value="2">2 Stars</SelectItem>
              <SelectItem value="1">1 Star</SelectItem>
            </SelectContent>
          </Select>
        </div>
      </Card>

      <div className="grid grid-cols-1 lg:grid-cols-3 gap-4">
        <Card className="p-6 rounded-2xl border-border/60 lg:col-span-1">
          <h3 className="font-serif text-lg font-semibold mb-4">Rating Breakdown</h3>
          <div className="space-y-2">
            {ratingBreakdown.map((item) => (
              <div key={item.star} className="flex items-center gap-3">
                <span className="text-sm font-medium w-8">{item.star}★</span>
                <div className="flex-1 h-2 bg-muted rounded-full overflow-hidden">
                  <div
                    className="h-full bg-warning rounded-full"
                    style={{
                      width: `${reviews.length > 0 ? (item.count / reviews.length) * 100 : 0}%`,
                    }}
                  />
                </div>
                <span className="text-xs text-muted-foreground w-8 text-right">{item.count}</span>
              </div>
            ))}
          </div>
        </Card>

        <Card className="p-6 rounded-2xl border-border/60 lg:col-span-2">
          <h3 className="font-serif text-lg font-semibold mb-4">All Reviews</h3>
          {loading ? (
            <div className="flex items-center justify-center py-8">
              <div className="inline-block w-6 h-6 border-2 border-primary/30 border-t-primary rounded-full animate-spin" />
            </div>
          ) : filteredReviews.length === 0 ? (
            <div className="text-center py-8 text-muted-foreground">No reviews yet</div>
          ) : (
            <div className="space-y-4 max-h-[600px] overflow-y-auto">
              {filteredReviews.map((r) => (
                <div key={r.id} className="p-4 rounded-xl border border-border/60">
                  <div className="flex items-start justify-between mb-2">
                    <div>
                      <span className="font-medium text-sm">{r.customer_name}</span>
                      <span className="text-xs text-muted-foreground ml-2">{r.service_title}</span>
                    </div>
                    <div className="flex items-center gap-0.5">
                      {[1, 2, 3, 4, 5].map((s) => (
                        <Star
                          key={s}
                          className={`h-3.5 w-3.5 ${s <= r.rating ? "fill-warning text-warning" : "text-border"}`}
                        />
                      ))}
                    </div>
                  </div>
                  <p className="text-sm text-foreground/80 mb-2">{r.comment}</p>
                  {r.reply && (
                    <div className="bg-muted/40 rounded-lg p-3 mt-2">
                      <span className="text-xs font-medium text-muted-foreground">Your reply:</span>
                      <p className="text-sm mt-1">{r.reply}</p>
                    </div>
                  )}
                  <div className="flex items-center gap-2 mt-3">
                    {!r.reply && (
                      <Button
                        size="sm"
                        variant="outline"
                        className="rounded-lg"
                        onClick={() => {
                          setSelectedReview(r);
                          setIsReplyOpen(true);
                        }}
                      >
                        <MessageSquare className="h-3.5 w-3.5 mr-1" />
                        Reply
                      </Button>
                    )}
                    {r.status !== "reported" && (
                      <Button
                        size="sm"
                        variant="outline"
                        className="rounded-lg text-destructive border-destructive/30"
                        onClick={() => handleReport(r.id)}
                      >
                        <Flag className="h-3.5 w-3.5 mr-1" />
                        Report
                      </Button>
                    )}
                  </div>
                </div>
              ))}
            </div>
          )}
        </Card>
      </div>

      {isReplyOpen && selectedReview && (
        <FormDialog
          open={isReplyOpen}
          onOpenChange={(open) => {
            setIsReplyOpen(open);
            if (!open) setSelectedReview(null);
          }}
          trigger={<div />}
          title="Reply to Review"
          description={`Reply to review from ${selectedReview.customer_name}`}
          submitLabel="Post Reply"
          successMessage="Reply posted"
          onSubmit={handleReply}
        >
          <Field label="Your Reply">
            <Textarea
              value={replyText}
              onChange={(e) => setReplyText(e.target.value)}
              placeholder="Write your reply..."
              className="rounded-xl min-h-[100px]"
            />
          </Field>
        </FormDialog>
      )}
    </div>
  );
}
