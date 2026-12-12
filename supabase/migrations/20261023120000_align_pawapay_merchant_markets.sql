-- Keep persisted payment/order rows compatible with the current merchant
-- market rollout, including both DRC currencies and Sierra Leonean leones.
-- Legacy market/currency values remain allowed so existing records continue
-- to be updateable. These checks do not imply merchant-account enablement.

ALTER TABLE public.payments
  DROP CONSTRAINT IF EXISTS payments_country_chk;
ALTER TABLE public.payments
  ADD CONSTRAINT payments_country_chk
  CHECK (
    country IN (
      'RW', 'CM', 'KE', 'UG', 'TZ', 'CD', 'GH', 'CI', 'NG', 'SN', 'ZM',
      'MW', 'BJ', 'GA', 'CG', 'SL'
    )
  )
  NOT VALID;

ALTER TABLE public.payments
  DROP CONSTRAINT IF EXISTS payments_currency_chk;
ALTER TABLE public.payments
  ADD CONSTRAINT payments_currency_chk
  CHECK (
    currency IN (
      'RWF', 'XAF', 'KES', 'UGX', 'TZS', 'CDF', 'GHS', 'XOF', 'NGN', 'ZMW',
      'MWK', 'USD', 'SLE'
    )
  )
  NOT VALID;

ALTER TABLE public.product_orders
  DROP CONSTRAINT IF EXISTS product_orders_country_check;
ALTER TABLE public.product_orders
  ADD CONSTRAINT product_orders_country_check
  CHECK (
    country IN (
      'RW', 'CM', 'KE', 'UG', 'TZ', 'CD', 'GH', 'CI', 'NG', 'SN', 'ZM',
      'MW', 'BJ', 'GA', 'CG', 'SL'
    )
  )
  NOT VALID;

ALTER TABLE public.product_orders
  DROP CONSTRAINT IF EXISTS product_orders_currency_check;
ALTER TABLE public.product_orders
  ADD CONSTRAINT product_orders_currency_check
  CHECK (
    currency IN (
      'RWF', 'XAF', 'KES', 'UGX', 'TZS', 'CDF', 'GHS', 'XOF', 'NGN', 'ZMW',
      'MWK', 'USD', 'SLE'
    )
  )
  NOT VALID;

ALTER TABLE public.service_providers
  DROP CONSTRAINT IF EXISTS service_providers_country_check;
ALTER TABLE public.service_providers
  ADD CONSTRAINT service_providers_country_check
  CHECK (
    country IN (
      'RW', 'CM', 'KE', 'UG', 'TZ', 'CD', 'GH', 'CI', 'NG', 'SN', 'ZM',
      'MW', 'BJ', 'GA', 'CG', 'SL'
    )
  )
  NOT VALID;
