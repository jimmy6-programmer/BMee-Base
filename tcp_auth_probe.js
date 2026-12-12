const {Client} = require('pg');
const net = require('net');

// ── Manual auth probe ──────────────────────────────────────────────────────────
// Send SSLRequest → get 'S' → create tls.TLSSocket via proper SSL callback
function probeAuth() {
  return new Promise((resolve, reject) => {
    const raw = net.createConnection({ host: 'aws-0-us-west-2.pooler.supabase.com', port: 5432 }, () => {
      // SSLRequest
      const sslReq = Buffer.alloc(8);
      sslReq.writeUInt32BE(8, 0);
      sslReq.writeUInt32BE(80877103, 4);
      raw.write(sslReq);
      raw.setNoDelay();
    });

    raw.on('error', reject);
    raw.once('data', (d) => {
      if (d[0] === 0x53) {
        console.log('[SSL] Pooler says S — upgrading via tls.connect({ socket: raw })...');
        raw.removeAllListeners('data');
        // Upgrade via proper callback (no events needed, callback = secureConnect notification)
        const tlsSock = require('tls').connect(
          { socket: raw, rejectUnauthorized: false, servername: 'aws-0-us-west-2.pooler.supabase.com' },
          () => {
            console.log('[TLS] secureConnect — sending StartupMessage');
            // Send Startup
            const body  = Buffer.concat([Buffer.from('user\0postgres.gyvrgmpwaebbbcmvvhix\0database\0postgres\0', 'latin1')]);
            const len   = Buffer.alloc(4);   len.writeUInt32BE(Buffer.byteLength(body) + 4 + 4, 0);
            const proto = Buffer.alloc(4);  proto.writeUInt32BE(196608);
            const start = Buffer.concat([len, proto, body, Buffer.alloc(1, 0)]);
            tlsSock.write(start);
            tlsSock.once('data', (auth) => {
              const type = String.fromCharCode(auth[0]);
              console.log('[AUTH] Message:', type, auth.length, 'bytes');
              if (type === 'R') {
                const code = auth.readUInt32BE(4);
                console.log('[AUTH] code:', code, code === 3 ? '→ CleartextPassword' : code === 0 ? '→ Trust' : '→ other');
                tlsSock.destroy();
                raw.destroy();
                resolve({ ok: true, authCode: code });
              } else {
                console.log('[AUTH] unexpected type, hex:', auth.toString('hex'));
                tlsSock.destroy(); raw.destroy();
                resolve({ ok: false, raw: auth });
              }
            });
          }
        );
        tlsSock.on('error', (e) => { console.log('[TLS socket err]', e.message); raw.destroy(); reject(e); });
        tlsSock.on('timeout', () => { tlsSock.destroy(); reject(new Error('TLS timeout')); });
      } else {
        console.log('[!] SSL=' + String.fromCharCode(d[0]));
        raw.destroy();
        reject(new Error('SSL not available'));
      }
    });
    raw.on('error', reject);
    raw.setTimeout(4000, () => { raw.destroy(); reject(new Error('TCP timeout')); });
  });
}

probeAuth().then(r => {
  console.log('\nRESULT:', JSON.stringify(r));
  process.exit(r.ok && r.authCode === 3 ? 0 : 1);
}).catch(e => { console.log('FATAL:', e.message); process.exit(1); });
