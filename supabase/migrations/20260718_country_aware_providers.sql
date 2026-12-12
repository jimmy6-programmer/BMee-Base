-- ============================================================
-- Migration: 2026-07-18 — Country-aware service providers
-- ============================================================
--
-- Context:
--   The app selects a country ('RW' | 'CM') via countryProvider and
--   expects providersProvider to return only providers for that country.
--   Two problems blocked this:
--     1. providersProvider fetched ALL providers (no country filter) — root cause.
--     2. Seed data stored lowercase full names ('rwanda' / 'cameroon') while
--        the app's countryProvider uses uppercase ISO codes ('RW' / 'CM'),
--        so a filter would have matched nothing.
--
-- This migration normalises service_providers.country to the uppercase
-- ISO-3166-1 alpha-2 codes used everywhere else in the app and enforces
-- it with a CHECK constraint + an index for fast country filtering.
-- ============================================================

-- 1. Normalise any existing values to uppercase ISO codes.
UPDATE service_providers
SET country = CASE
  WHEN lower(country) IN ('rw', 'rwanda') THEN 'RW'
  WHEN lower(country) IN ('cm', 'cameroon') THEN 'CM'
  ELSE upper(country)
END
WHERE country IS NOT NULL;

-- 2. Guard against any unexpected values: anything not RW/CM is defaulted to RW.
UPDATE service_providers
SET country = 'RW'
WHERE country IS NULL OR country NOT IN ('RW', 'CM');

-- 3. Enforce the canonical set of values.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'service_providers_country_check'
      AND conrelid = 'service_providers'::regclass
  ) THEN
    ALTER TABLE service_providers
      ADD CONSTRAINT service_providers_country_check
      CHECK (country IN ('RW', 'CM'));
  END IF;
END $$;

-- 4. Index for the country-filtered provider queries.
CREATE INDEX IF NOT EXISTS idx_service_providers_country
  ON service_providers(country);

-- 5. Verification — confirm country only holds RW / CM.
SELECT country, count(*) AS provider_count
FROM service_providers
GROUP BY country
ORDER BY country;
