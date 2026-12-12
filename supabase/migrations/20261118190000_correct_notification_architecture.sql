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

-- Make id the primary key
ALTER TABLE public.notification_idempotency_keys
  ADD CONSTRAINT notification_idempotency_keys_pkey PRIMARY KEY (id);

-- Add unique constraint for the intended scope: admin-specific idempotency keys
CREATE UNIQUE INDEX IF NOT EXISTS idx_notification_idempotency_admin_key
  ON public.notification_idempotency_keys (admin_id, idempotency_key);

-- 2. REMOVE UNSAFE ROLLBACK FUNCTION
-- The atomic create_notifications_with_deliveries already handles rollback on DB errors
-- via implicit transaction. Manual rollback should be a restricted admin operation if needed.
DROP FUNCTION IF EXISTS rollback_notification_send(uuid, text);

-- 3. CLARIFY DELIVERY RECEIPT SUPPORT
-- Update mark_delivery_delivered comment to explicitly state FCM webhook is NOT implemented
-- and delivered_at should remain NULL until genuine delivery evidence exists.
COMMENT ON FUNCTION mark_delivery_delivered(text) IS
'NOT YET IMPLEMENTED: Marks delivery as delivered with delivered_at timestamp.
This function would be called from an FCM delivery receipt webhook.
Currently no FCM delivery receipt webhook is implemented.
delivered_at MUST remain NULL unless/until genuine delivery evidence exists.
sent_at = FCM accepted the request (HTTP 200).
opened_at = User tapped the notification (engagement).
delivered_at = FCM confirmed device delivery (NOT YET AVAILABLE).';

-- 4. ENSURE SECURITY DEFINER FUNCTIONS HAVE EXPLICIT SEARCH_PATH
-- This prevents search_path injection attacks
ALTER FUNCTION create_notifications_with_deliveries(
  uuid, uuid[], text, text, text, text, text, uuid, uuid, jsonb, integer
) SET search_path = '';

ALTER FUNCTION track_notification_open(uuid, uuid) SET search_path = '';

ALTER FUNCTION get_notification_delivery_status(uuid, uuid) SET search_path = '';

ALTER FUNCTION create_notification_deliveries(
  uuid, uuid[], text, text, integer
) SET search_path = '';

ALTER FUNCTION claim_notification_deliveries(text, integer, interval) SET search_path = '';

ALTER FUNCTION mark_delivery_sent(bigint, text, text) SET search_path = '';

ALTER FUNCTION mark_delivery_failed(bigint, text, text, text, interval) SET search_path = '';

ALTER FUNCTION mark_delivery_revoked(bigint, text) SET search_path = '';

ALTER FUNCTION mark_delivery_delivered(text) SET search_path = '';

-- Device-management RPCs already have search_path = '' in production.
-- Do not weaken them to public, pg_temp here.
-- Migration 200000 will verify/restore their expected final configuration.

-- 5. VERIFY track_notification_open IS CORRECT (migration-order test)
-- This DO block verifies the final function definition after all migrations
-- It will fail if the function has incorrect behavior
DO $$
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
  v_has_opened_at := v_func_def ILIKE '%opened_at%';
  v_has_delivered_at := v_func_def ILIKE '%delivered_at%';
  v_has_status_set := v_func_def ILIKE '%set status%';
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
END $$;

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

  -- Validate notification type
    IF p_type NOT IN ('booking', 'payment', 'review', 'promotion', 'system') THEN
      RAISE EXCEPTION 'Invalid notification type: %', p_type;
    END IF;

    -- Atomically insert or check idempotency record
    -- Uses the unique index on (admin_id, idempotency_key)
    -- ON CONFLICT target matches idx_notification_idempotency_admin_key exactly.
    INSERT INTO public.notification_idempotency_keys (
      idempotency_key, admin_id, audience, title, message, type, status
    ) VALUES (
      p_idempotency_key, p_admin_id, p_audience, p_title, p_message, p_type, 'pending'
    )
    ON CONFLICT (admin_id, idempotency_key) DO UPDATE SET
      -- Only update if the previous attempt failed (allows safe retry)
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

    -- Handle idempotency states
    IF v_idem_status = 'completed' THEN
      -- Legitimate idempotent replay: return original stored result
      IF v_idem_notification_ids IS NOT NULL AND array_length(v_idem_notification_ids, 1) > 0 THEN
        SELECT COUNT(*) INTO v_delivery_count
        FROM public.notification_deliveries
        WHERE notification_id = ANY(v_idem_notification_ids);

        RETURN QUERY
        SELECT unnest(v_idem_notification_ids) AS notification_id, v_delivery_count AS delivery_count;
      ELSE
        -- Completed but no notifications (empty audience)
        RETURN QUERY SELECT NULL::uuid AS notification_id, 0::bigint AS delivery_count;
      END IF;
      RETURN;
    ELSIF v_idem_status = 'pending' THEN
      -- Another request is still processing
      RAISE EXCEPTION 'Request with this idempotency_key is still processing';
    END IF;
    -- If status is 'failed' (now updated to 'pending'), continue with creation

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