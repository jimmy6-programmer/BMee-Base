const https = require('https');

const sql = `ALTER TABLE bookings
ADD COLUMN IF NOT EXISTS applied_discount NUMERIC DEFAULT 0,
ADD COLUMN IF NOT EXISTS applied_discount_source TEXT,
ADD COLUMN IF NOT EXISTS applied_promo_code TEXT;`;

const body = JSON.stringify({ query: sql });

const options = {
  hostname: 'gyvrgmpwaebbbcmvvhix.supabase.co',
  path: '/rest/v1/rpc/execute_sql',
  method: 'POST',
  headers: {
    'Content-Type': 'application/json',
    'apikey': 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imd5dnJnbXB3YWViYmJjbXZ2aGl4Iiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc3NzI4MDI5NiwiZXhwIjoyMDkyODU2Mjk2fQ.ynCAJPhtps8-lj2AdK3UAUkWmSkCauix_ozLiwa_0RI',
    'Authorization': 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imd5dnJnbXB3YWViYmJjbXZ2aGl4Iiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc3NzI4MDI5NiwiZXhwIjoyMDkyODU2Mjk2fQ.ynCAJPhtps8-lj2AdK3UAUkWmSkCauix_ozLiwa_0RI'
  }
};

const req = https.request(options, (res) => {
  let d = '';
  res.on('data', (c) => d += c);
  res.on('end', () => console.log(d));
});

req.on('error', (e) => console.error(e));
req.write(body);
req.end();
