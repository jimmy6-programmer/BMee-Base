-- Migration: 20261022_product_orders_delivery_columns
-- Consolidated fix for product_orders delivery schema mismatch.

ALTER TABLE public.product_orders
  ADD COLUMN IF NOT EXISTS delivery_address TEXT,
  ADD COLUMN IF NOT EXISTS delivery_city    TEXT,
  ADD COLUMN IF NOT EXISTS delivery_notes   TEXT;