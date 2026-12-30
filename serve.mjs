import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createReadStream, existsSync, statSync } from 'node:fs';

const root = path.dirname(fileURLToPath(import.meta.url));
const host = '0.0.0.0';
const port = Number(process.env.SCHOOL_HUB_PORT || 4174);
const allowed = new Set([
  '/index.html', '/login.html', '/admin-setup.html', '/family.html',
  '/results.html', '/content.html', '/public.html', '/office-workflows.html',
  '/staff-workflows.html', '/supabase/config.js'
]);
const types = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8'
};

function handle(request, response) {
  let pathname;
  try {
    pathname = decodeURIComponent(new URL(request.url, `http://${host}`).pathname);
  } catch {
    response.writeHead(400).end('Bad request');
    return;
  }
  if (pathname === '/') pathname = '/index.html';
  if (!allowed.has(pathname)) {
    response.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' }).end('Not found');
    return;
  }
  const file = path.resolve(root, `.${pathname}`);
  if (!file.startsWith(root + path.sep) || !existsSync(file) || !statSync(file).isFile()) {
    response.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' }).end('Not found');
    return;
  }
  response.writeHead(200, {
    'Content-Type': types[path.extname(file)] || 'application/octet-stream',
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff'
  });
  createReadStream(file).pipe(response);
}

http.createServer(handle).listen(port, host, () => process.stdout.write(`School Office Hub listening on port ${port}\n`));
const ipv6Server = http.createServer(handle);
ipv6Server.on('error', error => {
  if (!['EAFNOSUPPORT', 'EADDRNOTAVAIL', 'EADDRINUSE'].includes(error.code)) process.stderr.write(`${error.message}\n`);
});
ipv6Server.listen({ port, host: '::1', ipv6Only: true });
