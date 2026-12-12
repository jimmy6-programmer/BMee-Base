-- ============================================================
-- Migration: 2026-07-29 — Service Providers RLS Select Policies
-- Allows providers to read their own row and admins to read all
-- ============================================================

-- Enable RLS on service_providers if not already enabled
ALTER TABLE service_providers ENABLE ROW LEVEL SECURITY;

-- Drop existing policies if they exist (idempotent)
DROP POLICY IF EXISTS "service_providers_select_owner" ON service_providers;
DROP POLICY IF EXISTS "service_providers_select_admin" ON service_providers;
DROP POLICY IF EXISTS "service_providers_select_authenticated" ON service_providers;

-- Provider can read their own row
CREATE POLICY "service_providers_select_owner" ON service_providers FOR SELECT
  TO authenticated USING (
    provider_user_id = auth.uid()
  );

-- Admin can read all providers
CREATE POLICY "service_providers_select_admin" ON service_providers FOR SELECT
  TO authenticated USING (
    EXISTS (SELECT 1 FROM users WHERE users.id = auth.uid() AND users.role = 'admin')
  );

-- Allow authenticated users to read providers that have been approved (for public data)
CREATE POLICY "service_providers_select_approved" ON service_providers FOR SELECT
  TO authenticated USING (
    approval_status = 'approved'
  );
