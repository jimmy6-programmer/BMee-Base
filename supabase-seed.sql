-- Database seeding script for Supabase
-- Run this in the Supabase SQL editor or as a migration

-- Create sample users first (if they don't exist)
INSERT INTO users (id, email, full_name, role) VALUES
('11111111-1111-1111-1111-111111111111', 'aisha@example.com', 'Aisha Johnson', 'provider'),
('22222222-2222-2222-2222-222222222222', 'relax@example.com', 'Maria Santos', 'provider'),
('33333333-3333-3333-3333-333333333333', 'glam@example.com', 'Sophia Rodriguez', 'provider')
ON CONFLICT (id) DO NOTHING;

-- Insert sample services
INSERT INTO services (title, description, category, duration_minutes, is_active) VALUES
('Swedish Full Body Massage', 'Relaxing massage to relieve stress and tension', 'massage', 90, true),
('Deep Tissue Massage', 'Targeted massage for muscle knots and pain relief', 'massage', 90, true),
('Knotless Box Braids', 'Medium length knotless box braids', 'hair', 300, true),
('Glam Party Makeup', 'Full face makeup with lashes and contouring', 'makeup', 75, true),
('Gel Manicure + Nail Art', 'Gel nails with beautiful design', 'nails', 60, true),
('Luxury Spa Package', 'Sauna + Body Scrub + Massage', 'spa', 180, true)
ON CONFLICT DO NOTHING;

-- Insert sample service providers
INSERT INTO service_providers (user_id, business_name, description, category, country, is_verified) VALUES
('11111111-1111-1111-1111-111111111111', 'Aisha Beauty Studio', 'Professional beauty services', 'hair', 'RW', true),
('22222222-2222-2222-2222-222222222222', 'Relax Haven Spa', 'Luxury spa and wellness', 'spa', 'RW', true),
('33333333-3333-3333-3333-333333333333', 'Glam by Sophia', 'Makeup and beauty services', 'makeup', 'CM', true)
ON CONFLICT DO NOTHING;

-- Insert provider-service relationships with custom pricing
INSERT INTO service_provider_services (service_id, provider_id, currency, price, is_available) VALUES
-- Aisha Beauty Studio services
((SELECT id FROM services WHERE title = 'Swedish Full Body Massage'), (SELECT id FROM service_providers WHERE business_name = 'Aisha Beauty Studio'), 'RWF', 4500, true),
((SELECT id FROM services WHERE title = 'Deep Tissue Massage'), (SELECT id FROM service_providers WHERE business_name = 'Aisha Beauty Studio'), 'RWF', 5500, true),
((SELECT id FROM services WHERE title = 'Knotless Box Braids'), (SELECT id FROM service_providers WHERE business_name = 'Aisha Beauty Studio'), 'RWF', 6500, true),

-- Relax Haven Spa services
((SELECT id FROM services WHERE title = 'Swedish Full Body Massage'), (SELECT id FROM service_providers WHERE business_name = 'Relax Haven Spa'), 'RWF', 4800, true),
((SELECT id FROM services WHERE title = 'Deep Tissue Massage'), (SELECT id FROM service_providers WHERE business_name = 'Relax Haven Spa'), 'RWF', 5800, true),
((SELECT id FROM services WHERE title = 'Luxury Spa Package'), (SELECT id FROM service_providers WHERE business_name = 'Relax Haven Spa'), 'RWF', 8500, true),

-- Glam by Sophia services
((SELECT id FROM services WHERE title = 'Glam Party Makeup'), (SELECT id FROM service_providers WHERE business_name = 'Glam by Sophia'), 'RWF', 5500, true),
((SELECT id FROM services WHERE title = 'Gel Manicure + Nail Art'), (SELECT id FROM service_providers WHERE business_name = 'Glam by Sophia'), 'RWF', 3500, true)
ON CONFLICT DO NOTHING;

-- Add some discounts
INSERT INTO service_provider_services (service_id, provider_id, currency, price, discount_type, discount_value, promo_code, start_date, end_date, is_discount_active, is_available) VALUES
((SELECT id FROM services WHERE title = 'Deep Tissue Massage'), (SELECT id FROM service_providers WHERE business_name = 'Aisha Beauty Studio'), 'RWF', 5500, 'percentage', 10, 'AISHA10', '2024-01-01', '2024-12-31', true, true),
((SELECT id FROM services WHERE title = 'Luxury Spa Package'), (SELECT id FROM service_providers WHERE business_name = 'Relax Haven Spa'), 'RWF', 8500, 'fixed_amount', 500, 'SPA500', '2024-01-01', '2024-12-31', true, true)
ON CONFLICT DO NOTHING;