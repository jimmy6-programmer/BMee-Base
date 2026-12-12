-- Welcome email queue and trigger
CREATE TABLE IF NOT EXISTS public.welcome_email_queue (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL UNIQUE REFERENCES auth.users(id) ON DELETE CASCADE,
  email text NOT NULL CHECK (length(trim(email)) > 0),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','processing','sent','failed','permanent_failed')),
  attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0 AND attempts <= 5),
  last_error text,
  claimed_at timestamptz,
  next_retry_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  processed_at timestamptz
);

CREATE OR REPLACE FUNCTION public.enqueue_welcome_email()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.email IS NULL OR length(trim(NEW.email)) = 0 THEN
    RETURN NEW;
  END IF;
  BEGIN
    INSERT INTO public.welcome_email_queue (user_id, email)
    VALUES (NEW.id, NEW.email)
    ON CONFLICT (user_id) DO NOTHING;
  EXCEPTION WHEN OTHERS THEN
    -- do not block account creation
    NULL;
  END;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_enqueue_welcome_email ON auth.users;
CREATE TRIGGER trg_enqueue_welcome_email
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.enqueue_welcome_email();

-- claim pending welcome emails
CREATE OR REPLACE FUNCTION public.claim_welcome_emails(batch_size int DEFAULT 10)
RETURNS SETOF public.welcome_email_queue
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF batch_size IS NULL OR batch_size < 1 OR batch_size > 50 THEN
    RAISE EXCEPTION 'Invalid batch_size: %', batch_size USING ERRCODE = '22023';
  END IF;

  RETURN QUERY
  UPDATE public.welcome_email_queue
  SET status = 'processing',
      attempts = attempts + 1,
      claimed_at = now()
  WHERE id IN (
    SELECT id FROM public.welcome_email_queue
    WHERE (
      status = 'pending'
      OR (status = 'failed' AND attempts < 5 AND (next_retry_at IS NULL OR next_retry_at <= now()))
      OR (status = 'processing' AND claimed_at IS NOT NULL AND claimed_at < now() - interval '10 minutes' AND attempts < 5)
    )
    AND status <> 'permanent_failed'
    AND attempts < 5
    ORDER BY created_at
    FOR UPDATE SKIP LOCKED
    LIMIT batch_size
  )
  RETURNING *;
END;
$$;

REVOKE ALL ON FUNCTION public.claim_welcome_emails(int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_welcome_emails(int) TO service_role;

-- table privileges
REVOKE ALL ON TABLE public.welcome_email_queue FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.welcome_email_queue TO service_role;

-- schedule welcome email processing every minute (idempotent)
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'process-welcome-emails') THEN
    PERFORM cron.schedule(
      'process-welcome-emails',
      '* * * * *',
      $$SELECT net.http_post(
        url := (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'project_url') || '/functions/v1/send-welcome-email',
        headers := jsonb_build_object('Authorization', 'Bearer ' || (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'bmee_welcome_cron_secret'))
      );$$
    );
  END IF;
END $$;
