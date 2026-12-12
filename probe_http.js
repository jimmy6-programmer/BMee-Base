const net = require('net');

const POOLER = 'aws-0-us-west-2.pooler.supabase.com';

async function probe(port, label) {
  return new Promise((res) => {
    const s = net.createConnection({ host: POOLER, port }, () => {
      console.log('[OPEN] ' + label + ' → sending HTTP GET');
      const req = 'GET / HTTP/1.1\r\nHost: ' + POOLER + '\r\nConnection: close\r\n\r\n';
      s.write(req);
    });
    const chunks = [];
    s.on('data', (d) => chunks.push(d));
    s.on('end', () => {
      const body = Buffer.concat(chunks).toString();
      console.log('[RESP] ' + label + ':', body.substring(0, 200));
      res();
    });
    s.on('error', (e) => { console.log('[FAIL] ' + label + ':', e.message); res(); });
    s.setTimeout(3000, () => { s.destroy(); console.log('[TO] ' + label); res(); });
  });
}

(async () => {
  await probe(5432,  ':5432');
  await probe(6543,  ':6543');
  await probe(5431,  ':5431');
  await probe(4444,  ':4444');
  await probe(8443,  ':8443');
  await probe(3000,  ':3000');
  await probe(8080,  ':8080');
  await probe(80,    ':80');
  await probe(443,   ':443');
})().catch(e => console.error(e));
