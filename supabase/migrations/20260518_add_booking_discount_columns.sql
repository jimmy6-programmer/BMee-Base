-- Migration: 2026-05-18-add-booking-discount-columns.sql
-- Adds the three production discount columns to the bookings table
-- to match the new centralized BestDiscountResolver architecture.

-- applied_discount:   stores the absolute savings amount (RWF 2500, RWF 5000, …)
-- applied_discount_source: 'provider' | 'promo' | null
-- applied_promo_code: winning promo code string, or NULL when provider discount wins

ALTER TABLE bookings
  ADD COLUMN IF NOT EXISTS applied_discount        NUMERIC DEFAULT 0,
  ADD COLUMN IF NOT EXISTS applied_discount_source TEXT,
  ADD COLUMN IF NOT EXISTS applied_promo_code      TEXT;

-- Drop the legacy column if it still exists (was renamed to applied_promo_code)
ALTER TABLE bookings DROP COLUMN IF EXISTS promo_code_used;

-- Fast lookup on promo code (for admin query and analytics queries)
CREATE INDEX IF NOT EXISTS idx_bookings_applied_promo_code
  ON bookings(applied_promo_code);

-- Quick verification of the new schema
SELECT column_name, data_type, is_nullable, column_default
FROM   information_schema.columns
WHERE  table_name = 'bookings'
  AND  column_name IN ('applied_discount','applied_discount_source','applied_promo_code')
ORDER  BY column_name;
