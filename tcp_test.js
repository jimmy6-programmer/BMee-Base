const {Client} = require('pg');
const seen = new Set();

function tryConn(variant) {
  const c = new Client({
    host: 'aws-0-us-west-2.pooler.supabase.com',
    port: 5432,
    user: variant.user,
    password: variant.pass || 'ynCAJPhtps8-lj2AdK3UAUkWmSkCauix_ozLiwa_0RI',
    database: 'postgres',
    ssl: { rejectUnauthorized: false },
  });
  c.connect().then(async () => {
    console.log('CONNECTED:', variant.label);
    try {
      const r = await c.query('SELECT current_database() AS db');
      console.log('  DB:', r.rows[0].db);
    } catch(e) { console.log('  QERR:', e.message.substring(0, 60)); }
    await c.end().catch(()=>{});
  }).catch(e => {
    const msg = (e.code || '') + ' ' + e.message.substring(0, 90);
    if (!seen.has(msg)) { console.log('ERR [' + variant.label + ']', msg); seen.add(msg); }
  });
}

[
  // Try various tenant domains as SNI
  {label: 'GYV@GYV-pooler-sni',       user: 'gyvrgmpwaebbbcmvvhix@gyvrgmpwaebbbcmvvhix.pooler.supabase.com'},
  {label: 'GYV@GYV-supabase-co',      user: 'gyvrgmpwaebbbcmvvhix@gyvrgmpwaebbbcmvvhix.supabase.co'},
  // Try role-based users
  {label: 'authenticator.GYV',        user: 'authenticator.gyvrgmpwaebbbcmvvhix'},
  {label: 'supabase_admin.GYV',       user: 'supabase_admin.gyvrgmpwaebbbcmvvhix'},
  {label: 'postgrest.GYV',            user: 'postgrest.gyvrgmpwaebbbcmvvhix'},
  // Try ID format (UUID)
  {label: 'uuid-time',                user: '333e1610-b2c4-4c05-9889-1fbe07c88c85@postgres'},
  // Try external_id from pooler documentation
  {label: 'GYV@external_id',          user: 'external_id.gyvrgmpwaebbbcmvvhix'},
  // Try with postgres password via pooler standard format
  {label: 'GYV-password@GYV-sni',     user: 'gyvrgmpwaebbbcmvvhix@gyvrgmpwaebbbcmvvhix.pooler.supabase.com', pass:'ynCAJPhtps8-lj2AdK3UAUkWmSkCauix_ozLiwa_0RI'},
  // Try port 6543
].forEach(tryConn);

setTimeout(() => { console.log('--- done ---'); process.exit(0); }, 12000);
