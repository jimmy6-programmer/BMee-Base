-- ============================================================
-- Migration: 2026-07-28 — Provider Portal
-- Extends existing schema for marketplace functionality
-- ============================================================

-- 1. Add provider_user_id to service_providers (links to users table)
ALTER TABLE service_providers
  ADD COLUMN IF NOT EXISTS provider_user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL;

-- 2. Add approval_status to service_providers
ALTER TABLE service_providers
  ADD COLUMN IF NOT EXISTS approval_status TEXT NOT NULL DEFAULT 'pending'
    CHECK (approval_status IN ('pending', 'approved', 'rejected', 'suspended'));

-- 3. Add created_by_provider_id to services (links to service_providers)
ALTER TABLE services
  ADD COLUMN IF NOT EXISTS created_by_provider_id UUID REFERENCES service_providers(id) ON DELETE SET NULL;

-- 4. Add approval_status to services
ALTER TABLE services
  ADD COLUMN IF NOT EXISTS approval_status TEXT NOT NULL DEFAULT 'draft'
    CHECK (approval_status IN ('draft', 'pending', 'approved', 'rejected'));

-- 5. Create service_images table (multiple images per service)
CREATE TABLE IF NOT EXISTS service_images (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  service_id UUID NOT NULL REFERENCES services(id) ON DELETE CASCADE,
  image_url TEXT NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_primary BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now()),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX IF NOT EXISTS idx_service_images_service_id ON service_images(service_id);
CREATE INDEX IF NOT EXISTS idx_service_images_sort_order ON service_images(sort_order);

-- 6. Create provider_availability table (working days, hours, vacation)
CREATE TABLE IF NOT EXISTS provider_availability (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  provider_id UUID NOT NULL REFERENCES service_providers(id) ON DELETE CASCADE,
  day_of_week INTEGER NOT NULL CHECK (day_of_week BETWEEN 0 AND 6),
  start_time TIME NOT NULL,
  end_time TIME NOT NULL,
  is_available BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now()),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now()),
  CONSTRAINT unique_provider_day UNIQUE (provider_id, day_of_week)
);

CREATE INDEX IF NOT EXISTS idx_provider_availability_provider_id ON provider_availability(provider_id);

-- 7. Create pending_revisions table for editing approved services
CREATE TABLE IF NOT EXISTS pending_revisions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  service_id UUID NOT NULL REFERENCES services(id) ON DELETE CASCADE,
  created_by_provider_id UUID REFERENCES service_providers(id) ON DELETE SET NULL,
  title TEXT,
  description TEXT,
  category_id UUID REFERENCES categories(id),
  duration_minutes INTEGER,
  base_price NUMERIC,
  currency TEXT,
  discount_percentage NUMERIC DEFAULT 0,
  discount_start_date DATE,
  discount_end_date DATE,
  is_available BOOLEAN DEFAULT true,
  tags TEXT[],
  requirements TEXT,
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'approved', 'rejected')),
  reviewed_by UUID REFERENCES auth.users(id),
  reviewed_at TIMESTAMPTZ,
  review_note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now()),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX IF NOT EXISTS idx_pending_revisions_service_id ON pending_revisions(service_id);
CREATE INDEX IF NOT EXISTS idx_pending_revisions_status ON pending_revisions(status);

-- 8. Add updated_at triggers for new tables
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END $$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS service_images_updated_at ON service_images;
CREATE TRIGGER service_images_updated_at BEFORE UPDATE ON service_images
  FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS provider_availability_updated_at ON provider_availability;
CREATE TRIGGER provider_availability_updated_at BEFORE UPDATE ON provider_availability
  FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS pending_revisions_updated_at ON pending_revisions;
CREATE TRIGGER pending_revisions_updated_at BEFORE UPDATE ON pending_revisions
  FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- 9. Enable RLS on new tables
ALTER TABLE service_images ENABLE ROW LEVEL SECURITY;
ALTER TABLE provider_availability ENABLE ROW LEVEL SECURITY;
ALTER TABLE pending_revisions ENABLE ROW LEVEL SECURITY;

-- 10. RLS Policies for service_images
-- Provider can manage their own service images
CREATE POLICY "service_images_select_owner" ON service_images FOR SELECT
  TO authenticated USING (
    EXISTS (
      SELECT 1 FROM services s
      JOIN service_providers sp ON s.created_by_provider_id = sp.id
      WHERE s.id = service_images.service_id
      AND sp.provider_user_id = auth.uid()
    )
  );

CREATE POLICY "service_images_insert_owner" ON service_images FOR INSERT
  TO authenticated WITH CHECK (
    EXISTS (
      SELECT 1 FROM services s
      JOIN service_providers sp ON s.created_by_provider_id = sp.id
      WHERE s.id = service_images.service_id
      AND sp.provider_user_id = auth.uid()
    )
  );

CREATE POLICY "service_images_update_owner" ON service_images FOR UPDATE
  TO authenticated USING (
    EXISTS (
      SELECT 1 FROM services s
      JOIN service_providers sp ON s.created_by_provider_id = sp.id
      WHERE s.id = service_images.service_id
      AND sp.provider_user_id = auth.uid()
    )
  );

CREATE POLICY "service_images_delete_owner" ON service_images FOR DELETE
  TO authenticated USING (
    EXISTS (
      SELECT 1 FROM services s
      JOIN service_providers sp ON s.created_by_provider_id = sp.id
      WHERE s.id = service_images.service_id
      AND sp.provider_user_id = auth.uid()
    )
  );

-- 11. RLS Policies for provider_availability
-- Provider can read/write their own availability
CREATE POLICY "provider_availability_select_owner" ON provider_availability FOR SELECT
  TO authenticated USING (
    EXISTS (
      SELECT 1 FROM service_providers sp
      WHERE sp.id = provider_availability.provider_id
      AND sp.provider_user_id = auth.uid()
    )
  );

CREATE POLICY "provider_availability_insert_owner" ON provider_availability FOR INSERT
  TO authenticated WITH CHECK (
    EXISTS (
      SELECT 1 FROM service_providers sp
      WHERE sp.id = provider_availability.provider_id
      AND sp.provider_user_id = auth.uid()
    )
  );

CREATE POLICY "provider_availability_update_owner" ON provider_availability FOR UPDATE
  TO authenticated USING (
    EXISTS (
      SELECT 1 FROM service_providers sp
      WHERE sp.id = provider_availability.provider_id
      AND sp.provider_user_id = auth.uid()
    )
  );

CREATE POLICY "provider_availability_delete_owner" ON provider_availability FOR DELETE
  TO authenticated USING (
    EXISTS (
      SELECT 1 FROM service_providers sp
      WHERE sp.id = provider_availability.provider_id
      AND sp.provider_user_id = auth.uid()
    )
  );

-- 12. RLS Policies for pending_revisions
-- Provider can manage their own revisions
CREATE POLICY "pending_revisions_select_owner" ON pending_revisions FOR SELECT
  TO authenticated USING (
    created_by_provider_id IN (
      SELECT id FROM service_providers WHERE provider_user_id = auth.uid()
    )
  );

CREATE POLICY "pending_revisions_insert_owner" ON pending_revisions FOR INSERT
  TO authenticated WITH CHECK (
    created_by_provider_id IN (
      SELECT id FROM service_providers WHERE provider_user_id = auth.uid()
    )
  );

CREATE POLICY "pending_revisions_update_owner" ON pending_revisions FOR UPDATE
  TO authenticated USING (
    created_by_provider_id IN (
      SELECT id FROM service_providers WHERE provider_user_id = auth.uid()
    )
  );

-- 13. RLS Policies for service_providers (update approval_status)
-- Only admin can update approval_status
DROP POLICY IF EXISTS "service_providers_update_admin" ON service_providers;
CREATE POLICY "service_providers_update_admin" ON service_providers FOR UPDATE
  TO authenticated USING (
    EXISTS (SELECT 1 FROM users WHERE users.id = auth.uid() AND users.role = 'admin')
  ) WITH CHECK (
    EXISTS (SELECT 1 FROM users WHERE users.id = auth.uid() AND users.role = 'admin')
  );

-- 14. RLS Policies for services (update approval_status)
-- Only admin can update approval_status
DROP POLICY IF EXISTS "services_update_admin" ON services;
CREATE POLICY "services_update_admin" ON services FOR UPDATE
  TO authenticated USING (
    EXISTS (SELECT 1 FROM users WHERE users.id = auth.uid() AND users.role = 'admin')
  ) WITH CHECK (
    EXISTS (SELECT 1 FROM users WHERE users.id = auth.uid() AND users.role = 'admin')
  );

-- 15. Helper function to check if current user is a provider
CREATE OR REPLACE FUNCTION is_provider()
RETURNS BOOLEAN LANGUAGE sql STABLE AS $$
  SELECT EXISTS (
    SELECT 1 FROM service_providers
    WHERE provider_user_id = auth.uid()
    AND approval_status = 'approved'
  );
$$;

-- 16. Helper function to check if current user is an admin
CREATE OR REPLACE FUNCTION is_admin()
RETURNS BOOLEAN LANGUAGE sql STABLE AS $$
  SELECT EXISTS (
    SELECT 1 FROM users WHERE users.id = auth.uid() AND users.role = 'admin'
  );
$$;