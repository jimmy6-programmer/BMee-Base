-- ============================================================
-- Phase 1 Post-Deployment Verification SQL
-- Migration: 20261118120000_notifications_realtime_and_indexes
--
-- Run against the remote project gyvrgmpwaebbbcmvvhix AFTER
-- applying deploy-20261118120000.sql to confirm success.
-- ============================================================

-- Verify notifications is in the supabase_realtime publication
SELECT tablename
FROM pg_publication_tables
WHERE pubname = 'supabase_realtime' AND tablename = 'notifications';

-- Verify all three indexes exist on public.notifications
SELECT indexname, indexdef
FROM pg_indexes
WHERE schemaname = 'public'
  AND tablename = 'notifications'
  AND indexname IN (
    'idx_notifications_user_created',
    'idx_notifications_user_unread',
    'idx_notifications_user_type'
  )
ORDER BY indexname;

-- Verify notification row count is preserved (compare with pre-deployment count)
SELECT count(*) AS notification_row_count FROM public.notifications;

-- Verify migration 20261118120000 is registered as applied
SELECT *
FROM supabase.schema_migrations
WHERE version = '20261118120000';
