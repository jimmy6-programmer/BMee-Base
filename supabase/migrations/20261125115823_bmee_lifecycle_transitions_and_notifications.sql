-- ============================================================
-- Migration: 20261125115823 — BMee lifecycle transitions and notifications
-- ============================================================
--
-- Defines the update_booking_status() and update_product_order_status()
-- RPCs used by the admin and provider dashboards, adds in_progress to
-- the booking status CHECK constraint, and installs triggers that
-- record status history and fire notifications automatically.

-- 1. Add in_progress to bookings status CHECK constraint ----------
ALTER TABLE public.bookings
  DROP CONSTRAINT IF EXISTS bookings_status_check;

ALTER TABLE public.bookings
  ADD CONSTRAINT bookings_status_check
  CHECK (status IN ('pending', 'paid', 'confirmed', 'in_progress', 'completed', 'cancelled'));

-- 2. Helper: is_admin() (idempotent, matches existing definition) --
CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN (
    SELECT EXISTS (
      SELECT 1 FROM public.users
      WHERE id = auth.uid() AND role = 'admin'
    )
  );
END;
$$;

-- 3. Helper: is_provider_of_booking() ----------------------------
CREATE OR REPLACE FUNCTION public.is_provider_of_booking(p_booking_id UUID)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_provider_user_id UUID;
BEGIN
  SELECT sp.provider_user_id INTO v_provider_user_id
  FROM public.bookings b
  JOIN public.service_providers sp ON sp.id = b.provider_id
  WHERE b.id = p_booking_id;

  IF v_provider_user_id IS NULL THEN
    RETURN false;
  END IF;

  RETURN v_provider_user_id = auth.uid();
END;
$$;

-- 4. update_booking_status() RPC ---------------------------------
CREATE OR REPLACE FUNCTION public.update_booking_status(
  p_booking_id UUID,
  p_new_status TEXT,
  p_reason TEXT DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_current_status TEXT;
  v_booking_exists BOOLEAN;
  v_is_authorized BOOLEAN;
BEGIN
  -- Verify the booking exists
  SELECT EXISTS (SELECT 1 FROM public.bookings WHERE id = p_booking_id) INTO v_booking_exists;
  IF NOT v_booking_exists THEN
    RAISE EXCEPTION 'Booking not found: %', p_booking_id
      USING ERRCODE = 'P0001';
  END IF;

  -- Get current status
  SELECT status INTO v_current_status
  FROM public.bookings
  WHERE id = p_booking_id;

  -- Authorization: admin or provider assigned to this booking
  SELECT public.is_admin() OR public.is_provider_of_booking(p_booking_id) INTO v_is_authorized;
  IF NOT v_is_authorized THEN
    RAISE EXCEPTION 'Unauthorized to update booking status: %', p_booking_id
      USING ERRCODE = '42501';
  END IF;

  -- Never allow manually setting paid (payment processing owns that)
  IF p_new_status = 'paid' THEN
    RAISE EXCEPTION 'Cannot manually set booking status to paid; payment processing owns that transition'
      USING ERRCODE = 'P0002';
  END IF;

  -- Validate transitions
  IF p_new_status = 'cancelled' THEN
    IF v_current_status NOT IN ('pending', 'paid', 'confirmed') THEN
      RAISE EXCEPTION 'Cannot cancel booking from status %', v_current_status
        USING ERRCODE = 'P0003';
    END IF;
  ELSIF p_new_status = 'confirmed' THEN
    IF v_current_status NOT IN ('pending', 'paid') THEN
      RAISE EXCEPTION 'Cannot confirm booking from status %', v_current_status
        USING ERRCODE = 'P0003';
    END IF;
  ELSIF p_new_status = 'in_progress' THEN
    IF v_current_status <> 'confirmed' THEN
      RAISE EXCEPTION 'Cannot set booking to in_progress from status %', v_current_status
        USING ERRCODE = 'P0003';
    END IF;
  ELSIF p_new_status = 'completed' THEN
    IF v_current_status <> 'in_progress' THEN
      RAISE EXCEPTION 'Cannot complete booking from status %', v_current_status
        USING ERRCODE = 'P0003';
    END IF;
  ELSE
    RAISE EXCEPTION 'Invalid target status %', p_new_status
      USING ERRCODE = 'P0004';
  END IF;

  -- No-op if status unchanged
  IF v_current_status = p_new_status THEN
    RETURN;
  END IF;

  -- Perform the update
  UPDATE public.bookings
    SET status = p_new_status,
        updated_at = timezone('utc', now())
  WHERE id = p_booking_id;

  -- Record status history
  INSERT INTO public.booking_status_history (
    booking_id, from_status, to_status, reason, changed_by
  ) VALUES (
    p_booking_id, v_current_status, p_new_status, p_reason, auth.uid()
  );
END;
$$;

REVOKE ALL ON FUNCTION public.update_booking_status(UUID, TEXT, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.update_booking_status(UUID, TEXT, TEXT) FROM anon;
REVOKE ALL ON FUNCTION public.update_booking_status(UUID, TEXT, TEXT) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.update_booking_status(UUID, TEXT, TEXT) TO authenticated;

-- 5. update_product_order_status() RPC ---------------------------
CREATE OR REPLACE FUNCTION public.update_product_order_status(
  p_order_id UUID,
  p_new_status TEXT,
  p_reason TEXT DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_current_status TEXT;
  v_order_exists BOOLEAN;
BEGIN
  -- Admin only
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Unauthorized: admin role required'
      USING ERRCODE = '42501';
  END IF;

  -- Verify the order exists
  SELECT EXISTS (SELECT 1 FROM public.product_orders WHERE id = p_order_id) INTO v_order_exists;
  IF NOT v_order_exists THEN
    RAISE EXCEPTION 'Product order not found: %', p_order_id
      USING ERRCODE = 'P0001';
  END IF;

  -- Get current status
  SELECT status INTO v_current_status
  FROM public.product_orders
  WHERE id = p_order_id;

  -- Validate transitions
  IF p_new_status = 'processing' THEN
    IF v_current_status <> 'paid' THEN
      RAISE EXCEPTION 'Cannot set product order to processing from status %', v_current_status
        USING ERRCODE = 'P0003';
    END IF;
  ELSIF p_new_status = 'shipped' THEN
    IF v_current_status <> 'processing' THEN
      RAISE EXCEPTION 'Cannot ship product order from status %', v_current_status
        USING ERRCODE = 'P0003';
    END IF;
  ELSIF p_new_status = 'delivered' THEN
    IF v_current_status <> 'shipped' THEN
      RAISE EXCEPTION 'Cannot deliver product order from status %', v_current_status
        USING ERRCODE = 'P0003';
    END IF;
  ELSIF p_new_status = 'cancelled' THEN
    IF v_current_status NOT IN ('paid', 'processing') THEN
      RAISE EXCEPTION 'Cannot cancel product order from status % (cancellation only before shipment)', v_current_status
        USING ERRCODE = 'P0003';
    END IF;
  ELSE
    RAISE EXCEPTION 'Invalid target status %', p_new_status
      USING ERRCODE = 'P0004';
  END IF;

  -- No-op if status unchanged
  IF v_current_status = p_new_status THEN
    RETURN;
  END IF;

  -- Perform the update
  UPDATE public.product_orders
    SET status = p_new_status,
        updated_at = timezone('utc', now())
  WHERE id = p_order_id;

  -- Record status history
  INSERT INTO public.product_order_status_history (
    order_id, from_status, to_status, reason, changed_by
  ) VALUES (
    p_order_id, v_current_status, p_new_status, p_reason, auth.uid()
  );
END;
$$;

REVOKE ALL ON FUNCTION public.update_product_order_status(UUID, TEXT, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.update_product_order_status(UUID, TEXT, TEXT) FROM anon;
REVOKE ALL ON FUNCTION public.update_product_order_status(UUID, TEXT, TEXT) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.update_product_order_status(UUID, TEXT, TEXT) TO authenticated;

-- 6. Triggers: auto-record status history on direct table updates --
--    (defense in depth: even if someone bypasses the RPC, history is captured)

CREATE OR REPLACE FUNCTION public.record_booking_status_history()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    INSERT INTO public.booking_status_history (
      booking_id, from_status, to_status, reason, changed_by
    ) VALUES (
      NEW.id, OLD.status, NEW.status, 'Direct table update', auth.uid()
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_record_booking_status_history ON public.bookings;
CREATE TRIGGER trg_record_booking_status_history
  AFTER UPDATE OF status ON public.bookings
  FOR EACH ROW EXECUTE FUNCTION public.record_booking_status_history();

CREATE OR REPLACE FUNCTION public.record_product_order_status_history()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    INSERT INTO public.product_order_status_history (
      order_id, from_status, to_status, reason, changed_by
    ) VALUES (
      NEW.id, OLD.status, NEW.status, 'Direct table update', auth.uid()
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_record_product_order_status_history ON public.product_orders;
CREATE TRIGGER trg_record_product_order_status_history
  AFTER UPDATE OF status ON public.product_orders
  FOR EACH ROW EXECUTE FUNCTION public.record_product_order_status_history();

-- 7. Triggers: auto-send notifications on status changes ---------
--    These call create_notifications_with_deliveries (service_role only)
--    so the SECURITY DEFINER trigger function elevates privileges.

CREATE OR REPLACE FUNCTION public.notify_booking_status_change()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id UUID;
  v_notification_id UUID;
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    SELECT user_id INTO v_user_id FROM public.bookings WHERE id = NEW.id;

    -- Generate an idempotency key from booking ID + new status + timestamp
    PERFORM public.create_notifications_with_deliveries(
      p_admin_id := auth.uid(),
      p_target_user_ids := ARRAY[v_user_id],
      p_title := 'Booking status updated',
      p_message := format('Your booking status changed to %s.', NEW.status),
      p_type := 'booking',
      p_idempotency_key := format('booking_status_%s_%s_%s', NEW.id, NEW.status, NEW.updated_at::text),
      p_audience := 'single',
      p_booking_id := NEW.id,
      p_order_id := NULL,
      p_data := jsonb_build_object(
        'type', 'booking',
        'booking_id', NEW.id::text,
        'status', NEW.status,
        'from_status', OLD.status
      ),
      p_dispatch_priority := 0
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_booking_status_change ON public.bookings;
CREATE TRIGGER trg_notify_booking_status_change
  AFTER UPDATE OF status ON public.bookings
  FOR EACH ROW EXECUTE FUNCTION public.notify_booking_status_change();

CREATE OR REPLACE FUNCTION public.notify_product_order_status_change()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id UUID;
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    SELECT user_id INTO v_user_id FROM public.product_orders WHERE id = NEW.id;

    PERFORM public.create_notifications_with_deliveries(
      p_admin_id := auth.uid(),
      p_target_user_ids := ARRAY[v_user_id],
      p_title := 'Product order status updated',
      p_message := format('Your product order status changed to %s.', NEW.status),
      p_type := 'booking',
      p_idempotency_key := format('order_status_%s_%s_%s', NEW.id, NEW.status, NEW.updated_at::text),
      p_audience := 'single',
      p_booking_id := NULL,
      p_order_id := NEW.id,
      p_data := jsonb_build_object(
        'type', 'booking',
        'booking_id', NULL,
        'order_id', NEW.id::text,
        'status', NEW.status,
        'from_status', OLD.status
      ),
      p_dispatch_priority := 0
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_product_order_status_change ON public.product_orders;
CREATE TRIGGER trg_notify_product_order_status_change
  AFTER UPDATE OF status ON public.product_orders
  FOR EACH ROW EXECUTE FUNCTION public.notify_product_order_status_change();
