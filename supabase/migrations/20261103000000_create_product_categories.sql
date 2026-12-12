-- ============================================================
-- Migration: 2026-11-03 — Create product_categories table and link to products
-- Idempotent and safe for existing data
-- ============================================================

-- Create product_categories table if it doesn't exist
CREATE TABLE IF NOT EXISTS product_categories (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  slug TEXT UNIQUE,
  description TEXT,
  image TEXT,
  image_url TEXT,
  sort_order INTEGER DEFAULT 0,
  status TEXT DEFAULT 'active' CHECK (status IN ('active', 'inactive')),
  is_active BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Create indexes
CREATE INDEX IF NOT EXISTS idx_product_categories_slug ON product_categories(slug);
CREATE INDEX IF NOT EXISTS idx_product_categories_status ON product_categories(status);
CREATE INDEX IF NOT EXISTS idx_product_categories_is_active ON product_categories(is_active);
CREATE INDEX IF NOT EXISTS idx_product_categories_sort_order ON product_categories(sort_order);

-- Add updated_at trigger
CREATE OR REPLACE FUNCTION update_product_categories_updated_at()
RETURNS TRIGGER AS \$\$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
\$\$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS product_categories_updated_at ON product_categories;
CREATE TRIGGER product_categories_updated_at BEFORE UPDATE ON product_categories
  FOR EACH ROW EXECUTE FUNCTION update_product_categories_updated_at();

-- Add category_id to products if it doesn't exist
ALTER TABLE products ADD COLUMN IF NOT EXISTS category_id UUID;

-- Add foreign key constraint if it doesn't exist
DO \$\$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint 
    WHERE conname = 'products_category_id_fkey'
  ) THEN
    ALTER TABLE products 
    ADD CONSTRAINT products_category_id_fkey 
    FOREIGN KEY (category_id) REFERENCES product_categories(id) ON DELETE SET NULL;
  END IF;
END \$\$;

-- Create index on products.category_id if it doesn't exist
CREATE INDEX IF NOT EXISTS idx_products_category_id ON products(category_id);

-- Enable RLS
ALTER TABLE product_categories ENABLE ROW LEVEL SECURITY;

-- RLS Policies for product_categories
DROP POLICY IF EXISTS "Product categories readable by all" ON product_categories;
CREATE POLICY "Product categories readable by all" ON product_categories FOR SELECT USING (true);

DROP POLICY IF EXISTS "Product categories insertable by authenticated" ON product_categories;
CREATE POLICY "Product categories insertable by authenticated" ON product_categories FOR INSERT WITH CHECK (auth.role() = 'authenticated');

DROP POLICY IF EXISTS "Product categories updatable by authenticated" ON product_categories;
CREATE POLICY "Product categories updatable by authenticated" ON product_categories FOR UPDATE USING (auth.role() = 'authenticated');

DROP POLICY IF EXISTS "Product categories deletable by authenticated" ON product_categories;
CREATE POLICY "Product categories deletable by authenticated" ON product_categories FOR DELETE USING (auth.role() = 'authenticated');
