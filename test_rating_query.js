const { createClient } = require('@supabase/supabase-js');

const cAdmin = createClient(
  'https://gyvrgmpwaebbbcmvvhix.supabase.co',
  'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imd5dnJnbXB3YWViYmJjbXZ2aGl4Iiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc3NzI4MDI5NiwiZXhwIjoyMDkyODU2Mjk2fQ.ynCAJPhtps8-lj2AdK3UAUkWmSkCauix_ozLiwa_0RI',
  { auth: { autoRefreshToken: false, persistSession: false } }
);

async function run() {
  // Find existing valid user id
  const users = await cAdmin.from('users').select('id').limit(5);
  if (users.error) { console.log('users error:', users.error.message); return; }
  const userId = users.data[0]?.id;
  console.log('UserId:', userId);
  if (!userId) { console.log('No users — need to insert one first'); return; }

  const sps = await cAdmin.from('service_provider_services').select('id, provider_id, service_id').eq('service_id', 'dadf0b07-45c9-4a56-ad92-90b2c653b7ee');
  const spsId = sps.data[0].id, provId = sps.data[0].provider_id;

  const now = new Date().toISOString().split('T')[0];
  const ins = await cAdmin.from('bookings').insert({
    user_id: userId,
    service_id: 'dadf0b07-45c9-4a56-ad92-90b2c653b7ee',
    provider_service_id: spsId,
    booking_date: now,
    booking_time: '10:00:00',
    notes: 'FK test booking',
    total_price: 4000,
    booked_price: 5000,
    applied_discount: 0,
    final_price: 4000,
    provider_name_snapshot: 'Test Provider',
    service_name_snapshot: 'Test Service',
    status: 'confirmed',
  }).select().single();
  if (ins.error) { console.log('Insert error:', ins.error.message); return; }
  const testBid = ins.data.id;
  console.log('Test booking id:', testBid);

  const tests = [
    ['Current rating (direct)', 'id, services(title), service_providers(business_name)'],
    ['Nested SPS→SP', 'id, services(title), service_providers:provider_service_id(service_providers(business_name, image_url))'],
    ['Nested SPS→SP (services also aliased)', 'id, services:service_id(title), service_providers:provider_service_id(service_providers(business_name, image_url))'],
  ];
  for (const [label, cols] of tests) {
    const r = await cAdmin.from('bookings').select(cols).eq('id', testBid).single();
    console.log(`\n--- ${label} ---`);
    console.log('Error?:', r.error?.message || 'none');
    if (!r.error) console.log('service_providers:', JSON.stringify(r.data.service_providers));
  }

  await cAdmin.from('bookings').delete().eq('id', testBid);
  console.log('\nCleaned up.');
}
run().catch(e => console.error('Unhandled:', e.message));
