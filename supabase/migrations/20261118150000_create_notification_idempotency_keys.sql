-- ============================================================
-- Migration: 20261118150000_create_notification_idempotency_keys
-- Creates a table for idempotency keys to prevent duplicate
-- notification sends from the admin API.
-- ============================================================

CREATE TABLE IF NOT EXISTS public.notification_idempotency_keys (
  idempotency_key   text PRIMARY KEY,
  admin_id          uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  notification_ids  uuid[] NOT NULL DEFAULT '{}',  -- IDs of created notifications
  audience          text NOT NULL,                  -- 'all' | 'active' | 'inactive' | 'user_ids'
  title             text NOT NULL,
  message           text,
  type              text NOT NULL,
  status            text NOT NULL DEFAULT 'completed'
    CHECK (status IN ('pending', 'completed', 'failed')),
  error_message     text,
  created_at        timestamptz NOT NULL DEFAULT timezone('utc', now()),
  completed_at      timestamptz
);

-- Index for admin lookup
CREATE INDEX IF NOT EXISTS idx_notification_idempotency_admin
  ON public.notification_idempotency_keys (admin_id, created_at DESC);

-- Enable RLS
ALTER TABLE public.notification_idempotency_keys ENABLE ROW LEVEL SECURITY;

-- Least-privilege table grants
REVOKE ALL ON TABLE public.notification_idempotency_keys FROM PUBLIC;
REVOKE ALL ON TABLE public.notification_idempotency_keys FROM anon;
REVOKE ALL ON TABLE public.notification_idempotency_keys FROM authenticated;
GRANT SELECT ON TABLE public.notification_idempotency_keys TO authenticated;
GRANT INSERT ON TABLE public.notification_idempotency_keys TO authenticated;
GRANT UPDATE ON TABLE public.notification_idempotency_keys TO authenticated;
-- service_role bypasses RLS for server-side operations

-- Admins can only see their own idempotency keys
DROP POLICY IF EXISTS "notification_idempotency_select_own" ON public.notification_idempotency_keys;
CREATE POLICY "notification_idempotency_select_own"
  ON public.notification_idempotency_keys FOR SELECT
  TO authenticated
  USING (admin_id = auth.uid());

-- Admins can insert their own idempotency keys
DROP POLICY IF EXISTS "notification_idempotency_insert_own" ON public.notification_idempotency_keys;
CREATE POLICY "notification_idempotency_insert_own"
  ON public.notification_idempotency_keys FOR INSERT
  TO authenticated
  WITH CHECK (admin_id = auth.uid());

-- Admins can update their own idempotency keys (status completion)
DROP POLICY IF EXISTS "notification_idempotency_update_own" ON public.notification_idempotency_keys;
CREATE POLICY "notification_idempotency_update_own"
  ON public.notification_idempotency_keys FOR UPDATE
  TO authenticated
  USING (admin_id = auth.uid())
  WITH CHECK (admin_id = auth.uid());

-- Service role bypasses RLS for server-side operations