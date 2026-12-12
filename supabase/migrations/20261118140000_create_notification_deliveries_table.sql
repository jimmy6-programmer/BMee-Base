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

-- Trigger to auto-update updated_at
DROP TRIGGER IF EXISTS notification_deliveries_updated_at ON public.notification_deliveries;
CREATE TRIGGER notification_deliveries_updated_at
  BEFORE UPDATE ON public.notification_deliveries
  FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- Function to create delivery records atomically with idempotency
-- Restricted to service_role: backend-only function.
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
    RETURNING id, user_id, device_id INTO v_delivery_id, v_user_id, v_device_record.id;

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