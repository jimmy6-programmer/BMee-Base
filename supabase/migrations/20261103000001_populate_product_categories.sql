-- ============================================================
-- Migration: 2026-11-03 â€” Populate product categories with existing products
-- Safe migration that reuses existing categories when possible
-- ============================================================

-- Create some default product categories if they don't exist
INSERT INTO product_categories (name, slug, description, sort_order, status, is_active)
VALUES 
  ('Skincare', 'skincare', 'Skincare products and treatments', 1, 'active', true),
  ('Hair Care', 'hair-care', 'Hair care and styling products', 2, 'active', true),
  ('Makeup', 'makeup', 'Cosmetics and makeup products', 3, 'active', true),
  ('Body Care', 'body-care', 'Body care and wellness products', 4, 'active', true),
  ('Uncategorized', 'uncategorized', 'Products without a specific category', 999, 'active', true)
ON CONFLICT (slug) DO NOTHING;

-- For products that might have category info from 'categories' table (services categories) - but this is separate
-- Try to map based on product names/keywords where possible, otherwise assign to Uncategorized
DO \$\$
DECLARE
  uncategorized_id UUID;
BEGIN
  -- Get uncategorized category id
  SELECT id INTO uncategorized_id FROM product_categories WHERE slug = 'uncategorized' LIMIT 1;
  
  -- Assign products without category to uncategorized if they exist
  UPDATE products 
  SET category_id = uncategorized_id 
  WHERE category_id IS NULL;
  
END \$\$;
