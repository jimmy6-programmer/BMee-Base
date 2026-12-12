-- ============================================================
-- Migration: 2026-06-04 — Create categories table (idempotent)
-- ============================================================

CREATE TABLE IF NOT EXISTS categories (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    name TEXT NOT NULL UNIQUE,
    description TEXT,
    image_url TEXT,
    is_active BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX IF NOT EXISTS idx_categories_active ON categories(is_active);
CREATE INDEX IF NOT EXISTS idx_categories_name ON categories(name);

ALTER TABLE services ADD COLUMN IF NOT EXISTS category_id UUID REFERENCES categories(id);
CREATE INDEX IF NOT EXISTS idx_services_category_id ON services(category_id);

INSERT INTO categories (name, description, is_active)
VALUES 
    ('massage', 'Relaxing body and deep tissue massage', true),
    ('hair', 'Professional hair braiding & styling', true),
    ('makeup', 'Glam makeup for any occasion', true),
    ('nails', 'Manicure, pedicure & nail art', true),
    ('spa', 'Luxury spa and sauna experience', true),
    ('facial', 'Rejuvenating facial treatments', true)
ON CONFLICT (name) DO NOTHING;

UPDATE services s
SET category_id = c.id
FROM categories c
WHERE s.category = c.name;

-- ============================================================
-- RLS Policies for categories table (idempotent)
-- ============================================================

ALTER TABLE categories ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "categories_select_active" ON categories;
CREATE POLICY "categories_select_active"
    ON categories FOR SELECT
    USING (is_active = true);

DROP POLICY IF EXISTS "categories_select_all" ON categories;
CREATE POLICY "categories_select_all"
    ON categories FOR SELECT
    USING (true);

DROP POLICY IF EXISTS "categories_insert_admin" ON categories;
CREATE POLICY "categories_insert_admin"
    ON categories FOR INSERT
    TO authenticated
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM users 
            WHERE users.id = auth.uid() 
            AND users.role = 'admin'
        )
    );

DROP POLICY IF EXISTS "categories_update_admin" ON categories;
CREATE POLICY "categories_update_admin"
    ON categories FOR UPDATE
    TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM users 
            WHERE users.id = auth.uid() 
            AND users.role = 'admin'
        )
    );

DROP POLICY IF EXISTS "categories_delete_admin" ON categories;
CREATE POLICY "categories_delete_admin"
    ON categories FOR DELETE
    TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM users 
            WHERE users.id = auth.uid() 
            AND users.role = 'admin'
        )
    );
