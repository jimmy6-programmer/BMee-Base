-- ============================================================
-- Migration: 20260912_admin_notifications_table
-- Materialised notification records with per-admin read state.
-- ============================================================

CREATE TABLE IF NOT EXISTS admin_notifications (
  id            TEXT        PRIMARY KEY,
  admin_id      UUID        NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  type          TEXT        NOT NULL,
  title         TEXT        NOT NULL,
  created_at    TIMESTAMPTZ NOT NULL,
  is_read       BOOLEAN     NOT NULL DEFAULT FALSE,
  read_at       TIMESTAMPTZ
);

ALTER TABLE admin_notifications ENABLE ROW LEVEL SECURITY;

-- Admins can only see their own notifications.
DROP POLICY IF EXISTS "admin_notifications_self" ON admin_notifications;
CREATE POLICY "admin_notifications_self"
  ON admin_notifications FOR ALL
  TO authenticated
  USING (admin_id = auth.uid())
  WITH CHECK (admin_id = auth.uid());

-- Index for fast unread-count lookups per admin.
CREATE INDEX IF NOT EXISTS idx_admin_notifications_admin_unread
  ON admin_notifications (admin_id, is_read, created_at DESC);