-- ============================================================
-- Migration: 2026-07-21 — Fix booking sync trigger for PawaPay
-- ============================================================
--
-- Context:
--   The original trigger in 20260719_pawapay_payments.sql set
--   bookings.status = 'completed' when a deposit payment completed.
--   This broke the new lifecycle:
--     pending → paid → confirmed → completed
--   because a PawaPay booking became 'completed' before the user
--   even paid. The initiate-payment Edge Function then rejected it
--   with "Booking is not in a payable state".
--
-- Fix:
--   1) Re-create sync_payment_to_order() so it sets bookings to
--      'paid' (not 'completed') on successful deposit.
--   2) Guard both booking and product_order updates with
--      `AND status = 'pending'` so the transition is idempotent.
-- ============================================================

CREATE OR REPLACE FUNCTION sync_payment_to_order()
RETURNS TRIGGER AS $$
BEGIN
  IF NEW.operation_type = 'deposit' AND NEW.status = 'completed' THEN
    IF NEW.product_order_id IS NOT NULL THEN
      UPDATE product_orders
        SET status = 'paid', updated_at = now()
        WHERE id = NEW.product_order_id AND status = 'pending';
    END IF;
    IF NEW.booking_id IS NOT NULL THEN
      UPDATE bookings
        SET status = 'paid', updated_at = now()
        WHERE id = NEW.booking_id AND status = 'pending';
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS payments_sync_order ON payments;
CREATE TRIGGER payments_sync_order
  AFTER INSERT OR UPDATE ON payments
  FOR EACH ROW EXECUTE FUNCTION sync_payment_to_order();
