-- ============================================================
-- Phase 1 Rollback / Recovery SQL
-- Migration: 20261118120000_notifications_realtime_and_indexes
--
-- Rollback operations (reverse order of deployment):
--   1. Drop the three indexes created by this migration
--   2. Remove notifications from supabase_realtime publication
--
-- Safety: All operations are conditional (IF EXISTS), so this
-- script is safe to re-run and will not error if objects are
-- already absent.
-- ============================================================

-- Step 1: Drop indexes (reverse order)
DROP INDEX IF EXISTS public.idx_notifications_user_type;
DROP INDEX IF EXISTS public.idx_notifications_user_unread;
DROP INDEX IF EXISTS public.idx_notifications_user_created;

-- Step 2: Remove notifications table from supabase_realtime publication
ALTER PUBLICATION supabase_realtime DROP TABLE IF EXISTS notifications;

-- Note: No data was modified during deployment, so no data
-- restoration is required. All notification rows are preserved.
