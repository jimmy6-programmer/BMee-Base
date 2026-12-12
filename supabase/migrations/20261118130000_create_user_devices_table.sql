-- ============================================================
-- Migration: 20261118130000_create_user_devices_table
-- Creates the user_devices table for FCM device token management.
-- Supports multiple devices per user with secure RLS policies.
-- All writes go through SECURITY DEFINER RPCs (migration 160000).
-- ============================================================

CREATE TABLE IF NOT EXISTS public.user_devices (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id         uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  device_id       text NOT NULL,                    -- Stable device identifier (e.g., flutter device_info)
  fcm_token       text NOT NULL,                    -- FCM registration token
  platform        text NOT NULL CHECK (platform IN ('android', 'ios', 'web')),
  app_version     text,                             -- App version for debugging
  device_model    text,                             -- Device model (optional)
  os_version      text,                             -- OS version (optional)
  is_active       boolean NOT NULL DEFAULT true,    -- Soft delete / logout flag
  last_used_at    timestamptz NOT NULL DEFAULT timezone('utc', now()),
  revoked_at      timestamptz,                      -- Set when token is invalidated by FCM
  created_at      timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at      timestamptz NOT NULL DEFAULT timezone('utc', now()),
  CONSTRAINT user_devices_user_device_unique UNIQUE (user_id, device_id)
);

-- Index for looking up active tokens by user (used by FCM delivery)
CREATE INDEX IF NOT EXISTS idx_user_devices_user_active
  ON public.user_devices (user_id, is_active, revoked_at)
  WHERE is_active = true AND revoked_at IS NULL;

-- Index for token lookup by FCM token (used for revocation on UNREGISTERED)
CREATE INDEX IF NOT EXISTS idx_user_devices_fcm_token
  ON public.user_devices (fcm_token)
  WHERE is_active = true;

-- Index for cleanup of stale devices
CREATE INDEX IF NOT EXISTS idx_user_devices_last_used
  ON public.user_devices (last_used_at)
  WHERE is_active = true;

-- Enable RLS
ALTER TABLE public.user_devices ENABLE ROW LEVEL SECURITY;

-- Users can view their own device registrations (SELECT only via RPC reads)
DROP POLICY IF EXISTS "user_devices_select_own" ON public.user_devices;
CREATE POLICY "user_devices_select_own"
  ON public.user_devices FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

-- No INSERT, UPDATE or DELETE table policies.
-- All device writes go through SECURITY DEFINER RPCs
-- (upsert_user_device, revoke_user_device, revoke_user_device_by_token)
-- which bypass RLS and enforce auth.uid() ownership internally.

-- Explicit table-level privileges
-- Revoke ALL from every role first. Production SQL Editor confirmed
-- default table ACL includes direct grants to anon, authenticated, and
-- service_role. REVOKE FROM PUBLIC alone is insufficient because those
-- grants are direct, not inherited through PUBLIC.
REVOKE ALL PRIVILEGES ON TABLE public.user_devices
FROM PUBLIC, anon, authenticated, service_role;

-- postgres: table owner, retains all privileges (implicit; owner
-- privileges are not affected by REVOKE).
-- service_role: required for server-side FCM delivery and cleanup.
--   SECURITY DEFINER RPCs run as owner, but direct service_role queries
--   bypass RLS and still need table-level privileges.
GRANT SELECT, INSERT, UPDATE, DELETE
ON TABLE public.user_devices
TO service_role;

-- authenticated: SELECT only. RLS restricts to own rows
-- (user_id = auth.uid()). No INSERT/UPDATE/DELETE — direct writes are
-- disallowed; all writes go through SECURITY DEFINER RPCs.
GRANT SELECT
ON TABLE public.user_devices
TO authenticated;

-- anon: zero table privileges. Explicitly revoked above; no grant remains.

-- Trigger to auto-update updated_at
-- References the existing production public.update_updated_at_column()
-- which is NOT replaced by this migration (already defined in production).
DROP TRIGGER IF EXISTS user_devices_updated_at ON public.user_devices;
CREATE TRIGGER user_devices_updated_at
  BEFORE UPDATE ON public.user_devices
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
