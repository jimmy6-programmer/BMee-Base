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
    AND status IN ('sent', 'pending', 'claimed', 'delivered');
END;
$$;

REVOKE ALL ON FUNCTION public.track_notification_open(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.track_notification_open(uuid, uuid) FROM anon;
REVOKE ALL ON FUNCTION public.track_notification_open(uuid, uuid) FROM service_role;
GRANT EXECUTE ON FUNCTION public.track_notification_open(uuid, uuid) TO authenticated;

-- New atomic function: Creates notification records AND their delivery jobs
-- in a single transaction. Uses idempotency key to prevent duplicates.
-- Returns the created notification IDs.
-- Backend-only: service_role required.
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
    IF p_type NOT IN ('booking', 'payment', 'review', 'promotion', 'system') THEN
      RAISE EXCEPTION 'Invalid notification type: %', p_type;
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

-- Function to rollback a failed notification send by idempotency key
-- Deletes notifications and delivery records created by a failed attempt
-- Backend-only: service_role required. Never executable by authenticated users.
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