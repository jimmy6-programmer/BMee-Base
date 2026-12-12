import { Link, Outlet, useLocation } from "@tanstack/react-router";
import { useState } from "react";
import { useAuth, AdminRouteGuard } from "@/providers/auth";
import {
  LayoutDashboard,
  Users,
  UserCog,
  UserCheck,
  Sparkles,
  CalendarCheck,
  CreditCard,
  Star,
  Gift,
  ShoppingBag,
  Bell,
  LifeBuoy,
  Settings,
  Search,
  ChevronLeft,
  Menu,
  LogOut,
  Link as LinkIcon,
  Package,
  ClipboardList,
  LayoutGrid,
  Layers,
} from "lucide-react";
import { cn } from "@/lib/utils";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Input } from "@/components/ui/input";
import { NotificationBell } from "@/components/admin/NotificationBell";
import { toast } from "sonner";

const nav = [
  { to: "/dashboard", label: "Dashboard", icon: LayoutDashboard },
  { to: "/users", label: "Users", icon: Users },
  { to: "/providers", label: "Service Providers", icon: UserCog },
  { to: "/admin/provider-approval", label: "Provider Approvals", icon: UserCheck },
  { to: "/admin/pending-services", label: "Pending Services", icon: ClipboardList },
  { to: "/services", label: "Services", icon: Sparkles },
  { to: "/categories", label: "Categories", icon: Gift },
  { to: "/products", label: "Products", icon: Package },
  { to: "/product-categories", label: "Product Categories", icon: LayoutGrid },
  { to: "/service-addons", label: "Service Add-ons", icon: Gift },
  { to: "/provider-services", label: "Provider Services", icon: LinkIcon },
  { to: "/bookings", label: "Bookings", icon: CalendarCheck },
  { to: "/product-orders", label: "Product Orders", icon: ShoppingBag },
  { to: "/payments", label: "Payments", icon: CreditCard },
  { to: "/reviews", label: "Reviews & Ratings", icon: Star },
  { to: "/promotions", label: "Promotions", icon: Gift },
  { to: "/notifications", label: "Notifications", icon: Bell },
  { to: "/support", label: "Support / Tickets", icon: LifeBuoy },
  { to: "/settings", label: "Settings", icon: Settings },
] as const;

export function AdminShell({ children }: { children: React.ReactNode }) {
  const { user, signOut } = useAuth();
  const location = useLocation();
  const pathname = location.pathname;
  const [collapsed, setCollapsed] = useState(false);

  const handleLogout = async () => {
    const { error } = await signOut();
    if (error) {
      toast.error("Failed to sign out. Please try again.");
      return;
    }
    window.location.replace("/");
  };

  return (
    <AdminRouteGuard>
      <div className="min-h-screen bg-background flex">
      <aside
        className={cn(
          "hidden md:flex flex-col border-r border-sidebar-border bg-sidebar sticky top-0 h-screen transition-all duration-300",
          collapsed ? "w-[72px]" : "w-[260px]",
        )}
      >
        <div className="h-16 flex items-center justify-between px-4 border-b border-sidebar-border">
          <Link to="/dashboard" className="flex items-center gap-2">
            <div
              className="h-9 w-9 rounded-xl flex items-center justify-center text-primary-foreground shadow-[var(--shadow-elegant)]"
              style={{ background: "var(--gradient-hero)" }}
            >
              <Layers className="h-5 w-5" />
            </div>
            {!collapsed && (
              <div className="leading-tight">
                <div className="font-serif text-lg font-semibold text-foreground">BELOLI</div>
                <div className="text-[10px] uppercase tracking-widest text-muted-foreground">
                  Admin
                </div>
              </div>
            )}
          </Link>
          <button
            onClick={() => setCollapsed((c) => !c)}
            className="text-muted-foreground hover:text-foreground transition-colors"
            aria-label="Toggle sidebar"
          >
            <ChevronLeft
              className={cn("h-4 w-4 transition-transform", collapsed && "rotate-180")}
            />
          </button>
        </div>
        <nav className="flex-1 overflow-y-auto py-4 px-3 space-y-1">
          {nav.map((item) => {
            const active =
              item.to === "/dashboard" ? pathname === "/dashboard" : pathname.startsWith(item.to);
            const Icon = item.icon;
            return (
              <Link
                key={item.to}
                to={item.to}
                className={cn(
                  "flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-medium transition-all",
                  active
                    ? "text-primary-foreground shadow-[var(--shadow-elegant)]"
                    : "text-sidebar-foreground hover:bg-sidebar-accent",
                )}
                style={active ? { background: "var(--gradient-primary)" } : undefined}
                title={collapsed ? item.label : undefined}
              >
                <Icon className="h-[18px] w-[18px] shrink-0" />
                {!collapsed && <span className="truncate">{item.label}</span>}
              </Link>
            );
          })}
        </nav>
        <div className="p-3 border-t border-sidebar-border">
          <div
            className={cn(
              "flex items-center gap-3 p-2 rounded-xl bg-card/60",
              collapsed && "justify-center",
            )}
          >
            <Avatar className="h-9 w-9 ring-2 ring-primary/20">
              <AvatarFallback className="bg-accent text-accent-foreground font-semibold">
                {user?.full_name?.[0] || user?.email?.[0]?.toUpperCase() || "A"}
              </AvatarFallback>
            </Avatar>
            {!collapsed && (
              <>
                <div className="flex-1 min-w-0">
                  <div className="text-sm font-medium truncate">{user?.full_name || "Admin"}</div>
                  <div className="text-xs text-muted-foreground truncate">{user?.email}</div>
                </div>
                <button
                  onClick={handleLogout}
                  className="text-muted-foreground hover:text-destructive transition-colors"
                  title="Sign out"
                >
                  <LogOut className="h-4 w-4" />
                </button>
              </>
            )}
          </div>
        </div>
      </aside>
      <div className="flex-1 flex flex-col min-w-0">
        <header className="sticky top-0 z-20 h-16 bg-background/80 backdrop-blur-xl border-b border-border flex items-center gap-4 px-6">
          <button className="md:hidden text-foreground">
            <Menu className="h-5 w-5" />
          </button>
          <div className="relative flex-1 max-w-md">
            <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-muted-foreground" />
            <Input
              placeholder="Search users, bookings, providers…"
              className="pl-9 bg-muted/60 border-transparent h-10 rounded-xl"
            />
          </div>
          <div className="flex items-center gap-2">
            <NotificationBell />
            <div className="hidden lg:flex items-center gap-3 pl-3 ml-1 border-l border-border">
              <div className="text-right leading-tight">
                <div className="text-sm font-medium">{user?.full_name || "Admin"}</div>
                <div className="text-xs text-muted-foreground">{user?.email}</div>
              </div>
              <div className="flex items-center gap-2">
                <Avatar className="h-9 w-9 ring-2 ring-primary/20">
                  <AvatarFallback className="bg-accent text-accent-foreground font-semibold">
                    {user?.full_name?.[0] || user?.email?.[0]?.toUpperCase() || "A"}
                  </AvatarFallback>
                </Avatar>
                <button
                  onClick={handleLogout}
                  className="text-muted-foreground hover:text-destructive transition-colors p-1 rounded"
                  title="Sign out"
                >
                  <LogOut className="h-4 w-4" />
                </button>
              </div>
            </div>
          </div>
        </header>
        <main className="flex-1 p-6 lg:p-8">{children}</main>
      </div>
      </div>
    </AdminRouteGuard>
  );
}
