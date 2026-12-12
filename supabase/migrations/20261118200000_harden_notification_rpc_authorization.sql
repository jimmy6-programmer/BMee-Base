-- ============================================================
-- Migration: 20261118200000_harden_notification_rpc_authorization
-- Hardens authorization on all notification RPCs:
--
-- Backend-only functions (service_role required):
--   create_notification_deliveries (4-param overload)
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
    RETURNING id, user_id, device_id INTO delivery_id, user_id, device_id;

    IF FOUND THEN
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
    WHERE id = p_delivery_id;
  ELSE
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
    AND claimed_by = p_worker_id;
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
-- ------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.mark_delivery_delivered(
  p_fcm_message_id text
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
    AND status = 'sent';
END;
$$;

REVOKE ALL ON FUNCTION public.mark_delivery_delivered(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.mark_delivery_delivered(text) FROM anon;
REVOKE ALL ON FUNCTION public.mark_delivery_delivered(text) FROM authenticated;
REVOKE ALL ON FUNCTION public.mark_delivery_delivered(text) FROM service_role;
GRANT EXECUTE ON FUNCTION public.mark_delivery_delivered(text) TO service_role;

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
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Service role required';
  END IF;

  IF p_type NOT IN ('booking', 'payment', 'review', 'promotion', 'system') THEN
    RAISE EXCEPTION 'Invalid notification type: %', p_type;
  END IF;

  INSERT INTO public.notification_idempotency_keys (
    idempotency_key, admin_id, audience, title, message, type, status
  ) VALUES (
    p_idempotency_key, p_admin_id, p_audience, p_title, p_message, p_type, 'pending'
  )
  -- ON CONFLICT target matches idx_notification_idempotency_admin_key
  -- (admin_id, idempotency_key) - unique constraint for admin-scoped idempotency.
  ON CONFLICT (admin_id, idempotency_key) DO UPDATE SET
    status = CASE
      WHEN notification_idempotency_keys.status = 'failed' THEN 'pending'
      ELSE notification_idempotency_keys.status
    END,
    audience = EXCLUDED.audience,
    title = EXCLUDED.title,
    message = EXCLUDED.message,
    type = EXCLUDED.type,
    error_message = CASE
      WHEN notification_idempotency_keys.status = 'failed' THEN NULL
      ELSE notification_idempotency_keys.error_message
    END
  RETURNING status, notification_ids INTO v_idem_status, v_idem_notification_ids;

  IF v_idem_status = 'completed' THEN
    IF v_idem_notification_ids IS NOT NULL AND array_length(v_idem_notification_ids, 1) > 0 THEN
      SELECT COUNT(*) INTO v_delivery_count
      FROM public.notification_deliveries
      WHERE notification_id = ANY(v_idem_notification_ids);

      RETURN QUERY
      SELECT unnest(v_idem_notification_ids) AS notification_id, v_delivery_count AS delivery_count;
    ELSE
      RETURN QUERY SELECT NULL::uuid AS notification_id, 0::bigint AS delivery_count;
    END IF;
    RETURN;
  ELSIF v_idem_status = 'pending' THEN
    RAISE EXCEPTION 'Request with this idempotency_key is still processing';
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
    AND status IN ('sent', 'pending', 'claimed', 'delivered');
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
