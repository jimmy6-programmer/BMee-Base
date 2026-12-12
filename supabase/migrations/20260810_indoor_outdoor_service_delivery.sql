-- ============================================================
-- Migration: 2026-08-10 — Add indoor/outdoor service delivery option
-- ============================================================
--
-- Adds service_location and indoor_surcharge columns to the bookings
-- table to support the new Indoor/Outdoor service delivery feature.
--
-- Existing columns reused:
--   booked_price = base/original service price (already exists)
--   final_price  = authoritative final booking amount (already exists)
--
-- Pricing calculation order (Option A — discount first, then surcharge):
--   1. booked_price = base service price
--   2. Apply best discount to booked_price
--   3. Add 15% indoor surcharge (if indoor selected)
--   4. Add add-ons
--   5. = final_price / total_price
--
-- Backward compatibility:
--   Existing bookings default to 'outdoor' with 0 surcharge.

ALTER TABLE bookings
  ADD COLUMN IF NOT EXISTS service_location TEXT DEFAULT 'outdoor' CHECK (service_location IN ('indoor', 'outdoor')),
  ADD COLUMN IF NOT EXISTS indoor_surcharge NUMERIC DEFAULT 0;

-- Backfill existing bookings: set service_location = 'outdoor'
-- and indoor_surcharge = 0 for any bookings that don't have these values.
UPDATE bookings
SET
  indoor_surcharge = COALESCE(indoor_surcharge, 0),
  service_location = COALESCE(service_location, 'outdoor')
WHERE indoor_surcharge IS NULL
   OR service_location IS NULL;

-- Index for filtering bookings by service location
CREATE INDEX IF NOT EXISTS idx_bookings_service_location
  ON bookings(service_location);

-- Verification
SELECT column_name, data_type, is_nullable, column_default
FROM information_schema.columns
WHERE table_name = 'bookings'
  AND column_name IN ('service_location', 'indoor_surcharge')
ORDER BY column_name;
