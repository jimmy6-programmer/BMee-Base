-- ============================================================
-- Migration: 2026-07-30 — Remove service_images references
-- The service_images table does not exist in the actual database.
-- This migration cleans up any remnants and ensures no code
-- depends on it.
-- ============================================================

-- Drop service_images policies if they exist
DROP POLICY IF EXISTS "service_images_select_admin" ON service_images;
DROP POLICY IF EXISTS "service_images_select_owner" ON service_images;
DROP POLICY IF EXISTS "service_images_insert_owner" ON service_images;
DROP POLICY IF EXISTS "service_images_update_owner" ON service_images;
DROP POLICY IF EXISTS "service_images_delete_owner" ON service_images;

-- Drop service_images triggers if they exist
DROP TRIGGER IF EXISTS service_images_updated_at ON service_images;

-- Drop service_images table if it exists
DROP TABLE IF EXISTS service_images CASCADE;
