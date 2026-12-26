// page.js: Claudi's eyes and hands inside a web page. It runs in a world of its own next to the page: same document, separate variables.
(() => {
  if (globalThis.C) return
  const ids = new WeakMap(), els = new Map(); let n = 0, moved = performance.now(), before = null, clicked = null
  const num = e => { let i = ids.get(e); if (!i) { ids.set(e, i = ++n); els.set(i, new WeakRef(e)) } return i }
  const get = i => { const e = els.get(+i)?.deref(); return e?.isConnected ? e : null }
  const T = s => String(s ?? '').replace(/[\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]/g, '').replace(/\s+/g, ' ').trim()
  const cut = (s, m = 70) => s.length > m ? s.slice(0, m - 1) + '…' : s
  const norm = s => T(s).toLowerCase().replace(/[\u0591-\u05bd\u05bf\u05c1-\u05c7'"`׳״’‘“”]/g, '').replace(/[.,:;!?()[\]{}|*•…<>=+\-–—_/\\·]+/g, ' ').replace(/\s+/g, ' ').trim()
  const style = e => e.ownerDocument.defaultView.getComputedStyle(e)
  const up = e => e.parentElement || (e.getRootNode() instanceof ShadowRoot ? e.getRootNode().host : null) || frameOf(e)
  const frameOf = e => { try { return e.ownerDocument.defaultView?.frameElement || null } catch { return null } }
  const roots = () => { const o = [document]; for (let i = 0; i < o.length && i < 80; i++) for (const e of o[i].querySelectorAll('*')) { if (e.shadowRoot) o.push(e.shadowRoot); else if (e.localName === 'iframe' || e.localName === 'frame') { let d; try { d = e.contentDocument } catch {} if (d?.body) o.push(d) } } return o }
  const all = q => roots().flatMap(r => [...r.querySelectorAll(q)])
  const inside = (a, b) => { for (let x = b; x; x = up(x)) if (x === a) return true; return false }

  // What can be operated, and what it is called
  const ACT = 'a[href],area[href],button,input:not([type=hidden]),select,textarea,summary,[contenteditable]:not([contenteditable=false]),[role],[onclick]'
  const ROLES = { button: 'button', link: 'link', tab: 'tab', menuitem: 'menuitem', menuitemcheckbox: 'checkbox', menuitemradio: 'radio', checkbox: 'checkbox', radio: 'radio', switch: 'switch', option: 'option', combobox: 'combobox', textbox: 'field', searchbox: 'field', spinbutton: 'field', slider: 'slider', treeitem: 'item' }
  const kind = (e, deep) => {
    const t = e.localName, r = (e.getAttribute?.('role') || '').toLowerCase()
    if (t === 'input') { const y = e.type; return y === 'hidden' ? '' : /^(button|submit|reset|image)$/.test(y) ? 'button' : y === 'checkbox' ? (r === 'switch' ? 'switch' : 'checkbox') : y === 'radio' || y === 'file' ? y : y === 'range' ? 'slider' : 'field' }
    if (t === 'textarea') return 'field'; if (t === 'select') return 'select'
    if (e.isContentEditable && !e.parentElement?.isContentEditable) return 'field'
    if (ROLES[r]) return ROLES[r]
    if (t === 'a' && e.hasAttribute('href') || t === 'area') return 'link'
    if (t === 'button' || t === 'summary') return 'button'
    if (e.hasAttribute?.('onclick')) return 'click'
    if (deep && e.childNodes.length && e.nodeType === 1 && style(e).cursor === 'pointer' && !(t === 'label') && (!e.parentElement || style(e.parentElement).cursor !== 'pointer')) return 'click'      // a plain element that listens to clicks
    return ''
  }
  const icon = e => { const s = e.querySelector('svg,i,use,[data-icon],[data-lucide]') || e; const c = [s.getAttribute('data-icon'), s.getAttribute('data-lucide'), s.querySelector?.('use')?.getAttribute('href'), s.getAttribute('class'), e.getAttribute('data-testid'), e.id, e.getAttribute('class')].filter(Boolean).join(' ')
    const m = c.match(/(?:lucide|fa|icon|bi|ti|mdi|ri|tabler-icon|feather|material-icons?)[-_ ]([a-z][a-z0-9-]{1,28})/i) || c.match(/\b(close|delete|trash|edit|pencil|menu|search|plus|add|settings|gear|more|back|next|prev|save|send|copy|download|upload|filter|refresh|logout|user|info|help|play|pause)\b/i); return m ? `(icon ${m[1].toLowerCase()})` : '' }
  const near = e => { let x = e; for (let i = 0; i < 3 && x; i++, x = x.parentElement) { for (let p = x.previousElementSibling, k = 0; p && k < 2; p = p.previousElementSibling, k++) { const s = T(p.innerText); if (s && s.length < 60 && !p.querySelector('input,select,textarea')) return s } } const td = e.closest('td'), th = td?.closest('table')?.querySelectorAll('thead th')[td.cellIndex]; return T(th?.innerText) }
  const name = e => {
    const a = T(e.getAttribute('aria-label')); if (a) return a
    const by = e.getAttribute('aria-labelledby'); if (by) { const s = T(by.split(/\s+/).map(i => e.getRootNode().getElementById?.(i)?.textContent || '').join(' ')); if (s) return s }
    const t = e.localName
    if (t === 'input' && /^(button|submit|reset|image)$/.test(e.type)) return T(e.value || e.alt || e.title || e.type)
    if (t === 'input' || t === 'select' || t === 'textarea' || e.isContentEditable) {
      const l = e.labels?.length ? T([...e.labels].map(x => { const c = x.cloneNode(true); c.querySelectorAll('input,select,textarea,option,svg').forEach(y => y.remove()); return c.textContent }).join(' ')) : ''
      return l || T(e.placeholder || e.getAttribute('data-placeholder') || e.getAttribute('aria-placeholder') || e.title) || near(e) || T(e.name || e.id)
    }
    const s = T(e.innerText ?? e.textContent); if (s) return s
    const im = e.querySelector('img[alt]:not([alt=""]),svg title,[aria-label],[title]'); return T(im && (im.alt || im.getAttribute('aria-label') || im.getAttribute('title') || im.textContent)) || T(e.title) || T(e.getAttribute('data-tooltip') || e.getAttribute('data-original-title')) || icon(e) || (e.localName === 'a' ? cut(e.getAttribute('href') || '', 50) : '')
  }
  const off = e => e.disabled === true || e.getAttribute('aria-disabled') === 'true' || !!e.closest?.('fieldset[disabled]')
  const state = (e, k) => { const o = [], on = k === 'checkbox' || k === 'radio' || k === 'switch' ? (e.localName === 'input' ? e.checked : e.getAttribute('aria-checked') === 'true') : e.getAttribute('aria-pressed') === 'true' ? true : null
    if (on !== null) o.push(on ? 'on' : 'off'); if (e.getAttribute('aria-selected') === 'true' || (e.getAttribute('aria-current') || 'false') !== 'false') o.push('selected')
    const x = e.getAttribute('aria-expanded'); if (x) o.push(x === 'true' ? 'open' : 'closed'); if (off(e)) o.push('disabled'); if (e.required && !e.value) o.push('required'); if (e.getAttribute('aria-invalid') === 'true') o.push('invalid'); return o.join(' ') }
  const value = (e, k) => k === 'select' ? T(e.selectedOptions?.[0]?.text) : k === 'file' ? [...(e.files || [])].map(f => f.name).join(', ') : k === 'field' || k === 'slider' || k === 'combobox' ? (e.type === 'password' ? (e.value ? '•••' : '') : T(e.value ?? (e.isContentEditable ? e.innerText : ''))) : ''
  const token = (e, k, m = 70) => { let l = name(e); const v = value(e, k), s = state(e, k); if (e.isContentEditable && l === v) l = near(e); const op = k === 'select' && e.options.length < 9 ? ` {${[...e.options].map(o => cut(T(o.text), 24)).join(' | ')}}` : ''; return `[${num(e)}] ${k} "${cut(l, m)}"${v ? ` = "${cut(v, 60)}"` : ''}${op}${s ? ' ' + s : ''}` }

  // What the eye can see
  const shown = e => e.checkVisibility ? e.checkVisibility({ opacityProperty: true, visibilityProperty: true }) || e.checkVisibility({ visibilityProperty: true }) && e.getBoundingClientRect().top > innerHeight : e.getClientRects().length > 0        // text that only fades in once it is scrolled to is there all the same
  const folded = e => e.childElementCount > 0 && (e.offsetHeight === 0 || e.offsetWidth === 0) && e.offsetParent !== undefined && style(e).overflow !== 'visible' && style(e).display !== 'contents'
  const seen = e => { if (!shown(e)) return false; const r = e.getBoundingClientRect(); if (r.width < 2 || r.height < 2) return false; for (let p = up(e); p; p = up(p)) { if (p.localName === 'body') break; if (folded(p)) return false } const f = frameOf(e); return !f || seen(f) }
  const face = e => seen(e) ? e : /^(checkbox|radio|file)$/.test(e.type || '') ? [...(e.labels || []), e.parentElement].find(x => x && seen(x)) || null : null      // a styled switch hides its real checkbox
  const modal = () => {
    const d = all('dialog[open],[aria-modal=true],[role=dialog],[role=alertdialog]').filter(e => seen(e) && e.getBoundingClientRect().height > 60).pop(); if (d) return d
    let e = document.elementFromPoint(innerWidth / 2, innerHeight / 2), f = null
    for (; e && e !== document.body && e !== document.documentElement; e = up(e)) if (style(e).position === 'fixed') { const r = e.getBoundingClientRect(); if (r.width >= innerWidth * .85 && r.height >= innerHeight * .85) f = e }
    return f && T(f.innerText) && all(ACT).some(x => !f.contains(x) && seen(x)) ? f : null
  }

  // The page as lines: one line for a row, a card or a paragraph, with its controls inside it
  const INLINE = new Set('a abbr b bdi bdo cite code em font i img kbd label mark picture q s samp small span strong sub sup svg time u var wbr br button input select textarea'.split(' ')), DROP = new Set('script style noscript template head meta link base title param source track svg'.split(' '))
  const kids = e => e.localName === 'slot' && e.assignedNodes().length ? e.assignedNodes() : e.shadowRoot ? e.shadowRoot.childNodes : e.localName === 'iframe' || e.localName === 'frame' ? (() => { try { return e.contentDocument?.body ? [e.contentDocument.body] : [] } catch { return [] } })() : e.childNodes
  const lines = root => {
    const out = []; let row = [], text = '', y = null
    const piece = () => { const s = T(text); text = ''; if (s) row.push(cut(s, 500)) }
    const line = () => { piece(); if (row.length) out.push({ s: row.join(' · '), y: y ?? 0 }); row = []; y = null }
    const at = e => { if (y === null) y = e.getBoundingClientRect().top + scrollY }
    const small = e => { const c = e.getElementsByTagName('*').length; return c > 0 && c <= 16 && T(e.textContent).length <= 150 && !e.querySelector('h1,h2,h3,li+li,tr') }
    const go = (e, tight, mute) => {
      for (const c of kids(e)) {
        if (c.nodeType === 3) { if (!mute && c.data.trim()) { at(e); text += c.data } else if (!mute && c.data) text += ' '; continue }
        if (c.nodeType !== 1 || DROP.has(c.localName)) continue
        const soft = c.localName === 'input' && /^(checkbox|radio|file)$/.test(c.type)
        if (soft ? !face(c) : c.localName !== 'slot' && style(c).display !== 'contents' && (!shown(c) || folded(c))) continue
        const k = kind(c, !mute), flow = INLINE.has(c.localName)
        if (k) {
          const long = !/^(field|select|checkbox|radio|switch|file)$/.test(k) && T(c.innerText).length > 90, more = c.childElementCount && c.querySelector(ACT)
          if (!tight && !flow) line(); else piece(); at(c); row.push(token(c, k, long ? 48 : 70))
          if (long || more) go(c, true, !long); if (!tight && !flow) line(); continue
        }
        if (/^h[1-6]$/.test(c.localName)) { line(); at(c); text = '# '; go(c, true, mute); line(); continue }
        if (c.localName === 'tr' || c.getAttribute('role') === 'row') { line(); go(c, true, mute); line(); continue }
        if (c.localName === 'br') { if (!tight) line(); else text += ' '; continue }
        if (flow) { go(c, tight, mute); continue }
        if (tight) { piece(); go(c, true, mute); piece() } else { line(); go(c, small(c), mute); line() }
      }
    }
    go(root, false, false); line(); return out
  }
  const screen = (o = {}) => {
    const m = modal(), l = lines(m || document.body || document.documentElement), url = location.href; let pick = l.map(x => x.s), note = '', head = `${T(document.title) || '(no title)'} · ${location.href.length > 200 ? location.origin + location.pathname : location.href}`
    if (document.readyState === 'loading') note += '(still loading)\n'
    if (m) note += '(a window is open over the page; this is what is in it)\n'
    const set = new Set(pick)
    if (o.find) { const w = o.find.split(/[|,]/).map(norm).filter(Boolean).map(q => q.split(' ')); const f = pick.filter(s => { const t = norm(s); return w.some(q => q.every(z => t.includes(z))) }); before = { url, set }; return { head, text: note + (f.length ? f.slice(0, 80).join('\n') + (f.length > 80 ? `\n… ${f.length - 80} more` : '') : `nothing on the page matches (${pick.length} lines); inside=true searches what is hidden`) } }
    if (!o.whole && before && before.url === url && pick.length) { const nu = pick.filter(s => !before.set.has(s)), gone = [...before.set].filter(s => !set.has(s)).length, same = pick.length - nu.length; if (same >= pick.length * .4) { before = { url, set }; pick = nu; note += `(same page: ${nu.length ? 'only what is new or changed' : 'nothing changed'}; ${same} lines as before${gone ? `, ${gone} gone` : ''})\n` } }
    before = { url, set }
    const max = o.max || 9000; let size = pick.reduce((a, s) => a + s.length + 1, 0)
    if (size > max && pick.length === l.length) {              // too long: what is on the screen first, then around it
      let a = l.findIndex(x => x.y + 20 >= scrollY), b = a < 0 ? (a = 0) : a, s = 0; while (s < max && (a > 0 || b < l.length)) { if (b < l.length) s += l[b++].s.length + 1; if (s < max && a > 0 && l[a - 1].y > scrollY - innerHeight) s += l[--a].s.length + 1; else if (b >= l.length && a > 0) s += l[--a].s.length + 1 }
      pick = pick.slice(a, b); if (a) pick.unshift(`… ${a} lines above`); if (b < l.length) pick.push(`… ${l.length - b} more lines (use find, or an api step for the whole list)`)
    } else if (size > max) { let s = 0, i = 0; while (i < pick.length && (s += pick[i].length + 1) < max) i++; if (i < pick.length) pick = [...pick.slice(0, i), `… ${pick.length - i} more lines`] }
    return { head, text: note + pick.join('\n') }
  }

  // Finding the one that is meant
  const far = (a, b) => { if (Math.abs(a.length - b.length) > 1) return 2; let i = 0, j = 0, d = 0; while (i < a.length && j < b.length) { if (a[i] === b[j]) { i++; j++ } else { if (++d > 1) return 2; if (a.length > b.length) i++; else if (a.length < b.length) j++; else { i++; j++ } } } return d + (a.length - i) + (b.length - j) }
  const score = (q, s) => { if (!s) return 0; if (s === q) return 100; const w = q.split(' '), x = s.split(' '); if (s.startsWith(q + ' ')) return 84 - Math.min(20, x.length); if ((' ' + s + ' ').includes(' ' + q + ' ')) return 74 - Math.min(20, x.length); if (s.includes(q)) return 62 - Math.min(20, x.length)
    const hit = w.filter(a => x.some(b => b === a || a.length > 3 && (b.startsWith(a) || a.startsWith(b) && b.length > 3 || far(a, b) < 2))).length / w.length; return hit > .66 ? 45 * hit - Math.min(10, x.length) : 0 }
  const scope = q => { const z = norm(q), l = all('tr,li,[role=row],[role=listitem],article,section,fieldset,form,div,td').filter(e => { const s = e.textContent; return s.length < 3000 && norm(s).includes(z) && shown(e) }); return l.filter(e => !l.some(x => x !== e && e.contains(x) && x.querySelector(ACT) && inside(e, x))) }
  const FIELD = /^(field|select|combobox|slider|file)$/, CHECK = /^(checkbox|radio|switch)$/
  const find = o => {
    if (o.id) return get(o.id)
    const q = norm(o.text), m = modal(), act = o.do; if (!q && !o.selector) return null
    if (o.selector) { try { const l = all(o.selector); return l.find(e => face(e)) || l[0] || null } catch { return null } }
    let pool = all(ACT); const boxes = o.in ? scope(o.in) : null; let best = null, top = 0
    const wanted = k => act === 'fill' ? /^(field|combobox)$/.test(k) : act === 'select' ? /^(select|combobox|button|click)$/.test(k) : act === 'check' ? CHECK.test(k) || k === 'button' : act === 'upload' ? k === 'file' : true
    const rate = (e, k, extra) => { if (boxes && !boxes.some(b => inside(b, e))) return
      let s = Math.max(score(q, norm(name(e))), FIELD.test(k) ? Math.max(score(q, norm(e.placeholder)), score(q, norm(near(e))), score(q, norm(e.name)) * .8) : 0, score(q, norm(e.title)) * .9); if (s <= 0) return
      s += extra; const f = face(e); if (!f) s -= 60; if (m && !m.contains(e) && !inside(m, e)) s -= 50; if (off(e)) s -= 6; const r = f?.getBoundingClientRect(); if (r && r.bottom > 0 && r.top < innerHeight) s += 3; if (act === 'click' && FIELD.test(k)) s -= 8
      if (s > top) { top = s; best = e } }
    for (const e of pool) { const k = kind(e); if (k && wanted(k)) rate(e, k, 4) }
    if ((!best || top < 90) && act !== 'fill' && act !== 'upload' && act !== 'select') for (const e of all('*')) { if (DROP.has(e.localName) || e.childElementCount > 12 || e.textContent.length > 400 || kind(e)) continue; if (style(e).cursor === 'pointer' || [...e.childNodes].some(c => c.nodeType === 3 && c.data.trim())) rate(e, 'text', style(e).cursor === 'pointer' ? 2 : 0) }
    return top > 25 ? best : null
  }
  const why = e => { const o = [T(e.title), T((e.getAttribute('aria-describedby') || '').split(/\s+/).map(i => document.getElementById(i)?.textContent || '').join(' '))].filter(Boolean), f = e.form || e.closest('form'); const miss = f ? [...f.elements].filter(x => x.willValidate && !x.checkValidity()).map(x => `${name(x)}: ${x.validationMessage}`).slice(0, 5) : []; return cut([...o, ...miss].join('; '), 300) }
  const spot = e => {
    const f = face(e) || e, view = f.ownerDocument.defaultView; let r = f.getBoundingClientRect(); if (r.top < 60 || r.bottom > view.innerHeight - 20 || r.left < 0 || r.right > view.innerWidth) { f.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' }) }
    const b = [...f.getClientRects()].find(x => x.width > 1 && x.height > 1) || f.getBoundingClientRect(); let x = b.left + b.width / 2, y = b.top + b.height / 2; if (b.height > view.innerHeight) y = Math.max(b.top, 0) + 30
    let d = f.getRootNode(), h = d.elementFromPoint?.(x, y); while (h?.shadowRoot) { const z = h.shadowRoot.elementFromPoint(x, y); if (!z || z === h) break; h = z }
    const ok = h && (inside(f, h) || inside(h, f) || h.closest('label')?.control === e), cover = ok ? '' : h ? cut(name(h) || h.localName, 40) : 'outside'
    for (let w = frameOf(f); w; w = frameOf(w)) { const q = w.getBoundingClientRect(); x += q.left + w.clientLeft; y += q.top + w.clientTop }
    return { x, y, cover, w: b.width, h: b.height }
  }
  // A click is let through only to what was aimed at: anything else it might land on never hears of it
  let armed = null; const watched = new WeakSet()
  const guard = ev => {
    const a = armed; if (!a || !ev.isTrusted || performance.now() - a.at > 900) return
    const t = ev.composedPath()[0], ok = t?.nodeType === 1 && (inside(a.f, t) || inside(a.e, t) || inside(t, a.f) && t.localName !== 'body' && t.localName !== 'html' || t.closest('label')?.control === a.e)
    if (!ok) { ev.stopImmediatePropagation(); ev.preventDefault() }; if (ev.type === 'click') { clicked = ok; armed = null }
  }
  const arm = e => { armed = { e, f: face(e) || e, at: performance.now() }; const v = e.ownerDocument.defaultView; if (!watched.has(v)) { watched.add(v); for (const t of ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click']) v.addEventListener(t, guard, true) } }
  const scroller = () => { let e = document.elementFromPoint(innerWidth / 2, innerHeight / 2); while (e && !(e.scrollHeight > e.clientHeight + 40 && /auto|scroll|overlay/.test(getComputedStyle(e).overflowY))) e = e.parentElement; return e || document.scrollingElement || document.documentElement }
  const scroll = to => { const s = scroller(), h = s.clientHeight * .85, was = s.scrollTop; s.scrollTo({ top: to === 'top' ? 0 : to === 'bottom' ? s.scrollHeight : to === 'up' ? was - h : was + h, behavior: 'instant' }); return { moved: Math.round(s.scrollTop - was), left: Math.round(s.scrollHeight - s.clientHeight - s.scrollTop) } }
  const aim = o => {
    const e = find(o); if (!e) return null; const k = kind(e, true) || 'text', p = spot(e); clicked = null
    if (/^(click|check)$/.test(o.do)) arm(e)
    if (/^(click|check|fill|select)$/.test(o.do)) for (const b of saves()) if (off(b)) greyed.add(b)
    const v = e.ownerDocument.defaultView, z = devicePixelRatio
    return { id: num(e), kind: k, name: cut(name(e), 80), on: state(e, k).split(' ')[0], off: off(e), why: off(e) ? why(e) : '', hidden: !face(e), href: e.localName === 'a' ? e.href : '', form: !!(e.form || e.closest('form')), native: e.localName === 'select', ...p, sx: screenX + Math.max(0, (outerWidth - innerWidth) / 2), sy: screenY + outerHeight - innerHeight, z }
  }
  const tap = i => { const e = get(i); if (!e) return false; first(box(e)); e.focus?.({ preventScroll: true }); const p = spot(e), o = { bubbles: true, cancelable: true, composed: true, view: window, clientX: p.x, clientY: p.y, button: 0 }; for (const t of ['pointerdown', 'mousedown', 'pointerup', 'mouseup']) e.dispatchEvent(new (t[0] === 'p' ? PointerEvent : MouseEvent)(t, { ...o, pointerId: 1, isPrimary: true, buttons: /down/.test(t) ? 1 : 0 })); e.click(); return true }
  const focus = i => { const e = get(i); if (!e) return null; e.focus({ preventScroll: true }); if (e.select && !/^(date|time|datetime-local|month|week|color|number)$/.test(e.type)) e.select(); else if (e.isContentEditable) { const s = getSelection(), r = document.createRange(); r.selectNodeContents(e); s.removeAllRanges(); s.addRange(r) } else if (e.type === 'number') e.select?.(); return { plain: /^(date|time|datetime-local|month|week|color|range)$/.test(e.type || ''), had: T(e.value ?? e.innerText) } }
  const put = (i, v) => { const e = get(i); if (!e) return false; first(box(e)); if (e.isContentEditable) { e.textContent = v } else { const d = Object.getOwnPropertyDescriptor(e.localName === 'textarea' ? HTMLTextAreaElement.prototype : e.localName === 'select' ? HTMLSelectElement.prototype : HTMLInputElement.prototype, 'value'); d.set.call(e, v) } e.dispatchEvent(new InputEvent('input', { bubbles: true, composed: true, data: v, inputType: 'insertReplacementText' })); e.dispatchEvent(new Event('change', { bubbles: true })); return true }
  const read = i => { const e = get(i); return e ? T(e.value ?? e.innerText) : null }
  const choose = (i, t) => { const e = get(i); if (e?.localName !== 'select') return null; let b = null, top = 0; const q = norm(t); for (const o of e.options) { const s = Math.max(score(q, norm(o.text)), o.value === t ? 99 : 0); if (s > top) { top = s; b = o } } if (!b) return { no: [...e.options].slice(0, 30).map(o => T(o.text)) }; put(i, b.value); return { ok: T(b.text) } }
  const busy = () => { const on = (e, w, h) => { const r = e.getBoundingClientRect(); return seen(e) && r.top < innerHeight && r.bottom > 0 && r.width > w && r.height > h }        // a small pulsing dot is an ornament; a big empty one is a place kept for what is still to come
    return document.readyState === 'loading' || all('[aria-busy=true],[role=progressbar]:not([aria-valuenow]),.animate-spin,[class*=spinner i],[class*=loading i]').some(e => on(e, 3, 3)) || all('.animate-pulse,[class*=skeleton i]').some(e => on(e, 40, 9) && !T(e.innerText)) }
  const still = () => ({ ms: performance.now() - moved, busy: busy() })
  const has = t => { const q = norm(t); return roots().some(r => norm((r.body || r).innerText ?? r.textContent).includes(q)) }

  // What the eye cannot see
  const SECRET = /token|secret|passw|api[-_]?key|csrf|nonce|auth|session|jwt|signature/i, mask = (k, v) => SECRET.test(k) || /^(eyJ|[A-Za-z0-9_\-+/=.]{32,}$)/.test(v) ? '•••' : cut(T(v), 60)
  const cause = e => { for (let p = e; p; p = up(p)) { const s = style(p); const w = s.display === 'none' ? 'not displayed' : s.visibility === 'hidden' ? 'invisible' : +s.opacity === 0 ? 'transparent' : p.getAttribute('aria-hidden') === 'true' ? 'marked hidden' : folded(p) ? 'folded' : ''; if (w) { const o = p.id && document.querySelector(`[aria-controls="${CSS.escape(p.id)}"],[data-target="#${CSS.escape(p.id)}"],[href="#${CSS.escape(p.id)}"]`); return [p, w + (o ? `, opened by ${token(o, kind(o) || 'click')}` : '')] } } const r = e.getBoundingClientRect(); return [e, r.width < 2 ? 'no size' : 'off the page'] }
  const back = async () => {
    const o = [], add = (t, l, m = 30) => { l = [...new Set(l.filter(Boolean))]; if (l.length) o.push(`## ${t}`, ...l.slice(0, m), ...(l.length > m ? [`… ${l.length - m} more`] : [])) }
    const c = all(ACT).filter(e => kind(e)), hid = c.filter(e => !face(e)), by = new Map(); for (const e of hid) { const [p, w] = cause(e); const g = by.get(p) || { w, l: [] }; g.l.push(e); by.set(p, g) }
    add('Hidden controls', [...by.values()].map(g => `(${g.w}) ` + g.l.slice(0, 14).map(e => token(e, kind(e), 40) + (e.localName === 'a' ? ` → ${cut(e.getAttribute('href') || '', 60)}` : '')).join(' · ') + (g.l.length > 14 ? ` … ${g.l.length - 14} more` : '')), 24)
    add('Disabled, and why', c.filter(off).map(e => `${token(e, kind(e))}${why(e) ? ': ' + why(e) : ''}`), 15)
    add('Fields and their limits', all('input,select,textarea').filter(e => !/^(hidden|submit|button|checkbox|radio)$/.test(e.type)).map(e => { const x = ['type', 'min', 'max', 'step', 'minlength', 'maxlength', 'pattern', 'accept', 'inputmode'].map(a => e.getAttribute(a) && !(a === 'type' && e.type === 'text') ? `${a}=${cut(e.getAttribute(a), 40)}` : '').filter(Boolean); if (e.required) x.push('required'); if (e.readOnly) x.push('read only'); return x.length ? `[${num(e)}] "${cut(name(e), 40)}" (${e.name || e.id || '-'}) ${x.join(' ')}` : '' }), 25)
    add('Hidden values the form sends', all('input[type=hidden]').map(e => e.name && `${e.name} = ${mask(e.name, e.value)}`), 20)
    add('Forms', all('form').filter(f => f.getAttribute('action') || [...f.elements].some(x => x.name)).map(f => `${(f.getAttribute('method') || 'get').toUpperCase()} ${cut(f.getAttribute('action') || '(same page)', 80)}: ${[...f.elements].map(x => x.name).filter(Boolean).slice(0, 14).join(', ')}`), 8)
    add('Explanations that appear only on hover', all('[title],[data-tooltip],[data-tip]').map(e => { const t = T(e.title || e.getAttribute('data-tooltip') || e.getAttribute('data-tip')), l = T(e.innerText); return t && t !== l && t.length > 3 ? `${cut(l || icon(e) || e.localName, 40)}: ${cut(t, 140)}` : '' }), 20)
    add('Hidden text', all('p,span,div,li,td,small,strong,label').filter(e => [...e.childNodes].some(x => x.nodeType === 3 && x.data.trim().length > 2) && !shown(e) && T(e.textContent).length > 6 && T(e.textContent).length < 300).map(e => cut(T(e.textContent), 160)), 25)
    const data = all('script[type="application/json"],script[type="application/ld+json"]').map(s => { try { const d = JSON.parse(s.textContent); return `${s.id || s.type}: ${cut(Object.keys(Array.isArray(d) ? d[0] || {} : d).join(', '), 160)} (${(s.textContent.length / 1024).toFixed(1)} KB)` } catch { return '' } }); add('Data inside the page', data, 8)
    const src = [...document.scripts].map(s => s.src).filter(s => { try { return new URL(s).origin === location.origin } catch { return false } }).concat([...document.querySelectorAll('link[rel=modulepreload]')].map(l => l.href)).slice(0, 24), paths = new Set(), apis = new Set(); let read = 0
    await Promise.all(src.map(async u => { try { const t = await (await fetch(u, { cache: 'force-cache', signal: AbortSignal.timeout(2500) })).text(); if ((read += t.length) > 12e6) return
      for (const m of t.matchAll(/(?:path|to|href|navigate\(|push\()\s*[:=(]?\s*["'`](\/[a-zA-Z][\w\-/:]{1,60})["'`]/g)) if (!/^\/(api|assets|static|images?|fonts?)\b|\.\w{2,4}$/.test(m[1])) paths.add(m[1]); for (const m of t.matchAll(/["'`](\/(?:api|v\d|graphql|rest)\/[\w\-/:${}.]{2,70})/g)) apis.add(m[1].replace(/\$\{[^}]*\}?/g, '*')) } catch {} }))
    const links = new Set(all('a[href]').filter(e => face(e)).map(e => { try { return new URL(e.href).pathname } catch { return '' } })); add('Addresses in the code that no visible link leads to', [[...paths].filter(p => !links.has(p)).sort().slice(0, 90).join('  ')], 1); add('Data addresses in the code', [[...apis].sort().slice(0, 70).join('  ')], 1)
    const keep = s => { const l = []; for (let i = 0; i < s.length; i++) { const k = s.key(i); l.push(`${cut(k, 40)}${/^(true|false|null|-?\d{1,6}|"?[a-zA-Z_-]{1,20}"?)$/.test(s.getItem(k)) && !SECRET.test(k) ? '=' + s.getItem(k) : ''}`) } return l.slice(0, 40).join(', ') }
    try { add('Kept in the browser for this site', [localStorage.length && 'lasting: ' + keep(localStorage), sessionStorage.length && 'this tab: ' + keep(sessionStorage)]) } catch {}
    add('Frames from elsewhere', all('iframe').filter(f => { try { return !f.contentDocument } catch { return true } }).map(f => cut((f.title ? f.title + ': ' : '') + (f.src || '(no address)').split('?')[0], 120)), 8)
    const g = document.querySelector('meta[name=generator]')?.content, fw = [g, document.querySelector('#__next') && 'Next.js', document.querySelector('#root') && 'React-style app', document.querySelector('[data-v-app]') && 'Vue', document.querySelector('[ng-version]') && 'Angular', document.querySelector('link[href*="wp-content"]') && 'WordPress'].filter(Boolean); add('Built with', [fw.join(', ')])
    return o.join('\n') || 'nothing hidden here'
  }
  const seenCalls = () => { const m = new Map(); for (const e of performance.getEntriesByType('resource')) if (/^(fetch|xmlhttprequest)$/.test(e.initiatorType)) { const u = e.name.split('#')[0]; m.set(u, (m.get(u) || 0) + 1) } return [...m.keys()].slice(-60) }

  // Data the page itself works with
  const slim = (d, k = '', deep = 0) => { if (typeof d === 'string') return SECRET.test(k) && d.length > 8 ? '•••' : d.length > 240 ? d.slice(0, 240) + '…' : d; if (Array.isArray(d)) return deep > 5 ? `[${d.length}]` : d.length > 120 ? [...d.slice(0, 120).map(x => slim(x, k, deep + 1)), `… ${d.length - 120} more`] : d.map(x => slim(x, k, deep + 1)); if (d && typeof d === 'object') { if (deep > 6) return '{…}'; const o = {}; for (const [a, b] of Object.entries(d)) if (b !== null && b !== '' && b !== undefined) o[a] = slim(b, a, deep + 1); return o } return d }
  const api = async (o, pick) => { const r = await fetch(o.url, { method: o.method || 'GET', credentials: 'include', headers: { accept: 'application/json, text/plain, */*', ...(o.body !== undefined ? { 'content-type': 'application/json' } : {}), ...(o.headers || {}) }, body: o.body === undefined ? undefined : typeof o.body === 'string' ? o.body : JSON.stringify(o.body), signal: AbortSignal.timeout(20000) }); const t = await r.text(); let d = null; try { d = JSON.parse(t) } catch {}
    if (d === null) return { status: r.status, type: r.headers.get('content-type') || '', out: cut(t, 6000) }; if (pick && r.ok) d = await pick(d); return { status: r.status, out: d, n: Array.isArray(d) ? d.length : undefined } }
  const show = (d, m = 8000) => { const s = typeof d === 'string' ? d : JSON.stringify(slim(d)) ?? 'undefined'; return s.length > m ? s.slice(0, m) + `… (${s.length} characters in all; narrow it)` : s }
  const table = q => { const e = typeof q === 'string' ? document.querySelector(q) : q || document.querySelector('table'); return e ? [...e.rows].map(r => [...r.cells].map(c => T(c.innerText))) : [] }

  // What shows whether the page asks to sign in, where something else was asked for
  const SIGN = /(^| )(log ?in|sign ?in|continue with|התחבר|התחברות|התחברו|להתחבר|כניסה|הזדהות|המשך עם|המשיכו עם)( |$)/
  const door = () => { const len = T(document.body?.innerText).length; if (len > 9000) return { n: 999, len, at: location.href }
    const on = all(ACT).filter(e => kind(e) && seen(e)); return { n: on.length, len, at: location.href, pw: on.some(e => e.type === 'password'), asks: [...on, ...all('h1,h2,h3,label').filter(seen)].some(e => SIGN.test(norm(e.innerText || e.value || e.placeholder || e.getAttribute('aria-label')))) } }

  // What was typed, chosen or attached here and has not been sent: a page with something in it is never closed by itself.
  const SAVE = /(^| )(save|submit|send|publish|update|apply|post|reply|create|confirm|שמור|שמירה|שמרו|לשמור|שלח|שליחה|שלחו|פרסם|פרסום|עדכן|עדכון|החל|צור|הוסף|אישור|אשר)( |$)/, LOOK = /search|filter|lookup|חיפוש|חפש|סינון|סנן/i
  const NOSAVE = /draft|auto-?save|suggest|complete|valid|check|typing|preview|translat|spell|search|track|telemetr|analytic|metric|collect|beacon|heartbeat|presence|\/log|event|טיוט/i, OPEN = /unsaved changes|changes (are |were |have )?not (been )?saved|(שינויים|השינויים) (ש?לא|טרם|שטרם) נשמרו/i
  const was = new WeakMap(), edits = new Map(), greyed = new WeakSet(); let acted = 0, chose = 0
  const box = e => { if (e?.nodeType === 3) e = e.parentElement; if (/^(input|textarea|select)$/.test(e?.localName)) return /^(hidden|button|submit|reset|image)$/.test(e.type) ? null : e; if (!e?.isContentEditable) return null; while (e.parentElement?.isContentEditable) e = e.parentElement; return e }
  const holds = e => e.type === 'checkbox' || e.type === 'radio' ? String(e.checked) : e.type === 'file' ? String(e.files.length || '') : e.isContentEditable ? T(e.innerText) : String(e.value ?? '')
  const born = e => e.type === 'checkbox' || e.type === 'radio' ? String(e.defaultChecked) : e.localName === 'select' ? ([...e.options].find(o => o.defaultSelected) || e.options[0])?.value ?? '' : e.type === 'file' ? '' : String(e.defaultValue ?? '')
  const first = e => { if (e && !was.has(e)) was.set(e, holds(e)) }
  const edit = e => { if (e) { if (!was.has(e)) was.set(e, born(e)); edits.set(e, acted = Date.now()) } }
  const at = ev => ev.composedPath?.()[0] || ev.target
  for (const t of ['focusin', 'beforeinput', 'pointerdown', 'mousedown', 'keydown']) addEventListener(t, ev => { const e = at(ev); first(box(e) || box(e?.closest?.('label')?.control)); if (t !== 'focusin') acted = Date.now() }, true)
  for (const t of ['input', 'change']) addEventListener(t, ev => edit(box(at(ev))), true)
  addEventListener('click', ev => { if (at(ev)?.closest?.('[role=switch],[role=checkbox],[role=radio],[role=option],[role=menuitemcheckbox],[role=menuitemradio],[aria-pressed]')) chose = Date.now() }, true)
  const saves = () => all('button,input[type=submit],[role=button]').filter(e => SAVE.test(norm(name(e))))
  const bare = s => { s = String(s); if (/%[0-9a-f]{2}|\+/i.test(s) && !/^\s*[{[]/.test(s)) { try { s = decodeURIComponent(s.replace(/\+/g, ' ')) } catch {} } return ' ' + s.replace(/\\u([0-9a-f]{4})/gi, (_, h) => String.fromCharCode(parseInt(h, 16))).replace(/\\[nrt]/g, ' ').replace(/<[^<>]{0,300}>|&nbsp;|&#?\w{2,6};/g, ' ').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim() + ' ' }
  const nearby = u => { try { const s = h => h.split('.').slice(-2).join('.'); return s(new URL(u, location.href).hostname) === s(location.hostname) } catch { return false } }
  // `went` = what the page has sent since: [{ at, u, b }], only what was answered well.
  // Would it warn before leaving? Chrome itself passes over that question when it does not count the clicks here as a person's, so the page is asked directly.
  const warns = () => { try { const e = document.createEvent('BeforeUnloadEvent'); e.initEvent('beforeunload', false, true); dispatchEvent(e); return e.defaultPrevented || !!e.returnValue } catch { return false } }
  const unsaved = (raw = []) => {
    const went = raw.filter(w => { try { return !NOSAVE.test(new URL(w.u, location.href).pathname) && !/"(is_?)?(auto_?save|draft)"\s*:\s*(true|1)/i.test(w.b || '') } catch { return false } }).map(w => ({ at: w.at, b: bare(w.b || ''), kept: nearby(w.u) && !/"query"\s*:\s*"\s*(query\b|\{)/.test(w.b || '') }))
    const saved = t => went.some(w => w.kept && w.at >= t - 50), text = [], other = []
    for (const [e, t] of edits) {
      if (!e.isConnected) { edits.delete(e); continue }; const v = holds(e); if (v === was.get(e)) continue
      if (e.type === 'file' || /^(checkbox|radio|range|color)$/.test(e.type) || e.localName === 'select' || !T(v)) { other.push({ e, t }); continue }
      if (e.type === 'search' || LOOK.test([e.getAttribute('role'), e.name, e.id, e.placeholder, e.getAttribute('type'), e.getAttribute('aria-label'), name(e)].join(' ')) || e.name === 'q' || e.closest('[role=search]')) continue
      text.push({ e, t, v: bare(v) })
    }
    const has = (w, x) => w.at >= x.t - 50 && x.v.trim() && w.b.includes(x.v)
    const left = text.find(x => !went.some(w => has(w, x) && (x.v.trim().length > 2 || text.some(y => y !== x && y.v.trim().length > 2 && has(w, y)))))
    const label = e => cut(name(e) || T(e.placeholder) || e.name || e.localName, 40)
    if (left) return { why: 'text typed and not sent', where: label(left.e), text: left.e.type === 'password' ? '' : cut(T(holds(left.e)), 90) }
    const f = all('input[type=file]').find(e => e.files?.length && !saved(edits.get(e) || 0)); if (f) return { why: 'a file chosen and not sent', where: label(f), text: cut([...f.files].map(x => x.name).join(', '), 90) }
    const q = all('dialog[open],[aria-modal=true],[role=alertdialog]').find(e => acted && seen(e) && !/cookie|consent|עוגיות/i.test(e.className + ' ' + e.id + ' ' + e.innerText.slice(0, 400))); if (q) return { why: 'a window is open on it', where: cut(T(q.getAttribute('aria-label') || q.querySelector('h1,h2,h3,[role=heading]')?.innerText || q.innerText), 60), text: '' }
    const last = other.reduce((a, x) => Math.max(a, x.t), chose), on = acted && !saved(acted) || last && !saved(last) ? saves().filter(e => !off(e) && seen(e)) : []
    if (last && !saved(last) && on.length) return { why: 'something changed and not saved', where: label(other.at(-1)?.e || on[0]), text: '' }
    const woke = on.find(e => greyed.has(e)); if (acted && !saved(acted) && woke) return { why: 'something changed and not saved', where: label(woke), text: '' }
    if (acted && OPEN.test(document.body?.innerText || '')) return { why: 'the page says that changes are not saved', where: '', text: '' }
    for (const i of all('iframe,frame')) { try { const r = i.contentWindow?.C?.unsaved?.(raw); if (r) return r } catch {} }
    return acted && warns() ? { why: 'the page says that something in it is not saved', where: '', text: '' } : null
  }

  new MutationObserver(() => { moved = performance.now() }).observe(document, { subtree: true, childList: true, characterData: true, attributes: true, attributeFilter: ['disabled', 'hidden', 'open', 'aria-expanded', 'aria-selected', 'aria-checked', 'aria-hidden', 'aria-busy', 'value'] })
  globalThis.C = { screen, unsaved, aim, tap, focus, put, read, choose, still, has, back, api, show, table, calls: seenCalls, scroll, door, clicked: () => clicked, disarm: () => { armed = null }, text: q => T((q ? document.querySelector(q) : document.body)?.innerText), $: q => document.querySelector(q), $$: q => all(q), find: (text, d = 'click') => find({ text, do: d }), get, name }
})()
