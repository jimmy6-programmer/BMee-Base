-- ============================================================
-- Migration: 20261118120000_notifications_realtime_and_indexes
-- Adds notifications table to Supabase Realtime publication
-- and creates performance indexes for common query patterns.
-- ============================================================

-- Add notifications table to the supabase_realtime publication
-- so that Flutter can subscribe to real-time changes via Realtime channels.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND tablename = 'notifications'
  ) THEN
    EXECUTE 'ALTER PUBLICATION supabase_realtime ADD TABLE notifications';
  END IF;
END $$;

-- Composite index for user notification retrieval ordered by creation time
CREATE INDEX IF NOT EXISTS idx_notifications_user_created
  ON public.notifications (user_id, created_at DESC);

-- Composite index for unread notification counts per user
CREATE INDEX IF NOT EXISTS idx_notifications_user_unread
  ON public.notifications (user_id, is_read, created_at DESC);

-- Index for notification type filtering (used in UI grouping)
CREATE INDEX IF NOT EXISTS idx_notifications_user_type
  ON public.notifications (user_id, type, created_at DESC);