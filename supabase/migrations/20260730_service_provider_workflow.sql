-- ============================================================
-- Migration: 2026-07-30 — Service Provider Workflow Columns
-- Adds provider ownership and approval workflow to services table
-- ============================================================

-- 1. Add created_by_provider_id (idempotent)
ALTER TABLE services
  ADD COLUMN IF NOT EXISTS created_by_provider_id UUID REFERENCES service_providers(id) ON DELETE SET NULL;

-- 2. Add approval_status (idempotent)
ALTER TABLE services
  ADD COLUMN IF NOT EXISTS approval_status TEXT NOT NULL DEFAULT 'pending'
    CHECK (approval_status IN ('draft', 'pending', 'approved', 'rejected', 'archived'));

-- 3. Indexes for performance
CREATE INDEX IF NOT EXISTS idx_services_created_by_provider_id
  ON services(created_by_provider_id);

CREATE INDEX IF NOT EXISTS idx_services_approval_status
  ON services(approval_status);

-- 4. Backfill existing services: set approval_status = 'approved' for services
--    that already have a category_id (admin-created services)
UPDATE services
SET approval_status = 'approved'
WHERE approval_status = 'pending'
  AND category_id IS NOT NULL;

-- 5. Verification
SELECT
  approval_status,
  count(*) AS service_count
FROM services
GROUP BY approval_status
ORDER BY service_count DESC;
