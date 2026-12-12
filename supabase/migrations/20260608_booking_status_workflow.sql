-- Migration: 2026-06-08 — Booking Status Workflow
-- Updates the bookings table to support the new booking lifecycle:
--   pending -> completed (via Confirm button)
--   pending -> cancelled (via Cancel button)
-- Only completed bookings are eligible for reviews

-- Check if status column exists and add constraint for valid statuses
DO $$
BEGIN
  -- Add check constraint for valid status values
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint 
    WHERE conname = 'bookings_status_check' 
    AND conrelid = 'bookings'::regclass
  ) THEN
    ALTER TABLE bookings 
    ADD CONSTRAINT bookings_status_check 
    CHECK (status IN ('pending', 'completed', 'cancelled'));
  END IF;
END $$;

-- Add updated_at column if it doesn't exist
ALTER TABLE bookings 
ADD COLUMN IF NOT EXISTS updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW();

-- Ensure updated_at is updated on row changes
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END $$ LANGUAGE 'plpgsql';

-- Drop existing trigger if it exists
DROP TRIGGER IF EXISTS update_bookings_updated_at ON bookings;

-- Create trigger to auto-update updated_at
CREATE TRIGGER update_bookings_updated_at
BEFORE UPDATE ON bookings
FOR EACH ROW
EXECUTE PROCEDURE update_updated_at_column();

-- Verification query
SELECT 
  column_name, 
  data_type, 
  is_nullable, 
  column_default
FROM information_schema.columns
WHERE table_name = 'bookings'
  AND column_name IN ('status', 'updated_at')
ORDER BY column_name;