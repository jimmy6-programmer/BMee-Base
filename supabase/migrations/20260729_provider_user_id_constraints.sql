-- ============================================================
-- Migration: 2026-07-29 — Provider User ID Constraints
-- Adds UNIQUE constraint and index on service_providers.provider_user_id
-- provider_user_id is ONLY for Provider Portal authentication
-- ============================================================

-- 1. Add UNIQUE constraint on provider_user_id (nullable, so existing NULLs are allowed)
ALTER TABLE public.service_providers
  ADD CONSTRAINT IF NOT EXISTS service_providers_provider_user_id_unique
  UNIQUE (provider_user_id);

-- 2. Create index for faster provider lookups by auth user
CREATE UNIQUE INDEX IF NOT EXISTS idx_service_providers_provider_user_id
  ON public.service_providers(provider_user_id);

-- 3. Verification: show NULL provider_user_id count
SELECT
  CASE WHEN provider_user_id IS NULL THEN 'NULL' ELSE 'SET' END AS status,
  count(*) AS provider_count
FROM public.service_providers
GROUP BY status;
