-- ============================================================
-- Migration: 2026-07-23 — Atomic product stock RPC functions
-- ============================================================
--
-- Context:
--   Product stock must be deducted atomically after payment succeeds
--   to prevent inventory going negative under concurrent purchases.
--
--   We expose two RPC helpers:
--     - deduct_product_stock(p_product_id, p_quantity)
--         Returns true if stock was deducted (stock >= quantity).
--         Returns false if insufficient stock.
--
--     - restore_product_stock(p_product_id, p_quantity)
--         Restores stock after a refund/cancellation.
-- ============================================================

-- Drop existing functions if they exist (for clean re-runs)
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
