const { createClient } = require('@supabase/supabase-js');

const c = createClient(
  'https://gyvrgmpwaebbbcmvvhix.supabase.co',
  'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imd5dnJnbXB3YWViYmJjbXZ2aGl4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzcyODAyOTYsImV4cCI6MjA5Mjg1NjI5Nn0.LKPGexEqjQ8t_jk-LycyJH2FSChDYovkOEcH4ULpp_k',
);

// List all bookings to find any valid UUID
c.from('bookings').select('id, provider_service_id, service_id').limit(5).then((r) => {
  console.log('Bookings in DB:', r.data.length);
  if (r.data.length > 0) {
    console.log('First booking id:', r.data[0].id);
    console.log('provider_service_id:', r.data[0].provider_service_id);
    console.log('service_id:', r.data[0].service_id);
  }
  if (r.data.length > 1) {
    console.log('Second booking id:', r.data[1].id);
  }
  if (r.data.length === 0) {
    console.log('No bookings exist — the DB may be empty or this is a new deployment');
  }
}).catch(e => console.log('Caught:', e.message));
