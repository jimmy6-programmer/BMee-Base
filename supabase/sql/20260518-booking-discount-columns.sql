-- ============================================================
-- Migration: 2025-05-18 — Booking discount columns (new schema)
-- Applies to table: bookings
--
-- Context: BookingService.createBooking now sends three new keys:
--   applied_promo_code        TEXT
--   applied_discount_source   TEXT  ('provider' | 'promo')
--   applied_discount           NUM  (actual saved dollars)
--
-- The old key promo_code_used must be removed so Supabase does
-- NOT try to insert it (avoids PostgresException schema error).
-- ============================================================

-- 1. Savings amount (already present in most deployed schemas;
--    IF NOT EXISTS keeps this idempotent / safe to re-run).
ALTER TABLE bookings
  ADD COLUMN IF NOT EXISTS applied_discount NUMERIC DEFAULT 0;

-- 2. Which discount won — provider or promo
ALTER TABLE bookings
  ADD COLUMN IF NOT EXISTS applied_discount_source TEXT;

-- 3. Winning promo code string — NULL when provider discount wins
ALTER TABLE bookings
  ADD COLUMN IF NOT EXISTS applied_promo_code TEXT;

-- 4. Drop legacy column if it still exists (was renamed 2025-05-18)
ALTER TABLE bookings DROP COLUMN IF EXISTS promo_code_used;

-- 5. Fast index for admin analytics queries on promo codes
CREATE INDEX IF NOT EXISTS idx_bookings_applied_promo_code
  ON bookings(applied_promo_code);

-- 6. Verification — confirm the three columns now exist
SELECT
  column_name,
  data_type,
  is_nullable,
  COALESCE(column_default, 'NULL') AS column_default
FROM information_schema.columns
WHERE
  table_name   = 'bookings'
  AND column_name IN (
    'applied_discount',
    'applied_discount_source',
    'applied_promo_code'
  )
ORDER BY column_name;
