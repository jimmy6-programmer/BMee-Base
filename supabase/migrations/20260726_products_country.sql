-- ============================================================
-- Migration: 2026-07-26 — Add country column to products
-- ============================================================
--
-- Context:
--   Products must be filtered by country (Rwanda / Cameroon) so the
--   storefront only shows items available in the user's selected country.
--
--   All existing products default to Rwanda ('RW').
-- ============================================================

ALTER TABLE products
  ADD COLUMN IF NOT EXISTS country TEXT NOT NULL DEFAULT 'RW';

UPDATE products
  SET country = 'RW'
  WHERE country IS NULL;

CREATE INDEX IF NOT EXISTS idx_products_country
  ON products(country);
