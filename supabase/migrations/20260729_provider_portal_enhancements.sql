-- ============================================================
-- Migration: 20260729_provider_portal_enhancements
-- Adds missing columns and tables for the Provider Portal
-- ============================================================

-- 1. Add missing columns to service_providers
ALTER TABLE service_providers
  ADD COLUMN IF NOT EXISTS provider_name TEXT,
  ADD COLUMN IF NOT EXISTS address TEXT,
  ADD COLUMN IF NOT EXISTS national_id TEXT,
  ADD COLUMN IF NOT EXISTS business_registration TEXT,
  ADD COLUMN IF NOT EXISTS tax_number TEXT,
  ADD COLUMN IF NOT EXISTS profile_photo_url TEXT,
  ADD COLUMN IF NOT EXISTS cover_photo_url TEXT,
  ADD COLUMN IF NOT EXISTS working_hours TEXT,
  ADD COLUMN IF NOT EXISTS social_media TEXT,
  ADD COLUMN IF NOT EXISTS languages TEXT,
  ADD COLUMN IF NOT EXISTS experience TEXT,
  ADD COLUMN IF NOT EXISTS certificates TEXT;

-- 2. Add missing columns to services
ALTER TABLE services
  ADD COLUMN IF NOT EXISTS requirements TEXT,
  ADD COLUMN IF NOT EXISTS whats_included TEXT,
  ADD COLUMN IF NOT EXISTS whats_excluded TEXT,
  ADD COLUMN IF NOT EXISTS cancellation_policy TEXT,
  ADD COLUMN IF NOT EXISTS faqs TEXT,
  ADD COLUMN IF NOT EXISTS tags TEXT[];

-- 3. Create notifications table for providers
CREATE TABLE IF NOT EXISTS provider_notifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  provider_id UUID NOT NULL REFERENCES service_providers(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  message TEXT,
  type TEXT NOT NULL DEFAULT 'system'
    CHECK (type IN ('booking', 'review', 'approval', 'system', 'admin')),
  read BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX IF NOT EXISTS idx_provider_notifications_provider_id ON provider_notifications(provider_id);
CREATE INDEX IF NOT EXISTS idx_provider_notifications_read ON provider_notifications(read);

-- 4. Enable RLS on provider_notifications
ALTER TABLE provider_notifications ENABLE ROW LEVEL SECURITY;

CREATE POLICY "provider_notifications_select_owner" ON provider_notifications FOR SELECT
  TO authenticated USING (
    EXISTS (
      SELECT 1 FROM service_providers sp
      WHERE sp.id = provider_notifications.provider_id
      AND sp.provider_user_id = auth.uid()
    )
  );

CREATE POLICY "provider_notifications_insert_owner" ON provider_notifications FOR INSERT
  TO authenticated WITH CHECK (
    EXISTS (
      SELECT 1 FROM service_providers sp
      WHERE sp.id = provider_notifications.provider_id
      AND sp.provider_user_id = auth.uid()
    )
  );

CREATE POLICY "provider_notifications_update_owner" ON provider_notifications FOR UPDATE
  TO authenticated USING (
    EXISTS (
      SELECT 1 FROM service_providers sp
      WHERE sp.id = provider_notifications.provider_id
      AND sp.provider_user_id = auth.uid()
    )
  );

CREATE POLICY "provider_notifications_delete_owner" ON provider_notifications FOR DELETE
  TO authenticated USING (
    EXISTS (
      SELECT 1 FROM service_providers sp
      WHERE sp.id = provider_notifications.provider_id
      AND sp.provider_user_id = auth.uid()
    )
  );

-- 5. Add missing columns to bookings for provider reference
ALTER TABLE bookings
  ADD COLUMN IF NOT EXISTS provider_id UUID REFERENCES service_providers(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_bookings_provider_id ON bookings(provider_id);

-- 6. Add missing columns to payments for provider reference
ALTER TABLE payments
  ADD COLUMN IF NOT EXISTS provider_id UUID REFERENCES service_providers(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_payments_provider_id ON payments(provider_id);

-- 7. Add missing columns to reviews for provider reference
ALTER TABLE reviews
  ADD COLUMN IF NOT EXISTS provider_id UUID REFERENCES service_providers(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_reviews_provider_id ON reviews(provider_id);

-- 8. Verification queries
SELECT column_name, data_type
FROM information_schema.columns
WHERE table_name = 'service_providers'
  AND column_name IN ('provider_name', 'address', 'national_id', 'business_registration', 'tax_number', 'profile_photo_url', 'cover_photo_url', 'working_hours', 'social_media', 'languages', 'experience', 'certificates');

SELECT column_name, data_type
FROM information_schema.columns
WHERE table_name = 'services'
  AND column_name IN ('requirements', 'whats_included', 'whats_excluded', 'cancellation_policy', 'faqs', 'tags');