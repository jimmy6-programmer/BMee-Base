-- ============================================================
-- Migration: 2026-07-30 — Services RLS Policies
-- Provider ownership, admin access, customer read
-- Supports both legacy user_id and provider_user_id columns
-- ============================================================

-- Enable RLS on services if not already enabled
ALTER TABLE services ENABLE ROW LEVEL SECURITY;

-- Drop existing policies if they exist (idempotent)
DROP POLICY IF EXISTS "services_select_owner" ON services;
DROP POLICY IF EXISTS "services_select_approved" ON services;
DROP POLICY IF EXISTS "services_select_admin" ON services;
DROP POLICY IF EXISTS "services_insert_provider" ON services;
DROP POLICY IF EXISTS "services_update_owner" ON services;
DROP POLICY IF EXISTS "services_delete_owner" ON services;

-- Provider can read their own services
CREATE POLICY "services_select_owner" ON services FOR SELECT
  TO authenticated USING (
    created_by_provider_id IN (
      SELECT id FROM service_providers
      WHERE provider_user_id = auth.uid() OR user_id = auth.uid()
    )
  );

-- Admin can read all services
CREATE POLICY "services_select_admin" ON services FOR SELECT
  TO authenticated USING (
    EXISTS (SELECT 1 FROM users WHERE users.id = auth.uid() AND users.role = 'admin')
  );

-- Customer/authenticated users can read approved active services
CREATE POLICY "services_select_approved" ON services FOR SELECT
  TO authenticated USING (
    approval_status = 'approved'
    AND is_active = true
  );

-- Provider can insert their own services
CREATE POLICY "services_insert_provider" ON services FOR INSERT
  TO authenticated WITH CHECK (
    created_by_provider_id IN (
      SELECT id FROM service_providers
      WHERE provider_user_id = auth.uid() OR user_id = auth.uid()
    )
  );

-- Provider can update their own services
CREATE POLICY "services_update_owner" ON services FOR UPDATE
  TO authenticated USING (
    created_by_provider_id IN (
      SELECT id FROM service_providers
      WHERE provider_user_id = auth.uid() OR user_id = auth.uid()
    )
  );

-- Provider can delete their own services
CREATE POLICY "services_delete_owner" ON services FOR DELETE
  TO authenticated USING (
    created_by_provider_id IN (
      SELECT id FROM service_providers
      WHERE provider_user_id = auth.uid() OR user_id = auth.uid()
    )
  );
