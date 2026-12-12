-- ============================================================
-- Migration: 20261021_require_delivery_address
--
-- Requires a delivery address for product orders and service bookings,
-- and stores the address as a snapshot on the transaction.
--
-- Why a snapshot
--   The customer's address lives on `users.delivery_address` (+ `city`,
--   `address_notes`). If the admin dashboard read the profile address at
--   display time, a later profile change would silently move where an
--   existing order is delivered. The snapshot freezes the address at the
--   moment the transaction is created.
--
-- Why a trigger
--   Bookings are inserted directly by the app (PostgREST) and by the
--   legacy Express API (service role). Product orders are created through
--   the `create_validated_product_order` RPC and can also be inserted
--   directly. A BEFORE INSERT trigger covers every one of those paths, so
--   the requirement cannot be bypassed by calling the database directly.
--   The trigger also overwrites any client-supplied address with the
--   customer's saved profile address, so a caller cannot forge one.
--
-- Legacy rows
--   Existing bookings and product orders are left untouched and keep a NULL
--   address. They are NOT back-filled from the current profile address: the
--   profile address of today is not necessarily the address an old order was
--   delivered to. The admin dashboard shows "Address not available" for them.
--
-- Fulfillment rules
--   Every service in this app is performed at the customer's premises
--   (`bookings.service_location` selects indoor or outdoor, not a provider
--   location) and every product is delivered, so a delivery address is
--   required for all bookings and all orders. There is no non-delivery
--   fulfilment method in the current product.
-- ============================================================

-- 1. Snapshot columns -------------------------------------------------------

ALTER TABLE bookings
  ADD COLUMN IF NOT EXISTS delivery_address TEXT,
  ADD COLUMN IF NOT EXISTS delivery_city    TEXT,
  ADD COLUMN IF NOT EXISTS delivery_notes   TEXT;

ALTER TABLE product_orders
  ADD COLUMN IF NOT EXISTS delivery_address TEXT,
  ADD COLUMN IF NOT EXISTS delivery_city    TEXT,
  ADD COLUMN IF NOT EXISTS delivery_notes   TEXT;

COMMENT ON COLUMN bookings.delivery_address IS
  'Delivery address captured when the booking was created (snapshot).';
COMMENT ON COLUMN bookings.delivery_city IS
  'City captured when the booking was created (snapshot).';
COMMENT ON COLUMN bookings.delivery_notes IS
  'Delivery notes captured when the booking was created (snapshot).';

COMMENT ON COLUMN product_orders.delivery_address IS
  'Delivery address captured when the order was created (snapshot).';
COMMENT ON COLUMN product_orders.delivery_city IS
  'City captured when the order was created (snapshot).';
COMMENT ON COLUMN product_orders.delivery_notes IS
  'Delivery notes captured when the order was created (snapshot).';

-- 2. Enforcement ------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.enforce_delivery_address()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_address TEXT;
  v_city    TEXT;
  v_notes   TEXT;
  v_action  TEXT;
BEGIN
  v_action := CASE TG_TABLE_NAME
    WHEN 'bookings'      THEN 'book a service'
    WHEN 'product_orders' THEN 'place an order'
    ELSE 'continue'
  END;

  -- The address always comes from the customer's saved profile, never from
  -- the request payload.
  SELECT u.delivery_address, u.city, u.address_notes
    INTO v_address, v_city, v_notes
  FROM public.users u
  WHERE u.id = NEW.user_id;

  IF v_address IS NULL OR btrim(v_address) = '' THEN
    RAISE EXCEPTION
      'A delivery address is required to %. Add your delivery address in your profile before continuing.',
      v_action
      USING ERRCODE = 'P0001';
  END IF;

  NEW.delivery_address := btrim(v_address);
  NEW.delivery_city    := NULLIF(btrim(COALESCE(v_city, '')), '');
  NEW.delivery_notes   := NULLIF(btrim(COALESCE(v_notes, '')), '');

  RETURN NEW;
END;
$$;

-- 3. Triggers ---------------------------------------------------------------

DROP TRIGGER IF EXISTS bookings_require_delivery_address ON bookings;
CREATE TRIGGER bookings_require_delivery_address
  BEFORE INSERT ON bookings
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_delivery_address();

DROP TRIGGER IF EXISTS product_orders_require_delivery_address ON product_orders;
CREATE TRIGGER product_orders_require_delivery_address
  BEFORE INSERT ON product_orders
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_delivery_address();
