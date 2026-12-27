// Page: the `page` tool. One web page, worked from the inside: its content as data, clicks and typing that need no mouse, several pages at once, and what the eye does not see.
import AppKit

struct Held: Error { let word: String }  // needs their own yes first

extension Act {
  func page() async -> ToolOut {
    let t0 = Date()
    let off = ToolOut(text: "The user stopped you. Do nothing more until told.", isError: true)
    let h = Hands.shared
    guard await turn() else { return off }
    defer { place?.pad.give() }
    Tools.mark(1)
    defer { Tools.mark(-1) }
    let p = Paging(lane)
    let now = h.turn
    let skip = before()
    defer { p.leave() }
    var s = await next(0)
    var done: [String] = []
    var kinds: [String] = []
    var failed = false
    var i = 0
    var left = false
    var redo = skip != nil
    do { try await p.enter(tab, going: s?["do"] as? String == "goto" ? s : nil, steps: s != nil) } catch is Stopped { return off } catch {
      _ = await whole()
      log("page \(tab.prefix(30)): \(error.localizedDescription.prefix(160))")
      return ToolOut(text: error.localizedDescription + (Chrome.shared.on ? "" : ". Work with look and act instead"), isError: true)
    }
    while let x = s {
      kinds.append(x["do"] as? String ?? "?")
      if lane == "main", i > 0, h.turn != now, h.sinceTold > 2 {
        left = true
        break
      }
      if redo, let line = skip?.same(i, x) {
        done.append(line)
        i += 1
        s = await next(i)
        continue
      }
      redo = false
      do {
        let line =
          "\(i + 1). "
          + (try await p.step(x) { k in  // this one never runs ahead of the whole call
            guard await self.whole() else { throw Stopped() }
            if !(await Gate.permitted(
              k, "\(tab) \(Gate.text(x))", confirmed: self.l.withLock { self.yes }, asked: self.l.withLock { self.args["asked"] as? String ?? "" },
              lane: self.lane))
            {
              throw Held(word: k.word)
            }
          })
        done.append(line)
        l.withLock { ran.append(line) }
      } catch is Stopped { return off } catch is Said {
        left = true
        i += 1
        break
      } catch let e as Held {
        done.append(
          Tools.front(lane)
            ? "\(i + 1). " + (await Gate.no(e.word, "this step ", lane))
            : "\(i + 1). NOT DONE: \(e.word) needs the user's own yes, which a helper cannot get. Finish the rest and say in your answer what is waiting for him"
        )
        failed = true
        break
      } catch {
        done.append(
          "\(i + 1). FAILED: \(p.g?.dialog.map { "the page asks: \"\($0.text.prefix(300))\". Answer with a dialog step" } ?? error.localizedDescription)"
        )
        failed = true
        break
      }
      i += 1
      s = await next(i)
      if s != nil { try? await p.settle() }
    }
    let ahead = Date().timeIntervalSince(t0)
    guard await whole() else { return off }
    if left {
      let n = l.withLock { steps.count }
      done.append("(he has just said something new\(i < n ? "; steps \(i + 1)-\(n) were not done, do them next if they still fit" : ""))")
    }
    try? await p.settle()
    let r = await p.show(args, failed: failed)
    log(
      "page \(tab == "front" ? "front" : "\(lane) own") \(kinds.joined(separator: ",")) \(Int(Date().timeIntervalSince(t0) * 1000)) ms\(early ? ", steps ran while it was written \(Int(ahead * 1000))" : "")\(failed ? ", failed: \(done.last?.prefix(120) ?? "")" : "")"
    )
    return ToolOut(text: (done + r.text).joined(separator: "\n"), jpeg: r.jpeg, isError: failed)
  }
}

final class Paging {
  let c = Chrome.shared, h = Hands.shared, lane: String
  var tab = Chrome.Tab(id: ""), own = false, front = false, g: Sheet!, began: Date?, raised = false, lent = false, gone = false,
    known: Set<String> = [], name = "", again: Chrome.Past?
  init(_ l: String) { lane = l }
  func check() throws { if Crew.halted(lane) { throw Stopped() } }
  func nap(_ s: Double, said now: Int? = nil) async throws {
    let end = Date().addingTimeInterval(s)
    repeat {
      try check()
      if let now, lane == "main", h.turn != now { throw Said() }
      try? await Task.sleep(nanoseconds: UInt64(min(0.012, max(0.001, end.timeIntervalSinceNow)) * 1e9))
    } while Date() < end
  }
  static func q(_ v: Any?) -> String {
    guard let v, let d = try? JSONSerialization.data(withJSONObject: [v]) else { return "undefined" }
    return String(String(decoding: d, as: UTF8.self).dropFirst().dropLast())
  }
  @discardableResult func js(_ code: String, timeout: Double = 8) async throws -> Any? {
    if let d = g.dialog { throw Oops("the page asks: \"\(d.text.prefix(300))\"") }
    return try await c.js(g, code, timeout: timeout)
  }

  // MARK: which page
  func enter(_ name: String, going: Obj?, steps: Bool) async throws {
    self.name = name
    let now = Date()
    try check()
    try await c.open()
    front = name.lowercased() == "front"
    let main = Tools.front(lane)
    if front {
      if !main { throw Oops("a helper has no page in front: give your tab a name of its own and start with a goto step") }
      tab = try await c.front()
    } else {
      await c.calm(name, lane: lane)
      if main, going == nil { again = c.was(name, lane: lane) }  // one of its own that was put away: that one is meant, not a tab of the user's with such a name
      if let t = c.named(name, lane: lane, own: going != nil || again != nil) {
        tab = t.tab
        own = t.own
        if !own, !main, steps {
          throw Oops(
            "\"\(tab.title.prefix(50))\" is the user's own open page: a helper may only read there. Open the address in a tab of your own (another name, start with goto)"
          )
        }
      } else if let again {
        tab = try await c.fresh(name, lane: lane, in: c.profiles.contains { $0.ctx == again.ctx } ? again.ctx : nil)
        own = true
        try await attach()
        try await load(again.url)
        try await settle()
        return
      } else if let going {
        tab = try await c.fresh(name, lane: lane, in: try await way(going, near: nil).first)
        own = true
      } else {
        throw Oops(
          "no page like \"\(name)\". Open now: "
            + c.tabs.filter { !$0.title.isEmpty }.prefix(24).map { "\($0.title.prefix(40))" }.joined(separator: " ; ")
            + ". A page of your own in the background starts with a goto step")
      }
    }
    try await attach()
    if own, g.woke > now {
      began = g.woke
      known = c.known
      try await settle()
    }  // it slept: what it does on waking comes first
  }
  func attach() async throws {
    let n = try await c.sheet(tab.id, own: own, hold: true)
    leave()
    g = n
  }
  func leave() {
    guard let old = g else { return }
    if lent {
      lent = false
      c.focus(old, false)
    }
    old.free()
    g = nil
  }

  // MARK: in which of their browser profiles
  private func way(_ s: Obj, near: String?) async throws -> [String] {
    if let p = s["profile"] as? String, !p.isEmpty { return [try c.profile(p)] }
    guard let u = Self.address(s["url"] as? String ?? s["text"] as? String ?? "") else { return [] }
    return await c.order(Web.host(u.absoluteString), near: near)
  }
  /// The page as it is after opening `to`: does it ask to sign in instead?
  private func locked(_ to: String) async -> Bool { ((try? await js("C.door()", timeout: 2)) as? Obj).map { Self.asks($0, for: to) } ?? false }
  static func asks(_ s: Obj, for to: String) -> Bool {
    func door(_ u: String) -> Bool {
      u.lowercased().range(
        of: "(^|[/.?&=#_-])(log-?in|sign-?in|o?auth2?|sso|wp-login|session/new)([/.?&=#_-]|$)|//accounts\\.", options: .regularExpression) != nil
    }
    let n = (s["n"] as? NSNumber)?.intValue ?? 0
    let len = (s["len"] as? NSNumber)?.intValue ?? 0
    let pw = s["pw"] as? Bool == true
    let words = s["asks"] as? Bool == true
    return !door(to) && (pw && (words ? n < 40 : n < 12) || words && n < 15 && len < 1500 || (pw || words) && door(s["at"] as? String ?? ""))
  }
  private func load(_ to: String) async throws {
    act()
    let t = Date()
    let r = try await c.send("Page.navigate", ["url": to], in: g.session, timeout: 20)
    if let e = r["errorText"] as? String, !e.isEmpty { throw Oops("\(to) did not open: \(e)") }
    if r["loaderId"] != nil { while g.moved < t, Date().timeIntervalSince(t) < 10 { try await nap(0.015) } }
  }
  /// The same address in their other open profiles, all at once; the first one that lets them in, in the order given.
  private func elsewhere(_ to: String, _ way: [String]) async -> Paging? {
    let runs = way.filter { $0 != tab.ctx }.prefix(2).enumerated().map { i, x in
      Task { () -> Paging? in
        let p = Paging(lane)
        guard let t = try? await c.fresh("\(name) try\(i)", lane: lane, in: x) else { return nil }
        p.tab = t
        p.own = true
        do {
          try await p.attach()
          try await p.load(to)
          try await p.settle()
          if !(await p.locked(to)) { return p }
        } catch {}
        c.put([p.tab.id])
        return nil
      }
    }
    for (i, r) in runs.enumerated() {
      if let p = await r.value {
        for x in runs[(i + 1)...] { Task { if let q = await x.value { c.put([q.tab.id]) } } }
        return p
      }
    }
    return nil
  }
  private func reach(_ to: String, _ s: Obj) async throws -> String {
    let at = c.tab(tab.id)
    let way = try await way(s, near: at.map { Web.blank($0.url) } ?? true ? nil : at?.ctx)
    let many = c.profiles.count > 1
    if let x = way.first, let at, !at.ctx.isEmpty, at.ctx != x {
      let old = tab.id
      tab = try await c.fresh(name, lane: lane, in: x)
      try await attach()
      c.put([old])
    }
    try await load(to)
    guard many, way.count > 1 else { return "opened \(to)" }
    let x = c.tab(tab.id)?.ctx ?? tab.ctx
    try await settle()
    guard g.dialog == nil, await locked(to) else { return "opened \(to)" }
    guard let p = await elsewhere(to, way) else {
      try check()
      return "opened \(to). It asks for a login, in the user's other open browser profiles too"
    }
    c.put([tab.id])
    leave()
    tab = p.tab
    g = p.g
    c.call(tab.id, name, lane)
    let y = c.called(c.tab(tab.id)?.ctx ?? tab.ctx)
    Know.settle(Web.host(to), y)
    return "opened \(to) in his browser profile \(y): in \(c.called(x)) it asks for a login"
  }
  /// The page in front asks for a login. When they are signed in to it in another open profile, that window comes forward with it.
  private func shown(_ u: URL, _ line: String) async throws -> String {
    guard front, c.profiles.count > 1 else { return line }
    let to = u.absoluteString
    try await settle()
    guard g.dialog == nil, await locked(to) else { return line }
    let x = c.tab(tab.id)?.ctx ?? tab.ctx
    guard let p = await elsewhere(to, await c.order(Web.host(to))) else {
      try check()
      return line + ". It asks for a login, in the user's other open browser profiles too"
    }
    let y = c.called(c.tab(p.tab.id)?.ctx ?? p.tab.ctx)
    c.put([p.tab.id])
    guard !y.isEmpty else { return line }
    Know.settle(Web.host(to), y)
    h.raise(profile: y)
    _ = try await h.visit(u, newTab: false)
    for _ in 0..<60 {
      if let t = try? await c.front(), t.ctx != x {
        tab = t
        break
      }
      try await nap(0.05)
    }
    try await attach()
    began = Date()
    known = c.known
    return "opened \(to) in the window of [\(y)]: [\(c.called(x))] asks for a login there"
  }
  /// Before touching: the page they look at comes to the front, a page behind behaves as if it had.
  private func act() {
    began = Date()
    known = c.known
    if front {
      if !raised {
        raised = true
        let h = h
        DispatchQueue.global(qos: .userInitiated).async { if let b = h.browser() { h.raise(b) } }
      }
    } else if !own, !lent {
      lent = true
      c.focus(g, true)
    }
  }

  // MARK: waiting
  /// After a step: the page answers, or is quiet.
  func settle() async throws {
    guard let t = began else { return }
    began = nil
    try await nap(0.05)
    while g.dialog == nil {
      let gone = Date().timeIntervalSince(t)
      let new = g.moved >= t
      if gone > (new ? 9 : 3.5) { break }
      let open = g.busy(since: t.addingTimeInterval(-0.02))  // what the step has set going: something being saved is waited for; a request for reading may be one that is meant to stay open
      if new && g.loading || open.writes > 0 || open.reads > 0 && gone < (new ? 1.2 : 0.8) {
        try await nap(0.03)
        continue
      }
      let s = try? await js("C.still()", timeout: 1.5) as? Obj
      let ms = (s?["ms"] as? NSNumber)?.doubleValue ?? 0
      if s != nil, s?["busy"] as? Bool != true || gone > (new ? 5 : 2.8), ms >= (open.reads > 0 ? 450 : 110) || gone > (open.reads > 0 ? 2.2 : 1.4) {
        break
      }
      try await nap(0.03)
    }
    if let n = c.openedBy(tab.id, before: known) {
      tab = n
      try await attach()
      if own { c.adopt(n.id, lane) }
      for _ in 0..<100 where g.loading { try await nap(0.03) }
    }  // the click opened another tab: the work goes on there
  }
  func aim(_ s: Obj, _ what: String, patience: Double = 7) async throws -> Obj {
    var o: Obj = ["do": what]
    for k in ["id", "text", "selector", "in"] { if let v = s[k], (v as? String)?.isEmpty != true { o[k] = v } }
    guard o["id"] != nil || o["text"] != nil || o["selector"] != nil else { throw Oops("say what: text, id or selector") }
    if again != nil, o["id"] != nil, o["text"] == nil, o["selector"] == nil {
      throw Oops("this tab had been put away and was opened again: the ids are new. Take them from the page below, or use text")
    }
    let t0 = Date()
    let said = "\"\(o["text"] ?? o["selector"] ?? "[\(o["id"] ?? "")]")\""
    while true {
      let a = try await js("C.aim(\(Self.q(o)))") as? Obj
      let t = Date().timeIntervalSince(t0)
      if let a, !(a["off"] as? Bool ?? false) && !(a["hidden"] as? Bool ?? false) || t > 1.6 || o["id"] != nil && a["hidden"] as? Bool == true {
        return a
      }
      if a == nil, o["id"] != nil { throw Oops("\(said) is not on the page any more; read it again") }
      if t > patience { throw Oops("nothing like \(said) on this page") }
      try await nap(0.05)
    }
  }
  private func num(_ a: Obj, _ k: String) -> Double { (a[k] as? NSNumber)?.doubleValue ?? 0 }
  private func able(_ a: Obj) throws {
    if a["off"] as? Bool == true {
      let w = a["why"] as? String ?? ""
      throw Oops("\"\(a["name"] ?? "")\" is disabled\(w.isEmpty ? "" : ": " + w)")
    }
  }

  // MARK: hands
  private func press(_ a: Obj) async throws {
    let id = Int(num(a, "id"))
    let cover = a["cover"] as? String ?? ""
    let t = Date()
    if a["hidden"] as? Bool == true || !cover.isEmpty {
      try await js("C.tap(\(id))")
      return
    }
    if front {
      let z = max(0.2, num(a, "z") / Double(NSScreen.main?.backingScaleFactor ?? 2))
      let at = CGPoint(x: num(a, "sx") + num(a, "x") * z, y: num(a, "sy") + num(a, "y") * z)
      DispatchQueue.main.async { if Conductor.live { Conductor.shared.stage?.ping(at) } }
    }
    let z = try await zoom(num(a, "z"))
    let e: Obj = ["x": num(a, "x") * z, "y": num(a, "y") * z, "button": "left", "clickCount": 1]
    c.post("Input.dispatchMouseEvent", e.merging(["type": "mouseMoved", "button": "none"]) { $1 }, in: g.session)
    c.post("Input.dispatchMouseEvent", e.merging(["type": "mousePressed", "buttons": 1]) { $1 }, in: g.session)
    _ = try? await c.send("Input.dispatchMouseEvent", e.merging(["type": "mouseReleased"]) { $1 }, in: g.session, timeout: 1.2)
    for _ in 0..<8 {
      if g.moved >= t || g.dialog != nil { return }
      let hit = try? await js("C.clicked()", timeout: 1.2) as? Bool
      if hit == true || g.moved >= t { return }
      if hit == false { break }
      try await nap(0.02)
    }
    if g.moved < t, g.dialog == nil {
      log("page: the click did not arrive, pressed from the inside")
      try? await js("C.disarm()")
      try await js("C.tap(\(id))")
    }
  }
  private static var zooms: [String: Double] = [:]  // CSS pixels to window points; asked once per page and zoom level
  private func zoom(_ z: Double) async throws -> Double {
    let k = g.session + " \(z)"
    if let v = Self.zooms[k] { return v }
    let m = try await c.send("Page.getLayoutMetrics", in: g.session)
    let v = ((m["cssVisualViewport"] as? Obj)?["zoom"] as? NSNumber)?.doubleValue ?? 1
    if Self.zooms.count > 60 { Self.zooms = [:] }
    Self.zooms[k] = v
    return v
  }
  static let keys: [String: (String, String, Int, String)] = [
    "enter": ("Enter", "Enter", 13, "\r"), "return": ("Enter", "Enter", 13, "\r"), "escape": ("Escape", "Escape", 27, ""),
    "esc": ("Escape", "Escape", 27, ""), "tab": ("Tab", "Tab", 9, ""), "backspace": ("Backspace", "Backspace", 8, ""),
    "delete": ("Backspace", "Backspace", 8, ""), "space": (" ", "Space", 32, " "),
    "up": ("ArrowUp", "ArrowUp", 38, ""), "down": ("ArrowDown", "ArrowDown", 40, ""), "left": ("ArrowLeft", "ArrowLeft", 37, ""),
    "right": ("ArrowRight", "ArrowRight", 39, ""), "home": ("Home", "Home", 36, ""), "end": ("End", "End", 35, ""),
    "pageup": ("PageUp", "PageUp", 33, ""), "pagedown": ("PageDown", "PageDown", 34, ""),
  ]
  func key(_ combo: String) async throws {
    let w = combo.lowercased().replacingOccurrences(of: "arrow", with: "").split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
    guard let last = w.last else { throw Oops("no key given") }
    var m = 0
    for x in w.dropLast() { m |= ["alt": 1, "option": 1, "ctrl": 2, "control": 2, "cmd": 4, "command": 4, "meta": 4, "shift": 8][x] ?? 0 }
    let k = Self.keys[last] ?? (last.count == 1 ? (last, "Key" + last.uppercased(), Int(last.uppercased().utf8.first ?? 0), last) : nil)
    guard let k else { throw Oops("unknown key \(combo)") }
    var e: Obj = ["key": k.0, "code": k.1, "windowsVirtualKeyCode": k.2, "modifiers": m]
    if m & 7 == 0, !k.3.isEmpty { e["text"] = k.3 }
    if m == 4, last == "a" { e["commands"] = ["selectAll"] }
    c.post("Input.dispatchKeyEvent", e.merging(["type": e["text"] == nil ? "rawKeyDown" : "keyDown"]) { $1 }, in: g.session)
    e["text"] = nil
    _ = try? await c.send("Input.dispatchKeyEvent", e.merging(["type": "keyUp"]) { $1 }, in: g.session, timeout: 1.5)
  }

  // MARK: steps
  static func address(_ s: String) -> URL? {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    return URL(string: t.contains("://") || t.hasPrefix("about:") ? t : "https://" + t)
  }
  func step(_ s: Obj, ask: (Gate) async throws -> Void) async throws -> String {
    try check()
    func str(_ k: String) -> String { (s[k] as? String) ?? (s[k] as? NSNumber)?.stringValue ?? "" }
    let op = str("do")
    if let d = g.dialog, op != "dialog" { throw Oops("the page asks: \"\(d.text.prefix(300))\". Answer with a dialog step") }
    if Pointer.now.hides(op, front: front, lane: lane) {
      throw Oops("the user chose to see the work on the screen: do this step with act, by its visible text")
    }
    switch op {
    case "goto":
      guard let u = Self.address(str("url").isEmpty ? str("text") : str("url")), let sch = u.scheme?.lowercased(),
        ["http", "https", "about"].contains(sch)
      else { throw Oops("goto needs a web address") }
      let to = u.absoluteString
      if own { return try await reach(to, s) }
      if front, !str("profile").isEmpty {
        h.raise(profile: c.called(try c.profile(str("profile"))))
        tab = try await c.front()
        try await attach()
      }
      if front, Web.flat(tab.url) != Web.flat(to), let b = h.browser(), !h.onMine(b.win), !Web.blank(tab.url) {
        let r = try await h.visit(u, newTab: false)
        began = Date()
        known = c.known
        for _ in 0..<60 {
          if let t = try? await c.front(), Web.host(t.url) == Web.host(to) || t.id != tab.id {
            tab = t
            break
          }
          try await nap(0.05)
        }
        try await attach()
        return try await shown(u, r)
      }
      if front, let b = h.browser() { h.own(b.win) }
      try await load(to)
      return try await shown(u, "opened \(to)")
    case "back":
      act()
      try await js("history.back()")
      return "went back"
    case "reload":
      act()
      let t = Date()
      try await c.send("Page.reload", in: g.session)
      while g.moved < t, Date().timeIntervalSince(t) < 10 { try await nap(0.02) }
      return "reloaded"
    case "click":
      let a = try await aim(s, "click")
      let name = a["name"] as? String ?? ""
      let hidden = a["hidden"] as? Bool == true
      try able(a)
      if let k = Gate.risk(step: ["do": "click"], label: name) ?? Gate.risk(step: ["do": "click"], label: str("text")) { try await ask(k) }
      if hidden, s["id"] == nil {
        let w = a["why"] as? String ?? ""
        throw Oops("\"\(name)\" [\(Int(num(a, "id")))] is there but hidden\(w.isEmpty ? "" : " (\(w))"): open what holds it, or click it by its id")
      }
      act()
      if own, !(a["href"] as? String ?? "").isEmpty {
        try await js("(e => { e = e && e.closest('a'); if (e) e.target = '' })(C.get(\(Int(num(a, "id")))))")
      }
      try await press(a)
      let cover = a["cover"] as? String ?? ""
      return "clicked \(a["kind"] ?? "") \"\(name)\""
        + (hidden
          ? " (it is hidden, pressed from the inside)"
          : cover.isEmpty
            ? "" : cover == "outside" ? " (out of sight, pressed from the inside)" : " (\"\(cover)\" lies over it, pressed from the inside)")
    case "fill", "type":
      let v = str("value")
      let a = try await aim(s, "fill")
      let id = Int(num(a, "id"))
      let name = a["name"] as? String ?? ""
      try able(a)
      let long = try await js("(e => !!e && (e.isContentEditable || e.localName === 'textarea'))(C.get(\(id)))") as? Bool == true
      let enter = s["enter"] as? Bool == true
      if long, enter { try await ask(Gate.kinds[0]) }  // Enter in a text box sends the message
      act()
      let f = try await js("C.focus(\(id))") as? Obj
      func flat(_ x: String) -> String { x.filter { !$0.isWhitespace && !"\u{200e}\u{200f}\u{202a}\u{202b}\u{202c}".contains($0) } }
      if f?["plain"] as? Bool == true || v.isEmpty {
        try await js("C.put(\(id), \(Self.q(v)))")
      } else {
        try await c.send("Input.insertText", ["text": v], in: g.session, timeout: 5)
        let now = flat(try await js("C.read(\(id))") as? String ?? "")
        if now != flat(v), !(long && now.contains(flat(v).prefix(20))) { try await js("C.put(\(id), \(Self.q(v)))") }
      }
      let now = try await js("C.read(\(id))") as? String ?? ""
      if enter { try await key("enter") }
      return "\"\(name)\" = \"\(now.prefix(80))\"" + (enter ? " + Enter" : "")
        + (flat(now) != flat(v) && !long ? " (the field changed what was typed)" : "")
    case "select":
      let a = try await aim(s, "select")
      let id = Int(num(a, "id"))
      try able(a)
      act()
      if a["native"] as? Bool == true {
        let r = try await js("C.choose(\(id), \(Self.q(str("value"))))") as? Obj
        if let no = r?["no"] as? [String] { throw Oops("no such option; there are: " + no.joined(separator: " | ")) }
        return "\"\(a["name"] ?? "")\" = \"\(r?["ok"] ?? "")\""
      }
      try await press(a)
      try await settle()
      let o = try await aim(["text": str("value")], "click", patience: 4)
      act()
      try await press(o)
      return "\"\(a["name"] ?? "")\" = \"\(o["name"] ?? "")\""
    case "check":
      let want = s["on"] as? Bool ?? true
      let a = try await aim(s, "check")
      try able(a)
      func on(_ a: Obj) -> Bool { (a["on"] as? Bool) ?? ["on", "true", "checked", "selected", "pressed"].contains(a["on"] as? String ?? "") }
      if on(a) == want { return "\"\(a["name"] ?? "")\" was already \(want ? "on" : "off")" }
      act()
      try await press(a)
      try await nap(0.06)
      let b = try? await aim(["id": Int(num(a, "id"))], "see", patience: 0.3)
      return "\"\(a["name"] ?? "")\" "
        + (b.map { on($0) == want } ?? true ? (want ? "on" : "off") : "pressed, but it does not show as \(want ? "on" : "off")")
    case "press":
      let k = str("key")
      if k.lowercased().hasSuffix("enter"),
        try await js("(e => !!e && (e.isContentEditable || e.localName === 'textarea'))(document.activeElement)") as? Bool == true
      {
        try await ask(Gate.kinds[0])
      }
      act()
      try await key(k)
      return "pressed \(k)"
    case "scroll":
      let to = str("to").isEmpty ? (str("text").isEmpty ? "down" : str("text")) : str("to")
      if ["top", "bottom", "up", "down"].contains(to) {
        began = Date()
        known = c.known
        let r = try await js("C.scroll(\(Self.q(to)))") as? Obj
        return "scrolled \(to)\(Int(num(r ?? [:], "left")) <= 2 ? ", the end" : "")"
      }
      let a = try await aim(["text": to], "see")
      return "scrolled to \"\(a["name"] ?? "")\""
    case "wait":
      let now = h.turn
      let t = str("text")
      let top = min(45, (s["seconds"] as? NSNumber)?.doubleValue ?? 12)
      let t0 = Date()
      if t.isEmpty {
        try await nap(top, said: now)
        return "waited"
      }
      while Date().timeIntervalSince(t0) < top {
        if try await js("C.has(\(Self.q(t)))") as? Bool == true { return "\"\(t)\" is there" }
        try await nap(0.08, said: now)
      }
      throw Oops("\"\(t)\" did not appear within \(Int(top)) s")
    case "api": return try await api(s, ask)
    case "upload":
      let files = (s["files"] as? [String] ?? [str("files")]).filter { !$0.isEmpty }.map { ($0 as NSString).expandingTildeInPath }
      if let m = files.first(where: { !FileManager.default.fileExists(atPath: $0) }) { throw Oops("no such file: \(m)") }
      if files.isEmpty { throw Oops("upload needs files: full paths") }
      try await ask(Gate.kinds[0])
      let a = try await aim(s, "upload")
      act()
      guard let o = try await c.js(g, "C.get(\(Int(num(a, "id"))))", object: true) as? String else { throw Oops("that file field is gone") }
      try await c.send("DOM.setFileInputFiles", ["files": files, "objectId": o], in: g.session)
      return "attached " + files.map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
    case "dialog":
      guard let d = g.dialog else { throw Oops("no question is open on the page") }
      let yes = s["accept"] as? Bool ?? true
      if yes, d.kind != "alert", let k = Gate.risk(words: d.text) { try await ask(k) }
      if yes, !own, d.kind == "beforeunload" { try await ask(Gate.kinds[3]) }  // leaving would lose what they typed
      began = Date()
      known = c.known
      var o: Obj = ["accept": yes]
      if s["value"] != nil { o["promptText"] = str("value") }
      try await c.send("Page.handleJavaScriptDialog", o, in: g.session)
      return "answered \"\(d.text.prefix(80))\": \(yes ? "yes" : "no")"
    case "show":
      if front { return "it is in front already" }
      if own, c.tab(tab.id)?.type != "page" {
        h.raise(profile: c.called(c.tab(tab.id)?.ctx ?? ""))
        return try await h.visit(URL(string: c.tab(tab.id)?.url ?? tab.url) ?? URL(string: "about:blank")!, newTab: false)
      }
      try await c.send("Target.activateTarget", ["targetId": tab.id])
      try await nap(0.08)
      if let b = h.browser() { h.raise(b) }
      return "\"\(tab.title.prefix(60))\" is in front"
    case "close":
      guard own else { throw Oops("only a tab of your own can be closed here") }
      gone = true
      began = nil
      try await c.send("Target.closeTarget", ["targetId": tab.id])
      return "closed"
    default: throw Oops("unknown step \"\(op)\"")
    }
  }

  // MARK: data
  static let risky: [(String, Int)] = [
    (#"delet|remov|destroy|cancel|unsubscrib|revoke|terminat|wipe|purge|trash|log.?out|sign.?out|מחק|מחיק|מחוק|הסר|הסיר|בטל"#, 1),
    (#"send|publish|broadcast|dispatch|resend|invite|שלח|שליח|לשלוח|פרסם"#, 0),
    (#"\bpay|payment|charge|refund|purchase|checkout|transfer|withdraw|שלם|תשלום|חיוב|זיכוי"#, 2),
  ]
  private func api(_ s: Obj, _ ask: (Gate) async throws -> Void) async throws -> String {
    let path = s["path"] as? String ?? s["url"] as? String ?? ""
    let base = URL(string: c.tab(tab.id)?.url ?? tab.url)
    let m = (s["method"] as? String ?? "GET").uppercased()
    guard let u = URL(string: path, relativeTo: base)?.absoluteURL, let o = Sheet.origin(u) else { throw Oops("api needs a path") }
    guard o == base.flatMap(Sheet.origin) || g.origins.contains(o) else { throw Oops("this page does not work with \(o)") }
    let words = (u.path + " " + (u.query ?? "") + " " + (m == "GET" ? "" : Self.q(s["body"]))).lowercased()
    if m != "GET", m != "HEAD" {
      let k = m == "DELETE" ? Gate.kinds[1] : Self.risky.first { words.range(of: $0.0, options: .regularExpression) != nil }.map { Gate.kinds[$0.1] }
      if let k {
        try await ask(k)
      } else if !(Know.system(u.host ?? "") != nil || g.requests.contains { $0.method == m && URL(string: $0.url)?.path == u.path }) {
        try await ask(Gate.kinds[3])
      }  // elsewhere, only what the page has itself been seen to do
    } else if u.path.lowercased().range(of: #"delet|remov|destroy|unsubscrib|log.?out|sign.?out|cancel"#, options: .regularExpression) != nil {
      try await ask(Gate.kinds[1])
    }
    let pick = s["pick"] as? String ?? ""
    if let w = Self.unsafe(pick) { throw Oops("pick may only read (\(w))") }
    var q: Obj = ["url": u.absoluteString, "method": m, "headers": g.heads(for: u)]
    if let b = s["body"], !(b is NSNull) { q["body"] = b }
    if m != "GET" {
      began = Date()
      known = c.known
    }
    let r =
      try await js(
        "(async () => { const r = await C.api(\(Self.q(q))\(Self.picking(pick))); return { s: r.status, t: r.type || '', n: r.n, o: C.show(r.out, \(Int(num(s, "max")) > 0 ? min(20000, Int(num(s, "max"))) : 6000)) } })()",
        timeout: 25) as? Obj ?? [:]
    let code = Int(num(r, "s"))
    let t = r["t"] as? String ?? ""
    return
      "\(m) \(u.path) → \(code)\(r["n"].map { ", \($0) items" } ?? "")\(t.isEmpty ? "" : " (\(t))")\([401, 403].contains(code) && g.heads(for: u).isEmpty ? " (the page adds a key of its own to its requests, not seen yet: reload the page, then ask again)" : "")\n\(r["o"] ?? "")"
  }
  static func picking(_ p: String) -> String {
    p.isEmpty ? "" : ", d => (" + fence + "return (" + (p.contains("=>") && !p.hasPrefix("d.") && !p.hasPrefix("d[") ? "(\(p))(d)" : p) + ")})())"
  }
  static func reading(_ body: String) -> String { "(async () => { const v = await \(fence)\(body)})(); return C.show(v, 9000) })()" }
  // What Claude writes for reading may only read. The names that act are not there, and the words for reaching them are refused.
  static let fence =
    "(() => { const fetch = undefined, XMLHttpRequest = undefined, WebSocket = undefined, EventSource = undefined, navigator = undefined, localStorage = undefined, sessionStorage = undefined, indexedDB = undefined, caches = undefined, history = undefined, open = undefined, postMessage = undefined, Worker = undefined, Function = undefined, chrome = undefined, window = { innerWidth, innerHeight, scrollX, scrollY, getComputedStyle }, self = window, globalThis = window, top = window, parent = window, frames = window; "
  static func unsafe(_ s: String) -> String? {
    s.range(
      of:
        #"\b(fetch|XMLHttpRequest|sendBeacon|WebSocket|EventSource|eval|Function|constructor|import|cookie|localStorage|sessionStorage|indexedDB|caches|innerHTML|outerHTML|insertAdjacent\w*|setAttribute\w*|removeAttribute|append\w*|prepend|replace(With|Children)|remove|submit|requestSubmit|reset|dispatchEvent|click|focus|write|execCommand|defaultView|ownerDocument|contentWindow|postMessage|pushState|replaceState|serviceWorker|assign|tap|put|choose|api|aim)\s*(\(|\.|\[|=|`)|\b(location|href|src|action|value|checked|disabled|textContent|innerText|cookie)\s*=[^=]|\[\s*(["'`][^\]]*["'`]\s*\+|[^\]]*\.(join|concat|reverse|fromCharCode))|\\u[0-9a-f{]|\\x[0-9a-f]|__proto__|Reflect|Proxy|\bcookie\b"#,
      options: [.regularExpression, .caseInsensitive]
    ).map { String(s[$0].prefix(30)) }
  }

  // MARK: what they get to see
  func show(_ a: Obj, failed: Bool) async -> (text: [String], jpeg: Data?) {
    var o: [String] = []
    var pic: Data?
    let url = c.tab(tab.id)?.url ?? tab.url
    if let d = g.dialog { return (["--- page now ---", "(the page asks, and waits for a dialog step: \"\(d.text.prefix(400))\")"], nil) }
    if gone || c.tab(tab.id) == nil { return (["(the tab is closed)"], nil) }
    do {
      if let code = a["js"] as? String, !code.isEmpty {
        if let w = Self.unsafe(code) {
          o.append("js was not run: it may only read, \"\(w)\" is not allowed; to act, use steps")
        } else {
          let body = code.range(of: #"(^|[;{\s])return\b"#, options: .regularExpression) != nil ? code : "return (\(code))"
          let v: Any?
          do { v = try await js(Self.reading(body), timeout: 15) } catch { v = "failed, \(error.localizedDescription)" }
          o.append("js: \(v ?? "undefined")")
          if a["steps"] == nil, a["find"] == nil, a["inside"] as? Bool != true { return (o, nil) }
        }
      }
      let find = a["find"] as? String ?? ""
      let s = try await js("C.screen(\(Self.q(["whole": a["whole"] as? Bool ?? (a["steps"] == nil && find.isEmpty), "find": find] as Obj)))") as? Obj
      let who = c.profiles.count > 1 ? c.called(c.tab(tab.id)?.ctx ?? "") : ""
      o += ["--- page now\(who.isEmpty ? "" : " [\(who)]") ---", s?["head"] as? String ?? url]
      let n = Know.arrive(url)
      if !n.isEmpty { o.append(n) }
      if own { o.append("(your own tab, in the background: the user does not see it)") }
      if again != nil {
        o.append("(it had been put away after a while without use, and was opened again at its address: check that it is where you left it)")
      }
      if Tools.front(lane), let w = c.left(but: tab.id) { o.append(w) }
      o.append(s?["text"] as? String ?? "")
      if a["inside"] as? Bool == true {
        o += ["--- behind the scenes ---", try await js("C.back()", timeout: 12) as? String ?? ""]
        var seen: Set<String> = []
        let r = g.requests.filter { seen.insert($0.method + $0.url).inserted }.suffix(30).map { r in
          let u = URL(string: r.url)
          return
            "\(r.method) \(r.url.hasPrefix(base(url)) ? String(r.url.dropFirst(base(url).count).prefix(140)) : String(r.url.prefix(140)))\(r.status > 0 ? " → \(r.status)" : "")\(u == nil ? "" : "")"
        }
        let older = try await js("C.calls().slice(-30).join('\\n')") as? String ?? ""
        if !r.isEmpty {
          o += ["Requests this page makes (usable in an api step):"] + r
        } else if !older.isEmpty {
          o += ["Requests this page made (usable in an api step):", String(older.prefix(3000))]
        }
        if !g.errors.isEmpty { o += ["Errors in the page:"] + g.errors.suffix(8) }
      }
    } catch { o.append("(the page cannot be read right now: \(error.localizedDescription))") }
    if a["image"] as? Bool == true {
      let hid = own && c.tab(tab.id)?.type != "page"
      pic = hid ? nil : await shot()
      if pic == nil {
        o.append(
          hid
            ? "(no picture: this tab is hidden and Chrome does not draw it. The text above is the whole page; a show step puts it in front of the user)"
            : "(no picture of this page)")
      }
    }
    return (o, pic)
  }
  private func base(_ u: String) -> String { URL(string: u).flatMap(Sheet.origin) ?? u }
  func shot() async -> Data? {
    guard
      let r = try? await c.send("Page.captureScreenshot", ["format": "jpeg", "quality": 70, "optimizeForSpeed": true], in: g.session, timeout: 5),
      let s = r["data"] as? String, let d = Data(base64Encoded: s), let i = NSBitmapImageRep(data: d)?.cgImage
    else { return nil }
    let k = min(1, 1280 / Double(max(i.width, i.height)))
    if k == 1 { return d }
    let w = Int(Double(i.width) * k)
    let h = Int(Double(i.height) * k)
    guard
      let x = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return d }
    x.interpolationQuality = .medium
    x.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
    return x.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .jpeg, properties: [.compressionFactor: 0.6]) }
  }
}
