-- ============================================================
-- Migration: 2026-06-05 — Add profile fields to users table
-- Applies to table: users
--
-- Context: Edit Profile form now persists user-delivery and
-- contact details in the existing users table so we do not need
-- a separate profiles table.
-- ============================================================

ALTER TABLE users
  ADD COLUMN IF NOT EXISTS avatar_url      TEXT,
  ADD COLUMN IF NOT EXISTS phone_number    TEXT,
  ADD COLUMN IF NOT EXISTS delivery_address TEXT,
  ADD COLUMN IF NOT EXISTS city             TEXT,
  ADD COLUMN IF NOT EXISTS address_notes   TEXT,
  ADD COLUMN IF NOT EXISTS updated_at       TIMESTAMPTZ DEFAULT timezone('utc', now());

-- Quick verification
SELECT column_name, data_type, is_nullable
FROM information_schema.columns
WHERE table_name = 'users'
  AND column_name IN ('avatar_url','phone_number','delivery_address','city','address_notes','updated_at')
ORDER BY column_name;
