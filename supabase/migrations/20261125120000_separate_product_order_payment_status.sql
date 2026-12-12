-- ============================================================
-- Migration: 20261125120000 — Separate product order payment status from fulfillment status
-- ============================================================
--
-- Context:
--   product_orders.status currently conflates fulfillment progress with
--   payment state. This migration introduces a dedicated payment_status
--   column so fulfillment status and payment status evolve independently.
--
--   Fulfillment status (status):     pending, processing, shipped, delivered, cancelled
--   Payment status (payment_status): pending, paid, failed, refunded
--
--   Legacy status values 'paid' and 'refunded' are retained for existing
--   records; no destructive data migration is performed.
--
-- BACKFILL PRECEDENCE (highest to lowest):
--   1. Legacy product_orders.status = 'refunded'  -> payment_status = 'refunded'
--   2. Verified full refund (completed refund total >= original deposit) -> 'refunded'
--   3. Completed cash deposit exists               -> 'paid'
--   4. Completed PawaPay deposit exists            -> 'paid'
--   5. Legacy product_orders.status = 'paid'       -> 'paid'
--   6. Latest payment record 'completed'          -> 'paid'
--   7. Latest payment record 'refunded'           -> 'refunded'
--   8. Latest payment record 'failed'             -> 'failed'
--   9. Latest payment record 'pending'            -> 'pending'
--  10. No payment evidence                       -> 'pending' (never falsely paid)
--
-- Refunds are separate rows in public.payments with operation_type='refund'
-- and parent_payment_id referencing the original deposit. Refund status can
-- be 'pending' or 'completed'. A completed refund total >= the original
-- deposit amount qualifies as a full refund. Partial refunds do NOT mark
-- the payment as fully refunded.
--
-- Existing foreign keys and UNIQUE constraints on
-- product_order_fulfillments.payment_id are preserved. Only the NOT NULL
-- constraint is relaxed to allow NULL payment_id for COD fulfillment.
-- ============================================================

BEGIN;

-- 1. Add payment_status column to product_orders ---------------------------
ALTER TABLE public.product_orders
  ADD COLUMN IF NOT EXISTS payment_status TEXT NOT NULL DEFAULT 'pending';

-- Idempotent CHECK constraint via pg_constraint existence check
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'product_orders_payment_status_check'
      AND conrelid = 'public.product_orders'::regclass
  ) THEN
    ALTER TABLE public.product_orders
      ADD CONSTRAINT product_orders_payment_status_check
      CHECK (payment_status IN ('pending', 'paid', 'failed', 'refunded'));
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_product_orders_payment_status
  ON public.product_orders(payment_status);

-- 2. Allow NULL payment_id on product_order_fulfillments (COD may have no payment) --
ALTER TABLE public.product_order_fulfillments
  ALTER COLUMN payment_id DROP NOT NULL;

-- 3. Backfill existing orders ---------------------------------------------
DO $$
DECLARE
  v_order RECORD;
  v_has_completed_cash BOOLEAN;
  v_has_completed_pawapay BOOLEAN;
  v_latest_payment_status TEXT;
  v_payment_status TEXT;
BEGIN
  FOR v_order IN
    SELECT id, payment_method, status, total_amount
    FROM public.product_orders
  LOOP
    -- Default
    v_payment_status := 'pending';

    -- 1. Legacy refunded status -> refunded (highest precedence)
    IF v_order.status = 'refunded' THEN
      v_payment_status := 'refunded';

    ELSE
      -- Check for full refund: ALL completed deposits must be fully refunded.
      -- A completed deposit is fully refunded when its associated completed
      -- refunds (via parent_payment_id) total >= the deposit amount.
      -- Partial refunds do NOT mark the order as fully refunded.
      IF EXISTS (
        SELECT 1
        FROM public.payments d
        WHERE d.product_order_id = v_order.id
          AND d.operation_type = 'deposit'
          AND d.status = 'completed'
      ) AND NOT EXISTS (
        SELECT 1
        FROM public.payments d
        WHERE d.product_order_id = v_order.id
          AND d.operation_type = 'deposit'
          AND d.status = 'completed'
          AND COALESCE(
            (
              SELECT SUM(r.amount)
              FROM public.payments r
              WHERE r.parent_payment_id = d.id
                AND r.operation_type = 'refund'
                AND r.status = 'completed'
            ),
            0
          ) < d.amount
      ) THEN
        v_payment_status := 'refunded';
      ELSE
        -- 2-5. Check completed deposits
        SELECT EXISTS (
          SELECT 1 FROM public.payments
          WHERE product_order_id = v_order.id
            AND payment_method = 'cash'
            AND provider = 'cash'
            AND status = 'completed'
            AND operation_type = 'deposit'
        ) INTO v_has_completed_cash;

        SELECT EXISTS (
          SELECT 1 FROM public.payments
          WHERE product_order_id = v_order.id
            AND provider = 'pawapay'
            AND status = 'completed'
            AND operation_type = 'deposit'
        ) INTO v_has_completed_pawapay;

        IF v_has_completed_cash OR v_has_completed_pawapay THEN
          v_payment_status := 'paid';
        ELSIF v_order.status = 'paid' THEN
          -- Legacy paid -> paid
          v_payment_status := 'paid';
        ELSE
          -- Derive from latest payment record
          SELECT status INTO v_latest_payment_status
          FROM public.payments
          WHERE product_order_id = v_order.id
            AND operation_type = 'deposit'
          ORDER BY created_at DESC
          LIMIT 1;

          IF FOUND THEN
            IF v_latest_payment_status = 'completed' THEN
              v_payment_status := 'paid';
            ELSIF v_latest_payment_status = 'refunded' THEN
              v_payment_status := 'refunded';
            ELSIF v_latest_payment_status = 'failed' THEN
              v_payment_status := 'failed';
            ELSE
              v_payment_status := 'pending';
            END IF;
          ELSE
            v_payment_status := 'pending';
          END IF;
        END IF;
      END IF;
    END IF;

    UPDATE public.product_orders
      SET payment_status = v_payment_status
      WHERE id = v_order.id;
  END LOOP;
END $$;

COMMIT;
