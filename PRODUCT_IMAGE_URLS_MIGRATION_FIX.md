BMee — Fix Missing Production products.image_urls Column

## Step 1 — Inspection

**Migrations found:**
- 20260616_products_module.sql — creates products table with image_url (no image_urls)
- 20261018_add_image_urls_to_products.sql — adds image_urls TEXT[] DEFAULT '{}', backfills from image_url where non-empty (exists in repo; may not be deployed to live DB)
- 20261019_ensure_products_image_urls.sql — NEW forward-only idempotent migration (created)

**Repo state:**
- supabase-schema.sql does not contain image_urls definition (so source schema snapshot may be stale relative to intended schema)
- No other migration adds image_urls. Cannot confirm from repo whether 20261018 was applied to production; live DB reportedly missing image_urls (error 42703 selecting image_urls).

**Code state (already correct for multi-image):**
- Admin (ProductsPage.tsx): uploads all images to service-images (current bucket), stores all URLs in image_urls in order, syncs image_url to first; preserves order on edit.
- Mobile: Product model has imageUrl/imageUrls; product_service and productDetailProvider parse image_urls with legacy fallback; detail gallery renders all URLs (improved filtering). Utils: product_images.dart with parseProductImageUrls.

## Step 2 — Migration (forward-only)

Created: supabase/migrations/20261019_ensure_products_image_urls.sql
`sql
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
`

Notes:
- Uses IF NOT EXISTS (idempotent). Preserves image_url. Does not drop/rename columns. Only backfills where empty/null; never overwrites existing populated image_urls. No data other than image_urls modified for affected rows.

## Step 3 — Admin/Mobile already handle multi-image correctly
- Admin persists every uploaded URL in image_urls in order and syncs image_url to first. No silent discarding.
- Mobile parsing supports image_urls with legacy fallback; gallery renders all images.

## Step 4 — Tests added/verified
- Added: apps/mobile/test/product_images_test.dart (5 tests for parseProductImageUrls: empty cases, legacy fallback, all non-empty in order, trimming/filtering, order preservation).
- Verified: product_currency_test.dart (8/8) + product_images_test.dart (5/5) = 13/13 passing.
- Admin TS: ProductsPage.tsx has 0 errors (npx tsc --noEmit).

## Step 5 — Files changed
- supabase/migrations/20261019_ensure_products_image_urls.sql (new)
- apps/mobile/test/product_images_test.dart (new)
- apps/mobile/lib/features/products/screens/product_detail_screen.dart (defensive trimming/filtering in _getProductImages) — minor robustness improvement

## Manual steps to apply to intended Supabase project (do NOT apply from code)
1. Review migration 20261019_ensure_products_image_urls.sql in repo.
2. Apply via Supabase CLI: supabase db push (if using linked project) or run SQL in Dashboard → SQL Editor on the target project.
3. Verify in SQL Editor:
`sql
SELECT column_name, data_type 
FROM information_schema.columns 
WHERE table_schema='public' AND table_name='products' AND column_name='image_urls';

-- Check backfill
SELECT id, image_url, image_urls 
FROM public.products 
WHERE image_url IS NOT NULL AND TRIM(image_url) <> '' 
LIMIT 5;
`
4. Confirm affected products show image_urls = ARRAY[image_url] (or already populated). Column must exist (no 42703 on select).
5. Test admin create/edit with multiple images (uploads to service-images currently; do not switch buckets without verifying product-images). Test mobile product detail shows both images.
6. If 20261018 was already applied but live missing column for some reason, 20261019 is idempotent and safe.

**Status:** Migration created and idempotent. Code/tests validated. Do not declare production fixed until column verified live.
