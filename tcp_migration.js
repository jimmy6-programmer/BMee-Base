const net = require('net');
const tls = require('tls');

const POOLER = 'aws-0-us-west-2.pooler.supabase.com';
const PORT   = 5432;
const USER   = 'postgres.gyvrgmpwaebbbcmvvhix';
const PASS   = 'ynCAJPhtps8-lj2AdK3UAUkWmSkCauix_ozLiwa_0RI';
const DB     = 'postgres';

const DDL = `
  ALTER TABLE bookings
    ADD COLUMN IF NOT EXISTS applied_discount_source TEXT,
    ADD COLUMN IF NOT EXISTS applied_promo_code      TEXT;
  ALTER TABLE bookings
    DROP COLUMN IF EXISTS promo_code_used;
  SELECT column_name, data_type, is_nullable
  FROM   information_schema.columns
  WHERE  table_name = 'bookings'
    AND  column_name IN ('applied_discount_source', 'applied_promo_code')
  ORDER  BY column_name;
`;

function mkStartup({ sni, ext_id }) {
  const parts = [
    Buffer.from('user\0' + USER + '\0',   'latin1'),
    Buffer.from('database\0' + DB + '\0', 'latin1'),
  ];
  if (sni)    parts.push(Buffer.from('sni_hostname\0' + sni + '\0', 'latin1'));
  if (ext_id) parts.push(Buffer.from('external_id\0' + ext_id + '\0', 'latin1'));
  const body = Buffer.concat(parts);
  const len  = Buffer.alloc(4);
  len.writeUInt32BE(4 + Buffer.byteLength(body) + 4, 0);
  const proto = Buffer.alloc(4);
  proto.writeUInt32BE(196608);
  return Buffer.concat([len, proto, body, Buffer.alloc(1, 0)]);
}
function mkPwd(pass) {
  const pw  = Buffer.from(pass + '\0', 'latin1');
  const pkt = Buffer.alloc(4 + pw.length + 4);
  pkt.writeUInt32BE(pw.length + 4, 0);
  pkt.writeUInt32BE(3, 4);
  pw.copy(pkt, 8 + 4);
  return pkt;
}
function mkQuery(sql) {
  const body = Buffer.from('Q\0' + sql + '\0', 'latin1');
  const pkt  = Buffer.alloc(4 + body.length);
  pkt.writeUInt32BE(body.length, 0);
  body.copy(pkt, 4);
  return pkt;
}

// ── Single connection pipeline: TCP → SSL 'S' → TLS → Postgres ─────────────────
async function tryConnect(label, { sni, ext_id }) {
  return new Promise((resolve) => {
    const raw = net.createConnection({ host: POOLER, port: PORT }, () => {
      raw.setNoDelay();
      // SSLRequest
      const req = Buffer.alloc(8);
      req.writeUInt32BE(8, 0);
      req.writeUInt32BE(80877103, 4);
      raw.write(req);
    });

    let sslOk = false;

    raw.once('data', (d) => {
      if (d[0] === 0x53) {
        sslOk = true;
        // Wait a bit for pooler to drain, then STARTTLS
        setTimeout(() => {
          raw.removeAllListeners();
          raw.pause();
          const TLS = tls.connect({
            socket: raw,
            rejectUnauthorized: false,
            servername: POOLER,
          });
          TLS.once('secureConnect', () => runPostgres(TLS, label, resolve));
          TLS.once('error', (e)  => { console.log('[TLS_ERR ' + label + ']', e.message); resolve(); });
          TLS.setTimeout(5000, () => { TLS.destroy(); resolve(); });
        }, 200);
      } else {
        console.log('[SSL_DECLINED ' + label + '] 0x' + d[0].toString(16));
        raw.destroy();
        resolve();
      }
    });

    raw.on('error', (e) => { console.log('[TCP_ERR ' + label + ']', e.message); resolve(); });
    raw.setTimeout(5000, () => { if (!sslOk) { raw.destroy(); console.log('[TCP_TO   ' + label + ']'); resolve(); }});
    setTimeout(() => { if (raw && !raw.destroyed) { raw.destroy(); console.log('[G_TO     ' + label + ']'); resolve(); }}, 8000);
  });
}

function runPostgres(tlsSock, label, done) {
  console.log('[TLS_OK ' + label + ']');
  tlsSock.write(mkStartup({ sni: null, ext_id: null }));

  const msgs = [];
  tlsSock.on('data', (d) => {
    msgs.push(d);
    const buf = Buffer.concat(msgs);
    if (d[0] === 0x5a || buf.length > 400) { // Z = ReadyForQuery
      const text = buf.toString('latin1').replace(/[\x00-\x1f\x7f-\xff]/g, c => c === '\n' ? '\n' : (c.charCodeAt(0) < 128 ? String.fromCharCode(c.charCodeAt(0)) : '<0x' + c.charCodeAt(0).toString(16) + '>'));
      console.log('[' + label + ']', text.split('\n').filter(l => l.trim()).join(' | ').substring(0, 150));
      tlsSock.destroy();
      done();
    }
  });
  tlsSock.setTimeout(4000, () => { tlsSock.destroy(); done(); });
}

// ── Run variants (baseline + 6 guc_param variants) ─────────────────────────────
(async () => {
  const variants = [
    { label: 'baseline              (empty SNI/EXT)',
      sni: undefined, ext_id: undefined },
    { label: 'guc snihostname=pFQDN',
      sni: 'gyvrgmpwaebbbcmvvhix.pooler.supabase.com' },
    { label: 'guc snihostname=host',
      sni: POOLER },
    { label: 'guc externalid=FQDN',
      ext_id: 'gyvrgmpwaebbbcmvvhix' },
    { label: 'guc externalid=host',
      ext_id: POOLER },
    { label: 'guc externalid=null  sni=pFQDN',
      ext_id: null, sni: 'gyvrgmpwaebbbcmvvhix.pooler.supabase.com' },
    { label: 'guc both=host',
      ext_id: POOLER, sni: POOLER },
  ];

  for (const v of variants) {
    await tryConnect(v.label, { sni: v.sni, ext_id: v.ext_id });
    await new Promise(r => setTimeout(r, 500)); // gap between attempts
  }

  setTimeout(() => process.exit(0), 2000);
})().catch(e => { console.error(e); });
