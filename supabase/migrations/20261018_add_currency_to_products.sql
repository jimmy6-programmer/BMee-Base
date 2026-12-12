-- ============================================================
-- Migration: 2026-10-18 — Add currency column to products
-- ============================================================
--
-- Context:
--   Products previously stored price without an explicit currency.
--   All existing product prices are confirmed to be RWF (Rwandan Franc).
--   This migration adds an explicit currency column so product prices
--   can be displayed and stored with their currency.
--
--   All existing products are backfilled to RWF via the column default.
--   No prices are converted, rounded, or relabeled.
--   New countries remain disabled; RWF is the only currency in scope.
-- ============================================================

ALTER TABLE products
  ADD COLUMN IF NOT EXISTS currency TEXT NOT NULL DEFAULT 'RWF';

UPDATE products
  SET currency = 'RWF'
  WHERE currency IS NULL;

-- Verification — confirm every product now carries RWF.
SELECT currency, count(*) AS product_count
FROM products
GROUP BY currency
ORDER BY currency;
