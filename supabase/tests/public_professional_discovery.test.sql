BEGIN;

SELECT plan(48);

SELECT ok(
  to_regprocedure('public.validate_provider_claim_invitation(text)') IS NOT NULL,
  'provider claim validation RPC exists'
);
SELECT ok(
  (SELECT prosecdef
          AND array_to_string(proconfig, ';') ILIKE
              '%search_path=pg_catalog, public, pg_temp%'
   FROM pg_proc
   WHERE oid = 'public.validate_provider_claim_invitation(text)'::regprocedure),
  'provider claim validation RPC is definer-scoped with a fixed search path'
);
SELECT ok(
  has_function_privilege(
    'anon',
    'public.validate_provider_claim_invitation(text)',
    'EXECUTE'
  ),
  'anonymous invitees can validate claim links'
);
SELECT ok(
  has_function_privilege(
    'authenticated',
    'public.validate_provider_claim_invitation(text)',
    'EXECUTE'
  ),
  'authenticated invitees can validate claim links'
);
SELECT ok(
  (SELECT pg_get_function_result(oid) NOT ILIKE '%token%'
          AND pg_get_function_result(oid) NOT ILIKE '%user_id%'
          AND pg_get_function_result(oid) NOT ILIKE '%national_id%'
   FROM pg_proc
   WHERE oid = 'public.validate_provider_claim_invitation(text)'::regprocedure),
  'claim validation response excludes tokens and private provider identifiers'
);

SELECT ok(
  to_regprocedure('public.get_public_professional_discovery(text)') IS NOT NULL,
  'public discovery RPC exists'
);
SELECT ok(
  (SELECT prosecdef FROM pg_proc
   WHERE oid = 'public.get_public_professional_discovery(text)'::regprocedure),
  'public discovery RPC uses definer privileges'
);
SELECT ok(
  (SELECT array_to_string(proconfig, ';') ILIKE
            '%search_path=pg_catalog, public, pg_temp%'
   FROM pg_proc
   WHERE oid = 'public.get_public_professional_discovery(text)'::regprocedure),
  'public discovery RPC pins its search path'
);

SELECT ok(
  NOT has_table_privilege('anon', 'public.service_providers', 'SELECT'),
  'anonymous users cannot select provider base rows'
);
SELECT ok(
  NOT has_table_privilege('anon', 'public.service_provider_services', 'SELECT'),
  'anonymous users cannot select provider offering base rows'
);
SELECT ok(
  NOT has_table_privilege('anon', 'public.services', 'SELECT'),
  'anonymous users cannot select service base rows'
);
SELECT ok(
  has_table_privilege('anon', 'public.categories', 'SELECT'),
  'anonymous users retain category read access'
);
SELECT ok(
  has_function_privilege(
    'anon',
    'public.get_public_professional_discovery(text)',
    'EXECUTE'
  ),
  'anonymous users can execute discovery RPC'
);
SELECT ok(
  has_function_privilege(
    'authenticated',
    'public.get_public_professional_discovery(text)',
    'EXECUTE'
  ),
  'authenticated customers can execute discovery RPC'
);
SELECT ok(
  (SELECT pg_get_function_result(oid) NOT ILIKE '%user_id%'
          AND pg_get_function_result(oid) NOT ILIKE '%claim%'
          AND pg_get_function_result(oid) NOT ILIKE '%rejection%'
   FROM pg_proc
   WHERE oid = 'public.get_public_professional_discovery(text)'::regprocedure),
  'RPC response excludes provider ownership and moderation fields'
);
SELECT ok(
  to_regprocedure('public.get_public_service_catalog(text)') IS NOT NULL,
  'public service catalog RPC exists'
);
SELECT ok(
  (SELECT prosecdef FROM pg_proc
   WHERE oid = 'public.get_public_service_catalog(text)'::regprocedure),
  'public service catalog RPC uses definer privileges'
);
SELECT ok(
  (SELECT array_to_string(proconfig, ';') ILIKE
            '%search_path=pg_catalog, public, pg_temp%'
   FROM pg_proc
   WHERE oid = 'public.get_public_service_catalog(text)'::regprocedure),
  'public service catalog RPC pins its search path'
);
SELECT ok(
  has_function_privilege(
    'anon',
    'public.get_public_service_catalog(text)',
    'EXECUTE'
  ),
  'anonymous users can execute the service catalog RPC'
);
SELECT ok(
  has_function_privilege(
    'authenticated',
    'public.get_public_service_catalog(text)',
    'EXECUTE'
  ),
  'authenticated customers can execute the service catalog RPC'
);
SELECT ok(
  (SELECT pg_get_function_result(oid) ILIKE '%service_price%'
          AND pg_get_function_result(oid) ILIKE '%service_duration_minutes%'
          AND pg_get_function_result(oid) NOT ILIKE '%provider_name%'
          AND pg_get_function_result(oid) NOT ILIKE '%user_id%'
          AND pg_get_function_result(oid) NOT ILIKE '%email%'
   FROM pg_proc
   WHERE oid = 'public.get_public_service_catalog(text)'::regprocedure),
  'service catalog exposes offering fields without provider profile details'
);
SELECT ok(
  (SELECT bool_and(relrowsecurity)
   FROM pg_class
   WHERE oid IN (
     'public.service_providers'::regclass,
     'public.service_provider_services'::regclass,
     'public.services'::regclass
   )),
  'RLS remains enabled on all protected base tables'
);

SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'service_providers'
      AND policyname IN ('Public can view providers', 'service_providers_select_approved')
  ),
  'broad provider read policies are removed'
);
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'service_providers'
      AND policyname IN ('service_providers_select_owner', 'service_providers_select_admin')
    GROUP BY tablename
    HAVING count(DISTINCT policyname) = 2
  ),
  'provider-owner and administrator read policies remain'
);
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'service_providers'
      AND policyname = 'service_providers_update_claim'
  ),
  'existing provider claim update policy remains unchanged'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'service_provider_services'
      AND policyname = 'Public can view active provider services'
  ),
  'broad offering read policy is removed'
);
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'service_provider_services'
      AND policyname = 'service_provider_services_select_own'
  )
  AND EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'service_provider_services'
      AND policyname = 'Admins can manage all provider services'
  ),
  'provider-owner and administrator offering policies remain'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'services'
      AND policyname IN (
        'Anyone can view services',
        'Public can view services',
        'services_select_approved'
      )
  ),
  'broad service read policies are removed'
);
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'services'
      AND policyname = 'services_select_owner'
  )
  AND EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'services'
      AND policyname = 'services_select_admin'
  ),
  'service-owner and administrator read policies remain'
);
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'categories'
      AND policyname = 'categories_select_active'
  )
  AND NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'categories'
      AND policyname = 'categories_select_all'
  ),
  'category reads remain limited to active categories'
);

CREATE TEMP TABLE discovery_fixture_ids ON COMMIT DROP AS
SELECT
  gen_random_uuid() AS active_category_id,
  gen_random_uuid() AS inactive_category_id,
  gen_random_uuid() AS approved_provider_id,
  gen_random_uuid() AS pending_provider_id,
  gen_random_uuid() AS active_service_id,
  gen_random_uuid() AS inactive_service_id,
  gen_random_uuid() AS pending_service_id,
  gen_random_uuid() AS inactive_category_service_id,
  gen_random_uuid() AS unavailable_service_id;

INSERT INTO public.categories (id, name, is_active)
SELECT active_category_id, 'Discovery active ' || active_category_id, TRUE
FROM discovery_fixture_ids;
INSERT INTO public.categories (id, name, is_active)
SELECT inactive_category_id, 'Discovery inactive ' || inactive_category_id, FALSE
FROM discovery_fixture_ids;

INSERT INTO public.service_providers (
  id, business_name, description, category,
  location, country, approval_status, rating, total_reviews, is_verified,
  image_url, provider_claim_token,
  provider_claim_expires_at, provider_claim_used_at
)
SELECT
  approved_provider_id, 'Public test provider',
  'Public biography', 'Beauty', 'Kigali', 'RW', 'approved',
  4.8, 12, TRUE, 'https://images.example.test/business.jpg',
  'claim-' || substring(md5(approved_provider_id::text), 1, 12),
  now() + interval '1 day', NULL
FROM discovery_fixture_ids;
INSERT INTO public.service_providers (
  id, business_name, country, approval_status
)
SELECT pending_provider_id, 'Pending test provider', 'RW', 'pending'
FROM discovery_fixture_ids;

INSERT INTO public.services (
  id, title, description, category_id, duration_minutes, image_url,
  is_active, approval_status
)
SELECT active_service_id, 'Active test service', 'Active description',
       active_category_id, 45, 'https://images.example.test/service.jpg',
       TRUE, 'approved'
FROM discovery_fixture_ids;
INSERT INTO public.services (
  id, title, category_id, duration_minutes, is_active, approval_status
)
SELECT inactive_service_id, 'Inactive test service', active_category_id,
       30, FALSE, 'approved'
FROM discovery_fixture_ids;
INSERT INTO public.services (
  id, title, category_id, duration_minutes, is_active, approval_status
)
SELECT pending_service_id, 'Pending test service', active_category_id,
       30, TRUE, 'pending'
FROM discovery_fixture_ids;
INSERT INTO public.services (
  id, title, category_id, duration_minutes, is_active, approval_status
)
SELECT inactive_category_service_id, 'Inactive category service',
       inactive_category_id, 30, TRUE, 'approved'
FROM discovery_fixture_ids;
INSERT INTO public.services (
  id, title, category_id, duration_minutes, is_active, approval_status
)
SELECT unavailable_service_id, 'Unavailable offering service',
       active_category_id, 30, TRUE, 'approved'
FROM discovery_fixture_ids;

INSERT INTO public.service_provider_services (
  provider_id, service_id, price, is_available
)
SELECT approved_provider_id, active_service_id, 8100, TRUE
FROM discovery_fixture_ids;
INSERT INTO public.service_provider_services (
  provider_id, service_id, price, is_available
)
SELECT approved_provider_id, inactive_service_id, 5000, TRUE
FROM discovery_fixture_ids;
INSERT INTO public.service_provider_services (
  provider_id, service_id, price, is_available
)
SELECT approved_provider_id, pending_service_id, 5000, TRUE
FROM discovery_fixture_ids;
INSERT INTO public.service_provider_services (
  provider_id, service_id, price, is_available
)
SELECT approved_provider_id, inactive_category_service_id, 5000, TRUE
FROM discovery_fixture_ids;
INSERT INTO public.service_provider_services (
  provider_id, service_id, price, is_available
)
SELECT approved_provider_id, unavailable_service_id, 5000, FALSE
FROM discovery_fixture_ids;
INSERT INTO public.service_provider_services (
  provider_id, service_id, price, is_available
)
SELECT pending_provider_id, active_service_id, 5000, TRUE
FROM discovery_fixture_ids;

SELECT is(
  (SELECT business_name
   FROM public.validate_provider_claim_invitation(
     'claim-' || (SELECT substring(md5(approved_provider_id::text), 1, 12)
                 FROM discovery_fixture_ids)
   )),
  'Public test provider',
  'valid, unexpired claim token resolves only the provider display name'
);
SELECT is(
  (SELECT is_claimed
   FROM public.validate_provider_claim_invitation(
     'claim-' || (SELECT substring(md5(approved_provider_id::text), 1, 12)
                 FROM discovery_fixture_ids)
   )),
  FALSE,
  'claim validation reports the existing unclaimed status'
);
SELECT is(
  (SELECT count(*)::integer
   FROM public.validate_provider_claim_invitation('invalid-token')),
  0,
  'invalid claim tokens return no provider information'
);

SELECT is(
  (SELECT count(*)::integer
   FROM public.get_public_professional_discovery('RW')),
  1,
  'discovery returns only approved providers with active, available services in active categories'
);
SELECT is(
  (SELECT count(*)::integer
   FROM public.get_public_professional_discovery('CM')),
  0,
  'country filtering excludes providers outside the selected country'
);
SELECT is(
  (SELECT provider_id
   FROM public.get_public_professional_discovery('RW')
   LIMIT 1),
  (SELECT approved_provider_id FROM discovery_fixture_ids),
  'discovery returns the approved provider ID'
);
SELECT is(
  (SELECT service_price
   FROM public.get_public_professional_discovery('RW')
   LIMIT 1),
  8100::numeric,
  'discovery returns the provider-specific service price'
);
SELECT is(
  (SELECT service_duration_minutes
   FROM public.get_public_professional_discovery('RW')
   LIMIT 1),
  45,
  'discovery returns the service duration'
);
SELECT is(
  (SELECT category_id::text || ':' || category_name
   FROM public.get_public_professional_discovery('RW')
   LIMIT 1),
  (SELECT active_category_id::text || ':Discovery active ' || active_category_id::text
   FROM discovery_fixture_ids),
  'discovery returns the active service category'
);
SELECT is(
  (SELECT provider_image_url
   FROM public.get_public_professional_discovery('RW')
   LIMIT 1),
  'https://images.example.test/business.jpg',
  'discovery returns only the public provider image'
);
SELECT is(
  (SELECT provider_name
   FROM public.get_public_professional_discovery('RW')
   LIMIT 1),
  'Public test provider',
  'discovery returns the public business display name'
);
SELECT is(
  (SELECT provider_experience IS NULL
   FROM public.get_public_professional_discovery('RW')
   LIMIT 1),
  TRUE,
  'discovery does not fabricate unavailable professional experience'
);
SELECT is(
  (SELECT count(*)::integer
   FROM public.get_public_service_catalog('RW')),
  1,
  'service catalog returns active offerings for approved providers only'
);
SELECT is(
  (SELECT count(*)::integer
   FROM public.get_public_service_catalog('CM')),
  0,
  'service catalog filters by country'
);
SELECT is(
  (SELECT provider_id
   FROM public.get_public_service_catalog('RW')
   LIMIT 1),
  (SELECT approved_provider_id FROM discovery_fixture_ids),
  'service catalog returns the offering provider ID'
);
SELECT is(
  (SELECT service_price
   FROM public.get_public_service_catalog('RW')
   LIMIT 1),
  8100::numeric,
  'service catalog returns the provider-specific offering price'
);
SELECT is(
  (SELECT service_duration_minutes
   FROM public.get_public_service_catalog('RW')
   LIMIT 1),
  45,
  'service catalog returns the service duration'
);
SELECT is(
  (SELECT category_id::text || ':' || category_name
   FROM public.get_public_service_catalog('RW')
   LIMIT 1),
  (SELECT active_category_id::text || ':Discovery active ' || active_category_id::text
   FROM discovery_fixture_ids),
  'service catalog returns active category details'
);

SELECT * FROM finish();
ROLLBACK;
