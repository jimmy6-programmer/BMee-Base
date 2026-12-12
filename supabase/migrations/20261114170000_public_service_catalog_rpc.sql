BEGIN;

CREATE OR REPLACE FUNCTION public.get_public_service_catalog(
  p_country TEXT DEFAULT NULL
)
RETURNS TABLE (
  provider_service_id UUID,
  provider_id UUID,
  service_id UUID,
  service_price NUMERIC,
  service_currency TEXT,
  is_available BOOLEAN,
  discount_type TEXT,
  discount_value NUMERIC,
  promo_code TEXT,
  discount_start_date TIMESTAMPTZ,
  discount_end_date TIMESTAMPTZ,
  is_discount_active BOOLEAN,
  service_name TEXT,
  service_description TEXT,
  service_image_url TEXT,
  service_duration_minutes INTEGER,
  category_id UUID,
  category_name TEXT
)
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $function$
  SELECT
    sps.id,
    sp.id,
    s.id,
    sps.price,
    COALESCE(sps.currency, 'RWF'),
    sps.is_available,
    sps.discount_type,
    sps.discount_value,
    sps.promo_code,
    sps.start_date,
    sps.end_date,
    COALESCE(sps.is_discount_active, FALSE),
    s.title,
    s.description,
    s.image_url,
    s.duration_minutes,
    c.id,
    c.name
  FROM public.service_provider_services AS sps
  JOIN public.service_providers AS sp ON sp.id = sps.provider_id
  JOIN public.services AS s ON s.id = sps.service_id
  JOIN public.categories AS c ON c.id = s.category_id
  WHERE sps.is_available IS TRUE
    AND sp.approval_status = 'approved'
    AND s.is_active IS TRUE
    AND s.approval_status = 'approved'
    AND c.is_active IS TRUE
    AND (
      p_country IS NULL
      OR sp.country = upper(btrim(p_country))
    )
  ORDER BY s.created_at DESC, s.title, sp.id
$function$;

ALTER FUNCTION public.get_public_service_catalog(TEXT)
  OWNER TO postgres;

REVOKE ALL ON FUNCTION public.get_public_service_catalog(TEXT)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_public_service_catalog(TEXT)
  TO anon, authenticated;

NOTIFY pgrst, 'reload schema';

COMMIT;
