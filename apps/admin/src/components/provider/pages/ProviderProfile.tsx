import { useState, useEffect } from "react";
import { useAuth } from "@/providers/auth";
import { supabase } from "@project/supabase/client";
import { PageHeader } from "@/components/admin/PageHeader";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Label } from "@/components/ui/label";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import { Button } from "@/components/ui/button";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { Switch } from "@/components/ui/switch";
import {
  User,
  MapPin,
  Phone,
  Globe,
  Languages,
  Award,
  Briefcase,
  Image as ImageIcon,
} from "lucide-react";
import { toast } from "sonner";

export function ProviderProfilePage() {
  const { user } = useAuth();
  const [loading, setLoading] = useState(false);
  const [profile, setProfile] = useState({
    full_name: "",
    business_name: "",
    email: "",
    phone: "",
    country: "RW",
    address: "",
    description: "",
    provider_name: "",
    national_id: "",
    business_registration: "",
    tax_number: "",
    working_hours: "",
    social_media: "",
    languages: "",
    experience: "",
    certificates: "",
    profile_photo_url: "",
    cover_photo_url: "",
  });

  useEffect(() => {
    fetchProfile();
  }, [user]);

  const fetchProfile = async () => {
    if (!user) return;
    try {
      const { data, error } = await supabase
        .from("service_providers")
        .select("*")
        .eq("provider_user_id", user.id)
        .maybeSingle();

      if (error) throw error;
      if (data) {
        setProfile({
          full_name: data.full_name || user.full_name || "",
          business_name: data.business_name || "",
          email: user.email || "",
          phone: data.phone || "",
          country: data.country || "RW",
          address: data.address || "",
          description: data.description || "",
          provider_name: data.provider_name || "",
          national_id: data.national_id || "",
          business_registration: data.business_registration || "",
          tax_number: data.tax_number || "",
          working_hours: data.working_hours || "",
          social_media: data.social_media || "",
          languages: data.languages || "",
          experience: data.experience || "",
          certificates: data.certificates || "",
          profile_photo_url: data.profile_photo_url || "",
          cover_photo_url: data.cover_photo_url || "",
        });
      }
    } catch (err) {
      console.error("Error fetching profile:", err);
    }
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setLoading(true);
    try {
      const { error } = await supabase.from("service_providers").upsert({
        provider_user_id: user?.id,
        full_name: profile.full_name,
        business_name: profile.business_name,
        phone: profile.phone,
        country: profile.country,
        address: profile.address,
        description: profile.description,
        provider_name: profile.provider_name,
        national_id: profile.national_id,
        business_registration: profile.business_registration,
        tax_number: profile.tax_number,
        working_hours: profile.working_hours,
        social_media: profile.social_media,
        languages: profile.languages,
        experience: profile.experience,
        certificates: profile.certificates,
        profile_photo_url: profile.profile_photo_url,
        cover_photo_url: profile.cover_photo_url,
        approval_status: "pending",
      });

      if (error) throw error;
      toast.success("Profile updated successfully");
    } catch (err) {
      console.error("Error updating profile:", err);
      toast.error("Failed to update profile");
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="space-y-6">
      <h1 className="text-2xl font-serif font-semibold text-foreground">Profile Settings</h1>
      <p className="text-sm text-muted-foreground">
        Manage your provider profile and business information.
      </p>

      <form onSubmit={handleSubmit} className="space-y-6">
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <User className="h-4 w-4" />
              Business Information
            </CardTitle>
          </CardHeader>
          <CardContent className="space-y-4">
            <div className="grid grid-cols-2 gap-4">
              <div className="space-y-2">
                <Label htmlFor="fullName">Full Name</Label>
                <Input
                  id="fullName"
                  value={profile.full_name}
                  onChange={(e) => setProfile((p) => ({ ...p, full_name: e.target.value }))}
                />
              </div>
              <div className="space-y-2">
                <Label htmlFor="providerName">Provider Name</Label>
                <Input
                  id="providerName"
                  value={profile.provider_name}
                  onChange={(e) => setProfile((p) => ({ ...p, provider_name: e.target.value }))}
                />
              </div>
            </div>
            <div className="grid grid-cols-2 gap-4">
              <div className="space-y-2">
                <Label htmlFor="businessName">Business Name</Label>
                <Input
                  id="businessName"
                  value={profile.business_name}
                  onChange={(e) => setProfile((p) => ({ ...p, business_name: e.target.value }))}
                />
              </div>
              <div className="space-y-2">
                <Label htmlFor="email">Email</Label>
                <Input
                  id="email"
                  type="email"
                  value={profile.email}
                  disabled
                  className="bg-muted"
                />
              </div>
            </div>
            <div className="grid grid-cols-2 gap-4">
              <div className="space-y-2">
                <Label htmlFor="phone">Phone</Label>
                <Input
                  id="phone"
                  value={profile.phone}
                  onChange={(e) => setProfile((p) => ({ ...p, phone: e.target.value }))}
                  placeholder="+250..."
                />
              </div>
              <div className="space-y-2">
                <Label htmlFor="country">Country</Label>
                <Select
                  value={profile.country}
                  onValueChange={(v) => setProfile((p) => ({ ...p, country: v }))}
                >
                  <SelectTrigger className="rounded-xl">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="RW">Rwanda</SelectItem>
                    <SelectItem value="CM">Cameroon</SelectItem>
                  </SelectContent>
                </Select>
              </div>
            </div>
            <div className="space-y-2">
              <Label htmlFor="address">Address</Label>
              <Input
                id="address"
                value={profile.address}
                onChange={(e) => setProfile((p) => ({ ...p, address: e.target.value }))}
                placeholder="Your business address"
              />
            </div>
            <div className="space-y-2">
              <Label htmlFor="description">Business Description</Label>
              <Textarea
                id="description"
                value={profile.description}
                onChange={(e) => setProfile((p) => ({ ...p, description: e.target.value }))}
                placeholder="Describe your business..."
                className="rounded-xl min-h-[80px]"
              />
            </div>
          </CardContent>
        </Card>

        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <ImageIcon className="h-4 w-4" />
              Photos
            </CardTitle>
          </CardHeader>
          <CardContent className="space-y-4">
            <div className="space-y-2">
              <Label htmlFor="profilePhoto">Profile Photo</Label>
              <Input id="profilePhoto" type="file" accept="image/*" />
            </div>
            <div className="space-y-2">
              <Label htmlFor="coverPhoto">Cover Photo</Label>
              <Input id="coverPhoto" type="file" accept="image/*" />
            </div>
          </CardContent>
        </Card>

        <Card>
          <CardHeader>
            <CardTitle>Verification Documents</CardTitle>
          </CardHeader>
          <CardContent className="space-y-4">
            <div className="space-y-2">
              <Label htmlFor="nationalId">National ID</Label>
              <Input
                id="nationalId"
                value={profile.national_id}
                onChange={(e) => setProfile((p) => ({ ...p, national_id: e.target.value }))}
              />
            </div>
            <div className="space-y-2">
              <Label htmlFor="businessRegistration">Business Registration (optional)</Label>
              <Input
                id="businessRegistration"
                value={profile.business_registration}
                onChange={(e) =>
                  setProfile((p) => ({ ...p, business_registration: e.target.value }))
                }
              />
            </div>
            <div className="space-y-2">
              <Label htmlFor="taxNumber">Tax Number (optional)</Label>
              <Input
                id="taxNumber"
                value={profile.tax_number}
                onChange={(e) => setProfile((p) => ({ ...p, tax_number: e.target.value }))}
              />
            </div>
          </CardContent>
        </Card>

        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <Briefcase className="h-4 w-4" />
              Professional Details
            </CardTitle>
          </CardHeader>
          <CardContent className="space-y-4">
            <div className="grid grid-cols-2 gap-4">
              <div className="space-y-2">
                <Label htmlFor="experience">Years of Experience</Label>
                <Input
                  id="experience"
                  value={profile.experience}
                  onChange={(e) => setProfile((p) => ({ ...p, experience: e.target.value }))}
                  placeholder="e.g. 5 years"
                />
              </div>
              <div className="space-y-2">
                <Label htmlFor="certificates">Certificates</Label>
                <Input
                  id="certificates"
                  value={profile.certificates}
                  onChange={(e) => setProfile((p) => ({ ...p, certificates: e.target.value }))}
                  placeholder="List your certificates"
                />
              </div>
            </div>
            <div className="space-y-2">
              <Label htmlFor="languages">Languages</Label>
              <Input
                id="languages"
                value={profile.languages}
                onChange={(e) => setProfile((p) => ({ ...p, languages: e.target.value }))}
                placeholder="e.g. English, French, Kinyarwanda"
              />
            </div>
            <div className="space-y-2">
              <Label htmlFor="socialMedia">Social Media</Label>
              <Input
                id="socialMedia"
                value={profile.social_media}
                onChange={(e) => setProfile((p) => ({ ...p, social_media: e.target.value }))}
                placeholder="e.g. https://instagram.com/yourbusiness"
              />
            </div>
          </CardContent>
        </Card>

        <Card>
          <CardHeader>
            <CardTitle>Working Hours</CardTitle>
          </CardHeader>
          <CardContent className="space-y-4">
            <div className="space-y-2">
              <Label htmlFor="workingHours">Weekly Schedule</Label>
              <Textarea
                id="workingHours"
                value={profile.working_hours}
                onChange={(e) => setProfile((p) => ({ ...p, working_hours: e.target.value }))}
                placeholder="e.g. Mon-Fri: 9am-6pm, Sat: 10am-2pm"
                className="rounded-xl min-h-[80px]"
              />
            </div>
          </CardContent>
        </Card>

        <div className="flex items-center gap-3">
          <Button
            type="submit"
            disabled={loading}
            className="rounded-xl text-primary-foreground"
            style={{ background: "var(--gradient-primary)" }}
          >
            {loading ? "Saving..." : "Save Profile"}
          </Button>
        </div>
      </form>
    </div>
  );
}
