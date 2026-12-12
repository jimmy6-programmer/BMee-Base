-- ============================================================
-- Phase 2: Notification Database Chain Deployment
-- Production Supabase project: gyvrgmpwaebbbcmvvhix
--
-- Applies migrations in order, SKIPPING 20261118160000
-- (device-management RPCs already deployed via Phase 3 under
-- remote migration version 20261122090936).
--
-- Migration sequence:
--   1. 20261118140000 — notification_deliveries table
--   2. 20261118150000 — notification_idempotency_keys table
--   3. 20261118170000 — delivery integrity + worker functions
--   4. 20261118180000 — create_notifications_with_deliveries (initial)
--   5. 20261118190000 — idempotent replacement; fixes key scope
--   6. 20261118200000 — authorization hardening (final state)
--
-- Each migration uses CREATE OR REPLACE, IF NOT EXISTS, and
-- ADD COLUMN IF NOT EXISTS where applicable. Safe to re-run.
--
-- TRANSACTION SAFETY: The main deployment (Sections 1-6) is wrapped in an
-- explicit transaction block. All statements are transaction-compatible
-- (no CREATE INDEX CONCURRENTLY, no VACUUM, no CREATE/DROP DATABASE).
-- On any error, the entire transaction rolls back, leaving the database
-- in its pre-deployment state. The script can be safely re-run after
-- fixing the error. Verification queries (if run) execute after COMMIT.
-- ============================================================


BEGIN;

-- ============================================================
-- Migration: 20261118140000_create_notification_deliveries_table
-- Source: supabase/migrations/20261118140000_create_notification_deliveries_table.sql
-- ============================================================

-- ============================================================
-- Migration: 20261118140000_create_notification_deliveries_table
-- Creates the notification_deliveries table for tracking FCM delivery
-- status, retries, and idempotency across multiple devices.
-- ============================================================

CREATE TABLE IF NOT EXISTS public.notification_deliveries (
  id                  bigserial PRIMARY KEY,
  notification_id     uuid NOT NULL REFERENCES public.notifications(id) ON DELETE CASCADE,
  user_id             uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  device_id           uuid REFERENCES public.user_devices(id) ON DELETE SET NULL,
  channel             text NOT NULL DEFAULT 'fcm'
    CHECK (channel IN ('fcm', 'in_app', 'email', 'sms')),
  status              text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'sent', 'delivered', 'failed', 'revoked', 'cancelled')),
  attempt_count       integer NOT NULL DEFAULT 0,
  max_attempts        integer NOT NULL DEFAULT 3,
  last_attempt_at     timestamptz,
  next_retry_at       timestamptz,
  fcm_message_id      text,                           -- Provider message ID for deduplication
  idempotency_key     text,                           -- Client-provided key to prevent duplicate sends
  error_code          text,                           -- FCM error code (e.g., UNREGISTERED, QUOTA_EXCEEDED)
  error_message       text,                           -- Human-readable error details
  sent_at             timestamptz,
  delivered_at        timestamptz,
  failed_at           timestamptz,
  created_at          timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at          timestamptz NOT NULL DEFAULT timezone('utc', now())
);

-- Unique constraint to prevent duplicate delivery records for same notification+device+idempotency
-- NOTE: This index uses device_id and is TEMPORARY. It is DROPPED and REPLACED by
-- Migration 170000 (Section 3) with a new index on (notification_id, user_id, idempotency_key)
-- to handle NULL device_id properly. The 4-param function using this index is also
-- replaced by a 5-param version and ultimately DROPPED by Migration 200000 (Section 6).
-- Partial index predicate: WHERE idempotency_key IS NOT NULL
CREATE UNIQUE INDEX IF NOT EXISTS idx_notification_deliveries_idempotent
  ON public.notification_deliveries (notification_id, device_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

-- Index for finding pending deliveries ready for retry
CREATE INDEX IF NOT EXISTS idx_notification_deliveries_retry
  ON public.notification_deliveries (next_retry_at, status)
  WHERE status IN ('pending', 'failed') AND next_retry_at IS NOT NULL;

-- Index for looking up deliveries by notification (admin history)
CREATE INDEX IF NOT EXISTS idx_notification_deliveries_notification
  ON public.notification_deliveries (notification_id, created_at DESC);

-- Index for looking up deliveries by user (user-facing history)
CREATE INDEX IF NOT EXISTS idx_notification_deliveries_user
  ON public.notification_deliveries (user_id, created_at DESC);

-- Index for finding deliveries by FCM message ID (callback deduplication)
CREATE INDEX IF NOT EXISTS idx_notification_deliveries_fcm_msg
  ON public.notification_deliveries (fcm_message_id)
  WHERE fcm_message_id IS NOT NULL;

-- Index for cleanup of old failed deliveries
CREATE INDEX IF NOT EXISTS idx_notification_deliveries_failed
  ON public.notification_deliveries (failed_at, status)
  WHERE status = 'failed';

-- Enable RLS
ALTER TABLE public.notification_deliveries ENABLE ROW LEVEL SECURITY;

-- Least-privilege table grants
REVOKE ALL ON TABLE public.notification_deliveries FROM PUBLIC;
REVOKE ALL ON TABLE public.notification_deliveries FROM anon;
REVOKE ALL ON TABLE public.notification_deliveries FROM authenticated;
GRANT SELECT ON TABLE public.notification_deliveries TO authenticated;
-- service_role bypasses RLS for server-side operations

-- Users can view delivery status for their own notifications
DROP POLICY IF EXISTS "notification_deliveries_select_own" ON public.notification_deliveries;
CREATE POLICY "notification_deliveries_select_own"
  ON public.notification_deliveries FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

-- Trigger dependency: create the trigger function before attaching the trigger.
-- Only create if it does not already exist, to avoid overwriting a shared
-- function that may be used by unrelated production tables.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc
    WHERE proname = 'update_updated_at_column'
      AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public')
  ) THEN
    CREATE OR REPLACE FUNCTION public.update_updated_at_column()
    RETURNS trigger
    LANGUAGE plpgsql
    AS $$
    BEGIN
      NEW.updated_at = timezone('utc', now());
      RETURN NEW;
    END;
    $$;
  END IF;
END $$;

-- Trigger to auto-update updated_at
DROP TRIGGER IF EXISTS notification_deliveries_updated_at ON public.notification_deliveries;
CREATE TRIGGER notification_deliveries_updated_at
  BEFORE UPDATE ON public.notification_deliveries
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- Function to create delivery records atomically with idempotency
-- Restricted to service_role: backend-only function.
-- ON CONFLICT target (notification_id, device_id, idempotency_key) matches
-- the TEMPORARY index created in this section. This index and function are
-- REPLACED by Migration 170000 (Section 3) and the 4-param function is
-- DROPPED by Migration 200000 (Section 6).
CREATE OR REPLACE FUNCTION public.create_notification_deliveries(
  p_notification_id uuid,
  p_user_ids uuid[],
  p_idempotency_key text DEFAULT NULL,
  p_channel text DEFAULT 'fcm'
) RETURNS TABLE (delivery_id bigint, user_id uuid, device_id uuid)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
  v_device_record RECORD;
  v_delivery_id bigint;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  FOREACH v_user_id IN ARRAY p_user_ids LOOP
    -- Get the most recent active device for this user
    SELECT id INTO v_device_record
    FROM public.user_devices
    WHERE user_id = v_user_id
      AND is_active = true
      AND revoked_at IS NULL
    ORDER BY last_used_at DESC
    LIMIT 1;

    -- Insert delivery record with idempotency
    INSERT INTO public.notification_deliveries (
      notification_id, user_id, device_id, channel, status, idempotency_key
    ) VALUES (
      p_notification_id, v_user_id, v_device_record.id, p_channel, 'pending', p_idempotency_key
    )
    ON CONFLICT (notification_id, device_id, idempotency_key) DO NOTHING
    RETURNING id, user_id, device_id INTO v_delivery_id, v_user_id, v_device_id;

    IF FOUND THEN
      RETURN NEXT;
    END IF;
  END LOOP;
  RETURN;
END;
$$;

REVOKE ALL ON FUNCTION public.create_notification_deliveries(uuid, uuid[], text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_notification_deliveries(uuid, uuid[], text, text) FROM anon;
REVOKE ALL ON FUNCTION public.create_notification_deliveries(uuid, uuid[], text, text) FROM authenticated;
REVOKE ALL ON FUNCTION public.create_notification_deliveries(uuid, uuid[], text, text) FROM service_role;
GRANT EXECUTE ON FUNCTION public.create_notification_deliveries(uuid, uuid[], text, text) TO service_role;


-- ============================================================
-- Migration: 20261118150000_create_notification_idempotency_keys
-- Source: supabase/migrations/20261118150000_create_notification_idempotency_keys.sql
-- ============================================================

-- ============================================================
-- Migration: 20261118150000_create_notification_idempotency_keys
-- Creates a table for idempotency keys to prevent duplicate
-- notification sends from the admin API.
-- ============================================================

CREATE TABLE IF NOT EXISTS public.notification_idempotency_keys (
  idempotency_key   text PRIMARY KEY,
  admin_id          uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  notification_ids  uuid[] NOT NULL DEFAULT '{}',  -- IDs of created notifications
  audience          text NOT NULL,                  -- 'all' | 'active' | 'inactive' | 'user_ids'
  title             text NOT NULL,
  message           text,
  type              text NOT NULL,
  status            text NOT NULL DEFAULT 'completed'
    CHECK (status IN ('pending', 'completed', 'failed')),
  error_message     text,
  created_at        timestamptz NOT NULL DEFAULT timezone('utc', now()),
  completed_at      timestamptz,
  request_payload   jsonb NOT NULL DEFAULT '{}'::jsonb
);

-- Index for admin lookup
CREATE INDEX IF NOT EXISTS idx_notification_idempotency_admin
  ON public.notification_idempotency_keys (admin_id, created_at DESC);

-- Enable RLS
ALTER TABLE public.notification_idempotency_keys ENABLE ROW LEVEL SECURITY;

-- Least-privilege table grants
REVOKE ALL ON TABLE public.notification_idempotency_keys FROM PUBLIC;
REVOKE ALL ON TABLE public.notification_idempotency_keys FROM anon;
REVOKE ALL ON TABLE public.notification_idempotency_keys FROM authenticated;
GRANT SELECT ON TABLE public.notification_idempotency_keys TO authenticated;
-- service_role bypasses RLS for server-side operations

-- Admins can only see their own idempotency keys
DROP POLICY IF EXISTS "notification_idempotency_select_own" ON public.notification_idempotency_keys;
CREATE POLICY "notification_idempotency_select_own"
  ON public.notification_idempotency_keys FOR SELECT
  TO authenticated
  USING (admin_id = auth.uid());

-- Service role bypasses RLS for server-side operations


-- ============================================================
-- Migration: 20261118170000_fix_notification_deliveries_integrity
-- Source: supabase/migrations/20261118170000_fix_notification_deliveries_integrity.sql
-- ============================================================

-- ============================================================
-- Migration: 20261118170000_fix_notification_deliveries_integrity
-- Fixes nullable column uniqueness issue and makes delivery creation atomic.
-- Adds worker-friendly columns for reliable dispatch processing.
-- ============================================================

-- First, drop the problematic unique index
DROP INDEX IF EXISTS idx_notification_deliveries_idempotent;

-- Create a new unique index that handles NULL device_id properly
-- Uses user_id instead of device_id for deduplication since device_id can be NULL
-- (when no active device exists at creation time)
-- Partial index predicate: WHERE idempotency_key IS NOT NULL
CREATE UNIQUE INDEX IF NOT EXISTS idx_notification_deliveries_idempotent
  ON public.notification_deliveries (notification_id, user_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

-- Add worker dispatch columns for atomic claim-and-process pattern
ALTER TABLE public.notification_deliveries
  ADD COLUMN IF NOT EXISTS claimed_at timestamptz,
  ADD COLUMN IF NOT EXISTS claimed_by text,          -- worker identifier
  ADD COLUMN IF NOT EXISTS dispatch_priority integer NOT NULL DEFAULT 0;

-- Index for worker to claim pending deliveries efficiently
-- Note: no volatile now() in partial index predicate --
-- next_retry_at is used instead for retry scheduling.
CREATE INDEX IF NOT EXISTS idx_notification_deliveries_claim
  ON public.notification_deliveries (dispatch_priority DESC, created_at ASC)
  WHERE status IN ('pending', 'failed')
    AND claimed_at IS NULL
    AND attempt_count < max_attempts;

-- Ensure update_updated_at_column function exists
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc 
    WHERE proname = 'update_updated_at_column' 
    AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public')
  ) THEN
    CREATE OR REPLACE FUNCTION update_updated_at_column()
    RETURNS TRIGGER AS $fn$
    BEGIN
      NEW.updated_at = timezone('utc', now());
      RETURN NEW;
    END;
    $fn$ LANGUAGE plpgsql;
  END IF;
END $$;

-- Replace create_notification_deliveries with fully atomic version
-- ON CONFLICT target (notification_id, user_id, idempotency_key) matches
-- idx_notification_deliveries_idempotent created in this section.
-- PostgreSQL infers the partial unique index from the column list.
CREATE OR REPLACE FUNCTION create_notification_deliveries(
  p_notification_id uuid,
  p_user_ids uuid[],
  p_idempotency_key text DEFAULT NULL,
  p_channel text DEFAULT 'fcm',
  p_dispatch_priority integer DEFAULT 0
) RETURNS TABLE (delivery_id bigint, user_id uuid, device_id uuid)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
  v_device_id uuid;
  v_delivery_id bigint;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  FOREACH v_user_id IN ARRAY p_user_ids LOOP
    -- Atomically find the most recent active device for this user
    -- Using a subquery to avoid race conditions
    SELECT id INTO v_device_id
    FROM public.user_devices
    WHERE user_id = v_user_id
      AND is_active = true
      AND revoked_at IS NULL
    ORDER BY last_used_at DESC
    LIMIT 1;

    -- Single atomic INSERT with ON CONFLICT for idempotency
    INSERT INTO public.notification_deliveries (
      notification_id, user_id, device_id, channel, status, idempotency_key, dispatch_priority
    ) VALUES (
      p_notification_id, v_user_id, v_device_id, p_channel, 'pending', p_idempotency_key, p_dispatch_priority
    )
    ON CONFLICT (notification_id, user_id, idempotency_key) DO NOTHING
    RETURNING id, user_id, device_id INTO v_delivery_id, v_user_id, v_device_id;

    IF FOUND THEN
      delivery_id := v_delivery_id;
      user_id := v_user_id;
      device_id := v_device_id;
      RETURN NEXT;
    END IF;
  END LOOP;
  RETURN;
END;
$$;

-- Grant execute to service_role only (backend-only function).
REVOKE ALL ON FUNCTION public.create_notification_deliveries(uuid, uuid[], text, text, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_notification_deliveries(uuid, uuid[], text, text, integer) FROM anon;
REVOKE ALL ON FUNCTION public.create_notification_deliveries(uuid, uuid[], text, text, integer) FROM authenticated;
REVOKE ALL ON FUNCTION public.create_notification_deliveries(uuid, uuid[], text, text, integer) FROM service_role;
GRANT EXECUTE ON FUNCTION public.create_notification_deliveries(uuid, uuid[], text, text, integer) TO service_role;

-- New function: Atomically claim pending deliveries for processing
-- Returns claimed deliveries for the worker to process
CREATE OR REPLACE FUNCTION public.claim_notification_deliveries(
  p_worker_id text,
  p_limit integer DEFAULT 50,
  p_stale_claim_interval interval DEFAULT '5 minutes'
) RETURNS TABLE (
  id bigint,
  notification_id uuid,
  user_id uuid,
  device_id uuid,
  channel text,
  idempotency_key text,
  attempt_count integer,
  max_attempts integer
) LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_delivery RECORD;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  -- Validate inputs
  IF p_worker_id IS NULL OR p_worker_id = '' THEN
    RAISE EXCEPTION 'worker_id must not be empty';
  END IF;

  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 1000 THEN
    RAISE EXCEPTION 'limit must be between 1 and 1000';
  END IF;

  IF p_stale_claim_interval IS NULL OR p_stale_claim_interval <= interval '0 seconds' THEN
    RAISE EXCEPTION 'stale_claim_interval must be positive';
  END IF;
  IF p_stale_claim_interval > interval '24 hours' THEN
    RAISE EXCEPTION 'stale_claim_interval must not exceed 24 hours';
  END IF;

  -- Atomically claim unclaimed or stale deliveries that are due for retry
  FOR v_delivery IN
    SELECT id, notification_id, user_id, device_id, channel, idempotency_key, attempt_count, max_attempts
    FROM public.notification_deliveries
    WHERE status IN ('pending', 'failed')
      AND attempt_count < max_attempts
      AND (claimed_at IS NULL OR claimed_at < now() - p_stale_claim_interval)
      AND (next_retry_at IS NULL OR next_retry_at <= now())
    ORDER BY dispatch_priority DESC, created_at ASC
    LIMIT p_limit
    FOR UPDATE SKIP LOCKED
  LOOP
    -- Update claim timestamp and worker ID, increment attempt_count
    UPDATE public.notification_deliveries
    SET claimed_at = now(),
        claimed_by = p_worker_id,
        attempt_count = attempt_count + 1,
        last_attempt_at = now()
    WHERE id = v_delivery.id;

    -- Assign output variables explicitly (attempt_count is post-increment value)
    id := v_delivery.id;
    notification_id := v_delivery.notification_id;
    user_id := v_delivery.user_id;
    device_id := v_delivery.device_id;
    channel := v_delivery.channel;
    idempotency_key := v_delivery.idempotency_key;
    attempt_count := v_delivery.attempt_count + 1;
    max_attempts := v_delivery.max_attempts;

    RETURN NEXT;
  END LOOP;
  RETURN;
END;
$$;

REVOKE ALL ON FUNCTION public.claim_notification_deliveries(text, integer, interval) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.claim_notification_deliveries(text, integer, interval) FROM anon;
REVOKE ALL ON FUNCTION public.claim_notification_deliveries(text, integer, interval) FROM authenticated;
REVOKE ALL ON FUNCTION public.claim_notification_deliveries(text, integer, interval) FROM service_role;
GRANT EXECUTE ON FUNCTION public.claim_notification_deliveries(text, integer, interval) TO service_role;

-- New function: Mark delivery as sent with FCM message ID
CREATE OR REPLACE FUNCTION public.mark_delivery_sent(
  p_delivery_id bigint,
  p_fcm_message_id text,
  p_worker_id text
) RETURNS void LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  UPDATE public.notification_deliveries
  SET status = 'sent',
      fcm_message_id = p_fcm_message_id,
      sent_at = now(),
      claimed_at = NULL,
      claimed_by = NULL
  WHERE id = p_delivery_id
    AND claimed_by = p_worker_id;  -- Only the claiming worker can update
END;
$$;

REVOKE ALL ON FUNCTION public.mark_delivery_sent(bigint, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.mark_delivery_sent(bigint, text, text) FROM anon;
REVOKE ALL ON FUNCTION public.mark_delivery_sent(bigint, text, text) FROM authenticated;
REVOKE ALL ON FUNCTION public.mark_delivery_sent(bigint, text, text) FROM service_role;
GRANT EXECUTE ON FUNCTION public.mark_delivery_sent(bigint, text, text) TO service_role;

-- New function: Mark delivery as failed with error details and schedule retry
CREATE OR REPLACE FUNCTION public.mark_delivery_failed(
  p_delivery_id bigint,
  p_error_code text,
  p_error_message text,
  p_worker_id text,
  p_retry_interval interval DEFAULT '1 minute'
) RETURNS void LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_delivery RECORD;
  v_next_retry timestamptz;
  v_exponent integer;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  -- Validate retry interval input
  IF p_retry_interval IS NULL THEN
    RAISE EXCEPTION 'retry_interval must not be null';
  END IF;
  IF p_retry_interval <= interval '0' THEN
    RAISE EXCEPTION 'retry_interval must be positive';
  END IF;
  -- Cap maximum retry interval to 24 hours to prevent excessive values
  IF p_retry_interval > interval '24 hours' THEN
    RAISE EXCEPTION 'retry_interval must not exceed 24 hours';
  END IF;

  -- Get current delivery state with ownership check
  SELECT attempt_count, max_attempts INTO v_delivery
  FROM public.notification_deliveries
  WHERE id = p_delivery_id
    AND claimed_by = p_worker_id;

  IF NOT FOUND THEN
    RETURN;  -- Not claimed by this worker or doesn't exist
  END IF;

  -- Bound exponent to prevent overflow: max 10 (2^10 = 1024, times max 24h interval = ~1024 days, but we cap at 24h anyway)
  -- Since max_attempts defaults to 3, attempt_count will be <= 3, but we defensively bound it
  v_exponent := LEAST(v_delivery.attempt_count, 10);

  -- Calculate next retry with exponential backoff (bounded at 24 hours)
  v_next_retry := LEAST(
    now() + (p_retry_interval * (2 ^ v_exponent)),
    now() + interval '24 hours'
  );

  IF v_delivery.attempt_count >= v_delivery.max_attempts THEN
    -- Max attempts reached, mark as permanently failed
    UPDATE public.notification_deliveries
    SET status = 'failed',
        error_code = p_error_code,
        error_message = p_error_message,
        failed_at = now(),
        next_retry_at = NULL,
        claimed_at = NULL,
        claimed_by = NULL
    WHERE id = p_delivery_id
      AND claimed_by = p_worker_id;  -- Re-verify ownership
  ELSE
    -- Schedule retry
    UPDATE public.notification_deliveries
    SET status = 'pending',
        error_code = p_error_code,
        error_message = p_error_message,
        next_retry_at = v_next_retry,
        claimed_at = NULL,
        claimed_by = NULL
    WHERE id = p_delivery_id
      AND claimed_by = p_worker_id;  -- Re-verify ownership
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.mark_delivery_failed(bigint, text, text, text, interval) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.mark_delivery_failed(bigint, text, text, text, interval) FROM anon;
REVOKE ALL ON FUNCTION public.mark_delivery_failed(bigint, text, text, text, interval) FROM authenticated;
REVOKE ALL ON FUNCTION public.mark_delivery_failed(bigint, text, text, text, interval) FROM service_role;
GRANT EXECUTE ON FUNCTION public.mark_delivery_failed(bigint, text, text, text, interval) TO service_role;

-- New function: Mark delivery as revoked (device token invalid)
CREATE OR REPLACE FUNCTION public.mark_delivery_revoked(
  p_delivery_id bigint,
  p_worker_id text
) RETURNS void LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  UPDATE public.notification_deliveries
  SET status = 'revoked',
      failed_at = now(),
      claimed_at = NULL,
      claimed_by = NULL
  WHERE id = p_delivery_id
    AND claimed_by = p_worker_id;  -- Re-verify ownership
END;
$$;

REVOKE ALL ON FUNCTION public.mark_delivery_revoked(bigint, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.mark_delivery_revoked(bigint, text) FROM anon;
REVOKE ALL ON FUNCTION public.mark_delivery_revoked(bigint, text) FROM authenticated;
REVOKE ALL ON FUNCTION public.mark_delivery_revoked(bigint, text) FROM service_role;
GRANT EXECUTE ON FUNCTION public.mark_delivery_revoked(bigint, text) TO service_role;

-- New function: Mark delivery as delivered (for FCM delivery receipts)
-- This would be called from an FCM delivery receipt webhook
CREATE OR REPLACE FUNCTION public.mark_delivery_delivered(
  p_fcm_message_id text
) RETURNS void LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  UPDATE public.notification_deliveries
  SET status = 'delivered',
      delivered_at = now()
  WHERE fcm_message_id = p_fcm_message_id
    AND status = 'sent';
END;
$$;

REVOKE ALL ON FUNCTION public.mark_delivery_delivered(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.mark_delivery_delivered(text) FROM anon;
REVOKE ALL ON FUNCTION public.mark_delivery_delivered(text) FROM authenticated;
REVOKE ALL ON FUNCTION public.mark_delivery_delivered(text) FROM service_role;
GRANT EXECUTE ON FUNCTION public.mark_delivery_delivered(text) TO service_role;

-- New function: Track notification open (client-side reporting)
-- Call this when user taps a notification to track engagement
CREATE OR REPLACE FUNCTION public.track_notification_open(
  p_notification_id uuid,
  p_user_id uuid
) RETURNS void LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Authentication required';
  END IF;

  IF p_user_id IS NOT DISTINCT FROM auth.uid() IS NOT TRUE THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Cannot track another user notification';
  END IF;

  -- Update opened_at for engagement tracking only; does NOT modify
  -- status or delivered_at (transport-layer delivery evidence).
  UPDATE public.notification_deliveries
  SET opened_at = COALESCE(opened_at, now())
  WHERE notification_id = p_notification_id
    AND user_id = auth.uid()
    AND status IN ('sent', 'pending', 'delivered');
END;
$$;

REVOKE ALL ON FUNCTION public.track_notification_open(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.track_notification_open(uuid, uuid) FROM anon;
REVOKE ALL ON FUNCTION public.track_notification_open(uuid, uuid) FROM service_role;
GRANT EXECUTE ON FUNCTION public.track_notification_open(uuid, uuid) TO authenticated;


-- ============================================================
-- Migration: 20261118180000_atomic_notification_delivery_and_engagement
-- Source: supabase/migrations/20261118180000_atomic_notification_delivery_and_engagement.sql
-- ============================================================

-- ============================================================
-- Migration: 20261118180000_atomic_notification_delivery_and_engagement
-- Adds atomic notification + delivery creation, fixes delivery/engagement
-- semantics with distinct timestamps, and enforces cross-user isolation.
-- ============================================================

-- Add opened_at column to notification_deliveries for tracking user engagement
-- separately from FCM transport delivery (delivered_at)
ALTER TABLE public.notification_deliveries
  ADD COLUMN IF NOT EXISTS opened_at timestamptz;

-- Ensure notifications table has columns required by create_notifications_with_deliveries
-- The live table may have an older schema without booking_id, order_id, or data.
ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS booking_id uuid,
  ADD COLUMN IF NOT EXISTS order_id uuid,
  ADD COLUMN IF NOT EXISTS data jsonb;

-- Index for engagement analytics
CREATE INDEX IF NOT EXISTS idx_notification_deliveries_opened
  ON public.notification_deliveries (opened_at)
  WHERE opened_at IS NOT NULL;

-- Fix track_notification_open to use opened_at (user engagement)
-- instead of incorrectly updating delivered_at (transport delivery)
-- Also enforce that users can only acknowledge their own notifications
-- User-facing: authenticated users only, ownership enforced.
CREATE OR REPLACE FUNCTION public.track_notification_open(
  p_notification_id uuid,
  p_user_id uuid
) RETURNS void LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Authentication required';
  END IF;

  IF p_user_id IS NOT DISTINCT FROM auth.uid() IS NOT TRUE THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Cannot track another user notification';
  END IF;

  -- Update opened_at for engagement tracking only; does NOT modify
  -- status or delivered_at (transport-layer delivery evidence).
  UPDATE public.notification_deliveries
  SET opened_at = COALESCE(opened_at, now())
  WHERE notification_id = p_notification_id
    AND user_id = auth.uid()
    AND status IN ('sent', 'pending', 'delivered');
END;
$$;

REVOKE ALL ON FUNCTION public.track_notification_open(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.track_notification_open(uuid, uuid) FROM anon;
REVOKE ALL ON FUNCTION public.track_notification_open(uuid, uuid) FROM service_role;
GRANT EXECUTE ON FUNCTION public.track_notification_open(uuid, uuid) TO authenticated;

-- Initial version of create_notifications_with_deliveries (will be replaced by migration 190000)
-- This version uses a simple EXISTS check which has a race condition.
-- The final version in migration 190000 uses ON CONFLICT for atomic idempotency.
CREATE OR REPLACE FUNCTION public.create_notifications_with_deliveries(
  p_admin_id uuid,
  p_target_user_ids uuid[],
  p_title text,
  p_message text,
  p_type text,
  p_idempotency_key text,
  p_audience text,
  p_booking_id uuid DEFAULT NULL,
  p_order_id uuid DEFAULT NULL,
  p_data jsonb DEFAULT NULL,
  p_dispatch_priority integer DEFAULT 0
) RETURNS TABLE (notification_id uuid, delivery_count bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_notification_id uuid;
  v_notification_ids uuid[] := '{}';
  v_delivery_count bigint;
  v_user_id uuid;
  v_device_id uuid;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  -- Verify idempotency key hasn't been used by this admin
  IF EXISTS (
    SELECT 1 FROM public.notification_idempotency_keys
    WHERE admin_id = p_admin_id
      AND idempotency_key = p_idempotency_key
  ) THEN
    RAISE EXCEPTION 'Duplicate idempotency_key';
  END IF;

  -- Validate notification type
  IF p_type IS NULL OR p_type NOT IN ('booking', 'payment', 'review', 'promotion', 'system') THEN
    RAISE EXCEPTION 'Invalid notification type: %', p_type;
  END IF;
  IF p_target_user_ids IS NULL THEN
    RAISE EXCEPTION 'target_user_ids must not be null; use an empty array for an empty audience';
  END IF;

  -- Create idempotency record with pending status
  INSERT INTO public.notification_idempotency_keys (
    idempotency_key, admin_id, audience, title, message, type, status
  ) VALUES (
    p_idempotency_key, p_admin_id, p_audience, p_title, p_message, p_type, 'pending'
  );

  -- Create notification records and delivery records atomically
  FOREACH v_user_id IN ARRAY p_target_user_ids LOOP
    -- Insert notification
    INSERT INTO public.notifications (user_id, title, message, type, booking_id, order_id, data, is_read)
    VALUES (v_user_id, p_title, p_message, p_type, p_booking_id, p_order_id, p_data, false)
    RETURNING id INTO v_notification_id;

    v_notification_ids := array_append(v_notification_ids, v_notification_id);

    -- Find most recent active device for this user
    SELECT id INTO v_device_id
    FROM public.user_devices
    WHERE user_id = v_user_id
      AND is_active = true
      AND revoked_at IS NULL
    ORDER BY last_used_at DESC
    LIMIT 1;

    -- Insert delivery record with idempotency
    -- ON CONFLICT target matches idx_notification_deliveries_idempotent
    -- (notification_id, user_id, idempotency_key) with WHERE idempotency_key IS NOT NULL.
    INSERT INTO public.notification_deliveries (
      notification_id, user_id, device_id, channel, status, idempotency_key, dispatch_priority
    ) VALUES (
      v_notification_id, v_user_id, v_device_id, 'fcm', 'pending', p_idempotency_key, p_dispatch_priority
    )
    ON CONFLICT (notification_id, user_id, idempotency_key)
      WHERE idempotency_key IS NOT NULL
    DO NOTHING;
  END LOOP;

  -- Update idempotency record to completed
  UPDATE public.notification_idempotency_keys
  SET status = 'completed',
      notification_ids = v_notification_ids,
      completed_at = timezone('utc', now())
  WHERE admin_id = p_admin_id
    AND idempotency_key = p_idempotency_key;

  -- Return summary
  SELECT COUNT(*) INTO v_delivery_count
  FROM public.notification_deliveries
  WHERE notification_id = ANY(v_notification_ids);

  RETURN QUERY
  SELECT unnest(v_notification_ids) AS notification_id, v_delivery_count AS delivery_count;
END;
$$;

REVOKE ALL ON FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) FROM anon;
REVOKE ALL ON FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) FROM authenticated;
REVOKE ALL ON FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) FROM service_role;
GRANT EXECUTE ON FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) TO service_role;

-- Function to rollback a failed notification send by idempotency key
-- Deletes notifications and delivery records created by a failed attempt
-- Backend-only: service_role required. Never executable by authenticated users.
-- NOTE: This function is created here but will be DROPPED by migration 190000
-- as it is superseded by the atomic ON CONFLICT approach in the final
-- create_notifications_with_deliveries. Kept for migration-order completeness.
CREATE OR REPLACE FUNCTION public.rollback_notification_send(
  p_admin_id uuid,
  p_idempotency_key text
) RETURNS void LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_notification_ids uuid[];
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  -- Get notification IDs from idempotency record
  SELECT notification_ids INTO v_notification_ids
  FROM public.notification_idempotency_keys
  WHERE admin_id = p_admin_id
    AND idempotency_key = p_idempotency_key;

  IF v_notification_ids IS NULL OR array_length(v_notification_ids, 1) IS NULL THEN
    RETURN; -- Nothing to rollback
  END IF;

  -- Delete delivery records (cascades to notification_deliveries)
  DELETE FROM public.notification_deliveries
  WHERE notification_id = ANY(v_notification_ids);

  -- Delete notifications
  DELETE FROM public.notifications
  WHERE id = ANY(v_notification_ids);

  -- Update idempotency record to failed
  UPDATE public.notification_idempotency_keys
  SET status = 'failed',
      error_message = 'Rolled back due to error',
      completed_at = timezone('utc', now())
  WHERE admin_id = p_admin_id
    AND idempotency_key = p_idempotency_key;
END;
$$;

REVOKE ALL ON FUNCTION public.rollback_notification_send(uuid, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rollback_notification_send(uuid, text) FROM anon;
REVOKE ALL ON FUNCTION public.rollback_notification_send(uuid, text) FROM authenticated;
REVOKE ALL ON FUNCTION public.rollback_notification_send(uuid, text) FROM service_role;
GRANT EXECUTE ON FUNCTION public.rollback_notification_send(uuid, text) TO service_role;

-- Function to get delivery status for a notification (for user/admin viewing)
-- Ensures users can only see their own delivery status
-- User-facing: authenticated users only, ownership enforced.
CREATE OR REPLACE FUNCTION public.get_notification_delivery_status(
  p_notification_id uuid,
  p_user_id uuid
) RETURNS TABLE (
  delivery_id bigint,
  status text,
  sent_at timestamptz,
  delivered_at timestamptz,
  opened_at timestamptz,
  fcm_message_id text,
  error_code text,
  error_message text,
  attempt_count integer
) LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Authentication required';
  END IF;

  IF p_user_id IS NOT DISTINCT FROM auth.uid() IS NOT TRUE THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Cannot view another user delivery status';
  END IF;

  RETURN QUERY
  SELECT nd.id, nd.status, nd.sent_at, nd.delivered_at, nd.opened_at,
         nd.fcm_message_id, nd.error_code, nd.error_message, nd.attempt_count
  FROM public.notification_deliveries nd
  WHERE nd.notification_id = p_notification_id
    AND nd.user_id = auth.uid();
END;
$$;

REVOKE ALL ON FUNCTION public.get_notification_delivery_status(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_notification_delivery_status(uuid, uuid) FROM anon;
REVOKE ALL ON FUNCTION public.get_notification_delivery_status(uuid, uuid) FROM service_role;
GRANT EXECUTE ON FUNCTION public.get_notification_delivery_status(uuid, uuid) TO authenticated;


-- ============================================================
-- Migration: 20261118190000_correct_notification_architecture
-- Source: supabase/migrations/20261118190000_correct_notification_architecture.sql
-- ============================================================

-- ============================================================
-- Migration: 20261118190000_correct_notification_architecture
-- Corrects notification architecture defects identified in pre-staging review:
-- 1. Fixes idempotency key scope to (admin_id, idempotency_key)
-- 2. Removes unsafe rollback_notification_send function
-- 3. Clarifies delivery receipt support (no FCM webhook implemented)
-- 4. Ensures SECURITY DEFINER functions have explicit search_path
-- 5. Adds migration-order test for track_notification_open correctness
-- ============================================================

-- 1. FIX IDEMPOTENCY KEY SCOPE
-- Change from global PRIMARY KEY on idempotency_key to UNIQUE (admin_id, idempotency_key)
-- This allows different admins to use the same idempotency key independently.

-- Drop the existing primary key constraint
ALTER TABLE public.notification_idempotency_keys
  DROP CONSTRAINT IF EXISTS notification_idempotency_keys_pkey;

-- Add new primary key (using a surrogate UUID) and unique constraint on (admin_id, idempotency_key)
ALTER TABLE public.notification_idempotency_keys
  ADD COLUMN IF NOT EXISTS id uuid NOT NULL DEFAULT gen_random_uuid();
ALTER TABLE public.notification_idempotency_keys
  ADD COLUMN IF NOT EXISTS request_payload jsonb NOT NULL DEFAULT '{}'::jsonb;

-- Make id the primary key
ALTER TABLE public.notification_idempotency_keys
  ADD CONSTRAINT notification_idempotency_keys_pkey PRIMARY KEY (id);

-- Add unique constraint for the intended scope: admin-specific idempotency keys
-- This is a total unique index (no WHERE predicate) since idempotency_key is NOT NULL
CREATE UNIQUE INDEX IF NOT EXISTS idx_notification_idempotency_admin_key
  ON public.notification_idempotency_keys (admin_id, idempotency_key);

-- 2. REMOVE UNSAFE ROLLBACK FUNCTION
-- The atomic create_notifications_with_deliveries already handles rollback on DB errors
-- via implicit transaction. Manual rollback should be a restricted admin operation if needed.
DROP FUNCTION IF EXISTS public.rollback_notification_send(uuid, text);

-- 3. CLARIFY DELIVERY RECEIPT SUPPORT
-- Update mark_delivery_delivered comment to explicitly state FCM webhook is NOT implemented
-- and delivered_at should remain NULL until genuine delivery evidence exists.
COMMENT ON FUNCTION public.mark_delivery_delivered(text, text) IS
'Marks delivery as delivered with delivered_at timestamp.
This function would be called from an FCM delivery receipt webhook.
Currently no FCM delivery receipt webhook is implemented.
delivered_at MUST remain NULL unless/until genuine delivery evidence exists.
sent_at = FCM accepted the request (HTTP 200).
opened_at = User tapped the notification (engagement).
delivered_at = FCM confirmed device delivery (NOT YET AVAILABLE).';

-- 4. ENSURE SECURITY DEFINER FUNCTIONS HAVE EXPLICIT SEARCH_PATH
-- This prevents search_path injection attacks
ALTER FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) SET search_path = '';

ALTER FUNCTION public.track_notification_open(uuid, uuid) SET search_path = '';

ALTER FUNCTION public.get_notification_delivery_status(uuid, uuid) SET search_path = '';

ALTER FUNCTION public.create_notification_deliveries(
  uuid, uuid[], text, text, integer
) SET search_path = '';

ALTER FUNCTION public.claim_notification_deliveries(text, integer, interval) SET search_path = '';

ALTER FUNCTION public.mark_delivery_sent(bigint, text, text) SET search_path = '';

ALTER FUNCTION public.mark_delivery_failed(bigint, text, text, text, interval) SET search_path = '';

ALTER FUNCTION public.mark_delivery_revoked(bigint, text) SET search_path = '';

ALTER FUNCTION public.mark_delivery_delivered(text, text) SET search_path = '';

-- Device-management RPCs already have search_path = '' in production.
-- Do not weaken them to public, pg_temp here.
-- Migration 200000 will verify/restore their expected final configuration.

-- 5. VERIFY track_notification_open IS CORRECT (migration-order test)
-- This DO block verifies the final function definition after all migrations
-- It will fail if the function has incorrect behavior
DO $outer$
DECLARE
  v_func_def text;
  v_has_opened_at boolean := false;
  v_has_delivered_at boolean := false;
  v_has_status_set boolean := false;
  v_has_user_id_check boolean := false;
  v_has_auth_uid_check boolean := false;
  v_has_coalesce boolean := false;
BEGIN
  -- Get the function definition
  SELECT prosrc INTO v_func_def
  FROM pg_proc
  WHERE proname = 'track_notification_open'
    AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public')
    AND proargtypes[0] = 'uuid'::regtype
    AND proargtypes[1] = 'uuid'::regtype;

  IF v_func_def IS NULL THEN
    RAISE EXCEPTION 'track_notification_open function not found';
  END IF;

  -- Check for correct behavior
  v_has_opened_at :=   v_func_def ~* 'set[[:space:]]+opened_at[[:space:]]*=';
  v_has_delivered_at := v_func_def ~* 'set[[:space:]]+delivered_at[[:space:]]*=';
  v_has_status_set := v_func_def ~* 'set[[:space:][:cntrl:],]+status[[:space:]]*=';
  v_has_user_id_check := v_func_def ILIKE '%user_id = auth.uid()%';
  v_has_auth_uid_check := v_func_def ILIKE '%auth.uid()%';
  v_has_coalesce := v_func_def ILIKE '%coalesce%';

  -- Verify requirements
  IF NOT v_has_opened_at THEN
    RAISE EXCEPTION 'MIGRATION ORDER TEST FAILED: track_notification_open must update opened_at';
  END IF;

  IF v_has_delivered_at THEN
    RAISE EXCEPTION 'MIGRATION ORDER TEST FAILED: track_notification_open must NOT modify delivered_at';
  END IF;

  IF v_has_status_set THEN
    RAISE EXCEPTION 'MIGRATION ORDER TEST FAILED: track_notification_open must NOT modify status';
  END IF;

  IF NOT v_has_user_id_check THEN
    RAISE EXCEPTION 'MIGRATION ORDER TEST FAILED: track_notification_open must enforce user_id = auth.uid()';
  END IF;

  IF NOT v_has_auth_uid_check THEN
    RAISE EXCEPTION 'MIGRATION ORDER TEST FAILED: track_notification_open must reference auth.uid()';
  END IF;

  IF NOT v_has_coalesce THEN
    RAISE EXCEPTION 'MIGRATION ORDER TEST FAILED: track_notification_open must use COALESCE for opened_at';
  END IF;

  RAISE NOTICE 'MIGRATION ORDER TEST PASSED: track_notification_open has correct behavior';
END
$outer$;

-- 6. VERIFY IDEMPOTENCY KEY CONSTRAINT
DO $$
DECLARE
  v_constraint_count integer;
BEGIN
  -- Verify the unique index exists on (admin_id, idempotency_key)
  SELECT count(*) INTO v_constraint_count
  FROM pg_indexes
  WHERE schemaname = 'public'
    AND tablename = 'notification_idempotency_keys'
    AND indexname = 'idx_notification_idempotency_admin_key';

  IF v_constraint_count = 0 THEN
    RAISE EXCEPTION 'VERIFICATION FAILED: Unique index idx_notification_idempotency_admin_key not found';
  END IF;

  RAISE NOTICE 'VERIFICATION PASSED: Idempotency key constraint (admin_id, idempotency_key) exists';
END $$;

-- 7. VERIFY ROLLBACK FUNCTION IS REMOVED
DO $$
DECLARE
  v_func_count integer;
BEGIN
  SELECT count(*) INTO v_func_count
  FROM pg_proc
  WHERE proname = 'rollback_notification_send'
    AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');

  IF v_func_count > 0 THEN
    RAISE EXCEPTION 'VERIFICATION FAILED: rollback_notification_send function still exists';
  END IF;

  RAISE NOTICE 'VERIFICATION PASSED: rollback_notification_send function removed';
END $$;

-- 8. CORRECTED ATOMIC RPC FUNCTION WITH PROPER IDEMPOTENCY HANDLING
-- Uses INSERT ON CONFLICT on the unique index (admin_id, idempotency_key)
-- to atomically handle concurrent requests with the same idempotency key.
-- Distinguishes between completed, pending, and failed states for safe retries.
-- Backend-only: service_role required.
-- State machine:
--   NEW key (no row) -> INSERT succeeds, status='pending', proceed to create notifications
--   COMPLETED key -> ON CONFLICT does not fire, RETURNING gives 'completed', return original IDs
--   PENDING key -> ON CONFLICT does not fire, RETURNING gives 'pending', reject with exception
--   FAILED key -> ON CONFLICT fires UPDATE, status becomes 'pending', proceed to create notifications
CREATE OR REPLACE FUNCTION public.create_notifications_with_deliveries(
  p_admin_id uuid,
  p_target_user_ids uuid[],
  p_title text,
  p_message text,
  p_type text,
  p_idempotency_key text,
  p_audience text,
  p_booking_id uuid DEFAULT NULL,
  p_order_id uuid DEFAULT NULL,
  p_data jsonb DEFAULT NULL,
  p_dispatch_priority integer DEFAULT 0
) RETURNS TABLE (notification_id uuid, delivery_count bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_notification_id uuid;
  v_notification_ids uuid[] := '{}';
  v_delivery_count bigint;
  v_user_id uuid;
  v_device_id uuid;
  v_idem_status text;
  v_idem_notification_ids uuid[];
  v_request_payload jsonb;
  v_stored_payload jsonb;
  v_inserted boolean := false;
  v_idem_row RECORD;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  -- Validate inputs
  IF p_admin_id IS NULL THEN
    RAISE EXCEPTION 'admin_id must not be null';
  END IF;
  IF p_idempotency_key IS NULL OR p_idempotency_key = '' THEN
    RAISE EXCEPTION 'idempotency_key must not be null or empty';
  END IF;
  IF p_type IS NULL OR p_type NOT IN ('booking', 'payment', 'review', 'promotion', 'system') THEN
    RAISE EXCEPTION 'Invalid notification type: %', p_type;
  END IF;
  IF p_target_user_ids IS NULL THEN
    RAISE EXCEPTION 'target_user_ids must not be null; use an empty array for an empty audience';
  END IF;

  v_request_payload := jsonb_build_object(
    'audience', p_audience, 'title', p_title, 'message', p_message,
    'type', p_type, 'target_user_ids', to_jsonb(p_target_user_ids),
    'booking_id', p_booking_id, 'order_id', p_order_id, 'data', p_data,
    'dispatch_priority', p_dispatch_priority
  );

  -- Non-empty audience: attempt to insert new idempotency record
  -- Use ON CONFLICT DO NOTHING to detect if key already exists
  INSERT INTO public.notification_idempotency_keys (
    idempotency_key, admin_id, audience, title, message, type, status,
    notification_ids, request_payload
  ) VALUES (
    p_idempotency_key, p_admin_id, p_audience, p_title, p_message, p_type, 'pending',
    '{}', v_request_payload
  )
  ON CONFLICT (admin_id, idempotency_key) DO NOTHING
  RETURNING status, notification_ids INTO v_idem_status, v_idem_notification_ids;

  IF FOUND THEN
    -- New key inserted successfully, we own the creation
    v_inserted := true;
    v_idem_status := 'pending';
  ELSE
    -- Key already exists, lock the row and read current state
    SELECT status, notification_ids, request_payload
      INTO v_idem_status, v_idem_notification_ids, v_stored_payload
    FROM public.notification_idempotency_keys
    WHERE admin_id = p_admin_id
      AND idempotency_key = p_idempotency_key
    FOR UPDATE;

    IF v_stored_payload IS DISTINCT FROM v_request_payload THEN
      RAISE EXCEPTION 'Idempotency key reused for a different request payload';
    END IF;

    -- State machine logic
    IF v_idem_status = 'completed' THEN
      -- Idempotent replay: return original stored result
      IF v_idem_notification_ids IS NOT NULL AND array_length(v_idem_notification_ids, 1) > 0 THEN
        SELECT COUNT(*) INTO v_delivery_count
        FROM public.notification_deliveries
        WHERE notification_id = ANY(v_idem_notification_ids);

        RETURN QUERY
        SELECT unnest(v_idem_notification_ids) AS notification_id, v_delivery_count AS delivery_count;
      ELSE
        -- Completed but no notifications (empty audience)
        RETURN;
      END IF;
      RETURN;
    ELSIF v_idem_status = 'pending' THEN
      -- Another request is still processing
      RAISE EXCEPTION 'Request with this idempotency_key is still processing';
    ELSIF v_idem_status = 'failed' THEN
      -- Previous attempt failed, allow retry by transitioning to pending
      UPDATE public.notification_idempotency_keys
      SET status = 'pending',
          error_message = NULL,
          notification_ids = '{}',
          completed_at = NULL,
          audience = p_audience,
          title = p_title,
          message = p_message,
          type = p_type,
          request_payload = v_request_payload
      WHERE admin_id = p_admin_id
        AND idempotency_key = p_idempotency_key;
      v_idem_status := 'pending';
      v_inserted := true;  -- We now own the retry
    ELSE
      RAISE EXCEPTION 'Unknown idempotency status: %', v_idem_status;
    END IF;
  END IF;

  -- Create notification records and delivery records atomically
  FOREACH v_user_id IN ARRAY p_target_user_ids LOOP
    -- Insert notification
    INSERT INTO public.notifications (user_id, title, message, type, booking_id, order_id, data, is_read)
    VALUES (v_user_id, p_title, p_message, p_type, p_booking_id, p_order_id, p_data, false)
    RETURNING id INTO v_notification_id;

    v_notification_ids := array_append(v_notification_ids, v_notification_id);

    -- Find most recent active device for this user
    SELECT id INTO v_device_id
    FROM public.user_devices
    WHERE user_id = v_user_id
      AND is_active = true
      AND revoked_at IS NULL
    ORDER BY last_used_at DESC
    LIMIT 1;

    -- Insert delivery record with idempotency
    -- ON CONFLICT target (notification_id, user_id, idempotency_key) matches
    -- idx_notification_deliveries_idempotent (created by Migration 170000).
    -- PostgreSQL infers the partial unique index from the column list.
    INSERT INTO public.notification_deliveries (
      notification_id, user_id, device_id, channel, status, idempotency_key, dispatch_priority
    ) VALUES (
      v_notification_id, v_user_id, v_device_id, 'fcm', 'pending', p_idempotency_key, p_dispatch_priority
    )
    ON CONFLICT (notification_id, user_id, idempotency_key) DO NOTHING;
  END LOOP;

  -- Update idempotency record to completed
  UPDATE public.notification_idempotency_keys
  SET status = 'completed',
      notification_ids = v_notification_ids,
      completed_at = timezone('utc', now())
  WHERE admin_id = p_admin_id
    AND idempotency_key = p_idempotency_key;

  -- Return summary
  SELECT COUNT(*) INTO v_delivery_count
  FROM public.notification_deliveries
  WHERE notification_id = ANY(v_notification_ids);

  RETURN QUERY
  SELECT unnest(v_notification_ids) AS notification_id, v_delivery_count AS delivery_count;
END;
$$;

REVOKE ALL ON FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) FROM anon;
REVOKE ALL ON FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) FROM authenticated;
REVOKE ALL ON FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) FROM service_role;
GRANT EXECUTE ON FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) TO service_role;

-- Device-management RPCs already have search_path = '' in production.
-- Do not weaken them here. Migration 200000 verifies/restores final config.

-- 9. VERIFY CORRECTED IDEMPOTENCY BEHAVIOR
DO $$
DECLARE
  v_func_def text;
  v_has_on_conflict boolean := false;
  v_has_completed_check boolean := false;
  v_has_pending_check boolean := false;
  v_has_failed_retry boolean := false;
  v_has_original_result boolean := false;
BEGIN
  SELECT prosrc INTO v_func_def
  FROM pg_proc
  WHERE proname = 'create_notifications_with_deliveries'
    AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public')
    AND proargtypes[0] = 'uuid'::regtype
    AND proargtypes[1] = 'uuid[]'::regtype;

  IF v_func_def IS NULL THEN
    RAISE EXCEPTION 'create_notifications_with_deliveries function not found';
  END IF;

  v_has_on_conflict := v_func_def ILIKE '%on conflict%';
  v_has_completed_check := v_func_def ILIKE '%status = ''completed''%';
  v_has_pending_check := v_func_def ILIKE '%status = ''pending''%';
  v_has_failed_retry := v_func_def ILIKE '%status = ''failed''%';
  v_has_original_result := v_func_def ILIKE '%return query%' AND v_func_def ILIKE '%unnest%';

  IF NOT v_has_on_conflict THEN
    RAISE EXCEPTION 'VERIFICATION FAILED: Function must use ON CONFLICT for idempotency';
  END IF;

  IF NOT v_has_completed_check THEN
    RAISE EXCEPTION 'VERIFICATION FAILED: Function must handle completed status for idempotent replay';
  END IF;

  IF NOT v_has_pending_check THEN
    RAISE EXCEPTION 'VERIFICATION FAILED: Function must reject concurrent pending requests';
  END IF;

  IF NOT v_has_failed_retry THEN
    RAISE EXCEPTION 'VERIFICATION FAILED: Function must allow retry of failed requests';
  END IF;

  RAISE NOTICE 'VERIFICATION PASSED: Atomic RPC has correct idempotency behavior';
END $$;


-- ============================================================
-- Migration: 20261118200000_harden_notification_rpc_authorization
-- Source: supabase/migrations/20261118200000_harden_notification_rpc_authorization.sql
-- ============================================================

-- ============================================================
-- Migration: 20261118200000_harden_notification_rpc_authorization
-- Hardens authorization on all notification RPCs:
--
-- Backend-only functions (service_role required):
--   create_notification_deliveries (5-param overload)
--   claim_notification_deliveries
--   mark_delivery_sent
--   mark_delivery_failed
--   mark_delivery_revoked
--   mark_delivery_delivered
--   create_notifications_with_deliveries
--
-- User-facing functions (auth.uid() ownership required):
--   track_notification_open
--   get_notification_delivery_status
--
-- All functions: SECURITY DEFINER, SET search_path = '',
-- schema-qualified objects, explicit REVOKE/GRANT privileges.
-- rollback_notification_send is intentionally NOT restored
-- (dropped by migration 190000, no production callers).
-- ============================================================

-- ------------------------------------------------------------------
-- Backend-only: create_notification_deliveries (5-param overload)
-- Drop the obsolete 4-param overload from migration 140000 to avoid
-- ambiguous overload resolution. The 5-param version supersedes it.
-- ------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.create_notification_deliveries(uuid, uuid[], text, text);

CREATE OR REPLACE FUNCTION public.create_notification_deliveries(
  p_notification_id uuid,
  p_user_ids uuid[],
  p_idempotency_key text DEFAULT NULL,
  p_channel text DEFAULT 'fcm',
  p_dispatch_priority integer DEFAULT 0
) RETURNS TABLE (delivery_id bigint, user_id uuid, device_id uuid)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
  v_device_id uuid;
  v_delivery_id bigint;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  FOREACH v_user_id IN ARRAY p_user_ids LOOP
    SELECT id INTO v_device_id
    FROM public.user_devices
    WHERE user_id = v_user_id
      AND is_active = true
      AND revoked_at IS NULL
    ORDER BY last_used_at DESC
    LIMIT 1;

    INSERT INTO public.notification_deliveries (
      notification_id, user_id, device_id, channel, status, idempotency_key, dispatch_priority
    ) VALUES (
      p_notification_id, v_user_id, v_device_id, p_channel, 'pending', p_idempotency_key, p_dispatch_priority
    )
    -- ON CONFLICT target matches idx_notification_deliveries_idempotent
    -- (notification_id, user_id, idempotency_key) with WHERE idempotency_key IS NOT NULL.
    -- PostgreSQL infers the partial unique index from the column list.
    ON CONFLICT (notification_id, user_id, idempotency_key) DO NOTHING
    RETURNING id, user_id, device_id INTO v_delivery_id, v_user_id, v_device_id;

    IF FOUND THEN
      delivery_id := v_delivery_id;
      user_id := v_user_id;
      device_id := v_device_id;
      RETURN NEXT;
    END IF;
  END LOOP;
  RETURN;
END;
$$;

REVOKE ALL ON FUNCTION public.create_notification_deliveries(uuid, uuid[], text, text, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_notification_deliveries(uuid, uuid[], text, text, integer) FROM anon;
REVOKE ALL ON FUNCTION public.create_notification_deliveries(uuid, uuid[], text, text, integer) FROM authenticated;
REVOKE ALL ON FUNCTION public.create_notification_deliveries(uuid, uuid[], text, text, integer) FROM service_role;
GRANT EXECUTE ON FUNCTION public.create_notification_deliveries(uuid, uuid[], text, text, integer) TO service_role;

-- ------------------------------------------------------------------
-- Backend-only: claim_notification_deliveries
-- Migration 170000 created this function.
-- ------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.claim_notification_deliveries(
  p_worker_id text,
  p_limit integer DEFAULT 50,
  p_stale_claim_interval interval DEFAULT '5 minutes'
) RETURNS TABLE (
  id bigint,
  notification_id uuid,
  user_id uuid,
  device_id uuid,
  channel text,
  idempotency_key text,
  attempt_count integer,
  max_attempts integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_delivery RECORD;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  -- Validate inputs
  IF p_worker_id IS NULL OR p_worker_id = '' THEN
    RAISE EXCEPTION 'worker_id must not be empty';
  END IF;

  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 1000 THEN
    RAISE EXCEPTION 'limit must be between 1 and 1000';
  END IF;

  IF p_stale_claim_interval IS NULL OR p_stale_claim_interval <= interval '0 seconds' THEN
    RAISE EXCEPTION 'stale_claim_interval must be positive';
  END IF;
  IF p_stale_claim_interval > interval '24 hours' THEN
    RAISE EXCEPTION 'stale_claim_interval must not exceed 24 hours';
  END IF;

  -- Atomically claim unclaimed or stale deliveries that are due for retry
  FOR v_delivery IN
    SELECT id, notification_id, user_id, device_id, channel, idempotency_key, attempt_count, max_attempts
    FROM public.notification_deliveries
    WHERE status IN ('pending', 'failed')
      AND attempt_count < max_attempts
      AND (claimed_at IS NULL OR claimed_at < now() - p_stale_claim_interval)
      AND (next_retry_at IS NULL OR next_retry_at <= now())
    ORDER BY dispatch_priority DESC, created_at ASC
    LIMIT p_limit
    FOR UPDATE SKIP LOCKED
  LOOP
    UPDATE public.notification_deliveries
    SET claimed_at = now(),
        claimed_by = p_worker_id,
        attempt_count = attempt_count + 1,
        last_attempt_at = now()
    WHERE id = v_delivery.id;

    -- Assign output variables explicitly (attempt_count is post-increment value)
    id := v_delivery.id;
    notification_id := v_delivery.notification_id;
    user_id := v_delivery.user_id;
    device_id := v_delivery.device_id;
    channel := v_delivery.channel;
    idempotency_key := v_delivery.idempotency_key;
    attempt_count := v_delivery.attempt_count + 1;
    max_attempts := v_delivery.max_attempts;

    RETURN NEXT;
  END LOOP;
  RETURN;
END;
$$;

REVOKE ALL ON FUNCTION public.claim_notification_deliveries(text, integer, interval) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.claim_notification_deliveries(text, integer, interval) FROM anon;
REVOKE ALL ON FUNCTION public.claim_notification_deliveries(text, integer, interval) FROM authenticated;
REVOKE ALL ON FUNCTION public.claim_notification_deliveries(text, integer, interval) FROM service_role;
GRANT EXECUTE ON FUNCTION public.claim_notification_deliveries(text, integer, interval) TO service_role;

-- ------------------------------------------------------------------
-- Backend-only: mark_delivery_sent
-- Migration 170000 created this function.
-- ------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.mark_delivery_sent(
  p_delivery_id bigint,
  p_fcm_message_id text,
  p_worker_id text
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  UPDATE public.notification_deliveries
  SET status = 'sent',
      fcm_message_id = p_fcm_message_id,
      sent_at = now(),
      claimed_at = NULL,
      claimed_by = NULL
  WHERE id = p_delivery_id
    AND claimed_by = p_worker_id;
END;
$$;

REVOKE ALL ON FUNCTION public.mark_delivery_sent(bigint, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.mark_delivery_sent(bigint, text, text) FROM anon;
REVOKE ALL ON FUNCTION public.mark_delivery_sent(bigint, text, text) FROM authenticated;
REVOKE ALL ON FUNCTION public.mark_delivery_sent(bigint, text, text) FROM service_role;
GRANT EXECUTE ON FUNCTION public.mark_delivery_sent(bigint, text, text) TO service_role;

-- ------------------------------------------------------------------
-- Backend-only: mark_delivery_failed
-- Migration 170000 created this function.
-- ------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.mark_delivery_failed(
  p_delivery_id bigint,
  p_error_code text,
  p_error_message text,
  p_worker_id text,
  p_retry_interval interval DEFAULT '1 minute'
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_delivery RECORD;
  v_next_retry timestamptz;
  v_exponent integer;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  -- Validate retry interval input
  IF p_retry_interval IS NULL THEN
    RAISE EXCEPTION 'retry_interval must not be null';
  END IF;
  IF p_retry_interval <= interval '0' THEN
    RAISE EXCEPTION 'retry_interval must be positive';
  END IF;
  -- Cap maximum retry interval to 24 hours to prevent excessive values
  IF p_retry_interval > interval '24 hours' THEN
    RAISE EXCEPTION 'retry_interval must not exceed 24 hours';
  END IF;

  SELECT attempt_count, max_attempts INTO v_delivery
  FROM public.notification_deliveries
  WHERE id = p_delivery_id
    AND claimed_by = p_worker_id;

  IF NOT FOUND THEN
    RETURN;
  END IF;

  -- Bound exponent to prevent overflow: max 10 (2^10 = 1024, times max 24h interval = ~1024 days, but we cap at 24h anyway)
  -- Since max_attempts defaults to 3, attempt_count will be <= 3, but we defensively bound it
  v_exponent := LEAST(v_delivery.attempt_count, 10);

  v_next_retry := LEAST(
      now() + (p_retry_interval * (2 ^ v_exponent)),
      now() + interval '24 hours'
    );

  IF v_delivery.attempt_count >= v_delivery.max_attempts THEN
    UPDATE public.notification_deliveries
    SET status = 'failed',
        error_code = p_error_code,
        error_message = p_error_message,
        failed_at = now(),
        next_retry_at = NULL,
        claimed_at = NULL,
        claimed_by = NULL
    WHERE id = p_delivery_id
      AND claimed_by = p_worker_id;  -- Re-verify ownership
  ELSE
    UPDATE public.notification_deliveries
    SET status = 'pending',
        error_code = p_error_code,
        error_message = p_error_message,
        next_retry_at = v_next_retry,
        claimed_at = NULL,
        claimed_by = NULL
    WHERE id = p_delivery_id
      AND claimed_by = p_worker_id;  -- Re-verify ownership
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.mark_delivery_failed(bigint, text, text, text, interval) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.mark_delivery_failed(bigint, text, text, text, interval) FROM anon;
REVOKE ALL ON FUNCTION public.mark_delivery_failed(bigint, text, text, text, interval) FROM authenticated;
REVOKE ALL ON FUNCTION public.mark_delivery_failed(bigint, text, text, text, interval) FROM service_role;
GRANT EXECUTE ON FUNCTION public.mark_delivery_failed(bigint, text, text, text, interval) TO service_role;

-- ------------------------------------------------------------------
-- Backend-only: mark_delivery_revoked
-- Migration 170000 created this function.
-- ------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.mark_delivery_revoked(
  p_delivery_id bigint,
  p_worker_id text
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  UPDATE public.notification_deliveries
  SET status = 'revoked',
      failed_at = now(),
      claimed_at = NULL,
      claimed_by = NULL
  WHERE id = p_delivery_id
    AND claimed_by = p_worker_id;  -- Re-verify ownership
END;
$$;

REVOKE ALL ON FUNCTION public.mark_delivery_revoked(bigint, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.mark_delivery_revoked(bigint, text) FROM anon;
REVOKE ALL ON FUNCTION public.mark_delivery_revoked(bigint, text) FROM authenticated;
REVOKE ALL ON FUNCTION public.mark_delivery_revoked(bigint, text) FROM service_role;
GRANT EXECUTE ON FUNCTION public.mark_delivery_revoked(bigint, text) TO service_role;

-- ------------------------------------------------------------------
-- Backend-only: mark_delivery_delivered
-- Migration 170000 created this function.
-- Intended for an FCM delivery receipt webhook (not yet implemented).
-- Worker ownership is enforced: only the claiming worker can mark a
-- delivery as delivered.
-- ------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.mark_delivery_delivered(
  p_fcm_message_id text,
  p_worker_id text
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  UPDATE public.notification_deliveries
  SET status = 'delivered',
      delivered_at = now()
  WHERE fcm_message_id = p_fcm_message_id
    AND status = 'sent'
    AND claimed_by = p_worker_id;
END;
$$;

REVOKE ALL ON FUNCTION public.mark_delivery_delivered(text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.mark_delivery_delivered(text, text) FROM anon;
REVOKE ALL ON FUNCTION public.mark_delivery_delivered(text, text) FROM authenticated;
REVOKE ALL ON FUNCTION public.mark_delivery_delivered(text, text) FROM service_role;
GRANT EXECUTE ON FUNCTION public.mark_delivery_delivered(text, text) TO service_role;

-- ------------------------------------------------------------------
-- Backend-only: create_notifications_with_deliveries
-- Migration 180000 created this function; migration 190000 replaced it
-- with idempotency-key ON CONFLICT handling. Using the 190000 version.
-- ------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.create_notifications_with_deliveries(
  p_admin_id uuid,
  p_target_user_ids uuid[],
  p_title text,
  p_message text,
  p_type text,
  p_idempotency_key text,
  p_audience text,
  p_booking_id uuid DEFAULT NULL,
  p_order_id uuid DEFAULT NULL,
  p_data jsonb DEFAULT NULL,
  p_dispatch_priority integer DEFAULT 0
) RETURNS TABLE (notification_id uuid, delivery_count bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_notification_id uuid;
  v_notification_ids uuid[] := '{}';
  v_delivery_count bigint;
  v_user_id uuid;
  v_device_id uuid;
  v_idem_status text;
  v_idem_notification_ids uuid[];
  v_request_payload jsonb;
  v_stored_payload jsonb;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  IF p_admin_id IS NULL THEN
    RAISE EXCEPTION 'admin_id must not be null';
  END IF;
  IF p_idempotency_key IS NULL OR p_idempotency_key = '' THEN
    RAISE EXCEPTION 'idempotency_key must not be null or empty';
  END IF;
  IF p_type IS NULL OR p_type NOT IN ('booking', 'payment', 'review', 'promotion', 'system') THEN
    RAISE EXCEPTION 'Invalid notification type: %', p_type;
  END IF;
  IF p_target_user_ids IS NULL THEN
    RAISE EXCEPTION 'target_user_ids must not be null; use an empty array for an empty audience';
  END IF;

  v_request_payload := jsonb_build_object(
    'audience', p_audience,
    'title', p_title,
    'message', p_message,
    'type', p_type,
    'target_user_ids', to_jsonb(COALESCE(p_target_user_ids, '{}'::uuid[])),
    'booking_id', p_booking_id,
    'order_id', p_order_id,
    'data', p_data,
    'dispatch_priority', p_dispatch_priority
  );

  INSERT INTO public.notification_idempotency_keys (
    idempotency_key, admin_id, audience, title, message, type, status,
    notification_ids, request_payload
  ) VALUES (
    p_idempotency_key, p_admin_id, p_audience, p_title, p_message, p_type, 'pending',
    '{}', v_request_payload
  )
  ON CONFLICT (admin_id, idempotency_key) DO NOTHING
  ;

  IF FOUND THEN
    -- This transaction owns the newly inserted pending record.
    NULL;
  ELSE
    SELECT status, notification_ids, request_payload
      INTO v_idem_status, v_idem_notification_ids, v_stored_payload
    FROM public.notification_idempotency_keys
    WHERE admin_id = p_admin_id
      AND idempotency_key = p_idempotency_key
    FOR UPDATE;

    IF v_stored_payload IS DISTINCT FROM v_request_payload THEN
      RAISE EXCEPTION 'Idempotency key reused for a different request payload';
    END IF;

    IF v_idem_status = 'completed' THEN
      IF v_idem_notification_ids IS NOT NULL AND array_length(v_idem_notification_ids, 1) > 0 THEN
        SELECT COUNT(*) INTO v_delivery_count
        FROM public.notification_deliveries
        WHERE notification_id = ANY(v_idem_notification_ids);

        RETURN QUERY
        SELECT unnest(v_idem_notification_ids) AS notification_id, v_delivery_count AS delivery_count;
      ELSE
        RETURN;
      END IF;
      RETURN;
    ELSIF v_idem_status = 'pending' THEN
      RAISE EXCEPTION 'Request with this idempotency_key is still processing';
    ELSIF v_idem_status = 'failed' THEN
      UPDATE public.notification_idempotency_keys
      SET status = 'pending',
          error_message = NULL,
          notification_ids = '{}',
          completed_at = NULL,
          audience = p_audience,
          title = p_title,
          message = p_message,
          type = p_type,
          request_payload = v_request_payload
      WHERE admin_id = p_admin_id
        AND idempotency_key = p_idempotency_key;
    ELSE
      RAISE EXCEPTION 'Unknown idempotency status: %', v_idem_status;
    END IF;
  END IF;

  FOREACH v_user_id IN ARRAY p_target_user_ids LOOP
    INSERT INTO public.notifications (user_id, title, message, type, booking_id, order_id, data, is_read)
    VALUES (v_user_id, p_title, p_message, p_type, p_booking_id, p_order_id, p_data, false)
    RETURNING id INTO v_notification_id;

    v_notification_ids := array_append(v_notification_ids, v_notification_id);

    SELECT id INTO v_device_id
    FROM public.user_devices
    WHERE user_id = v_user_id
      AND is_active = true
      AND revoked_at IS NULL
    ORDER BY last_used_at DESC
    LIMIT 1;

    INSERT INTO public.notification_deliveries (
      notification_id, user_id, device_id, channel, status, idempotency_key, dispatch_priority
    ) VALUES (
      v_notification_id, v_user_id, v_device_id, 'fcm', 'pending', p_idempotency_key, p_dispatch_priority
    )
    -- ON CONFLICT target matches idx_notification_deliveries_idempotent
    -- (notification_id, user_id, idempotency_key) with WHERE idempotency_key IS NOT NULL.
    ON CONFLICT (notification_id, user_id, idempotency_key) DO NOTHING;
  END LOOP;

  UPDATE public.notification_idempotency_keys
  SET status = 'completed',
      notification_ids = v_notification_ids,
      completed_at = timezone('utc', now())
  WHERE admin_id = p_admin_id
    AND idempotency_key = p_idempotency_key;

  SELECT COUNT(*) INTO v_delivery_count
  FROM public.notification_deliveries
  WHERE notification_id = ANY(v_notification_ids);

  RETURN QUERY
  SELECT unnest(v_notification_ids) AS notification_id, v_delivery_count AS delivery_count;
END;
$$;

REVOKE ALL ON FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) FROM anon;
REVOKE ALL ON FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) FROM authenticated;
REVOKE ALL ON FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) FROM service_role;
GRANT EXECUTE ON FUNCTION public.create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) TO service_role;

-- ------------------------------------------------------------------
-- User-facing: track_notification_open
-- Migration 180000 replaced the 170000 version (opened_at instead of
-- delivered_at). Flutter calls with p_user_id = auth.uid().
-- ------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.track_notification_open(
  p_notification_id uuid,
  p_user_id uuid
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Authentication required';
  END IF;

  IF p_user_id IS NOT DISTINCT FROM auth.uid() IS NOT TRUE THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Cannot track another user notification';
  END IF;

  UPDATE public.notification_deliveries
  SET opened_at = COALESCE(opened_at, now())
  WHERE notification_id = p_notification_id
    AND user_id = auth.uid()
    AND status IN ('sent', 'pending', 'delivered');
END;
$$;

REVOKE ALL ON FUNCTION public.track_notification_open(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.track_notification_open(uuid, uuid) FROM anon;
REVOKE ALL ON FUNCTION public.track_notification_open(uuid, uuid) FROM service_role;
GRANT EXECUTE ON FUNCTION public.track_notification_open(uuid, uuid) TO authenticated;

-- ------------------------------------------------------------------
-- User-facing: get_notification_delivery_status
-- Migration 180000 created this function.
-- ------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_notification_delivery_status(
  p_notification_id uuid,
  p_user_id uuid
) RETURNS TABLE (
  delivery_id bigint,
  status text,
  sent_at timestamptz,
  delivered_at timestamptz,
  opened_at timestamptz,
  fcm_message_id text,
  error_code text,
  error_message text,
  attempt_count integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Authentication required';
  END IF;

  IF p_user_id IS NOT DISTINCT FROM auth.uid() IS NOT TRUE THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Cannot view another user delivery status';
  END IF;

  RETURN QUERY
  SELECT nd.id, nd.status, nd.sent_at, nd.delivered_at, nd.opened_at,
         nd.fcm_message_id, nd.error_code, nd.error_message, nd.attempt_count
  FROM public.notification_deliveries nd
  WHERE nd.notification_id = p_notification_id
    AND nd.user_id = auth.uid();
END;
$$;

REVOKE ALL ON FUNCTION public.get_notification_delivery_status(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_notification_delivery_status(uuid, uuid) FROM anon;
REVOKE ALL ON FUNCTION public.get_notification_delivery_status(uuid, uuid) FROM service_role;
GRANT EXECUTE ON FUNCTION public.get_notification_delivery_status(uuid, uuid) TO authenticated;

-- ------------------------------------------------------------------
-- rollback_notification_send: intentionally NOT restored.
-- Created by migration 180000, dropped by migration 190000.
-- No production callers exist (verified: no Edge Function, Flutter,
-- or database function references it).
-- ------------------------------------------------------------------

-- Restore search_path = '' for device-management RPCs.
-- Migration 190000 explicitly does NOT modify device-management RPCs
-- (lines 72-74: "Do not weaken them to public, pg_temp here").
-- Migration 200000 confirms/ensures empty search_path on all RPCs.
ALTER FUNCTION public.upsert_user_device(
  uuid, text, text, text, text, text, text
) SET search_path = '';

ALTER FUNCTION public.revoke_user_device(
  uuid, text
) SET search_path = '';

ALTER FUNCTION public.revoke_user_device_by_token(
  text
) SET search_path = '';

COMMIT;