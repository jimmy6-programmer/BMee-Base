-- ============================================================
-- Migration: 20261118160000_create_device_management_functions
-- Creates RPC functions for device token management.
-- These are called by the Flutter app to register/revoke devices.
-- All functions are SECURITY DEFINER with explicit search_path,
-- auth.uid() authorization, input validation, and restricted
-- execution privileges.
-- ============================================================

-- Function to upsert a user device (register or update token).
-- Only the authenticated user may register devices for themselves.
-- p_user_id MUST match auth.uid(); cross-user registration is rejected.
CREATE OR REPLACE FUNCTION public.upsert_user_device(
  p_user_id uuid,
  p_device_id text,
  p_fcm_token text,
  p_platform text,
  p_app_version text DEFAULT NULL,
  p_device_model text DEFAULT NULL,
  p_os_version text DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- Require an authenticated caller.
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Authentication required';
  END IF;

  -- Validate required inputs.
  IF p_device_id IS NULL OR trim(p_device_id) = '' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'device_id is required';
  END IF;
  IF p_fcm_token IS NULL OR trim(p_fcm_token) = '' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'fcm_token is required';
  END IF;
  IF p_platform IS NULL OR p_platform NOT IN ('android', 'ios', 'web') THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'platform must be android, ios, or web';
  END IF;

  -- Enforce that the caller can only register their own devices.
  IF p_user_id IS NOT DISTINCT FROM auth.uid() THEN
    INSERT INTO public.user_devices (
      user_id, device_id, fcm_token, platform, app_version,
      device_model, os_version, is_active, last_used_at, revoked_at
    ) VALUES (
      p_user_id, p_device_id, p_fcm_token, p_platform,
      p_app_version, p_device_model, p_os_version,
      true, timezone('utc', now()), NULL
    )
    ON CONFLICT (user_id, device_id) DO UPDATE SET
      fcm_token = EXCLUDED.fcm_token,
      platform = EXCLUDED.platform,
      app_version = EXCLUDED.app_version,
      device_model = EXCLUDED.device_model,
      os_version = EXCLUDED.os_version,
      is_active = true,
      last_used_at = timezone('utc', now()),
      revoked_at = NULL,
      updated_at = timezone('utc', now());
  ELSE
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Cannot register devices for another user';
  END IF;
END;
$$;

-- Explicitly revoke EXECUTE from every role, including service_role.
-- Default grants may give service_role direct access; this must be removed.
REVOKE ALL ON FUNCTION public.upsert_user_device(uuid, text, text, text, text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.upsert_user_device(uuid, text, text, text, text, text, text) FROM anon;
REVOKE ALL ON FUNCTION public.upsert_user_device(uuid, text, text, text, text, text, text) FROM service_role;
GRANT EXECUTE ON FUNCTION public.upsert_user_device(uuid, text, text, text, text, text, text) TO authenticated;

-- Function to revoke a user device (soft delete on logout).
-- Only the authenticated user may revoke their own devices.
-- p_user_id MUST match auth.uid(); cross-user revocation is rejected.
CREATE OR REPLACE FUNCTION public.revoke_user_device(
  p_user_id uuid,
  p_device_id text
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- Require an authenticated caller.
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Authentication required';
  END IF;

  -- Validate required inputs.
  IF p_device_id IS NULL OR trim(p_device_id) = '' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'device_id is required';
  END IF;

  -- Enforce that the caller can only revoke their own devices.
  IF p_user_id IS NOT DISTINCT FROM auth.uid() THEN
    UPDATE public.user_devices
    SET
      is_active = false,
      revoked_at = timezone('utc', now()),
      updated_at = timezone('utc', now())
    WHERE user_id = auth.uid()
      AND device_id = p_device_id;
  ELSE
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Cannot revoke devices for another user';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.revoke_user_device(uuid, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.revoke_user_device(uuid, text) FROM anon;
REVOKE ALL ON FUNCTION public.revoke_user_device(uuid, text) FROM service_role;
GRANT EXECUTE ON FUNCTION public.revoke_user_device(uuid, text) TO authenticated;

-- Function to revoke device by FCM token (used when FCM returns UNREGISTERED).
-- The caller can only revoke devices belonging to auth.uid().
-- The FCM token is NOT treated as an authorization mechanism.
CREATE OR REPLACE FUNCTION public.revoke_user_device_by_token(
  p_fcm_token text
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- Require an authenticated caller.
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Authentication required';
  END IF;

  -- Validate required input.
  IF p_fcm_token IS NULL OR trim(p_fcm_token) = '' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'fcm_token is required';
  END IF;

  -- Only revoke devices belonging to the authenticated user.
  -- Even if another user's device shares the same token, it cannot be revoked
  -- by this caller because the WHERE clause filters by user_id = auth.uid().
  UPDATE public.user_devices
  SET
    is_active = false,
    revoked_at = timezone('utc', now()),
    updated_at = timezone('utc', now())
  WHERE fcm_token = p_fcm_token
    AND user_id = auth.uid()
    AND is_active = true;
END;
$$;

REVOKE ALL ON FUNCTION public.revoke_user_device_by_token(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.revoke_user_device_by_token(text) FROM anon;
REVOKE ALL ON FUNCTION public.revoke_user_device_by_token(text) FROM service_role;
GRANT EXECUTE ON FUNCTION public.revoke_user_device_by_token(text) TO authenticated;
