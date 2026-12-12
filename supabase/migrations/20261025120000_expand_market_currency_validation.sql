-- Align product and payment compatibility checks with the canonical
-- country/currency pairs defined by the product pricing migration.
-- NOT VALID preserves legacy rows while enforcing new inserts and updates.

BEGIN;

CREATE OR REPLACE FUNCTION public.product_currency_decimal_places(
    p_currency TEXT
)
RETURNS INTEGER
LANGUAGE SQL
IMMUTABLE
PARALLEL SAFE
AS $$
    SELECT CASE
        WHEN p_currency IN ('USD', 'KES', 'SLE', 'ZMW') THEN 2
        ELSE 0
    END;
$$;

GRANT EXECUTE ON FUNCTION
    public.product_currency_decimal_places(TEXT) TO PUBLIC;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = 'public.products'::regclass
          AND conname = 'products_country_currency_supported_check'
    ) THEN
        ALTER TABLE public.products
            ADD CONSTRAINT products_country_currency_supported_check
            CHECK (
                public.is_supported_product_currency(country, currency)
            ) NOT VALID;
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = 'public.payments'::regclass
          AND conname = 'payments_country_currency_supported_check'
    ) THEN
        ALTER TABLE public.payments
            ADD CONSTRAINT payments_country_currency_supported_check
            CHECK (
                public.is_supported_product_currency(country, currency)
            ) NOT VALID;
    END IF;
END;
$$;

COMMIT;
