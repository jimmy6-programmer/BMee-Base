-- ============================================================
-- Migration: 2026-07-30 — Fix services.approval_status constraint
-- Extends CHECK to include archive/reactivate states used by
-- ProviderServices.tsx, and aligns default with provider creation
-- flow (new provider services are created as 'pending').
-- ============================================================

ALTER TABLE services DROP CONSTRAINT IF EXISTS services_approval_status_check;

ALTER TABLE services
  ADD CONSTRAINT services_approval_status_check
  CHECK (approval_status IN ('draft', 'pending', 'approved', 'rejected', 'archived', 'inactive'));

ALTER TABLE services
  ALTER COLUMN approval_status SET DEFAULT 'pending';

-- ============================================================
-- Migration: 2026-07-30 — service_images admin RLS policies
-- Allows admins to read service_images when viewing services
-- through the admin dashboard (e.g. Pending Services approval).
-- ============================================================

DROP POLICY IF EXISTS "service_images_select_admin" ON service_images;
CREATE POLICY "service_images_select_admin" ON service_images FOR SELECT
  TO authenticated USING (
    EXISTS (
      SELECT 1 FROM services s
      WHERE s.id = service_images.service_id
    )
  );
