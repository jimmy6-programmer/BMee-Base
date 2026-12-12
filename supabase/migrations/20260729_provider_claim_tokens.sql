-- ============================================================
-- Migration: 2026-07-29 — Provider Claim Tokens
-- Adds secure single-use claim token fields to service_providers
-- ============================================================

-- 1. Add claim token columns
ALTER TABLE public.service_providers
  ADD COLUMN IF NOT EXISTS provider_claim_token TEXT NULL,
  ADD COLUMN IF NOT EXISTS provider_claim_expires_at TIMESTAMPTZ NULL,
  ADD COLUMN IF NOT EXISTS provider_claim_used_at TIMESTAMPTZ NULL;

-- 2. Create unique index on claim token for fast lookups
--    NULL values are allowed and not indexed by unique constraints,
--    but we create a partial index for non-NULL values.
CREATE UNIQUE INDEX IF NOT EXISTS idx_service_providers_claim_token
  ON public.service_providers(provider_claim_token)
  WHERE provider_claim_token IS NOT NULL;

-- 3. Verification query
SELECT
  CASE
    WHEN provider_claim_token IS NULL THEN 'Not Invited'
    WHEN provider_claim_used_at IS NULL AND provider_claim_expires_at > now() THEN 'Invitation Sent'
    WHEN provider_claim_used_at IS NOT NULL THEN 'Claimed'
    ELSE 'Expired'
  END AS claim_status,
  count(*) AS provider_count
FROM public.service_providers
GROUP BY claim_status;
