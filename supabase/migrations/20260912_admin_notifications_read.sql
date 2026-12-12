-- ============================================================
-- Migration: 20260912_admin_notifications_read
-- Tracks which platform notifications an admin has already seen.
-- ============================================================

CREATE TABLE IF NOT EXISTS admin_notifications_read (
  admin_id    UUID        NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  notification_id TEXT     NOT NULL,
  read_at     TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now()),
  PRIMARY KEY (admin_id, notification_id)
);

ALTER TABLE admin_notifications_read ENABLE ROW LEVEL SECURITY;

-- Admins can read/write their own read-state rows.
DROP POLICY IF EXISTS "admin_notifications_read_self" ON admin_notifications_read;
CREATE POLICY "admin_notifications_read_self"
  ON admin_notifications_read FOR ALL
  TO authenticated
  USING (admin_id = auth.uid())
  WITH CHECK (admin_id = auth.uid());