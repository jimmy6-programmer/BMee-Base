BEGIN;

DROP POLICY IF EXISTS "Public can view providers"
  ON public.service_providers;
DROP POLICY IF EXISTS "service_providers_select_approved"
  ON public.service_providers;

DROP POLICY IF EXISTS "Public can view active provider services"
  ON public.service_provider_services;

DROP POLICY IF EXISTS "Anyone can view services"
  ON public.services;
DROP POLICY IF EXISTS "Public can view services"
  ON public.services;
DROP POLICY IF EXISTS "services_select_approved"
  ON public.services;

DROP POLICY IF EXISTS "categories_select_all"
  ON public.categories;

REVOKE ALL ON TABLE
  public.service_providers,
  public.service_provider_services,
  public.services
FROM PUBLIC, anon;

REVOKE ALL ON TABLE public.categories FROM PUBLIC, anon;
GRANT SELECT ON TABLE public.categories TO anon;

-- Claim links use a separate, minimal pre-authentication lookup.
CREATE OR REPLACE FUNCTION public.validate_provider_claim_invitation(
  p_claim_token TEXT
)
RETURNS TABLE (
  business_name TEXT,
  provider_name TEXT,
  is_claimed BOOLEAN
)
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $function$
  SELECT
    sp.business_name,
    NULL::TEXT,
    sp.provider_user_id IS NOT NULL
  FROM public.service_providers AS sp
  WHERE p_claim_token IS NOT NULL
    AND sp.provider_claim_token = p_claim_token
    AND sp.provider_claim_used_at IS NULL
    AND sp.provider_claim_expires_at > now()
  LIMIT 1
$function$;

ALTER FUNCTION public.validate_provider_claim_invitation(TEXT)
  OWNER TO postgres;

REVOKE ALL ON FUNCTION public.validate_provider_claim_invitation(TEXT)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.validate_provider_claim_invitation(TEXT)
  TO anon, authenticated;

-- This allowlisted RPC is the public/customer path through protected provider rows.
CREATE OR REPLACE FUNCTION public.get_public_professional_discovery(
  p_country TEXT DEFAULT NULL
)
RETURNS TABLE (
  provider_service_id UUID,
  provider_id UUID,
  service_id UUID,
  provider_name TEXT,
  provider_full_name TEXT,
  provider_description TEXT,
  provider_specialization TEXT,
  provider_experience TEXT,
  provider_location TEXT,
  provider_image_url TEXT,
  provider_rating NUMERIC,
  provider_review_count INTEGER,
  provider_is_verified BOOLEAN,
  provider_country TEXT,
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
    sp.business_name,
    NULL::TEXT,
    sp.description,
    sp.category,
    NULL::TEXT,
    sp.location,
    sp.image_url,
    COALESCE(sp.rating, 0),
    COALESCE(sp.total_reviews, 0),
    COALESCE(sp.is_verified, FALSE),
    sp.country,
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
  ORDER BY s.created_at DESC, sp.business_name, s.title
$function$;

ALTER FUNCTION public.get_public_professional_discovery(TEXT)
  OWNER TO postgres;

REVOKE ALL ON FUNCTION public.get_public_professional_discovery(TEXT)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_public_professional_discovery(TEXT)
  TO anon, authenticated;

NOTIFY pgrst, 'reload schema';

COMMIT;
