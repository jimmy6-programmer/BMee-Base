-- ============================================================
-- Migration: 2026-07-29 — Service Providers RLS Update Policy for Claim
-- Allows a newly authenticated provider to claim their own row
-- by setting provider_user_id and provider_claim_used_at
-- ============================================================

-- Drop existing update policy if it exists
DROP POLICY IF EXISTS "service_providers_update_claim" ON service_providers;

-- Provider can update their own claim row (set provider_user_id and provider_claim_used_at)
-- USING clause: which rows CAN be updated (unclaimed rows with a valid token)
-- WITH CHECK clause: what the NEW row must look like after update
CREATE POLICY "service_providers_update_claim" ON service_providers FOR UPDATE
  TO authenticated USING (
    provider_claim_used_at IS NULL
    AND provider_user_id IS NULL
    AND provider_claim_token IS NOT NULL
  ) WITH CHECK (
    provider_user_id = auth.uid()
    AND provider_claim_used_at IS NOT NULL
  );
