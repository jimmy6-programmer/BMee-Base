
-- Prevent non-admin users from assigning themselves the admin role.
-- Existing profiles and role assignments are preserved.

BEGIN;

CREATE OR REPLACE FUNCTION public.prevent_unauthorized_admin_role_assignment()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    IF NEW.role = 'admin'
       AND COALESCE(auth.role(), '') <> 'service_role'
       AND NOT public.is_admin()
    THEN
        RAISE EXCEPTION 'Only an administrator can assign the admin role.'
            USING ERRCODE = '42501';
    END IF;

    RETURN NEW;
END;
$$;

-- The function is intended to run only through its trigger.
REVOKE ALL ON FUNCTION
    public.prevent_unauthorized_admin_role_assignment()
FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS
    trg_prevent_unauthorized_admin_role_assignment
ON public.users;

CREATE TRIGGER trg_prevent_unauthorized_admin_role_assignment
BEFORE INSERT OR UPDATE OF role
ON public.users
FOR EACH ROW
EXECUTE FUNCTION public.prevent_unauthorized_admin_role_assignment();

COMMENT ON FUNCTION
    public.prevent_unauthorized_admin_role_assignment()
IS 'Prevents non-admin authenticated users from assigning the admin application role.';

COMMIT;
