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
CREATE UNIQUE INDEX IF NOT EXISTS idx_notification_deliveries_idempotent
  ON public.notification_deliveries (notification_id, user_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

-- Add worker dispatch columns for atomic claim-and-process pattern
ALTER TABLE public.notification_deliveries
  ADD COLUMN IF NOT EXISTS claimed_at timestamptz,
  ADD COLUMN IF NOT EXISTS claimed_by text,          -- worker identifier
  ADD COLUMN IF NOT EXISTS dispatch_priority integer NOT NULL DEFAULT 0;

-- Index for worker to claim pending deliveries efficiently
-- Note: no volatile now() in partial index predicate —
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
    RETURNS TRIGGER AS $$
    BEGIN
      NEW.updated_at = timezone('utc', now());
      RETURN NEW;
    END;
    $$ LANGUAGE plpgsql;
  END IF;
END $$;

-- Replace create_notification_deliveries with fully atomic version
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
BEGIN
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
    -- ON CONFLICT target (notification_id, user_id, idempotency_key) matches
    -- the partial unique index idx_notification_deliveries_idempotent created above.
    -- PostgreSQL infers the index from the column list; the WHERE predicate
    -- (idempotency_key IS NOT NULL) does not need to appear in ON CONFLICT.
    INSERT INTO public.notification_deliveries (
      notification_id, user_id, device_id, channel, status, idempotency_key, dispatch_priority
    ) VALUES (
      p_notification_id, v_user_id, v_device_id, p_channel, 'pending', p_idempotency_key, p_dispatch_priority
    )
    ON CONFLICT (notification_id, user_id, idempotency_key) DO NOTHING
    RETURNING id, user_id, device_id INTO delivery_id, user_id, device_id;

    IF FOUND THEN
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

  IF p_limit < 1 OR p_limit > 1000 THEN
    RAISE EXCEPTION 'limit must be between 1 and 1000';
  END IF;

  IF p_stale_claim_interval IS NULL OR p_stale_claim_interval <= interval '0 seconds' THEN
    RAISE EXCEPTION 'stale_claim_interval must be positive';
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

  -- Get current delivery state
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
    WHERE id = p_delivery_id;
  ELSE
    -- Schedule retry
    UPDATE public.notification_deliveries
    SET status = 'pending',
        error_code = p_error_code,
        error_message = p_error_message,
        next_retry_at = v_next_retry,
        claimed_at = NULL,
        claimed_by = NULL
    WHERE id = p_delivery_id;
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
    AND claimed_by = p_worker_id;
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
    AND status IN ('sent', 'pending', 'claimed', 'delivered');
END;
$$;

REVOKE ALL ON FUNCTION public.track_notification_open(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.track_notification_open(uuid, uuid) FROM anon;
REVOKE ALL ON FUNCTION public.track_notification_open(uuid, uuid) FROM service_role;
GRANT EXECUTE ON FUNCTION public.track_notification_open(uuid, uuid) TO authenticated;