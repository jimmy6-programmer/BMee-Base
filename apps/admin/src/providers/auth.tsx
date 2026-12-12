import React, { createContext, useCallback, useContext, useEffect, useRef, useState } from "react";
import type { AuthChangeEvent, Session } from "@supabase/supabase-js";
import { supabase } from "@project/supabase/client";
import {
  ADMIN_ACCESS_DENIED_MESSAGE,
  ADMIN_REVALIDATION_INTERVAL_MS,
  VERIFY_FAILED_MESSAGE,
  clearAdminDenialReason,
  isSameSessionIdentity,
  selectAuthoritativeDenialReason,
  shouldRevalidateAdmin,
  storeAdminDenialReason,
} from "@/lib/adminAccess";

export type AppRole = "admin" | "provider" | "customer";

type PortalUser = {
  id: string;
  email?: string;
  full_name?: string | null;
  role?: AppRole;
};

export { ADMIN_ACCESS_DENIED_MESSAGE, VERIFY_FAILED_MESSAGE } from "@/lib/adminAccess";

type VerifyReason = "initial" | "periodic" | "token_refresh" | "visibility" | "manual" | "sign_in";

type VerifyOptions = {
  force?: boolean;
  accessToken?: string | null;
  reason?: VerifyReason;
};

type AuthContextType = {
  user: PortalUser | null;
  loading: boolean;
  adminCheckLoading: boolean;
  isAdmin: boolean;
  accessDeniedReason: string | null;
  clearAccessDenied: () => void;
  verifyAdmin: (
    userId: string,
    options?: VerifyOptions,
  ) => Promise<{ authorized: boolean; reason?: string }>;
  signIn: (
    email: string,
    password: string,
  ) => Promise<{ error: { message: string } | null; authorized?: boolean; reason?: string }>;
  signUp: (email: string, password: string) => Promise<{ data: any; error: any }>;
  signOut: () => Promise<{ error: any }>;
};

const AuthContext = createContext<AuthContextType | undefined>(undefined);

export const useAuth = () => {
  const context = useContext(AuthContext);
  if (context === undefined) {
    throw new Error("useAuth must be used within an AuthProvider");
  }
  return context;
};

function sessionIdentity(session: Session | null | undefined) {
  return session?.user
    ? { userId: session.user.id, accessToken: session.access_token ?? null }
    : null;
}

function isProviderPortalPath(): boolean {
  return typeof window !== "undefined" && window.location.pathname.startsWith("/provider");
}

export function AdminRouteGuard({ children }: { children: React.ReactNode }) {
  const { user, loading, isAdmin, verifyAdmin } = useAuth();

  useEffect(() => {
    if (loading) return;
    if (!user) {
      window.location.replace("/");
      return;
    }
    if (!isAdmin) {
      void verifyAdmin(user.id, { force: true, reason: "initial" });
    }
  }, [isAdmin, loading, user, verifyAdmin]);

  if (loading || (user && !isAdmin)) {
    return (
      <div className="min-h-screen flex items-center justify-center bg-background">
        <div className="text-center">
          <div className="inline-block w-8 h-8 border-4 border-primary/30 border-t-primary rounded-full animate-spin mb-4" />
          <p className="text-sm text-muted-foreground">Verifying administrator access...</p>
        </div>
      </div>
    );
  }

  if (!isAdmin) return null;
  return <>{children}</>;
}

export const AuthProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [user, setUser] = useState<PortalUser | null>(null);
  const [loading, setLoading] = useState(true);
  const [adminCheckLoading, setAdminCheckLoading] = useState(false);
  const [accessDeniedReason, setAccessDeniedReason] = useState<string | null>(null);

  const currentUser = useRef<PortalUser | null>(null);
  const currentSession = useRef<Session | null>(null);
  const adminUserId = useRef<string | null>(null);
  const lastVerifiedAt = useRef<number | null>(null);
  const adminCheckSeq = useRef(0);
  const sessionSeq = useRef(0);
  const verification = useRef<{
    userId: string;
    promise: Promise<{ authorized: boolean; reason?: string }>;
  } | null>(null);
  const signingIn = useRef(false);
  const signingOutInProgress = useRef(false);

  const clearAccessDenied = useCallback(() => {
    clearAdminDenialReason();
    setAccessDeniedReason(null);
  }, []);

  const applySession = useCallback((session: Session | null, event?: AuthChangeEvent | "INITIAL_SESSION" | "SIGNED_IN") => {
    if (signingOutInProgress.current) {
      // During explicit logout, ignore auth state changes that might restore a session
      currentSession.current = null;
      currentUser.current = null;
      adminUserId.current = null;
      lastVerifiedAt.current = null;
      adminCheckSeq.current += 1;
      verification.current = null;
      setUser(null);
      setAdminCheckLoading(false);
      return;
    }

    const sameUserRefresh =
      event === "TOKEN_REFRESHED" &&
      !!session?.user &&
      currentUser.current?.id === session.user.id;

    currentSession.current = session;

    if (!session?.user) {
      currentUser.current = null;
      adminUserId.current = null;
      lastVerifiedAt.current = null;
      adminCheckSeq.current += 1;
      verification.current = null;
      setUser(null);
      setAdminCheckLoading(false);
      return;
    }

    const nextUser: PortalUser = { id: session.user.id, email: session.user.email ?? undefined };

    if (sameUserRefresh) {
      // Token refresh for same identity: require revalidation
      currentUser.current = { ...(currentUser.current ?? nextUser), id: nextUser.id, email: nextUser.email };
      lastVerifiedAt.current = null;
      verification.current = null;
      setUser((prev) => (prev && prev.id === nextUser.id ? { ...prev, email: nextUser.email } : prev));
      return;
    }

    // New, changed, or re-established session: fail closed until explicitly verified as admin.
    sessionSeq.current += 1;
    currentUser.current = nextUser;
    adminUserId.current = null;
    lastVerifiedAt.current = null;
    adminCheckSeq.current += 1;
    verification.current = null;
    setUser(nextUser);
    setAdminCheckLoading(false);
  }, []);

  const verifyAdmin = useCallback(
    (userId: string, options?: VerifyOptions): Promise<{ authorized: boolean; reason?: string }> => {
      if (signingOutInProgress.current) {
        return Promise.resolve({ authorized: false });
      }

      // Admin authorization applies to admin portal only; provider portal keeps its own flow.
      if (isProviderPortalPath() && options?.reason !== "sign_in" && options?.reason !== "initial") {
        // Avoid interfering with provider portal sessions/background revalidation.
        return Promise.resolve({ authorized: false });
      }

      if (!currentUser.current || currentUser.current.id !== userId) {
        return Promise.resolve({ authorized: false });
      }

      const now = Date.now();
      const force = options?.force === true;
      if (adminUserId.current === userId) {
        if (!force && !shouldRevalidateAdmin(lastVerifiedAt.current, now)) {
          return Promise.resolve({ authorized: true });
        }
      }

      if (verification.current?.userId === userId) {
        return verification.current.promise;
      }

      const seq = ++adminCheckSeq.current;
      const contextSeq = sessionSeq.current;
      const deniedSession = {
        userId,
        accessToken: options?.accessToken ?? currentSession.current?.access_token ?? null,
      };
      setAdminCheckLoading(true);

      const isCurrentVerificationContext = () =>
        adminCheckSeq.current === seq &&
        sessionSeq.current === contextSeq &&
        currentUser.current?.id === userId;

      const deny = async (reason: string): Promise<{ authorized: boolean; reason?: string }> => {
        if (adminCheckSeq.current !== seq) return { authorized: false };

        let latestMatchesDeniedSession = false;
        try {
          const {
            data: { session: latestSession },
          } = await supabase.auth.getSession();
          if (adminCheckSeq.current !== seq) return { authorized: false };
          latestMatchesDeniedSession = isSameSessionIdentity(sessionIdentity(latestSession), deniedSession);
        } catch (error) {
          console.error("Could not confirm session identity for denied access:", error);
          latestMatchesDeniedSession = false;
        }

        if (adminCheckSeq.current !== seq) return { authorized: false };

        // If a newer/different session exists, abort stale denial without affecting it.
        if (!latestMatchesDeniedSession || !isCurrentVerificationContext()) {
          // Stale or superseded denial: do not sign out, do not change authorization state.
          return { authorized: false };
        }

        // Revoke local admin access for the affected session only.
        adminUserId.current = null;
        lastVerifiedAt.current = null;
        currentUser.current = null;
        setUser((prev) => (prev?.id === userId ? null : prev));

        let finalReason = reason;
        storeAdminDenialReason(finalReason);
        setAccessDeniedReason(finalReason);

        try {
          const { error } = await supabase.auth.signOut({ scope: "local" } as any);
          if (error) {
            console.error("Could not sign out a session denied admin access:", error);
            finalReason = `${reason} The session could not be ended automatically; please sign out and try again.`;
            setAccessDeniedReason(finalReason);
            storeAdminDenialReason(finalReason);
          }
        } catch (error) {
          console.error("Could not sign out a session denied admin access:", error);
          finalReason = `${reason} The session could not be ended automatically; please sign out and try again.`;
          setAccessDeniedReason(finalReason);
          storeAdminDenialReason(finalReason);
        }

        setAdminCheckLoading(false);
        return { authorized: false, reason: finalReason };
      };

      const promise = (async () => {
        try {
          const { data: profile, error } = await supabase
            .from("users")
            .select("role, full_name")
            .eq("id", userId)
            .single();

          if (!isCurrentVerificationContext()) {
            return { authorized: false };
          }

          if (error || !profile) {
            return deny(VERIFY_FAILED_MESSAGE);
          }
          if (profile.role !== "admin") {
            return deny(ADMIN_ACCESS_DENIED_MESSAGE);
          }

          adminUserId.current = userId;
          lastVerifiedAt.current = Date.now();
          setUser({
            id: userId,
            email: currentUser.current?.email,
            role: "admin",
            full_name: (profile as any).full_name ?? null,
          });
          setAccessDeniedReason(null);
          clearAdminDenialReason();
          setAdminCheckLoading(false);
          return { authorized: true };
        } catch {
          if (!isCurrentVerificationContext()) {
            return { authorized: false };
          }
          return deny(VERIFY_FAILED_MESSAGE);
        }
      })();

      verification.current = { userId, promise };
      void promise.finally(() => {
        if (verification.current?.promise === promise) verification.current = null;
      });
      return promise;
    },
    [],
  );

  useEffect(() => {
    let mounted = true;
    const initSeq = ++sessionSeq.current;

    const init = async () => {
      try {
        const {
          data: { session },
        } = await supabase.auth.getSession();
        if (!mounted || sessionSeq.current !== initSeq || signingIn.current) return;
        applySession(session, "INITIAL_SESSION");
      } catch {
        if (mounted && sessionSeq.current === initSeq) {
          applySession(null);
        }
      } finally {
        if (mounted && sessionSeq.current === initSeq) setLoading(false);
      }
    };

    void init();

    const {
      data: { subscription },
    } = supabase.auth.onAuthStateChange((event, session) => {
      if (!mounted || signingIn.current) return;
      if (signingOutInProgress.current && event !== "SIGNED_OUT") {
        applySession(null);
        setLoading(false);
        return;
      }
      applySession(session, event);
      setLoading(false);

      if (
        event === "TOKEN_REFRESHED" &&
        session?.user?.id &&
        !isProviderPortalPath() &&
        !signingOutInProgress.current &&
        (adminUserId.current === session.user.id || window.location.pathname === "/")
      ) {
        void verifyAdmin(session.user.id, {
          force: true,
          accessToken: session.access_token,
          reason: "token_refresh",
        });
      }
    });

    return () => {
      mounted = false;
      subscription.unsubscribe();
    };
  }, [applySession, verifyAdmin]);

  // Periodic revalidation for active verified admin sessions (admin portal only).
  useEffect(() => {
    if (loading) return;
    if (!user?.id || user.role !== "admin") return;
    if (isProviderPortalPath()) return;
    if (signingOutInProgress.current) return;

    const tick = () => {
      if (signingOutInProgress.current) return;
      void verifyAdmin(user.id, { force: true, reason: "periodic" });
    };

    const interval = window.setInterval(() => {
      if (typeof document !== "undefined" && document.visibilityState === "visible") tick();
    }, ADMIN_REVALIDATION_INTERVAL_MS);

    return () => window.clearInterval(interval);
  }, [loading, user?.id, user?.role, verifyAdmin]);

  // Revalidate when tab becomes active after being in the background (admin portal only).
  useEffect(() => {
    if (loading) return;
    if (!user?.id || user.role !== "admin") return;
    if (isProviderPortalPath()) return;
    if (signingOutInProgress.current) return;

    const onVisible = () => {
      if (document.visibilityState === "visible" && !signingOutInProgress.current) {
        void verifyAdmin(user.id, { force: true, reason: "visibility" });
      }
    };
    document.addEventListener("visibilitychange", onVisible);
    return () => document.removeEventListener("visibilitychange", onVisible);
  }, [loading, user?.id, user?.role, verifyAdmin]);

  const signIn = async (email: string, password: string) => {
    signingIn.current = true;
    signingOutInProgress.current = false;
    clearAccessDenied();
    setLoading(true);
    try {
      const { data, error } = await supabase.auth.signInWithPassword({ email, password });
      if (error) {
        setLoading(false);
        return { error: { message: error.message }, authorized: false };
      }

      sessionSeq.current += 1;
      applySession(data.session ?? null, "SIGNED_IN");
      setLoading(false);

      if (!data.session?.user) {
        return {
          error: { message: "Unable to verify the authenticated session." },
          authorized: false,
        };
      }

      const result = await verifyAdmin(data.session.user.id, {
        force: true,
        accessToken: data.session.access_token,
        reason: "sign_in",
      });

      if (!result.authorized) {
        // Return authoritative denial reason directly from verification result.
        return {
          error: null,
          authorized: false,
          reason: selectAuthoritativeDenialReason(result.reason),
        };
      }

      clearAdminDenialReason();
      return { error: null, authorized: true };
    } finally {
      signingIn.current = false;
    }
  };

  const signUp = async (email: string, password: string) => {
    const { data, error } = await supabase.auth.signUp({ email, password });
    return { data, error };
  };

  const signOut = async () => {
    signingOutInProgress.current = true;
    sessionSeq.current += 1;
    adminCheckSeq.current += 1;
    verification.current = null;
    currentUser.current = null;
    currentSession.current = null;
    adminUserId.current = null;
    lastVerifiedAt.current = null;
    setUser(null);
    clearAccessDenied();
    setAdminCheckLoading(false);
    setLoading(false);

    let signOutError: any = null;
    try {
      const { error } = await supabase.auth.signOut({ scope: "local" } as any);
      signOutError = error ?? null;
    } catch (error) {
      signOutError = error;
    }

    // Ensure state remains cleared even if listeners fire after sign-out
    currentUser.current = null;
    currentSession.current = null;
    adminUserId.current = null;
    setUser(null);
    setAccessDeniedReason(null);
    setAdminCheckLoading(false);

    return { error: signOutError };
  };

  const value: AuthContextType = {
    user,
    loading,
    adminCheckLoading,
    isAdmin: user?.role === "admin",
    accessDeniedReason,
    clearAccessDenied,
    verifyAdmin,
    signIn,
    signUp,
    signOut,
  };

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
};
