-- Migration: 2026-10-19 — Ensure products.image_urls exists and backfill from image_url (forward-only)
-- Safe/idempotent migration to fix missing image_urls column in live DB

BEGIN;

-- Add column if missing
ALTER TABLE public.products 
  ADD COLUMN IF NOT EXISTS image_urls TEXT[] DEFAULT '{}';

-- Backfill from legacy image_url
UPDATE public.products
SET image_urls = ARRAY[image_url]
WHERE image_url IS NOT NULL
  AND TRIM(image_url) <> ''
  AND (image_urls IS NULL OR COALESCE(array_length(image_urls, 1), 0) = 0);

COMMIT;
