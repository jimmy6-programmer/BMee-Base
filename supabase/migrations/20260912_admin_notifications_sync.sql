-- ============================================================
-- Migration: 20260912_admin_notifications_sync
-- Populates admin_notifications from the source tables whenever
-- a new row is created in bookings, users, service_providers, or reviews.
-- ============================================================

-- Helper: insert one notification row for the admin.
CREATE OR REPLACE FUNCTION admin_notify()
RETURNS TRIGGER AS $$
BEGIN
  IF (TG_OP = 'INSERT') THEN
    IF (TG_TABLE_NAME = 'bookings') THEN
      INSERT INTO admin_notifications (id, admin_id, type, title, created_at, is_read)
      SELECT
        'booking:' || NEW.id,
        u.id,
        'booking',
        COALESCE(c.full_name, 'A customer') || ' booked ' || COALESCE(s.title, 'a service'),
        NEW.created_at,
        false
      FROM users u
      LEFT JOIN users c ON c.id = NEW.user_id
      LEFT JOIN services s ON s.id = NEW.service_id
      WHERE u.role = 'admin';
    ELSIF (TG_TABLE_NAME = 'users') THEN
      INSERT INTO admin_notifications (id, admin_id, type, title, created_at, is_read)
      SELECT
        'user:' || NEW.id,
        u.id,
        'user',
        COALESCE(NEW.full_name, 'A user') || ' registered as a new user',
        NEW.created_at,
        false
      FROM users u
      WHERE u.role = 'admin';
    ELSIF (TG_TABLE_NAME = 'service_providers') THEN
      INSERT INTO admin_notifications (id, admin_id, type, title, created_at, is_read)
      SELECT
        'provider:' || NEW.id,
        u.id,
        'provider',
        'Provider ' || COALESCE(NEW.business_name, 'Unknown') || ' submitted documents',
        NEW.created_at,
        false
      FROM users u
      WHERE u.role = 'admin';
    ELSIF (TG_TABLE_NAME = 'reviews') THEN
      INSERT INTO admin_notifications (id, admin_id, type, title, created_at, is_read)
      SELECT
        'review:' || NEW.id,
        u.id,
        'review',
        COALESCE(c.full_name, 'A customer') || ' left a review',
        NEW.created_at,
        false
      FROM users u
      LEFT JOIN users c ON c.id = NEW.user_id
      WHERE u.role = 'admin';
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Attach triggers (idempotent).
DROP TRIGGER IF EXISTS trg_admin_notify_bookings ON bookings;
CREATE TRIGGER trg_admin_notify_bookings
  AFTER INSERT ON bookings
  FOR EACH ROW EXECUTE FUNCTION admin_notify();

DROP TRIGGER IF EXISTS trg_admin_notify_users ON users;
CREATE TRIGGER trg_admin_notify_users
  AFTER INSERT ON users
  FOR EACH ROW EXECUTE FUNCTION admin_notify();

DROP TRIGGER IF EXISTS trg_admin_notify_providers ON service_providers;
CREATE TRIGGER trg_admin_notify_providers
  AFTER INSERT ON service_providers
  FOR EACH ROW EXECUTE FUNCTION admin_notify();

DROP TRIGGER IF EXISTS trg_admin_notify_reviews ON reviews;
CREATE TRIGGER trg_admin_notify_reviews
  AFTER INSERT ON reviews
  FOR EACH ROW EXECUTE FUNCTION admin_notify();

-- One-time backfill for existing rows.
INSERT INTO admin_notifications (id, admin_id, type, title, created_at, is_read)
SELECT
  'booking:' || b.id,
  u.id,
  'booking',
  COALESCE(c.full_name, 'A customer') || ' booked ' || COALESCE(s.title, 'a service'),
  b.created_at,
  false
FROM bookings b
CROSS JOIN users u
LEFT JOIN users c ON c.id = b.user_id
LEFT JOIN services s ON s.id = b.service_id
WHERE u.role = 'admin'
  AND NOT EXISTS (
    SELECT 1 FROM admin_notifications n WHERE n.id = 'booking:' || b.id
  );

INSERT INTO admin_notifications (id, admin_id, type, title, created_at, is_read)
SELECT
  'user:' || u2.id,
  admin.id,
  'user',
  COALESCE(u2.full_name, 'A user') || ' registered as a new user',
  u2.created_at,
  false
FROM users u2
CROSS JOIN users admin
WHERE admin.role = 'admin'
  AND NOT EXISTS (
    SELECT 1 FROM admin_notifications n WHERE n.id = 'user:' || u2.id
  );

INSERT INTO admin_notifications (id, admin_id, type, title, created_at, is_read)
SELECT
  'provider:' || sp.id,
  admin.id,
  'provider',
  'Provider ' || COALESCE(sp.business_name, 'Unknown') || ' submitted documents',
  sp.created_at,
  false
FROM service_providers sp
CROSS JOIN users admin
WHERE admin.role = 'admin'
  AND NOT EXISTS (
    SELECT 1 FROM admin_notifications n WHERE n.id = 'provider:' || sp.id
  );

INSERT INTO admin_notifications (id, admin_id, type, title, created_at, is_read)
SELECT
  'review:' || r.id,
  admin.id,
  'review',
  COALESCE(c.full_name, 'A customer') || ' left a review',
  r.created_at,
  false
FROM reviews r
CROSS JOIN users admin
LEFT JOIN users c ON c.id = r.user_id
WHERE admin.role = 'admin'
  AND NOT EXISTS (
    SELECT 1 FROM admin_notifications n WHERE n.id = 'review:' || r.id
  );