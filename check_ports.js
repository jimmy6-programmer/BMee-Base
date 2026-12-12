const net = require('net');

const targets = [
  { host: 'aws-0-us-west-2.pooler.supabase.com', port: 5432, label: 'POOLER :5432' },
  { host: 'aws-0-us-west-2.pooler.supabase.com', port: 6543, label: 'POOLER :6543 (transaction mode)' },
  { host: 'gyvrgmpwaebbbcmvvhix.supabase.co',   port: 5432, label: 'DIRECT :5432' },
];

async function probe(t) {
  return new Promise((resolve) => {
    const socket = net.createConnection({ host: t.host, port: t.port, timeout: 5000 },
    () => { console.log(`[OPEN]  ${t.label}`); socket.destroy(); resolve('open'); });
    socket.on('timeout',  () => { console.log(`[TIMEOUT] ${t.label}`); socket.destroy(); resolve('timeout'); });
    socket.on('error',    (err) => { console.log(`[ERR]   ${t.label}: ${err.code}`); resolve('error'); });
    socket.on('close',    (hadErr) => { if (!hadErr) resolve('open'); else console.log(`[CLOSED] ${t.label}`); });
  });
}

(async () => {
  for (const t of targets) await probe(t);
})();
