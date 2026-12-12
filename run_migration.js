const { createClient } = require('@supabase/supabase-js');

const supabase = createClient(
  'https://gyvrgmpwaebbbcmvvhix.supabase.co',
  'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imd5dnJnbXB3YWViYmJjbXZ2aGl4Iiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc3NzI4MDI5NiwiZXhwIjoyMDkyODU2Mjk2fQ.ynCAJPhtps8-lj2AdK3UAUkWmSkCauix_ozLiwa_0RI',
  { isAdmin: true }  // service_role key → isAdmin bypasses RLS
);

// ── Attempt 1: direct table INSERT with targeted error inspection ──────────────
const should_exist = {
  user_id: '333e1610-b2c4-4c05-9889-1fbe07c88c85',
  service_id: 'a6543fa5-03e1-4108-bbd2-042ca50dc9fb',
  provider_service_id: '885998e4-9fec-449e-a795-dafd0b9e022b',
  booking_date: '2099-01-01',
  booking_time: '00:00:00',
  status: 'confirmed',
  total_price: 100.0,
  booked_price: 100.0,
  applied_discount: 0.0,
  applied_discount_source: 'test_migration_via_insert',
  applied_promo_code: 'TEST_MIGRATION_VIA_INSERT',
  final_price: 100.0,
  provider_name_snapshot: 'MIGRATION_TEST',
  service_name_snapshot: 'MIGRATION_TEST',
};

(async () => {
  // Attempt 1
  console.log('[1] INSERT with new columns');
  const r = await supabase.from('bookings').insert([should_exist]);
  console.log('  Success:', r.error === null);
  if (r.error) {
    console.log('  Error:', r.error.message, r.error.details);
    console.log('  code:', r.error.code);
    console.log('  hint:', r.error.hint);
  } else {
    console.log('  Inserted row, new columns accepted!');
    process.exit(0);
  }

  // If INSERT fails on applied_promo_code but succeeded on applied_discount_source
  // that means applied_discount_source exists but applied_promo_code doesn't

  // Attempt 2: PATCH existing booking (SQL-less, just check acceptance)
  console.log('\n[2] Checking applied_promo_code via INSERT mock response');
  const r2 = await supabase.from('bookings').insert([{
    user_id: '333e1610-b2c4-4c05-9889-1fbe07c88c85',
    service_id: 'a6543fa5-03e1-4108-bbd2-042ca50dc9fb',
    provider_service_id: '885998e4-9fec-449e-a795-dafd0b9e022b',
    booking_date: '2099-01-01',
    booking_time: '00:00:00',
    status: 'confirmed',
    total_price: 100.0,
    booked_price: 100.0,
    applied_discount: 0.0,
    final_price: 100.0,
    provider_name_snapshot: 'TEST2',
    service_name_snapshot: 'TEST2',
  }]);

  // Attempt 3: Hack — find the booking table's AS definition in postgREST cache
  // and rebuild with our columns
  const r3 = await supabase.from('bookings')
    .select('*')
    .eq('id', '43b9cc3a-4141-46ef-bee6-c6f08ae1740c')
    .single();
  if (r3.data) {
    console.log('\n[3] Booking columns that PostgREST knows about (sorted):');
    Object.keys(r3.data).sort().forEach(k => console.log(' ', k));
  }

  // Attempt 4: Use postgREST "Prefer: return=representation" to see full row
  const r4 = await supabase.from('bookings')
    .insert([{
      user_id: '333e1610-b2c4-4c05-9889-1fbe07c88c85',
      service_id: 'a6543fa5-03e1-4108-bbd2-042ca50dc9fb',
      provider_service_id: '885998e4-9fec-449e-a795-dafd0b9e022b',
      booking_date: '2099-01-01',
      booking_time: '00:00:00',
      status: 'confirmed',
      total_price: 100.0,
      booked_price: 100.0,
      applied_discount: 0.0,
      final_price: 100.0,
      provider_name_snapshot: 'TEST3',
      service_name_snapshot: 'TEST3',
    }]);
})().catch(e => console.error('FATAL:', e));
