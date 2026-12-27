// hands.mjs <Claudi's executable>: speaks to `Claudi --hands` the way the Claude app does, line by line, with Claudi itself open. Ends with 1 when an answer is missing or wrong.
import { spawn } from 'node:child_process';
import { createInterface } from 'node:readline';
const p = spawn(process.argv[2], ['--hands'], { stdio: ['pipe', 'pipe', 'inherit'] }), waits = new Map();
let n = 0, bad = 0;
const ok = (c, s) => { console.log(`${c ? 'ok  ' : 'BAD '} ${s}`); if (!c) bad++; };
createInterface({ input: p.stdout }).on('line', l => { let j; try { j = JSON.parse(l); } catch { return ok(false, 'a line that is not JSON: ' + l.slice(0, 200)); } waits.get(j.id)?.(j); waits.delete(j.id); });
const say = j => p.stdin.write(JSON.stringify({ jsonrpc: '2.0', ...j }) + '\n');
const ask = (method, params) => new Promise(done => { const id = ++n; waits.set(id, done); setTimeout(() => { if (waits.delete(id)) done({ late: true }); }, 45000).unref(); say({ id, method, params }); });

const a = await ask('initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'try', version: '1' } });
ok(a.result?.serverInfo?.name?.startsWith('claudi'), 'it says who it is' + (a.result ? '' : ': ' + JSON.stringify(a)));
ok(/hands and eyes/.test(a.result?.instructions ?? ''), 'it says how to work with it');
say({ method: 'notifications/initialized' });
const tools = (await ask('tools/list', {})).result?.tools ?? [], names = tools.map(t => t.name);
ok(['act', 'look', 'page', 'shell'].every(t => names.includes(t)), 'the tools: ' + names.join(', '));
ok(!names.includes('delegate'), 'only the tools that are for it');
ok(tools.every(t => t.annotations?.readOnlyHint === ['look', 'find_page', 'tools'].includes(t.name)), 'a tool that changes something does not say it only reads');
const [one, two] = await Promise.all([ask('tools/call', { name: 'shell', arguments: { command: 'echo first; sleep 1', title: 'a try' } }), ask('tools/call', { name: 'shell', arguments: { command: 'echo second', title: 'a try' } })]);
const text = r => r.result?.content?.map(c => c.text ?? '').join(' ') ?? JSON.stringify(r);
ok(text(one).includes('first') && text(two).includes('second'), 'two calls at once, each with its own answer: ' + (text(one) + ' | ' + text(two)).replace(/\s+/g, ' ').slice(0, 200));
ok((await ask('tools/call', { name: 'nonsense', arguments: {} })).result?.isError === true, 'an unknown tool is refused');
const t = Date.now(); p.stdin.end();
const code = await new Promise(d => { p.on('exit', d); setTimeout(() => d('still open'), 8000).unref(); });
ok(code === 0, `it closes together with Claude: ${code}, ${Date.now() - t} ms`);
if (code === 'still open') p.kill();
console.log(bad ? `HANDS ${bad} bad` : 'HANDS all good'); process.exit(bad ? 1 : 0);
