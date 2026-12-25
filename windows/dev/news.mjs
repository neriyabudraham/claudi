// The news of a version: what every Claudi on Windows reads once a day, signed. The private key is never in this folder.
//   node news.mjs key <private.pem>                                                 makes a key, prints the public half for Core/Update.cs
//   node news.mjs sign <private.pem> <Claudi.exe> <version> <build> <address> <latest.json> [what is new]
//   node news.mjs check <public half> <latest.json> [Claudi.exe]
import { createHash, createPublicKey, generateKeyPairSync, createPrivateKey, sign, verify } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
const [, , what, ...a] = process.argv, how = 'ieee-p1363';
const half = key => { const j = createPublicKey(key).export({ format: 'jwk' }); return Buffer.concat([Buffer.from(j.x, 'base64url'), Buffer.from(j.y, 'base64url')]).toString('base64'); };
const stop = s => { console.error(s); process.exit(1); };
if (what === 'key') {
  const { privateKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' });
  writeFileSync(a[0], privateKey.export({ type: 'pkcs8', format: 'pem' }), { mode: 0o600, flag: 'wx' }); console.log(half(privateKey));
} else if (what === 'sign') {
  const [pem, exe, version, build, url, out, text = ''] = a, file = readFileSync(exe), key = createPrivateKey(readFileSync(pem));
  if (!/^\d+\.\d+$/.test(version) || !/^[1-9]\d*$/.test(build) || file.toString('latin1', 0, 2) !== 'MZ') stop('version x.y, build 1 or more, and a Windows program');
  const news = Buffer.from(JSON.stringify({ version, build: +build, url, size: file.length, sha256: createHash('sha256').update(file).digest('hex'), what: text }));
  writeFileSync(out, JSON.stringify({ news: news.toString('base64'), sign: sign('sha256', news, { key, dsaEncoding: how }).toString('base64') }) + '\n'); console.log(`NEWS_OK ${version} (${build})`);
} else if (what === 'check') {
  const [pub, path, exe] = a, raw = Buffer.from(pub, 'base64'), j = JSON.parse(readFileSync(path, 'utf8')), news = Buffer.from(j.news, 'base64');
  const key = createPublicKey({ format: 'jwk', key: { kty: 'EC', crv: 'P-256', x: raw.subarray(0, 32).toString('base64url'), y: raw.subarray(32).toString('base64url') } });
  if (!verify('sha256', news, { key, dsaEncoding: how }, Buffer.from(j.sign, 'base64'))) stop('NEWS_BAD the signature is not of this key');
  const n = JSON.parse(news); if (exe && createHash('sha256').update(readFileSync(exe)).digest('hex') !== n.sha256) stop('NEWS_BAD another file');
  console.log(`NEWS_OK ${n.version} (${n.build})`);
} else stop('key, sign or check');
