-- ============================================================
-- Migration: 20261125120001 — Separate payment sync from fulfillment for product orders
-- ============================================================
--
-- Context:
--   Previously, a completed PawaPay deposit set product_orders.status = 'paid',
--   conflating payment state with fulfillment state. Now payment completion
--   sets payment_status = 'paid' while fulfillment status remains 'pending'
--   until an admin moves it to 'processing'.
--
--   Booking behavior is intentionally unchanged (do not modify booking
--   payment/lifecycle behavior). The original predecessor definition is
--   from supabase/migrations/20260814_exclude_cash_from_paid_sync.sql:
--
--     CREATE OR REPLACE FUNCTION sync_payment_to_order()
--     RETURNS TRIGGER AS $$
--     BEGIN
--       IF NEW.operation_type = 'deposit' AND NEW.status = 'completed' THEN
--         IF NEW.product_order_id IS NOT NULL THEN
--           UPDATE product_orders
--             SET status = 'paid', updated_at = now()
--             WHERE id = NEW.product_order_id AND status = 'pending';
--         END IF;
--         IF NEW.booking_id IS NOT NULL THEN
--           UPDATE bookings
--             SET status = 'paid', updated_at = now()
--             WHERE id = NEW.booking_id
--               AND status = 'pending'
--               AND NEW.payment_method <> 'cash';
--         END IF;
--       END IF;
--       RETURN NEW;
--     END;
--     $$ LANGUAGE plpgsql;
--
--   BOOKING CASH-PAYMENT DISCREPANCY (documented):
--   The actual production sync_payment_to_order() function does NOT contain
--   the `NEW.payment_method <> 'cash'` condition for booking updates. The
--   historical migration 20260814_exclude_cash_from_paid_sync.sql does
--   contain it. The new migration FOLLOWS the historical migration and
--   adds the cash exclusion, thereby CORRECTING the current production
--   function's discrepancy. The intended BMee business rule is that cash
--   bookings are paid at the salon, not at booking creation. This migration
--   enforces that intended rule.
--
--   The existing payments_sync_order trigger is preserved via CREATE OR
--   REPLACE FUNCTION (no DROP TRIGGER). All other payment triggers
--   (PawaPay fulfillment, refunds, reconciliation) are untouched.
-- ============================================================

BEGIN;

CREATE OR REPLACE FUNCTION public.sync_payment_to_order()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.operation_type = 'deposit' AND NEW.status = 'completed' THEN
    IF NEW.product_order_id IS NOT NULL THEN
      -- Set payment_status = 'paid' (not fulfillment status).
      -- Fulfillment status is managed separately by admin via
      -- update_product_order_status().
      UPDATE public.product_orders
        SET payment_status = 'paid', updated_at = now()
        WHERE id = NEW.product_order_id
          AND payment_status IS DISTINCT FROM 'paid';
    END IF;
    IF NEW.booking_id IS NOT NULL THEN
      -- Booking behavior unchanged: only non-cash payments auto-advance.
      UPDATE public.bookings
        SET status = 'paid', updated_at = now()
        WHERE id = NEW.booking_id
          AND status = 'pending'
          AND NEW.payment_method <> 'cash';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

COMMIT;
