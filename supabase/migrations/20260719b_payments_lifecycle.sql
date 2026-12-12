-- ============================================================
-- Migration: 2026-07-19b — PayaPay payments hardening + lifecycle
-- ============================================================
--
-- Upgrades the EXISTING `payments` table (DOES NOT recreate it).
--
-- Renames legacy columns to canonical names:
--   payment_provider      -> provider
--   transaction_reference -> provider_reference
--   payment_status        -> provider_status
--
-- Adds missing columns idempotently, constrains values, enables Realtime,
-- and re-points the order-sync trigger to the new lifecycle.
--
-- Booking lifecycle:   pending -> paid -> confirmed -> completed -> cancelled
-- Product lifecycle:   pending -> paid -> processing -> shipped -> delivered -> cancelled
-- Payment lifecycle:   pending -> completed | failed | cancelled | expired
-- ============================================================================

-- 1. Rename legacy columns to canonical names (idempotent) -----------------
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_name = 'payments' AND column_name = 'payment_provider'
  ) THEN
    EXECUTE 'ALTER TABLE payments RENAME COLUMN payment_provider TO provider';
  END IF;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_name = 'payments' AND column_name = 'transaction_reference'
  ) THEN
    EXECUTE 'ALTER TABLE payments RENAME COLUMN transaction_reference TO provider_reference';
  END IF;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_name = 'payments' AND column_name = 'payment_status'
  ) THEN
    EXECUTE 'ALTER TABLE payments RENAME COLUMN payment_status TO provider_status';
  END IF;
END $$;

-- 2. Add missing columns (idempotent) --------------------------------------
ALTER TABLE payments
  ADD COLUMN IF NOT EXISTS product_order_id UUID REFERENCES product_orders(id) ON DELETE SET NULL;

ALTER TABLE payments
  ADD COLUMN IF NOT EXISTS country TEXT NOT NULL DEFAULT 'RW';

ALTER TABLE payments
  ADD COLUMN IF NOT EXISTS phone_number TEXT;

ALTER TABLE payments
  ADD COLUMN IF NOT EXISTS operation_type TEXT NOT NULL DEFAULT 'deposit';

ALTER TABLE payments
  ADD COLUMN IF NOT EXISTS callback_payload JSONB;

ALTER TABLE payments
  ADD COLUMN IF NOT EXISTS merchant_reference TEXT;

ALTER TABLE payments
  ADD COLUMN IF NOT EXISTS operator TEXT;

ALTER TABLE payments
  ADD COLUMN IF NOT EXISTS completed_at TIMESTAMPTZ;

ALTER TABLE payments
  ADD COLUMN IF NOT EXISTS failed_at TIMESTAMPTZ;

ALTER TABLE payments
  ADD COLUMN IF NOT EXISTS cancelled_at TIMESTAMPTZ;

ALTER TABLE payments
  ADD COLUMN IF NOT EXISTS expired_at TIMESTAMPTZ;

ALTER TABLE payments
  ADD COLUMN IF NOT EXISTS refunded_at TIMESTAMPTZ;

ALTER TABLE payments
  ADD COLUMN IF NOT EXISTS parent_payment_id UUID
    REFERENCES payments(id) ON DELETE SET NULL;

-- 3. provider_reference must be UNIQUE (PawaPay depositId/refundId) ---------
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'payments_provider_reference_key'
    AND conrelid = 'payments'::regclass
  ) THEN
    -- De-duplicate defensively: keep the latest row per reference.
    DELETE FROM payments a
    USING payments b
    WHERE a.provider_reference = b.provider_reference
      AND a.provider_reference IS NOT NULL
      AND a.id <> b.id
      AND a.created_at < b.created_at;

    ALTER TABLE payments
      ADD CONSTRAINT payments_provider_reference_key UNIQUE (provider_reference);
  END IF;
END $$;

-- 4. Constrain country / currency values -----------------------------------
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'payments_country_chk' AND conrelid = 'payments'::regclass
  ) THEN
    ALTER TABLE payments
      ADD CONSTRAINT payments_country_chk CHECK (country IN ('RW', 'CM'));
  END IF;
END $$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'payments_currency_chk' AND conrelid = 'payments'::regclass
  ) THEN
    ALTER TABLE payments
      ADD CONSTRAINT payments_currency_chk CHECK (currency IN ('RWF', 'XAF'));
  END IF;
END $$;

-- 5. Booking status enum: add paid + confirmed -----------------------------
ALTER TABLE bookings
  DROP CONSTRAINT IF EXISTS bookings_status_check;

ALTER TABLE bookings
  ADD CONSTRAINT bookings_status_check
  CHECK (status IN ('pending', 'paid', 'confirmed', 'completed', 'cancelled'));

-- 6. Product order status enum: full commerce lifecycle ---------------------
ALTER TABLE product_orders
  DROP CONSTRAINT IF EXISTS product_orders_status_check;

ALTER TABLE product_orders
  ADD CONSTRAINT product_orders_status_check
  CHECK (status IN ('pending', 'paid', 'processing', 'shipped', 'delivered', 'cancelled'));

-- 7. Realtime: enable change tracking on the three payment-relevant tables.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND tablename = 'payments'
  ) THEN
    EXECUTE 'ALTER PUBLICATION supabase_realtime ADD TABLE payments';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND tablename = 'bookings'
  ) THEN
    EXECUTE 'ALTER PUBLICATION supabase_realtime ADD TABLE bookings';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND tablename = 'product_orders'
  ) THEN
    EXECUTE 'ALTER PUBLICATION supabase_realtime ADD TABLE product_orders';
  END IF;
END $$;

-- 8. Re-point the sync trigger to the new lifecycle ------------------------
--    On a COMPLETED deposit: mark the linked booking/order as 'paid'.
CREATE OR REPLACE FUNCTION sync_payment_to_order()
RETURNS TRIGGER AS $$
BEGIN
  IF NEW.operation_type = 'deposit' AND NEW.status = 'completed' THEN
    IF NEW.product_order_id IS NOT NULL THEN
      UPDATE product_orders
        SET status = 'paid', updated_at = now()
        WHERE id = NEW.product_order_id AND status = 'pending';
    END IF;
    IF NEW.booking_id IS NOT NULL THEN
      UPDATE bookings
        SET status = 'paid', updated_at = now()
        WHERE id = NEW.booking_id AND status = 'pending';
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS payments_sync_order ON payments;
CREATE TRIGGER payments_sync_order AFTER INSERT OR UPDATE ON payments
  FOR EACH ROW EXECUTE FUNCTION sync_payment_to_order();

-- 9. RLS: allow the sync trigger / Edge Functions (service role) to write.
--    Client policies remain unchanged; see 20260719_pawapay_payments.sql.
