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
import { UserCheck, UserX, User } from "lucide-react";
import { FormDialog, Field } from "@/components/admin/FormDialog";
import { TableShell } from "@/components/admin/DataTable";
import { supabase } from "@project/supabase/client";
import { toast } from "sonner";

interface User {
  id: string;
  email: string;
  full_name?: string;
  role: string;
  phone?: string;
  avatar_url?: string;
  created_at: string;
  updated_at: string;
}

export function UsersPage() {
  const [users, setUsers] = useState<User[]>([]);
  const [loading, setLoading] = useState(true);
  const [editingUser, setEditingUser] = useState<User | null>(null);
  const [isEditDialogOpen, setIsEditDialogOpen] = useState(false);

  // Fetch users on component mount
  useEffect(() => {
    fetchUsers();
  }, []);

  const fetchUsers = async () => {
    try {
      const { data, error } = await supabase
        .from("users")
        .select("*")
        .order("created_at", { ascending: false });

      if (error) {
        console.error("Error fetching users:", error);
        toast.error("Failed to load users");
      } else {
        setUsers(data || []);
      }
    } catch (err) {
      console.error("Unexpected error fetching users:", err);
      toast.error("Failed to load users");
    } finally {
      setLoading(false);
    }
  };

  const handleEdit = (user: User) => {
    setEditingUser(user);
    setIsEditDialogOpen(true);
  };

  const handleRoleToggle = async (userId: string, currentRole: string) => {
    const newRole = currentRole === "admin" ? "customer" : "admin";

    try {
      console.log(`Changing user ${userId} role from ${currentRole} to ${newRole}`);

      const { data, error } = await supabase
        .from("users")
        .update({ role: newRole })
        .eq("id", userId)
        .select();

      if (error) {
        console.error("Error updating user role:", error);
        toast.error(`Failed to update user role: ${error.message}`);
      } else {
        console.log("User role updated successfully:", data);
        toast.success(`User role changed to ${newRole}`);
        await fetchUsers(); // Refresh the list
      }
    } catch (err) {
      console.error("Unexpected error updating role:", err);
      toast.error("Failed to update user role");
    }
  };

  const handleUpdate = async (formData: FormData) => {
    if (!editingUser) return;

    try {
      console.log("Updating user...");

      // Check if user is authenticated and is admin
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
        toast.error("Admin access required to update users");
        return;
      }

      // Update user in database (admins can only update role and basic info)
      const { data, error } = await supabase
        .from("users")
        .update({
          full_name: formData.get("full_name"),
          phone: formData.get("phone") || null,
          role: formData.get("role"),
        })
        .eq("id", editingUser.id)
        .select();

      console.log("Database update result:", { data, error });

      if (error) {
        console.error("Database update error:", error);
        toast.error(`Failed to update user: ${error.message}`);
        return;
      }

      console.log("User updated successfully:", data);
      toast.success("User updated successfully!");
      await fetchUsers(); // Refresh the list
      setIsEditDialogOpen(false);
      setEditingUser(null);
    } catch (error) {
      console.error("Unexpected error:", error);
      toast.error("An unexpected error occurred");
    }
  };

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-3xl font-bold tracking-tight">Registered Users</h1>
          <p className="text-muted-foreground">
            View and manage users who have registered through the mobile app
          </p>
        </div>
      </div>

      {/* Edit User Dialog */}
      <FormDialog
        open={isEditDialogOpen}
        onOpenChange={(open) => {
          setIsEditDialogOpen(open);
          if (!open) {
            setEditingUser(null);
          }
        }}
        trigger={<div />} // Controlled by state
        title="Edit User"
        description="Update user information and role"
        submitLabel="Update User"
        onSubmit={handleUpdate}
      >
        {editingUser && (
          <>
            <div className="mb-4 p-3 bg-amber-50 border border-amber-200 rounded-lg">
              <p className="text-sm text-amber-800">
                <strong>Note:</strong> Users manage their own profile information (name, phone,
                avatar) through the mobile app. As admin, you can only update their role and basic
                contact information.
              </p>
            </div>
            <Field label="Email">
              <Input value={editingUser.email} disabled className="bg-muted" />
              <p className="text-xs text-muted-foreground mt-1">Email cannot be changed</p>
            </Field>
            <Field label="Full Name">
              <Input name="full_name" defaultValue={editingUser.full_name || ""} />
            </Field>
            <Field label="Phone">
              <Input name="phone" type="tel" defaultValue={editingUser.phone || ""} />
            </Field>
            <Field label="Role">
              <Select name="role" defaultValue={editingUser.role}>
                <SelectTrigger>
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="customer">Customer</SelectItem>
                  <SelectItem value="provider">Provider</SelectItem>
                  <SelectItem value="admin">Admin</SelectItem>
                </SelectContent>
              </Select>
            </Field>
          </>
        )}
      </FormDialog>

      <TableShell
        title="All Registered Users"
        subtitle="Users who have signed up through the mobile app"
        headers={["Avatar", "Email", "Full Name", "Phone", "Role", "Actions"]}
        rows={
          loading
            ? []
            : users.map((user) => [
                user.avatar_url ? (
                  <img
                    src={user.avatar_url}
                    alt="Avatar"
                    className="w-10 h-10 rounded-full object-cover"
                  />
                ) : (
                  <div className="w-10 h-10 rounded-full bg-primary/10 flex items-center justify-center">
                    <User className="w-5 h-5 text-primary" />
                  </div>
                ),
                user.email,
                user.full_name || "N/A",
                user.phone || "N/A",
                <div className="flex items-center gap-2">
                  <span
                    className={`px-2 py-1 rounded-full text-xs font-medium ${
                      user.role === "admin"
                        ? "bg-purple-100 text-purple-800"
                        : user.role === "provider"
                          ? "bg-blue-100 text-blue-800"
                          : "bg-green-100 text-green-800"
                    }`}
                  >
                    {user.role}
                  </span>
                  <Button
                    size="sm"
                    variant="outline"
                    className="text-xs"
                    onClick={() => handleRoleToggle(user.id, user.role)}
                  >
                    {user.role === "admin" ? "Demote" : "Promote"}
                  </Button>
                </div>,
                <div className="flex gap-2">
                  <Button size="sm" variant="outline" onClick={() => handleEdit(user)}>
                    Edit
                  </Button>
                  <Button
                    size="sm"
                    variant="outline"
                    className="text-destructive"
                    onClick={() => {
                      if (
                        confirm(
                          `Are you sure you want to remove ${user.email} from the platform? This action cannot be undone.`,
                        )
                      ) {
                        toast.info(
                          "User removal requires Supabase Dashboard access. Please contact support.",
                        );
                      }
                    }}
                  >
                    Remove
                  </Button>
                </div>,
              ])
        }
        filters={
          loading ? (
            <div className="text-sm text-muted-foreground">Loading users...</div>
          ) : (
            <div className="text-sm text-muted-foreground">Total users: {users.length}</div>
          )
        }
      />
    </div>
  );
}
