-- ============================================================
-- Phase 1 Deployment: Migration 20261118120000
-- notifications_realtime_and_indexes
--
-- Target project: gyvrgmpwaebbbcmvvhix
-- Source: supabase/migrations/20261118120000_notifications_realtime_and_indexes.sql
--
-- Scope (approved operations only):
--   1. Add public.notifications to supabase_realtime publication (conditional)
--   2. Create index idx_notifications_user_created (IF NOT EXISTS)
--   3. Create index idx_notifications_user_unread (IF NOT EXISTS)
--   4. Create index idx_notifications_user_type (IF NOT EXISTS)
--
-- Safety properties:
--   - No DROP, TRUNCATE, DELETE, or ALTER TABLE (destructive)
--   - No row modification or deletion
--   - Idempotent (IF NOT EXISTS guards on all operations)
--   - Safe to inspect before execution
-- ============================================================

-- 1. Add notifications table to supabase_realtime publication
--    Safe if table is already included (guarded by IF NOT EXISTS check)
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND tablename = 'notifications'
  ) THEN
    EXECUTE 'ALTER PUBLICATION supabase_realtime ADD TABLE notifications';
  END IF;
END $$;

-- 2. Composite index for user notification retrieval ordered by creation time
CREATE INDEX IF NOT EXISTS idx_notifications_user_created
  ON public.notifications (user_id, created_at DESC);

-- 3. Composite index for unread notification counts per user
CREATE INDEX IF NOT EXISTS idx_notifications_user_unread
  ON public.notifications (user_id, is_read, created_at DESC);

-- 4. Index for notification type filtering (used in UI grouping)
CREATE INDEX IF NOT EXISTS idx_notifications_user_type
  ON public.notifications (user_id, type, created_at DESC);
