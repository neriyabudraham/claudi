#!/usr/bin/env node
// The words that ask for something are the same on every system: they are kept in the Mac's Gate.swift, and this writes them for C#, with the same cases to try.
//   node words.mjs <Gate.swift> <Checks8.swift> <windows folder>
import fs from 'node:fs'; import path from 'node:path';
const [gate, checks, out] = process.argv.slice(2), src = fs.readFileSync(gate, 'utf8'), tests = fs.readFileSync(checks, 'utf8');
/** One Swift string literal at the start of s → its value and what follows. */
function literal(s) {
  if (s.startsWith('#"')) { const e = s.indexOf('"#', 2); return [s.slice(2, e), s.slice(e + 2)]; }
  if (s[0] !== '"') throw new Error('no literal: ' + s.slice(0, 60));
  let i = 1, v = ''; for (; s[i] !== '"'; i++) { if (s[i] === '\\') { i++; v += { n: '\n', t: '\t', '"': '"', '\\': '\\' }[s[i]] ?? (() => { throw new Error('escape \\' + s[i]); })(); } else v += s[i]; }
  return [v, s.slice(i + 1)];
}
const cs = (v) => '@"' + v.replaceAll('"', '""') + '"';
const kinds = [...src.matchAll(/static let (\w+) = Gate\(word: ("[^"]*"), asked: /g)].map((m) => ({ name: m[1], word: JSON.parse(m[2]).replace("the Mac's system", 'the system of the computer'), asked: literal(src.slice(m.index + m[0].length))[0] }));
const text = (n) => { const m = new RegExp(`static let ${n} = `).exec(src); return literal(src.slice(m.index + m[0].length))[0]; };
const title = (s) => s[0].toUpperCase() + s.slice(1);
let c = '// Written by dev/words.mjs from the Mac\'s Gate.swift. Change the words there.\nnamespace Claudi;\n\npublic sealed partial class Gate {\n';
for (const k of kinds) c += `  public static readonly Gate ${title(k.name)} = new(${JSON.stringify(k.word)}, ${cs(k.asked)});\n`;
c += `  public static readonly Gate[] Kinds = [${['send', 'delete', 'pay', 'wide', 'live', 'system', 'restart', 'change'].map(title).join(', ')}];\n`;
for (const n of ['hold', 'ahead', 'told']) c += `  const string ${title(n)}Words = ${cs(text(n))};\n`;
fs.writeFileSync(path.join(out, 'Core/GateWords.cs'), c + '}\n');

const list = (s) => { const v = []; s = s.trimStart(); if (s[0] !== '[') throw new Error('no list: ' + s.slice(0, 50)); s = s.slice(1).trimStart(); while (s[0] !== ']') { const [x, r] = literal(s); v.push(x); s = r.replace(/^\s*,?\s*/, ''); } return [v, s.slice(1)]; };
const one = [], all = [], promises = [], answers = [];
for (const l of tests.split('\n').map((x) => x.trim())) {
  if (l.startsWith('for s in [')) {
    const [v, r] = list(l.slice(9)), m = /one\((?:Gate)?\.(\w+), s, \.(\w+)\)/.exec(r);
    if (m) for (const s of v) one.push({ gate: m[1], said: s, want: m[2] });
    else if (r.includes('ok(Talk.promises')) promises.push(...v); else if (r.includes('ok(!Talk.promises')) answers.push(...v);
  } else if (l.startsWith('one(')) for (const m of l.matchAll(/one\(Gate\.(\w+), ("[^"]*"), \.(\w+)\)/g)) one.push({ gate: m[1], said: literal(m[2])[0], want: m[3] });
  else if (l.startsWith('all(')) {
    const g = /^all\(Gate\.(\w+), /.exec(l); let [turn, r] = list(l.slice(g[0].length)); const t = { gate: g[1], turn };
    for (;;) { r = r.replace(/^\s*,\s*/, ''); if (r.startsWith('q: ')) [t.question, r] = literal(r.slice(3)); else if (r.startsWith('quote: ')) [t.quote, r] = literal(r.slice(7)); else if (r.startsWith('lately: ')) [t.lately, r] = list(r.slice(8)); else break; }
    const e = /^\.(\w+), /.exec(r); t.want = e[1]; t.name = literal(r.slice(e[0].length))[0]; all.push(t);
  }
}
if (one.length < 45 || all.length < 16 || !promises.length || !answers.length || kinds.length !== 8) throw new Error(`cases went missing: ${[one.length, all.length, promises.length, answers.length, kinds.length]}`);
fs.writeFileSync(path.join(out, 'Tests/words.json'), JSON.stringify({ one, all, promises, answers }, null, 1) + '\n');
console.log(`kinds ${kinds.length}, sentences ${one.length}, conversations ${all.length}, last lines ${promises.length + answers.length}`);
