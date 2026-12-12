-- ============================================================
-- Migration: 2026-07-29 — Provider Approval Workflow Columns
-- Adds approval_status, approved_at, rejected_at, rejection_reason
-- Backfills existing providers to 'approved'
-- ============================================================

-- 1. Add approval workflow columns
ALTER TABLE public.service_providers
  ADD COLUMN IF NOT EXISTS approval_status TEXT NULL,
  ADD COLUMN IF NOT EXISTS approved_at TIMESTAMPTZ NULL,
  ADD COLUMN IF NOT EXISTS rejected_at TIMESTAMPTZ NULL,
  ADD COLUMN IF NOT EXISTS rejection_reason TEXT NULL;

-- 2. Add CHECK constraint for valid approval status values
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'service_providers_approval_status_check'
  ) THEN
    ALTER TABLE public.service_providers
      ADD CONSTRAINT service_providers_approval_status_check
      CHECK (approval_status IS NULL OR approval_status IN ('pending', 'approved', 'rejected', 'suspended'));
  END IF;
END $$;

-- 3. Backfill existing providers (those created before Provider Portal) to 'approved'
--    Only backfill rows where approval_status is NULL
UPDATE public.service_providers
SET approval_status = 'approved'
WHERE approval_status IS NULL;

-- 4. Create index for faster approval queries
CREATE INDEX IF NOT EXISTS idx_service_providers_approval_status
  ON public.service_providers(approval_status);

-- 5. Verification
SELECT
  approval_status,
  count(*) AS provider_count
FROM public.service_providers
GROUP BY approval_status
ORDER BY provider_count DESC;
