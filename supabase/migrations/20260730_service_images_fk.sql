-- ============================================================
-- Migration: 2026-07-30 — Ensure service_images foreign key
-- Explicitly adds the FK from service_images.service_id to
-- services(id) if it is missing. This enables PostgREST
-- nested-select relationships and prevents PGRST200 errors.
-- ============================================================

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.table_constraints tc
    JOIN information_schema.key_column_usage kcu
      ON tc.constraint_name = kcu.constraint_name
      AND tc.table_schema = kcu.table_schema
    WHERE tc.table_name = 'service_images'
      AND tc.constraint_type = 'FOREIGN KEY'
      AND kcu.column_name = 'service_id'
  ) THEN
    ALTER TABLE service_images
      ADD CONSTRAINT service_images_service_id_fkey
      FOREIGN KEY (service_id) REFERENCES services(id) ON DELETE CASCADE;
  END IF;
END $$;

-- Refresh schema cache hint for Supabase PostgREST
-- (no-op on most hosts, harmless on others)
NOTIFY pgrst, 'reload schema';
