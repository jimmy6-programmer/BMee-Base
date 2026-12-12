const SUPABASE_URL = 'https://gyvrgmpwaebbbcmvvhix.supabase.co';
const KEY = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imd5dnJnbXB3YWViYmJjbXZ2aGl4Iiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc3NzI4MDI5NiwiZXhwIjoyMDkyODU2Mjk2fQ.ynCAJPhtps8-lj2AdK3UAUkWmSkCauix_ozLiwa_0RI';

(async () => {
  const r = await fetch(SUPABASE_URL + '/rest/v1/bookings?id=eq.43b9cc3a-4141-46ef-bee6-c6f08ae1740c', {
    headers: { 'apikey': KEY, 'Authorization': 'Bearer ' + KEY }
  });
  const data = await r.json();
  console.log('Status:', r.status);
  if (data.length > 0) {
    console.log('Keys:', Object.keys(data[0]));
    console.log('Row:', JSON.stringify(data[0], null, 2));
  } else {
    console.log('Empty:', JSON.stringify(data));
  }
})().catch(e => console.error(e));
