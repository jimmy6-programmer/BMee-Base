-- ============================================================
-- Migration: 2026-07-30 — Normalize provider country codes
-- Converts display names stored in service_providers.country
-- to ISO 3166-1 alpha-2 codes.
-- ============================================================

UPDATE service_providers
SET country = 'RW'
WHERE LOWER(TRIM(country)) IN ('rwanda', 'rw');

UPDATE service_providers
SET country = 'CM'
WHERE LOWER(TRIM(country)) IN ('cameroon', 'cm');

UPDATE service_providers
SET country = 'KE'
WHERE LOWER(TRIM(country)) IN ('kenya', 'ke');

UPDATE service_providers
SET country = 'UG'
WHERE LOWER(TRIM(country)) IN ('uganda', 'ug');

UPDATE service_providers
SET country = 'TZ'
WHERE LOWER(TRIM(country)) IN ('tanzania', 'tz');
