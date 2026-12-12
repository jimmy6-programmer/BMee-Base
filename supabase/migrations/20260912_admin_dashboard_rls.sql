-- ============================================================
-- Migration: 20260912_admin_dashboard_rls
-- Adds admin-only SELECT policies for the tables the admin
-- dashboard overview reads.
--
-- Tables affected:
--   users       — Total Users count
--   bookings    — Total Bookings count
--   payments    — Revenue (MTD) sum (already has admin policy)
--
-- Existing RLS on `payments` already grants admins SELECT
-- (see 20260719_pawapay_payments.sql). This migration only
-- adds the missing policies on `users` and `bookings`.
-- ============================================================

-- 1. users table -----------------------------------------------------------

ALTER TABLE users ENABLE ROW LEVEL SECURITY;

-- Users can read their own row (needed so an admin can verify their role).
DROP POLICY IF EXISTS "users_select_own" ON users;
CREATE POLICY "users_select_own"
  ON users FOR SELECT
  TO authenticated
  USING (id = auth.uid());

-- Admins can read all users.
DROP POLICY IF EXISTS "users_select_admin" ON users;
CREATE POLICY "users_select_admin"
  ON users FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM users
      WHERE users.id = auth.uid()
        AND users.role = 'admin'
    )
  );

-- 2. bookings table --------------------------------------------------------

ALTER TABLE bookings ENABLE ROW LEVEL SECURITY;

-- Bookings: admins can read all rows.
DROP POLICY IF EXISTS "bookings_select_admin" ON bookings;
CREATE POLICY "bookings_select_admin"
  ON bookings FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM users
      WHERE users.id = auth.uid()
        AND users.role = 'admin'
    )
  );

-- Bookings: providers can read their own bookings.
DROP POLICY IF EXISTS "bookings_select_provider" ON bookings;
CREATE POLICY "bookings_select_provider"
  ON bookings FOR SELECT
  TO authenticated
  USING (
    provider_id IN (
      SELECT sp.id
      FROM service_providers sp
      WHERE sp.provider_user_id = auth.uid()
    )
  );

-- Bookings: customers can read their own bookings.
DROP POLICY IF EXISTS "bookings_select_customer" ON bookings;
CREATE POLICY "bookings_select_customer"
  ON bookings FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());