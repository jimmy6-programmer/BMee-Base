const https = require('https');
const fs = require('fs');

const sql = fs.readFileSync(0, 'utf8');
const key = fs.readFileSync(__dirname + '/.env_service_role.txt', 'utf8').trim();

const body = JSON.stringify({ query: sql });

const options = {
  hostname: 'gyvrgmpwaebbbcmvvhix.supabase.co',
  path: '/rest/v1/rpc/execute_sql',
  method: 'POST',
  headers: {
    'Content-Type': 'application/json',
    'apikey': key,
    'Authorization': `Bearer ${key}`
  }
};

const req = https.request(options, (res) => {
  let d = '';
  res.on('data', (c) => d += c);
  res.on('end', () => {
    console.log('Status:', res.statusCode);
    console.log(d);
  });
});

req.on('error', (e) => console.error(e));
req.write(body);
req.end();
