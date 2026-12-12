-- ============================================================
-- Migration: 2026-06-16 — Products module standalone schema
-- ============================================================

-- Products table (standalone e-commerce product catalog)
CREATE TABLE IF NOT EXISTS products (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  description TEXT,
  ingredients TEXT,
  usage_instructions TEXT,
  image_url TEXT,
  price NUMERIC NOT NULL CHECK (price >= 0),
  original_price NUMERIC CHECK (original_price >= 0),
  stock_quantity INTEGER NOT NULL DEFAULT 0 CHECK (stock_quantity >= 0),
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Product orders header
CREATE TABLE IF NOT EXISTS product_orders (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  total_amount NUMERIC NOT NULL DEFAULT 0,
  currency TEXT NOT NULL DEFAULT 'RWF',
  country TEXT NOT NULL DEFAULT 'RW',
  payment_method TEXT NOT NULL DEFAULT 'mobile_money',
  status TEXT NOT NULL DEFAULT 'pending',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT product_orders_country_check CHECK (country IN ('RW', 'CM'))
);

-- Product order items
CREATE TABLE IF NOT EXISTS product_order_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL REFERENCES product_orders(id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
  quantity INTEGER NOT NULL CHECK (quantity > 0),
  unit_price NUMERIC NOT NULL CHECK (unit_price >= 0),
  subtotal NUMERIC NOT NULL CHECK (subtotal >= 0)
);

-- Indexes
CREATE INDEX IF NOT EXISTS idx_products_is_active ON products(is_active);
CREATE INDEX IF NOT EXISTS idx_products_created_at ON products(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_product_orders_user_id ON product_orders(user_id);
CREATE INDEX IF NOT EXISTS idx_product_orders_status ON product_orders(status);
CREATE INDEX IF NOT EXISTS idx_product_orders_created_at ON product_orders(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_product_order_items_order_id ON product_order_items(order_id);
CREATE INDEX IF NOT EXISTS idx_product_order_items_product_id ON product_order_items(product_id);

-- Updated_at triggers
CREATE OR REPLACE FUNCTION update_products_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS products_updated_at ON products;
CREATE TRIGGER products_updated_at BEFORE UPDATE ON products
  FOR EACH ROW EXECUTE FUNCTION update_products_updated_at();

CREATE OR REPLACE FUNCTION update_product_orders_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS product_orders_updated_at ON product_orders;
CREATE TRIGGER product_orders_updated_at BEFORE UPDATE ON product_orders
  FOR EACH ROW EXECUTE FUNCTION update_product_orders_updated_at();

-- Row-Level Security policies
ALTER TABLE products ENABLE ROW LEVEL SECURITY;
ALTER TABLE product_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE product_order_items ENABLE ROW LEVEL SECURITY;

-- Products: public read for active, authenticated write for admin
DROP POLICY IF EXISTS "Products readable by all" ON products;
CREATE POLICY "Products readable by all" ON products FOR SELECT USING (true);

DROP POLICY IF EXISTS "Products insertable by authenticated" ON products;
CREATE POLICY "Products insertable by authenticated" ON products FOR INSERT WITH CHECK (auth.role() = 'authenticated');

DROP POLICY IF EXISTS "Products updatable by authenticated" ON products;
CREATE POLICY "Products updatable by authenticated" ON products FOR UPDATE USING (auth.role() = 'authenticated');

DROP POLICY IF EXISTS "Products deletable by authenticated" ON products;
CREATE POLICY "Products deletable by authenticated" ON products FOR DELETE USING (auth.role() = 'authenticated');

-- Product orders: users see own, admins see all
DROP POLICY IF EXISTS "Product orders insertable by authenticated" ON product_orders;
CREATE POLICY "Product orders insertable by authenticated" ON product_orders FOR INSERT WITH CHECK (auth.role() = 'authenticated');

DROP POLICY IF EXISTS "Product orders selectable by owner or admin" ON product_orders;
CREATE POLICY "Product orders selectable by owner or admin" ON product_orders FOR SELECT USING (
  auth.role() = 'authenticated' AND (user_id = auth.uid() OR EXISTS (
    SELECT 1 FROM users WHERE users.id = auth.uid() AND users.role = 'admin'
  ))
);

DROP POLICY IF EXISTS "Product orders updatable by authenticated" ON product_orders;
CREATE POLICY "Product orders updatable by authenticated" ON product_orders FOR UPDATE USING (auth.role() = 'authenticated');

-- Product order items
DROP POLICY IF EXISTS "Product order items selectable by order owner or admin" ON product_order_items;
CREATE POLICY "Product order items selectable by order owner or admin" ON product_order_items FOR SELECT USING (
  EXISTS (
    SELECT 1 FROM product_orders WHERE product_orders.id = order_id AND (
      product_orders.user_id = auth.uid() OR EXISTS (
        SELECT 1 FROM users WHERE users.id = auth.uid() AND users.role = 'admin'
      )
    )
  )
);

DROP POLICY IF EXISTS "Product order items insertable by authenticated" ON product_order_items;
CREATE POLICY "Product order items insertable by authenticated" ON product_order_items FOR INSERT WITH CHECK (auth.role() = 'authenticated');

-- Helper function to get current user role
CREATE OR REPLACE FUNCTION get_current_user_role()
RETURNS TEXT AS $$
BEGIN
  RETURN (SELECT role FROM users WHERE id = auth.uid());
END;
$$ LANGUAGE plpgsql STABLE;
