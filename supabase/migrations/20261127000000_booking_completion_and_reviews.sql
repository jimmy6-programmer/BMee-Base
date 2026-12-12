BEGIN;

-- 1. Trigger: enforce role-specific booking transitions
CREATE OR REPLACE FUNCTION private.enforce_bmee_booking_status_transition()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_is_admin boolean := false;
  v_is_provider boolean := false;
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    IF v_actor IS NULL THEN
      IF NOT (
        (OLD.status = 'pending' AND NEW.status IN ('paid','cancelled','confirmed')) OR
        (OLD.status = 'paid' AND NEW.status IN ('confirmed','cancelled')) OR
        (OLD.status = 'confirmed' AND NEW.status IN ('in_progress','cancelled')) OR
        (OLD.status = 'in_progress' AND NEW.status = 'completed')
      ) THEN
        RAISE EXCEPTION 'Invalid system booking transition % -> %', OLD.status, NEW.status USING ERRCODE = 'P0003';
      END IF;
      RETURN NEW;
    END IF;

    SELECT EXISTS (SELECT 1 FROM public.users u WHERE u.id = v_actor AND u.role = 'admin') INTO v_is_admin;
    SELECT EXISTS (
      SELECT 1 FROM public.service_providers sp
      WHERE sp.id = OLD.provider_id
        AND sp.provider_user_id = v_actor
    ) INTO v_is_provider;

    IF NEW.status = 'completed' THEN
      IF NOT (v_is_admin AND OLD.status = 'in_progress') THEN
        RAISE EXCEPTION 'Only admins may complete in_progress bookings' USING ERRCODE = '42501';
      END IF;
      RETURN NEW;
    END IF;

    IF v_is_admin THEN
      IF NOT (
        (OLD.status IN ('pending','paid') AND NEW.status IN ('confirmed','cancelled')) OR
        (OLD.status = 'confirmed' AND NEW.status IN ('in_progress','cancelled'))
      ) THEN
        RAISE EXCEPTION 'Invalid admin booking transition % -> %', OLD.status, NEW.status USING ERRCODE = 'P0003';
      END IF;
    ELSIF v_is_provider THEN
      IF NOT (
        (OLD.status IN ('pending','paid') AND NEW.status = 'confirmed') OR
        (OLD.status = 'confirmed' AND NEW.status = 'in_progress')
      ) THEN
        RAISE EXCEPTION 'Invalid provider booking transition % -> %', OLD.status, NEW.status USING ERRCODE = 'P0003';
      END IF;
    ELSE
      RAISE EXCEPTION 'Unauthorized booking status transition' USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

-- 2. update_booking_status RPC
CREATE OR REPLACE FUNCTION public.update_booking_status(
  p_booking_id UUID,
  p_new_status TEXT,
  p_reason TEXT DEFAULT NULL
) RETURNS public.bookings
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_booking public.bookings;
  v_current_status TEXT;
  v_is_admin BOOLEAN;
  v_is_provider BOOLEAN;
  v_actor UUID := auth.uid();
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_booking FROM public.bookings WHERE id = p_booking_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Booking not found: %', p_booking_id USING ERRCODE = 'P0001';
  END IF;

  v_current_status := v_booking.status;

  SELECT EXISTS (SELECT 1 FROM public.users u WHERE u.id = v_actor AND u.role = 'admin') INTO v_is_admin;
  SELECT EXISTS (
    SELECT 1 FROM public.service_providers sp
    WHERE sp.id = v_booking.provider_id
      AND sp.provider_user_id = v_actor
  ) INTO v_is_provider;

  -- authorization
  IF p_new_status = 'completed' THEN
    IF NOT v_is_admin THEN
      RAISE EXCEPTION 'Unauthorized to complete booking: %', p_booking_id USING ERRCODE = '42501';
    END IF;
  ELSE
    IF NOT (v_is_admin OR v_is_provider) THEN
      RAISE EXCEPTION 'Unauthorized to update booking status: %', p_booking_id USING ERRCODE = '42501';
    END IF;
  END IF;

  -- idempotent no-op after authorization, before transition validation
  IF v_current_status = p_new_status THEN
    RETURN v_booking;
  END IF;

  -- target/status validation
  IF p_new_status = 'completed' THEN
    IF v_current_status <> 'in_progress' THEN
      RAISE EXCEPTION 'Cannot complete booking from status %', v_current_status USING ERRCODE = 'P0003';
    END IF;
  ELSE
    IF p_new_status = 'paid' THEN
      RAISE EXCEPTION 'Cannot manually set booking status to paid' USING ERRCODE = 'P0002';
    ELSIF p_new_status = 'cancelled' THEN
      IF v_current_status NOT IN ('pending','paid','confirmed') OR (v_is_provider AND NOT v_is_admin) THEN
        IF (v_is_provider AND NOT v_is_admin) THEN
          RAISE EXCEPTION 'Providers cannot cancel bookings' USING ERRCODE = '42501';
        END IF;
        IF v_current_status NOT IN ('pending','paid','confirmed') THEN
          RAISE EXCEPTION 'Cannot cancel booking from status %', v_current_status USING ERRCODE = 'P0003';
        END IF;
      END IF;
    ELSIF p_new_status = 'confirmed' THEN
      IF v_current_status NOT IN ('pending','paid') THEN
        RAISE EXCEPTION 'Cannot confirm booking from status %', v_current_status USING ERRCODE = 'P0003';
      END IF;
    ELSIF p_new_status = 'in_progress' THEN
      IF v_current_status <> 'confirmed' THEN
        RAISE EXCEPTION 'Cannot set booking to in_progress from status %', v_current_status USING ERRCODE = 'P0003';
      END IF;
    ELSE
      RAISE EXCEPTION 'Invalid target status %', p_new_status USING ERRCODE = 'P0004';
    END IF;
  END IF;

  PERFORM pg_catalog.set_config('bmee.status_reason', COALESCE(LEFT(NULLIF(BTRIM(p_reason), ''), 1000), ''), true);

  UPDATE public.bookings
    SET status = p_new_status, updated_at = now()
  WHERE id = p_booking_id
  RETURNING * INTO v_booking;

  PERFORM pg_catalog.set_config('bmee.status_reason', '', true);

  RETURN v_booking;
END;
$$;

REVOKE ALL ON FUNCTION public.update_booking_status(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_booking_status(UUID, TEXT, TEXT) TO authenticated, service_role;

-- 3. Secure review INSERT policy
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT policyname FROM pg_policies WHERE schemaname='public' AND tablename='reviews' AND cmd = 'INSERT' LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.reviews', r.policyname);
  END LOOP;
END $$;

CREATE POLICY reviews_insert_secure ON public.reviews
FOR INSERT TO authenticated
WITH CHECK (
  auth.uid() = user_id
  AND reviews.booking_id IS NOT NULL
  AND EXISTS (
    SELECT 1 FROM public.bookings b
    WHERE b.id = reviews.booking_id
      AND b.user_id = auth.uid()
      AND b.status = 'completed'
  )
);

-- 4. Duplicate review check + unique index
LOCK TABLE public.reviews IN SHARE ROW EXCLUSIVE MODE;

DO $$
DECLARE dup_count integer;
BEGIN
  SELECT count(*) INTO dup_count
  FROM (SELECT booking_id FROM public.reviews WHERE booking_id IS NOT NULL GROUP BY booking_id HAVING count(*) > 1) d;
  IF dup_count > 0 THEN
    RAISE EXCEPTION 'Duplicate reviews found for bookings; reconcile before migration';
  END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS idx_reviews_booking_id_unique
  ON public.reviews (booking_id)
  WHERE booking_id IS NOT NULL;

COMMIT;
