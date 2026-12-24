// A small server for the app's tests: it answers in the same shapes as the real one, knows nobody,
// keeps everything in memory and listens on this computer only. It is also the shortest description of
// what a server for this app has to answer.
//
//   node Tests/server.mjs [port]
//
//   POST /api/v1/join                 {code, kind, name}          -> {key, name}             no key needed; a code works once
//   GET  /api/v1/me                                               -> the whole picture: rules, notes, devices
//   POST /api/v1/me/rules | notes     {text}                      -> the whole picture
//   PUT  /api/v1/me/rules | notes/:id {text}                      -> the whole picture
//   DELETE /api/v1/me/rules | notes/:id, /api/v1/me/notes         -> the whole picture
//   PUT  /api/v1/me/prefs             {natural, pace}             -> the whole picture
//   GET  /api/v1/me/turns?after=N, POST {turns, after}, DELETE [/:id] -> {seq, cleared, turns, gone}
//   PUT | DELETE /api/v1/me/devices/:id                           -> the whole picture, {ok} when it was this device
//   POST /api/v1/me/invite            {other, name, she, mac}     -> {id, url, until};  GET /:id -> {state};  DELETE /:id -> {ok}
//   POST /api/v1/phone                {text, stream, now, ...}    -> text/event-stream: hi, say, card, end
import http from 'node:http'
import { randomBytes } from 'node:crypto'
import { pathToFileURL } from 'node:url'

const MINUTES = 60_000
const random = (n) => randomBytes(n).toString('base64url')
const clean = (s, most) =>
  String(s ?? '')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, most)
const words = {
  login: 'צריך להתחבר.',
  token: 'החיבור לחשבון הסתיים. מתחברים שוב וממשיכים.',
  over: 'הקישור כבר לא תקף. מבקשים קישור חדש ומנסים שוב.',
  empty: 'חסר טקסט.',
  unknown: 'זה כבר לא קיים.',
  scope: 'אין הרשאה לפעולה הזאת.',
}
class Refusal extends Error {
  constructor(status, error) {
    super(error)
    Object.assign(this, { status, error })
  }
}

let db
function fresh() {
  db = { rev: 1, n: 0, rules: [], notes: [], prefs: {}, keys: {}, invites: {}, seq: 0, cleared: 0, turns: [], gone: [] }
}
const invite = (more = {}) => {
  const code = random(24)
  db.invites[code] = { id: random(9), until: Date.now() + 10 * MINUTES, ...more }
  return code
}
const add = (what, text, by) => {
  const line = { id: (what === 'rules' ? 'r' : 'n') + ++db.n, text: clean(text, what === 'rules' ? 500 : 300), at: Date.now(), by }
  if (!line.text) throw new Refusal(400, 'empty')
  db[what].push(line)
  db.rev++
  return line
}
const device = (k) => ({
  id: k.id,
  name: k.name,
  kind: k.kind,
  at: k.at,
  seen: k.seen,
  mac: k.mac,
  ...(k.who && { whose: k.who }),
  ...(k.by && { by: k.by }),
})
const picture = (me) => ({
  rev: db.rev,
  owner: true,
  this: me.id,
  rules: db.rules,
  notes: db.notes,
  prefs: db.prefs,
  devices: Object.values(db.keys)
    .sort((a, b) => (b.id === me.id) - (a.id === me.id) || b.seen - a.seen)
    .map(device),
  natural: { month: new Date().toISOString().slice(0, 7), seconds: 0 },
})
const history = (after) => {
  const s = Number.isInteger(after) && after >= 0 && after <= db.seq ? after : 0
  return {
    seq: db.seq,
    cleared: db.cleared,
    turns: db.turns.filter((t) => t.s > s).map(({ s, ...t }) => ({ ...t, from: Object.values(db.keys).find((k) => k.id === t.by)?.name ?? '' })),
    gone: db.gone.filter((g) => g.s > s).map((g) => g.id),
  }
}
const write = (list, by) => {
  for (const t of list) {
    if (!/^[\w-]{6,40}$/.test(t.id) || db.gone.some((g) => g.id === t.id) || t.at <= db.cleared) continue
    db.turns = db.turns.filter((x) => x.id !== t.id)
    db.turns.push({ id: t.id, asked: t.asked, answer: t.answer ?? '', done: t.done ?? [], at: t.at, by, s: ++db.seq })
  }
}
function join({ code, kind, name }) {
  const i = Object.hasOwn(db.invites, code ?? '') && db.invites[code]
  if (!i || i.done || i.until < Date.now()) throw new Refusal(410, 'over')
  const key = 'clk_' + random(32)
  const at = Date.now()
  const k = { id: random(9), name: clean(name, 40) + (i.name ? ' | ' + i.name : ''), kind, at, seen: at, mac: i.mac ?? !i.name, by: i.by, who: i.name }
  db.keys[key] = k
  i.done = k.id
  return { key, name: k.name }
}

/** What the mind would say. Two sentences are understood, so that a test can see a line being kept. */
async function answer(a, put, me) {
  const text = clean(a.text, 2000)
  const note = text.match(/^תזכור ש(.+)/)
  const rule = text.match(/^מעכשיו (.+)/)
  const kept = note ? [add('notes', note[1], me.id)] : rule ? [add('rules', rule[1], me.id)] : []
  const say = kept.length ? 'רשמתי.' : `זה שרת בדיקה. שאלת: ${text}`
  for (const d of say.match(/\S+\s*/g) ?? []) {
    put({ t: 'say', d })
    await new Promise((next) => setTimeout(next, 30))
  }
  return { say, steps: [], next: 'end', rev: db.rev, ...(kept.length && { kept: kept.map(({ id, text }) => ({ id, text })) }) }
}

async function serve(req, res) {
  const u = new URL(req.url, 'http://localhost')
  const send = (o, status = 200) => {
    res.writeHead(status, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' })
    res.end(JSON.stringify(o))
  }
  const read = async () => {
    let s = ''
    for await (const x of req) if ((s += x).length > 300_000) throw new Refusal(413, 'big')
    return s ? JSON.parse(s) : {}
  }
  const act = req.method + ' ' + u.pathname

  // the tests' own door
  if (act === 'POST /test/reset') return fresh(), send({ code: invite() })
  if (act === 'POST /test/join') return send(join(await read()))
  if (act === 'GET /test/state') return send(db)
  if (act === 'POST /test/turn') return write([{ at: Date.now(), ...(await read()) }], db.keys[u.searchParams.get('key')]?.id ?? ''), send({})

  if (act === 'POST /api/v1/join') return send(join(await read()))
  const key = (req.headers.authorization ?? '').replace(/^Bearer /, '')
  const me = Object.hasOwn(db.keys, key) && db.keys[key]
  if (!me) throw new Refusal(401, key ? 'token' : 'login')
  me.seen = Date.now()

  if (act === 'POST /api/v1/phone') {
    const a = await read()
    if (a.warm) return send({ ok: true })
    res.writeHead(200, { 'content-type': 'text/event-stream; charset=utf-8', 'cache-control': 'no-store' })
    const put = (o) => res.write(`data: ${JSON.stringify(o)}\n\n`)
    put({ t: 'hi' })
    put({ t: 'end', ...(await answer(a, put, me)) })
    return res.end()
  }

  const [, what = '', id] = u.pathname.match(/^\/api\/v1\/me(?:\/(\w+))?(?:\/([\w-]+))?$/) ?? [, null]
  const all = () => send(picture(me))
  const one = () => db[what].find((x) => x.id === id)
  switch (what === null ? '' : `${req.method} ${what}${id ? '/:id' : ''}`) {
    case 'GET ':
      return all()
    case 'POST rules':
    case 'POST notes':
      return add(what, (await read()).text, me.id), all()
    case 'PUT rules/:id':
    case 'PUT notes/:id': {
      if (!one()) throw new Refusal(404, 'unknown')
      one().text = clean((await read()).text, 500)
      db.rev++
      return all()
    }
    case 'DELETE rules/:id':
    case 'DELETE notes/:id':
      db[what] = db[what].filter((x) => x.id !== id)
      db.rev++
      return all()
    case 'DELETE notes':
      db.notes = []
      db.rev++
      return all()
    case 'PUT prefs':
      Object.assign(db.prefs, await read())
      db.rev++
      return all()
    case 'GET turns':
      return send(history(+u.searchParams.get('after')))
    case 'POST turns': {
      const a = await read()
      write(a.turns, me.id)
      return send(history(a.after))
    }
    case 'DELETE turns/:id':
      db.turns = db.turns.filter((t) => t.id !== id)
      db.gone.push({ id, s: ++db.seq })
      return send(history(0))
    case 'DELETE turns':
      Object.assign(db, { turns: [], gone: [], cleared: Date.now(), seq: db.seq + 1 })
      return send(history(0))
    case 'PUT devices/:id': {
      const k = Object.values(db.keys).find((k) => k.id === id)
      if (!k) throw new Refusal(404, 'unknown')
      const a = await read()
      if (a.name) k.name = clean(a.name, 40)
      if (typeof a.mac === 'boolean') k.mac = a.mac
      return all()
    }
    case 'DELETE devices/:id': {
      const own = id === 'this' || id === me.id
      const gone = Object.entries(db.keys).find(([, k]) => k.id === (own ? me.id : id))
      if (gone) delete db.keys[gone[0]]
      return own ? send({ ok: true }) : all()
    }
    case 'POST invite': {
      const a = await read()
      if (a.other && !clean(a.name, 30)) throw new Refusal(400, 'empty')
      const code = invite({ by: me.id, ...(a.other ? { name: clean(a.name, 30), mac: a.mac === true } : { mac: a.mac !== false }) })
      const { id, until } = db.invites[code]
      return send({ id, url: `${u.protocol}//${req.headers.host}/join/${code}`, until })
    }
    case 'GET invite/:id': {
      const i = Object.values(db.invites).find((i) => i.id === id)
      if (i?.done) return send({ state: 'joined', device: device(Object.values(db.keys).find((k) => k.id === i.done)) })
      return send(i && i.until > Date.now() ? { state: 'waiting', until: i.until } : { state: 'over' })
    }
    case 'DELETE invite/:id': {
      const i = Object.entries(db.invites).find(([, i]) => i.id === id && !i.done)
      if (i) delete db.invites[i[0]]
      return send({ ok: true })
    }
  }
  throw new Refusal(404, 'unknown')
}

fresh()
export const server = http.createServer((req, res) => {
  serve(req, res).catch((e) => {
    if (!(e instanceof Refusal)) console.error(e)
    if (res.headersSent) return res.end()
    res.writeHead(e.status ?? 500, { 'content-type': 'application/json; charset=utf-8' })
    res.end(JSON.stringify({ error: e.error ?? 'failed', message: words[e.error] ?? 'משהו השתבש. אפשר לנסות שוב.' }))
  })
})
if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const port = Number(process.argv[2]) || 7998
  server.listen(port, '127.0.0.1', () => console.log(`http://localhost:${port}`))
}
