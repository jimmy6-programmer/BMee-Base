-- ============================================================
-- Migration: 2026-07-19 — PawaPay payment infrastructure
-- ============================================================
--
-- Context:
--   The PawaPay integration routes ALL PawaPay traffic through Supabase
--   Edge Functions so the mobile app / admin dashboard never touch the
--   PawaPay API key directly. This migration creates:
--
--     payments           – reusable ledger for BOTH service bookings and
--                           product orders (single payment infrastructure).
--     payment_callbacks  – audit log of every raw callback PawaPay sends.
--
-- The two tables share a single `payments` record per financial operation,
-- keyed either to booking_id OR product_order_id (never both).
-- ============================================================

-- 1. payments table (reusable for bookings + product orders) -------------
CREATE TABLE IF NOT EXISTS payments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

  -- One of these two is populated, never both.
  booking_id UUID REFERENCES bookings(id) ON DELETE SET NULL,
  product_order_id UUID REFERENCES product_orders(id) ON DELETE SET NULL,

  -- PayaPay / provider identity.
  provider TEXT NOT NULL DEFAULT 'pawapay',
  provider_reference TEXT,                -- PawaPay depositId / refundId
  transaction_id TEXT,                    -- PawaPay providerTransactionId

  -- Money.
  amount NUMERIC NOT NULL CHECK (amount >= 0),
  currency TEXT NOT NULL,
  country TEXT NOT NULL,
  phone_number TEXT,
  payment_method TEXT,

  -- Lifecycle: pending -> completed | failed | cancelled | expired.
  status TEXT NOT NULL DEFAULT 'pending',
  operation_type TEXT NOT NULL DEFAULT 'deposit',  -- deposit | refund

  -- Full raw callback body, kept for reconciliation / debugging.
  callback_payload JSONB,

  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

  -- Exactly one parent must be set.
  CONSTRAINT payments_one_parent_chk
    CHECK (
      (booking_id IS NOT NULL AND product_order_id IS NULL)
      OR (booking_id IS NULL AND product_order_id IS NOT NULL)
    ),
  CONSTRAINT payments_status_chk
    CHECK (status IN ('pending', 'completed', 'failed', 'cancelled', 'expired')),
  CONSTRAINT payments_operation_chk
    CHECK (operation_type IN ('deposit', 'refund'))
);

-- 2. payment_callbacks audit log -----------------------------------------
CREATE TABLE IF NOT EXISTS payment_callbacks (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  payment_id UUID REFERENCES payments(id) ON DELETE SET NULL,
  operation_type TEXT NOT NULL,            -- deposit | refund
  provider_reference TEXT,                 -- PawaPay depositId / refundId
  status TEXT,                             -- COMPLETED | FAILED | PROCESSING
  raw_body JSONB NOT NULL,
  signature_valid BOOLEAN,
  processed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 3. Indexes -------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_payments_booking_id ON payments(booking_id);
CREATE INDEX IF NOT EXISTS idx_payments_product_order_id ON payments(product_order_id);
CREATE INDEX IF NOT EXISTS idx_payments_provider_reference ON payments(provider_reference);
CREATE INDEX IF NOT EXISTS idx_payments_transaction_id ON payments(transaction_id);
CREATE INDEX IF NOT EXISTS idx_payments_status ON payments(status);
CREATE INDEX IF NOT EXISTS idx_payments_created_at ON payments(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_payment_callbacks_payment_id ON payment_callbacks(payment_id);
CREATE INDEX IF NOT EXISTS idx_payment_callbacks_provider_reference ON payment_callbacks(provider_reference);

-- 4. updated_at trigger --------------------------------------------------
CREATE OR REPLACE FUNCTION update_payments_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS payments_updated_at ON payments;
CREATE TRIGGER payments_updated_at BEFORE UPDATE ON payments
  FOR EACH ROW EXECUTE FUNCTION update_payments_updated_at();

-- 5. Keep parent order/booking status in sync (optional convenience) -----
-- When a deposit completes, mark the linked product order as paid.
CREATE OR REPLACE FUNCTION sync_payment_to_order()
RETURNS TRIGGER AS $$
BEGIN
  IF NEW.operation_type = 'deposit' AND NEW.status = 'completed' AND NEW.product_order_id IS NOT NULL THEN
    UPDATE product_orders
      SET status = 'paid', updated_at = now()
      WHERE id = NEW.product_order_id AND status <> 'paid';
  END IF;
  IF NEW.operation_type = 'deposit' AND NEW.status = 'completed' AND NEW.booking_id IS NOT NULL THEN
    UPDATE bookings
      SET status = 'completed', updated_at = now()
      WHERE id = NEW.booking_id;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS payments_sync_order ON payments;
CREATE TRIGGER payments_sync_order AFTER INSERT OR UPDATE ON payments
  FOR EACH ROW EXECUTE FUNCTION sync_payment_to_order();

-- 6. Row-Level Security --------------------------------------------------
ALTER TABLE payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE payment_callbacks ENABLE ROW LEVEL SECURITY;

-- Helper: is the current user an admin?
-- (mirrors existing convention that users.role = 'admin')
CREATE OR REPLACE FUNCTION is_admin()
RETURNS BOOLEAN LANGUAGE sql STABLE AS $$
  SELECT EXISTS (
    SELECT 1 FROM users WHERE users.id = auth.uid() AND users.role = 'admin'
  );
$$;

-- payments: owners see their own; admins see all.
DROP POLICY IF EXISTS "Payments insertable by authenticated" ON payments;
CREATE POLICY "Payments insertable by authenticated" ON payments
  FOR INSERT TO authenticated WITH CHECK (true);

DROP POLICY IF EXISTS "Payments readable by owner or admin" ON payments;
CREATE POLICY "Payments readable by owner or admin" ON payments
  FOR SELECT TO authenticated USING (
    is_admin() OR booking_id IN (SELECT id FROM bookings WHERE user_id = auth.uid())
           OR product_order_id IN (SELECT id FROM product_orders WHERE user_id = auth.uid())
  );

DROP POLICY IF EXISTS "Payments updatable by admin only" ON payments;
CREATE POLICY "Payments updatable by admin only" ON payments
  FOR UPDATE TO authenticated USING (is_admin());

-- callback log: only admins can read (used by admin dashboard).
DROP POLICY IF EXISTS "Callbacks readable by admin" ON payment_callbacks;
CREATE POLICY "Callbacks readable by admin" ON payment_callbacks
  FOR SELECT TO authenticated USING (is_admin());

-- Edge Functions use the service role and bypass RLS, so the functions
-- themselves can always write. The above policies govern client access.
