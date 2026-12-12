-- ============================================================
-- Migration: 20261112000000_provider_notifications_table
-- Creates the provider_notifications table and its RLS policies.
--
-- This migration is intentionally focused: it only creates the
-- provider notification schema. It does NOT alter service_providers,
-- services, bookings, payments, or reviews columns (those are handled
-- by their own migrations).
--
-- The `id` column is TEXT (not UUID) so that source-event identity can
-- be encoded directly into the primary key, e.g. 'booking:<booking-id>'.
-- This mirrors the existing admin_notifications table design
-- (supabase/migrations/20260912_admin_notifications_table.sql).
-- ============================================================

CREATE TABLE IF NOT EXISTS provider_notifications (
  id            TEXT        PRIMARY KEY,
  provider_id   UUID        NOT NULL REFERENCES service_providers(id) ON DELETE CASCADE,
  source_table  TEXT        NOT NULL,
  source_record_id UUID     NOT NULL,
  event_type    TEXT        NOT NULL,
  type          TEXT        NOT NULL DEFAULT 'system'
    CHECK (type IN ('booking', 'review', 'approval', 'system', 'admin')),
  title         TEXT        NOT NULL,
  message       TEXT,
  read          BOOLEAN     NOT NULL DEFAULT FALSE,
  read_at       TIMESTAMPTZ,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now())
);

-- Prevent duplicate notifications for the same source event.
CREATE UNIQUE INDEX IF NOT EXISTS idx_provider_notifications_source_event
  ON provider_notifications (source_table, source_record_id, event_type);

-- Fast lookup per provider.
CREATE INDEX IF NOT EXISTS idx_provider_notifications_provider_id
  ON provider_notifications (provider_id);

-- Fast unread-count lookups per provider.
CREATE INDEX IF NOT EXISTS idx_provider_notifications_provider_unread
  ON provider_notifications (provider_id, read, created_at DESC);

-- Enable RLS.
ALTER TABLE provider_notifications ENABLE ROW LEVEL SECURITY;

-- Providers can only read notifications for their own provider row.
-- Ownership is verified through service_providers.provider_user_id = auth.uid().
DROP POLICY IF EXISTS "provider_notifications_select_owner" ON provider_notifications;
CREATE POLICY "provider_notifications_select_owner"
  ON provider_notifications FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM service_providers sp
      WHERE sp.id = provider_notifications.provider_id
        AND sp.provider_user_id = auth.uid()
    )
  );

-- Providers can only update (mark read) their own notifications.
DROP POLICY IF EXISTS "provider_notifications_update_owner" ON provider_notifications;
CREATE POLICY "provider_notifications_update_owner"
  ON provider_notifications FOR UPDATE
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM service_providers sp
      WHERE sp.id = provider_notifications.provider_id
        AND sp.provider_user_id = auth.uid()
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM service_providers sp
      WHERE sp.id = provider_notifications.provider_id
        AND sp.provider_user_id = auth.uid()
    )
  );

-- Providers can only delete their own notifications.
DROP POLICY IF EXISTS "provider_notifications_delete_owner" ON provider_notifications;
CREATE POLICY "provider_notifications_delete_owner"
  ON provider_notifications FOR DELETE
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM service_providers sp
      WHERE sp.id = provider_notifications.provider_id
        AND sp.provider_user_id = auth.uid()
    )
  );

-- Insertions are performed by SECURITY DEFINER triggers (see the sync
-- migration). The INSERT policy below is intentionally restrictive: it
-- only allows inserts that pass the WITH CHECK ownership predicate, so
-- a client cannot forge notifications for an arbitrary provider even if
-- a trigger is misconfigured. The trigger runs with SECURITY DEFINER and
-- bypasses this policy; direct client inserts are still ownership-checked.
DROP POLICY IF EXISTS "provider_notifications_insert_owner" ON provider_notifications;
CREATE POLICY "provider_notifications_insert_owner"
  ON provider_notifications FOR INSERT
  TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM service_providers sp
      WHERE sp.id = provider_notifications.provider_id
        AND sp.provider_user_id = auth.uid()
    )
  );