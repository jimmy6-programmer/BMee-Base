-- ============================================================
-- Migration: 2026-07-23 — Expand product_orders lifecycle
-- ============================================================
--
-- Context:
--   The original product_orders status constraint only allowed:
--     pending, cancelled, delivered
--   We need the full e-commerce lifecycle:
--     pending -> paid -> processing -> shipped -> delivered
--     plus refunded for returns.
-- ============================================================

ALTER TABLE product_orders
  DROP CONSTRAINT IF EXISTS product_orders_status_check;

ALTER TABLE product_orders
  ADD CONSTRAINT product_orders_status_check
  CHECK (status IN (
    'pending',
    'paid',
    'processing',
    'shipped',
    'delivered',
    'cancelled',
    'refunded'
  ));
