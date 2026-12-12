const http = require('http');

const server = http.createServer((req, res) => {
  console.log('Request received:', req.method, req.url);
  res.writeHead(200, { 'Content-Type': 'application/json' });
  res.end(JSON.stringify({ message: 'Hello from simple server' }));
});

server.listen(3003, '0.0.0.0', () => {
  console.log('Simple server listening on port 3003');
});