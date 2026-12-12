-- ============================================================
-- Migration: 2026-07-30 — Provider ownership RLS on service_provider_services
-- Adds policies so providers can only manage their own offerings.
-- Ownership: service_provider_services.provider_id -> service_providers.id
--            where service_providers.provider_user_id = auth.uid()
-- ============================================================

-- Enable RLS (idempotent)
ALTER TABLE service_provider_services ENABLE ROW LEVEL SECURITY;

-- Drop provider policies if they exist (for re-runs)
DROP POLICY IF EXISTS "service_provider_services_select_own" ON service_provider_services;
DROP POLICY IF EXISTS "service_provider_services_insert_own" ON service_provider_services;
DROP POLICY IF EXISTS "service_provider_services_update_own" ON service_provider_services;
DROP POLICY IF EXISTS "service_provider_services_delete_own" ON service_provider_services;

-- Provider can SELECT their own offerings
CREATE POLICY "service_provider_services_select_own"
  ON service_provider_services FOR SELECT
  TO authenticated
  USING (
    provider_id IN (
      SELECT id
      FROM service_providers
      WHERE provider_user_id = auth.uid()
    )
  );

-- Provider can INSERT only their own offerings (uses provider_id from the row being inserted)
CREATE POLICY "service_provider_services_insert_own"
  ON service_provider_services FOR INSERT
  TO authenticated
  WITH CHECK (
    provider_id IN (
      SELECT id
      FROM service_providers
      WHERE provider_user_id = auth.uid()
    )
  );

-- Provider can UPDATE only their own offerings
-- USING restricts which rows can be updated
-- WITH CHECK prevents changing provider_id to another provider
CREATE POLICY "service_provider_services_update_own"
  ON service_provider_services FOR UPDATE
  TO authenticated
  USING (
    provider_id IN (
      SELECT id
      FROM service_providers
      WHERE provider_user_id = auth.uid()
    )
  )
  WITH CHECK (
    provider_id IN (
      SELECT id
      FROM service_providers
      WHERE provider_user_id = auth.uid()
    )
  );

-- Provider can DELETE only their own offerings
CREATE POLICY "service_provider_services_delete_own"
  ON service_provider_services FOR DELETE
  TO authenticated
  USING (
    provider_id IN (
      SELECT id
      FROM service_providers
      WHERE provider_user_id = auth.uid()
    )
  );
