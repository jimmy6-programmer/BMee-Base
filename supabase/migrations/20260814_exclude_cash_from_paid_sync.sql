-- ============================================================
-- Migration: 2026-08-14 — Exclude cash payments from auto-paid sync
-- ============================================================
--
-- Context:
--   Cash on Delivery bookings should remain unpaid until the service
--   is completed and cash is collected. The sync_payment_to_order()
--   trigger previously marked any completed deposit as 'paid',
--   including local cash payments inserted by the client.
--
-- Fix:
--   Guard the bookings update so that only non-cash payment methods
--   (e.g. mobile_money, card) automatically advance the booking to
--   'paid'. Cash payments are inserted as 'pending' by the client
--   and must be manually confirmed to 'completed' later.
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
        WHERE id = NEW.booking_id
          AND status = 'pending'
          AND NEW.payment_method <> 'cash';
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;
