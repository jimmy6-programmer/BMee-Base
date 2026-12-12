-- ============================================================
-- Migration: 2026-07-30 — Ensure product stock RPC exists
-- This migration ensures the atomic stock deduction functions
-- exist with the correct definitions, even if the earlier
-- 20260723 migration was not applied to the live database.
-- ============================================================

DROP FUNCTION IF EXISTS public.deduct_product_stock(UUID, INT);
DROP FUNCTION IF EXISTS public.restore_product_stock(UUID, INT);

CREATE OR REPLACE FUNCTION public.deduct_product_stock(
  p_product_id UUID,
  p_quantity INT
)
RETURNS BOOLEAN AS $$
BEGIN
  IF p_quantity <= 0 THEN
    RETURN FALSE;
  END IF;

  UPDATE products
    SET stock_quantity = stock_quantity - p_quantity,
        updated_at = now()
    WHERE id = p_product_id
      AND stock_quantity >= p_quantity;

  RETURN FOUND;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.restore_product_stock(
  p_product_id UUID,
  p_quantity INT
)
RETURNS VOID AS $$
BEGIN
  IF p_quantity <= 0 THEN
    RETURN;
  END IF;

  UPDATE products
    SET stock_quantity = stock_quantity + p_quantity,
        updated_at = now()
    WHERE id = p_product_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
