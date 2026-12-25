// The files of one folder, for this computer only: node serve.mjs <folder> <port>
import { createServer } from 'node:http';
import { readFileSync } from 'node:fs';
import { basename, join } from 'node:path';
createServer((q, r) => { try { const b = readFileSync(join(process.argv[2], basename(q.url))); r.writeHead(200, { 'content-length': b.length }); r.end(b); } catch { r.writeHead(404); r.end(); } }).listen(+process.argv[3], '127.0.0.1');
