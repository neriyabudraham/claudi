// A stand-in for Claude, only for trying the app: it answers like the Messages API, on this computer, and nobody's account is needed.
// It asks for the hand that opens Notepad and writes in it, and once that hand has reported back it says one sentence.
//   node mind.mjs <port>
import { createServer } from 'node:http';

export const SAYS = 'כתבתי בפנקס הרשימות.';
const STEPS = { steps: [{ do: 'open', app: 'notepad' }, { do: 'type', text: 'שלום מקלודי' }] };

/** What came back from the hand, if the last message carries it. */
function report(messages) {
  const last = messages?.at(-1)?.content;
  const back = Array.isArray(last) ? last.find((x) => x.type === 'tool_result') : null;
  if (!back) return null;
  const words = Array.isArray(back.content) ? back.content.map((x) => x.text ?? '').join(' ') : String(back.content ?? '');
  return { bad: back.is_error === true, words };
}

/** One answer, in the pieces the real service sends. */
function events(q) {
  const warm = JSON.stringify(q.messages?.at(-1)?.content ?? '').includes('(warm-up');
  const hand = warm ? null : (q.tools ?? []).map((t) => t.name).find((n) => n.endsWith('__act')), back = report(q.messages);
  const id = `msg_${Date.now().toString(36)}`, out = [];
  const usage = { input_tokens: 1000, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 1 };
  out.push({ type: 'message_start', message: { id, type: 'message', role: 'assistant', model: q.model, content: [], stop_reason: null, stop_sequence: null, usage } });
  const use = hand && !back;
  if (use) {
    const written = JSON.stringify(STEPS), half = written.length >> 1;
    out.push({ type: 'content_block_start', index: 0, content_block: { type: 'tool_use', id: `toolu_${Date.now().toString(36)}`, name: hand, input: {} } });
    for (const piece of [written.slice(0, half), written.slice(half)]) out.push({ type: 'content_block_delta', index: 0, delta: { type: 'input_json_delta', partial_json: piece } });
  } else {
    out.push({ type: 'content_block_start', index: 0, content_block: { type: 'text', text: '' } });
    for (const piece of warm ? ['ok'] : back?.bad ? ['לא ', 'הצלחתי.'] : SAYS.split(/(?<= )/)) out.push({ type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text: piece } });
  }
  out.push({ type: 'content_block_stop', index: 0 });
  out.push({ type: 'message_delta', delta: { stop_reason: use ? 'tool_use' : 'end_turn', stop_sequence: null }, usage: { output_tokens: 20 } });
  out.push({ type: 'message_stop' });
  return out;
}

/** The same answer in one piece, for a request that does not ask for a stream. */
function whole(q) {
  const all = events(q), m = all[0].message, start = all[1].content_block, bits = all.filter((e) => e.type === 'content_block_delta').map((e) => e.delta.text ?? e.delta.partial_json).join('');
  return { ...m, content: [start.type === 'text' ? { type: 'text', text: bits } : { ...start, input: JSON.parse(bits) }], stop_reason: all.at(-2).delta.stop_reason };
}

createServer((req, res) => {
  let body = '';
  req.on('data', (d) => { body += d; });
  req.on('end', () => {
    const path = req.url.split('?')[0], json = (code, o) => { res.writeHead(code, { 'content-type': 'application/json' }); res.end(JSON.stringify(o)); };
    let q = {}; try { q = JSON.parse(body || '{}'); } catch { return json(400, { type: 'error', error: { type: 'invalid_request_error', message: 'not json' } }); }
    const back = report(q.messages);
    console.log(`${req.method} ${path} ${q.model ?? ''} tools ${(q.tools ?? []).length}${back ? ` the hand says${back.bad ? ' NO' : ''}: ${back.words.replace(/\s+/g, ' ').slice(0, 160)}` : ''}`);
    if (path.endsWith('/count_tokens')) return json(200, { input_tokens: 1000 });
    if (req.method !== 'POST' || !path.endsWith('/messages')) return json(404, { type: 'error', error: { type: 'not_found_error', message: 'not here' } });
    if (!q.stream) return json(200, whole(q));
    res.writeHead(200, { 'content-type': 'text/event-stream', 'cache-control': 'no-cache' });
    for (const e of events(q)) res.write(`event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`);
    res.end();
  });
}).listen(Number(process.argv[2] ?? 0), '127.0.0.1', function up() { console.log(`MIND ${this.address().port}`); });
