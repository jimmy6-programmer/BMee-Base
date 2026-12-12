-- ============================================================
-- Migration: 20261125115340 — BMee lifecycle status history foundation
-- ============================================================
--
-- Creates the status history tables used by the booking and
-- product-order lifecycle RPCs. History rows are written
-- automatically by database triggers; the frontend never
-- inserts, updates, or deletes on these tables.

-- 1. booking_status_history ---------------------------------------
CREATE TABLE IF NOT EXISTS public.booking_status_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  booking_id UUID NOT NULL REFERENCES public.bookings(id) ON DELETE CASCADE,
  from_status TEXT,
  to_status TEXT NOT NULL,
  reason TEXT,
  changed_by UUID REFERENCES auth.users(id),
  changed_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now())
);

COMMENT ON TABLE public.booking_status_history IS 'Immutable audit trail of booking status transitions.';
COMMENT ON COLUMN public.booking_status_history.from_status IS 'Previous booking status (NULL for initial creation).';
COMMENT ON COLUMN public.booking_status_history.to_status IS 'New booking status after transition.';
COMMENT ON COLUMN public.booking_status_history.reason IS 'Free-text reason provided by the caller.';
COMMENT ON COLUMN public.booking_status_history.changed_by IS 'Auth user ID that initiated the transition.';

CREATE INDEX IF NOT EXISTS idx_booking_status_history_booking_id
  ON public.booking_status_history(booking_id);
CREATE INDEX IF NOT EXISTS idx_booking_status_history_changed_at
  ON public.booking_status_history(changed_at DESC);

-- 2. product_order_status_history ---------------------------------
CREATE TABLE IF NOT EXISTS public.product_order_status_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL REFERENCES public.product_orders(id) ON DELETE CASCADE,
  from_status TEXT,
  to_status TEXT NOT NULL,
  reason TEXT,
  changed_by UUID REFERENCES auth.users(id),
  changed_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now())
);

COMMENT ON TABLE public.product_order_status_history IS 'Immutable audit trail of product-order status transitions.';
COMMENT ON COLUMN public.product_order_status_history.from_status IS 'Previous product-order status (NULL for initial creation).';
COMMENT ON COLUMN public.product_order_status_history.to_status IS 'New product-order status after transition.';
COMMENT ON COLUMN public.product_order_status_history.reason IS 'Free-text reason provided by the caller.';
COMMENT ON COLUMN public.product_order_status_history.changed_by IS 'Auth user ID that initiated the transition.';

CREATE INDEX IF NOT EXISTS idx_product_order_status_history_order_id
  ON public.product_order_status_history(order_id);
CREATE INDEX IF NOT EXISTS idx_product_order_status_history_changed_at
  ON public.product_order_status_history(changed_at DESC);

-- 3. RLS: read-only for authenticated users, no writes -----------
ALTER TABLE public.booking_status_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_order_status_history ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE tablename = 'booking_status_history' AND schemaname = 'public'
      AND policyname = 'Authenticated users can read booking status history'
  ) THEN
    CREATE POLICY "Authenticated users can read booking status history"
      ON public.booking_status_history
      FOR SELECT
      TO authenticated
      USING (true);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE tablename = 'booking_status_history' AND schemaname = 'public'
      AND policyname = 'No frontend inserts on booking status history'
  ) THEN
    CREATE POLICY "No frontend inserts on booking status history"
      ON public.booking_status_history
      FOR INSERT
      TO authenticated
      WITH CHECK (false);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE tablename = 'booking_status_history' AND schemaname = 'public'
      AND policyname = 'No frontend updates on booking status history'
  ) THEN
    CREATE POLICY "No frontend updates on booking status history"
      ON public.booking_status_history
      FOR UPDATE
      TO authenticated
      WITH CHECK (false);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE tablename = 'booking_status_history' AND schemaname = 'public'
      AND policyname = 'No frontend deletes on booking status history'
  ) THEN
    CREATE POLICY "No frontend deletes on booking status history"
      ON public.booking_status_history
      FOR DELETE
      TO authenticated
      USING (false);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE tablename = 'product_order_status_history' AND schemaname = 'public'
      AND policyname = 'Authenticated users can read product order status history'
  ) THEN
    CREATE POLICY "Authenticated users can read product order status history"
      ON public.product_order_status_history
      FOR SELECT
      TO authenticated
      USING (true);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE tablename = 'product_order_status_history' AND schemaname = 'public'
      AND policyname = 'No frontend inserts on product order status history'
  ) THEN
    CREATE POLICY "No frontend inserts on product order status history"
      ON public.product_order_status_history
      FOR INSERT
      TO authenticated
      WITH CHECK (false);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE tablename = 'product_order_status_history' AND schemaname = 'public'
      AND policyname = 'No frontend updates on product order status history'
  ) THEN
    CREATE POLICY "No frontend updates on product order status history"
      ON public.product_order_status_history
      FOR UPDATE
      TO authenticated
      WITH CHECK (false);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE tablename = 'product_order_status_history' AND schemaname = 'public'
      AND policyname = 'No frontend deletes on product order status history'
  ) THEN
    CREATE POLICY "No frontend deletes on product order status history"
      ON public.product_order_status_history
      FOR DELETE
      TO authenticated
      USING (false);
  END IF;
END $$;
