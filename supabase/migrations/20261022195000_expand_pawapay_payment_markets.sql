-- Expand persisted market codes for the planned 12-country rollout.
--
-- Public pawaPay market coverage does not imply merchant-account enablement.
-- Edge Functions must continue to validate country/provider/currency against
-- the merchant's server-side active configuration before initiating payment.
--
-- NOT VALID preserves existing rows without rewriting them while enforcing
-- the expanded checks for subsequent inserts and updates. Existing records
-- should be audited before these constraints are validated separately.

ALTER TABLE payments
  DROP CONSTRAINT IF EXISTS payments_country_chk;
ALTER TABLE payments
  ADD CONSTRAINT payments_country_chk
  CHECK (country IN ('RW', 'CM', 'KE', 'UG', 'TZ', 'CD', 'GH', 'CI', 'NG', 'SN', 'ZM', 'MW'))
  NOT VALID;

ALTER TABLE payments
  DROP CONSTRAINT IF EXISTS payments_currency_chk;
ALTER TABLE payments
  ADD CONSTRAINT payments_currency_chk
  CHECK (currency IN ('RWF', 'XAF', 'KES', 'UGX', 'TZS', 'CDF', 'GHS', 'XOF', 'NGN', 'ZMW', 'MWK'))
  NOT VALID;

ALTER TABLE product_orders
  DROP CONSTRAINT IF EXISTS product_orders_country_check;
ALTER TABLE product_orders
  ADD CONSTRAINT product_orders_country_check
  CHECK (country IN ('RW', 'CM', 'KE', 'UG', 'TZ', 'CD', 'GH', 'CI', 'NG', 'SN', 'ZM', 'MW'))
  NOT VALID;

ALTER TABLE product_orders
  DROP CONSTRAINT IF EXISTS product_orders_currency_check;
ALTER TABLE product_orders
  ADD CONSTRAINT product_orders_currency_check
  CHECK (currency IN ('RWF', 'XAF', 'KES', 'UGX', 'TZS', 'CDF', 'GHS', 'XOF', 'NGN', 'ZMW', 'MWK'))
  NOT VALID;

ALTER TABLE service_providers
  DROP CONSTRAINT IF EXISTS service_providers_country_check;
ALTER TABLE service_providers
  ADD CONSTRAINT service_providers_country_check
  CHECK (country IN ('RW', 'CM', 'KE', 'UG', 'TZ', 'CD', 'GH', 'CI', 'NG', 'SN', 'ZM', 'MW'))
  NOT VALID;

-- A unique event key makes callback audit insertion safe under concurrent
-- retries. Existing callback rows remain intact with NULL event_key values.
ALTER TABLE payment_callbacks
  ADD COLUMN IF NOT EXISTS event_key TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS payment_callbacks_event_key_key
  ON payment_callbacks(event_key);

-- The earlier payments lifecycle migration gives provider_reference a UNIQUE
-- constraint. Its unique index ensures callback reference lookup is singular.

-- All known status-writing Edge Functions use `WHERE status = 'pending'` for
-- compare-and-set updates. Enforce terminal immutability in the database too,
-- so a future writer cannot move a completed/failed/cancelled/expired payment.
CREATE OR REPLACE FUNCTION prevent_terminal_payment_status_change()
RETURNS TRIGGER AS $$
BEGIN
  IF OLD.status <> 'pending' AND NEW.status <> OLD.status THEN
    RAISE EXCEPTION 'terminal payment status is immutable';
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS payments_terminal_status_immutable ON payments;
CREATE TRIGGER payments_terminal_status_immutable
  BEFORE UPDATE OF status ON payments
  FOR EACH ROW EXECUTE FUNCTION prevent_terminal_payment_status_change();
