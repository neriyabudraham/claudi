// Chrome.swift: a direct line into their own Chrome (the DevTools protocol, over the browser's socket). Pages are read and worked from the inside, also ones that are not in front.
import AppKit

struct Oops: LocalizedError {
  let text: String
  init(_ t: String) { text = t }
  var errorDescription: String? { text }
}
typealias Obj = [String: Any]
func pick(_ s: String, _ re: String) -> String? {
  guard let r = try? NSRegularExpression(pattern: re), let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges > 1
  else { return nil }
  return Range(m.range(at: 1), in: s).map { String(s[$0]) }
}  // the first group

final class Chrome: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
  static let shared = Chrome()
  struct Tab {
    let id: String
    var url = "", title = "", type = "", ctx = "", opener = ""
  }
  static var folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Google/Chrome")
  static let script: String = Bundle.main.url(forResource: "page", withExtension: "js").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

  let l = NSLock()
  private var ws: URLSessionWebSocketTask?, up = false, n = 0, waiting: [Int: (c: CheckedContinuation<Obj, Error>, s: String?)] = [:],
    failed = Date.distantPast, why = ""
  private var opening: Task<Void, Error>?
  var list: [String: Tab] = [:], pages: [String: Sheet] = [:], mine: [String: String] = [:]  // pages by session, own tabs by "lane name"
  var ages = Ages(), tending = false, touched: [String: Date] = [:], refused: [String: Date] = [:], closing: Set<String> = [],
    past: [String: Past] = [:], stays: [String: Stay] = [:]  // Idle.swift: by tab, only past by "lane name"
  private var ready: [String: [String]] = [:], names: [String: String] = [:], kept = Date.distantPast  // by browser profile: blank pages kept waiting, and what they call it
  private(set) var home = ""  // the profile they used last
  var on: Bool { l.withLock { up } }
  var trouble: String { l.withLock { why } }

  // MARK: the line
  /// The port on which this process itself listens, asked of the system.
  static func port(_ pid: pid_t) -> Int? {
    let one = MemoryLayout<proc_fdinfo>.stride
    let size = Int(proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0))
    guard size > 0 else { return nil }
    var all = [proc_fdinfo](repeating: proc_fdinfo(), count: size / one + 64)
    var found: [Int] = []
    let got = Int(proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &all, Int32(all.count * one))) / one
    for f in all.prefix(max(0, got)) where Int(f.proc_fdtype) == Int(PROX_FDTYPE_SOCKET) {
      var s = socket_fdinfo()
      guard proc_pidfdinfo(pid, f.proc_fd, PROC_PIDFDSOCKETINFO, &s, Int32(MemoryLayout<socket_fdinfo>.size)) > 0,
        Int(s.psi.soi_kind) == Int(SOCKINFO_TCP)
      else { continue }
      let t = s.psi.soi_proto.pri_tcp
      if Int(t.tcpsi_state) == Int(TSI_S_LISTEN) { found.append(Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: t.tcpsi_ini.insi_lport)))) }
    }
    return found.contains(9222) ? 9222 : found.first
  }
  /// Chrome writes its full address to a file in its own folder, which macOS may keep closed to Claudi. A Chrome that asks "Allow remote debugging?" answers at the short address too, and asks the same question.
  static func address(_ port: Int, _ file: String?) -> String {
    let f = (file ?? "").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    return "ws://127.0.0.1:\(port)" + (f.count > 1 && f[0] == "\(port)" && f[1].hasPrefix("/devtools/browser") ? f[1] : "/devtools/browser")
  }
  func open() async throws {
    let t: Task<Void, Error>? = l.withLock {
      if up { return nil }
      if let t = opening { return t }
      let t = Task { try await self.dial() }
      opening = t
      return t
    }
    guard let t else { return }
    defer { l.withLock { if opening == t { opening = nil } } }
    do { try await t.value } catch {
      l.withLock { why = error.localizedDescription }
      throw error
    }
  }
  private func dial() async throws {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").first else {
      throw Oops("Chrome is not running")
    }
    guard let p = Self.port(app.processIdentifier),
      let url = URL(string: Self.address(p, try? String(contentsOf: Self.folder.appendingPathComponent("DevToolsActivePort"), encoding: .utf8)))
    else {
      throw Oops("Chrome does not allow it yet: the user has to switch on \"Allow remote debugging\" once, at chrome://inspect/#remote-debugging")
    }
    if (CGSessionCopyCurrentDictionary() as? Obj)?["CGSSessionScreenIsLocked"] as? Bool == true { throw Oops("the Mac is locked") }
    if Date().timeIntervalSince(failed) < 300 { throw Oops("Chrome did not let Claudi in a moment ago") }
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = 86400
    c.timeoutIntervalForResource = 86400 * 30
    let s = URLSession(configuration: c, delegate: self, delegateQueue: nil).webSocketTask(with: url)
    let t0 = Date()
    s.maximumMessageSize = 64 << 20
    l.withLock { ws = s }
    s.resume()
    hear(s)
    var seen: Date?
    var pressed = Date.distantPast
    while !on {  // Chrome holds a new line until "Allow remote debugging?" is answered; it is answered here, because it was asked for here
      try? await Task.sleep(nanoseconds: 60_000_000)
      if on { break }
      if AXIsProcessTrusted(), let yes = asks(app) {  // Chrome ignores a press on a question that has only just appeared, and presses that follow one another quickly
        if seen == nil { seen = Date() }
        if Date().timeIntervalSince(seen!) > 0.7, Date().timeIntervalSince(pressed) > 2 {
          pressed = Date()
          AXUIElementPerformAction(yes, kAXPressAction as CFString)
          log("Chrome asked, answered after \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
        }
      }
      if Date().timeIntervalSince(t0) > 25 || l.withLock({ ws !== s }) {
        failed = Date()
        s.cancel()
        throw Oops("Chrome did not answer")
      }
    }
    await here()
    _ = try await send("Target.setDiscoverTargets", ["discover": true])
    touch(0)
    log("inside Chrome after \(Int(Date().timeIntervalSince(t0) * 1000)) ms, \(l.withLock { list.count }) targets")
  }
  private func asks(_ app: NSRunningApplication) -> AXUIElement? {
    let h = Hands.shared
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    for w in h.els(ax, kAXWindowsAttribute) {
      for s in h.els(w, kAXChildrenAttribute) where h.role(s) == "AXSheet" {
        var words = ""
        var yes: AXUIElement?
        func go(_ e: AXUIElement, _ d: Int) {
          let r = h.role(e)
          let t = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].compactMap { h.attr(e, $0) as? String }.joined(separator: " ")
          words += t + " "
          if r == "AXButton",
            t.trimmingCharacters(in: .whitespaces).range(
              of: "^((זה בסדר|אישור|אפשר|לאפשר|Allow|OK) ?)+$", options: [.regularExpression, .caseInsensitive]) != nil
          {
            yes = e
          }
          if d < 9 { for k in h.els(e, kAXChildrenAttribute) { go(k, d + 1) } }
        }
        go(s, 0)
        if let yes, words.range(of: "ניפוי|debug|DevTools", options: [.regularExpression, .caseInsensitive]) != nil { return yes }
      }
    }
    return nil
  }
  func urlSession(_ s: URLSession, webSocketTask t: URLSessionWebSocketTask, didOpenWithProtocol p: String?) {
    l.withLock {
      if t === ws {
        up = true
        why = ""
      }
    }
  }
  private func hear(_ s: URLSessionWebSocketTask) {
    s.receive { [weak self] r in
      guard let self else { return }
      switch r {
      case .failure(let e): self.lost(s, e)
      case .success(let m):
        var d = Data()
        if case .string(let t) = m { d = Data(t.utf8) } else if case .data(let b) = m { d = b }
        if let o = (try? JSONSerialization.jsonObject(with: d)) as? Obj { self.take(o) }
        self.hear(s)
      }
    }
  }
  private func lost(_ s: URLSessionWebSocketTask, _ e: Error) {
    let w: [CheckedContinuation<Obj, Error>] = l.withLock {
      guard ws === s else { return [] }
      if up { log("Chrome closed the line") }
      ws = nil
      up = false
      list = [:]
      pages = [:]
      mine = [:]
      ready = [:]
      names = [:]
      kept = .distantPast
      touched = [:]
      refused = [:]
      closing = []
      stays = [:]
      defer { waiting = [:] }
      return waiting.values.map(\.c)
    }
    w.forEach { $0.resume(throwing: Oops("Chrome closed the line")) }
  }
  private func end(_ id: Int, _ r: Result<Obj, Error>) { l.withLock { waiting.removeValue(forKey: id) }?.c.resume(with: r) }
  func free(_ s: String, _ why: String) {
    let w = l.withLock { () -> [CheckedContinuation<Obj, Error>] in
      let k = waiting.filter { $0.value.s == s }
      k.keys.forEach { waiting[$0] = nil }
      return k.values.map(\.c)
    }
    w.forEach { $0.resume(throwing: Oops(why)) }
  }
  private func write(_ method: String, _ params: Obj, _ s: String?, _ c: CheckedContinuation<Obj, Error>?) -> Int {  // what is written first arrives first
    let (w, id): (URLSessionWebSocketTask?, Int) = l.withLock {
      n += 1
      let to = up ? ws : nil
      if to != nil, let c { waiting[n] = (c, s) }
      return (to, n)
    }
    guard let w else {
      c?.resume(throwing: Oops("Chrome is not connected"))
      return id
    }
    var m: Obj = ["id": id, "method": method, "params": params]
    if let s { m["sessionId"] = s }
    guard let d = try? JSONSerialization.data(withJSONObject: m) else {
      end(id, .failure(Oops("cannot be sent: \(method)")))
      return id
    }
    w.send(.string(String(decoding: d, as: UTF8.self))) { e in if let e { self.end(id, .failure(e)) } }
    return id
  }
  @discardableResult func send(_ method: String, _ params: Obj = [:], in s: String? = nil, timeout: Double = 10) async throws -> Obj {
    try await withCheckedThrowingContinuation { c in
      let id = write(method, params, s, c)
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
        self?.end(id, .failure(Oops("Chrome gave no answer within \(Int(timeout)) s")))
      }
    }
  }
  func post(_ method: String, _ params: Obj = [:], in s: String? = nil) { _ = write(method, params, s, nil) }  // nobody waits for the answer
  private func take(_ o: Obj) {
    if let id = o["id"] as? Int {
      if let e = o["error"] as? Obj {
        end(id, .failure(Oops(e["message"] as? String ?? "error")))
      } else {
        end(id, .success(o["result"] as? Obj ?? [:]))
      }
      return
    }
    let p = o["params"] as? Obj ?? [:]
    let m = o["method"] as? String ?? ""
    switch m {
    case "Target.targetCreated", "Target.targetInfoChanged":
      guard let t = p["targetInfo"] as? Obj, let id = t["targetId"] as? String else { return }
      func s(_ k: String) -> String { t[k] as? String ?? "" }
      l.withLock { list[id] = Tab(id: id, url: s("url"), title: s("title"), type: s("type"), ctx: s("browserContextId"), opener: s("openerId")) }
      if s("type") == "page" { touch() }
    case "Target.targetDestroyed": if let id = p["targetId"] as? String { ended(id) }
    case "Target.detachedFromTarget": if let s = p["sessionId"] as? String { l.withLock { pages[s] = nil } }
    default:
      if let s = o["sessionId"] as? String, let g = l.withLock({ pages[s] }) {
        g.take(m, p)
        if m == "Page.javascriptDialogOpening" { free(s, "the page has put up a question") }
      }
    }
  }

  // MARK: tabs
  var tabs: [Tab] { l.withLock { list.values.filter { $0.type == "page" && !$0.url.hasPrefix("devtools:") } } }
  func tab(_ id: String) -> Tab? { l.withLock { list[id] } }
  func front() async throws -> Tab {  // the tab they are looking at (or was, in Chrome's front window)
    try await open()
    let h = Hands.shared
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").first else {
      throw Oops("Chrome is not running")
    }
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    guard let w = h.window(ax) else { throw Oops("no Chrome window is open") }
    let url = h.page(w) ?? ""
    let title = Web.title((h.attr(w, kAXTitleAttribute) as? String) ?? "").page
    var c = tabs.filter { !url.isEmpty && $0.url == url }
    if c.isEmpty { c = tabs.filter { !$0.title.isEmpty && title.hasPrefix($0.title) } }
    if c.isEmpty, !url.isEmpty { c = tabs.filter { Web.flat($0.url) == Web.flat(url) } }
    if c.count > 1 {
      let t = c.filter { title.hasPrefix($0.title) }
      if !t.isEmpty { c = t }
    }
    if c.count > 1 {
      for t in c {
        if let g = try? await sheet(t.id),
          (try? await js(g, "document.visibilityState === 'visible' && document.hasFocus()", timeout: 1)) as? Bool == true
        {
          return t
        }
      }
      for t in c {
        if let g = try? await sheet(t.id), (try? await js(g, "document.visibilityState", timeout: 1)) as? String == "visible" { return t }
      }
    }
    guard let t = c.first else {
      throw Oops("the page in front (\(url.isEmpty ? title : Web.host(url))) cannot be read from the inside; use look and act")
    }
    return t
  }
  func named(_ words: String, lane: String, own: Bool = false) -> (tab: Tab, own: Bool)? {
    if let id = l.withLock({ () -> String? in
      let id = mine["\(lane) \(words.lowercased())"]
      if let id { touched[id] = Date() }
      return id
    }), let t = tab(id) {
      return (t, true)
    }
    return own ? nil : Self.pick(words, tabs, now: l.withLock { home }).map { ($0, false) }
  }
  /// Which open page is meant: by the words of its title, then of its address (never of the random part behind a "?"), those of the profile in use first.
  static func pick(_ words: String, _ tabs: [Tab], now: String = "") -> Tab? {
    let w = Web.norm(words).split(separator: " ").map(String.init)
    guard !w.isEmpty else { return nil }
    func bits(_ s: String) -> [Substring] { s.split { !$0.isLetter && !$0.isNumber } }
    func far(_ t: Tab) -> Int? {
      let title = Web.norm(t.title)
      let all = Web.norm(t.url)
      let at = all.replacingOccurrences(of: "\\?.*|#(?![/!]).*", with: "", options: .regularExpression)
      let a = bits(title)
      let b = bits(at)
      var other = 0
      for x in w where !(a.contains { $0 == x } || x.count > 2 && title.contains(x)) {
        guard
          x.contains("?") ? all.contains(x) : bits(x).count > 1 ? at.contains(x) : b.contains(where: { $0 == x || x.count > 2 && $0.hasPrefix(x) })
        else { return nil }
        other = 1000
      }
      return other + (t.ctx == now ? 0 : 500) + min(t.title.count, 400)
    }
    return tabs.compactMap { t in far(t).map { (t, $0) } }.min { $0.1 < $1.1 }?.0
  }
  /// A page of Claudi's own that does not show in the tab strip, in the profile `x` or in the one they are using now.
  func fresh(_ name: String, lane: String, in x: String? = nil) async throws -> Tab {
    try await open()
    let now = await here()
    let x = x ?? now
    var id = l.withLock { () -> String? in ready[x]?.isEmpty == false ? ready[x]!.removeLast() : nil }
    if id == nil, x == now { id = (try await send("Target.createTarget", ["url": "about:blank", "hidden": true]))["targetId"] as? String }
    if id == nil { id = try await beside(x) }
    guard let id else { throw Oops("Chrome opened no page") }
    call(id, name, lane)
    touch(1.5)
    return l.withLock {
      if list[id] == nil { list[id] = Tab(id: id, url: "about:blank", type: "other", ctx: x) }
      return list[id]!
    }
  }
  func call(_ id: String, _ name: String, _ lane: String) {
    l.withLock {
      let k = "\(lane) \(name.lowercased())"
      mine = mine.filter { $0.value != id }
      mine[k] = id
      past[k] = nil
      touched[id] = Date()
    }
    tend()
  }
  /// Done with pages of their own. A hidden one in a profile the user is not in now is kept: no new one could be opened there.
  func put(_ ids: [String]) {
    for id in ids {
      let s = l.withLock { () -> String? in
        mine = mine.filter { $0.value != id }
        lose(id)
        guard let t = list[id], t.type != "page", !t.ctx.isEmpty, t.ctx != home, ready[t.ctx, default: []].count < 2,
          let g = pages.values.first(where: { $0.tab == id }), g.dialog == nil
        else { return nil }
        ready[t.ctx, default: []].append(id)
        pages[g.session] = nil
        return g.session
      }
      if let s {
        post("Page.navigate", ["url": "about:blank"], in: s)
        post("Target.detachFromTarget", ["sessionId": s])
      } else {
        post("Target.closeTarget", ["targetId": id])
      }
    }
  }
  func isMine(_ id: String, _ lane: String) -> Bool { l.withLock { mine.contains { $0.value == id && $0.key.hasPrefix(lane + " ") } } }
  func adopt(_ id: String, _ lane: String) {
    l.withLock {
      mine["\(lane) opened-\(id.prefix(6))"] = id
      touched[id] = Date()
    }
    tend()
  }
  private func lose(_ id: String) {
    touched[id] = nil
    refused[id] = nil
    stays[id] = nil
  }  // under the lock
  func drop(_ lane: String) {
    let ids = l.withLock { () -> [String] in
      let k = mine.filter { $0.key.hasPrefix(lane + " ") && !$0.key.contains(" opened-") }
      k.keys.forEach { mine[$0] = nil }
      return Array(k.values)
    }
    put(ids)
  }
  func openedBy(_ id: String, before: Set<String>) -> Tab? {
    l.withLock { list.values.first { $0.opener == id && $0.type == "page" && !before.contains($0.id) } }
  }
  var known: Set<String> { l.withLock { Set(list.keys) } }

  // MARK: their browser profiles
  // Each profile is a signed-in world of its own, and a hidden page opens only in the one they used last. So a blank page is kept waiting in each one they use.
  @discardableResult private func here() async -> String {
    if let c = (try? await send("Target.getBrowserContexts", timeout: 2))?["defaultBrowserContextId"] as? String, !c.isEmpty {
      l.withLock { home = c }
    }
    return l.withLock { home }
  }
  private func touch(_ after: Double = 1) {
    guard
      l.withLock({
        let ok = up && Date().timeIntervalSince(kept) > 4
        if ok { kept = Date() }
        return ok
      })
    else { return }
    Task.detached(priority: .utility) {
      try? await Task.sleep(nanoseconds: UInt64(after * 1e9))
      await self.keep()
    }
  }
  private func keep() async {
    let now = await here()
    let open = Set(tabs.map(\.ctx))
    let want = open.count > 1 ? 2 : 1
    guard on, open.contains(now) else { return }
    while l.withLock({ ready[now, default: []].count < want }) {
      guard let id = (try? await send("Target.createTarget", ["url": "about:blank", "hidden": true]))?["targetId"] as? String else { break }
      l.withLock { ready[list[id]?.ctx ?? now, default: []].append(id) }
    }
    if open.count > 1, !open.isSubset(of: Set(l.withLock { Array(names.keys) })) { naming() }
  }
  /// A page is gone. When it was the last one of a profile they have closed, nothing of Claudi's may stay behind in it.
  private func ended(_ id: String) {
    let left = l.withLock { () -> [String] in
      let t = list.removeValue(forKey: id)
      lose(id)
      pages = pages.filter { $0.value.tab != id }
      mine = mine.filter { $0.value != id }
      ready = ready.mapValues { $0.filter { $0 != id } }
      guard let t, t.type == "page", !list.values.contains(where: { $0.type == "page" && $0.ctx == t.ctx }) else { return [] }
      let w = ready.removeValue(forKey: t.ctx) ?? []
      return w + mine.values.filter { list[$0]?.ctx == t.ctx }
    }
    left.forEach { post("Target.closeTarget", ["targetId": $0]) }
  }
  /// The title of a window carries the name of its profile, and the page in it is one of the open tabs.
  private func naming() {
    let n = Self.match(titles, tabs)
    l.withLock { names.merge(n) { $1 } }
  }
  private var titles: [String] {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").first else { return [] }
    let h = Hands.shared
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(ax, 0.25)
    return h.els(ax, kAXWindowsAttribute).compactMap { h.attr($0, kAXTitleAttribute) as? String }
  }
  static func match(_ windows: [String], _ tabs: [Tab]) -> [String: String] {
    var o: [String: String] = [:]
    for w in windows {
      let t = Web.title(w)
      guard !t.profile.isEmpty, !t.page.isEmpty else { continue }
      var c = tabs.filter { $0.title == t.page }
      if c.isEmpty { c = tabs.filter { $0.title.count > 3 && t.page.hasPrefix($0.title) } }
      let x = Set(c.map(\.ctx))
      if x.count == 1, let x = x.first, !x.isEmpty { o[x] = t.profile }
    }
    return o
  }
  /// The open profiles as (id, name); the name is empty until its window has been seen.
  var profiles: [(ctx: String, name: String)] {
    let o = Set(tabs.map(\.ctx)).subtracting([""])
    return l.withLock { o.map { ($0, names[$0] ?? "") } }
  }
  func called(_ x: String) -> String { l.withLock { names[x] ?? "" } }
  func profile(_ words: String) throws -> String {
    naming()
    let w = Web.norm(words).split(separator: " ")
    let p = profiles
    if let x = p.first(where: { p in !p.name.isEmpty && !w.isEmpty && w.allSatisfy { Web.norm(p.name).contains($0) } }) { return x.ctx }
    throw Oops(
      "no open browser profile like \"\(words)\"; open now: " + p.map { $0.name.isEmpty ? "(one without a name)" : $0.name }.joined(separator: " ; "))
  }
  /// Where to open an address: where it worked before, where the work is, where they are now, and then their other open profiles, those with that site open first.
  func order(_ host: String, near: String? = nil) async -> [String] {
    let now = await here()
    if profiles.contains(where: { $0.name.isEmpty }) { naming() }
    let known = Know.place(host)
    return Self.order(host, tabs, now: now, near: near, known: known.isEmpty ? nil : profiles.first { $0.name == known }?.ctx)
  }
  static func order(_ host: String, _ tabs: [Tab], now: String, near: String?, known: String?) -> [String] {
    var n: [String: Int] = [:]
    for t in tabs where !t.ctx.isEmpty { n[t.ctx, default: 0] += Web.host(t.url) == host ? 1000 : 1 }
    var o: [String] = []
    for x in [known, near, now].compactMap({ $0 }) + n.keys.sorted(by: { (n[$0]!, $0) > (n[$1]!, $1) }) where n[x] != nil && !o.contains(x) {
      o.append(x)
    }
    return o.isEmpty ? [now] : o
  }
  /// A tab at the back of a window of that profile: the way in when the user has moved on to another one and no page is left waiting. No window comes to the front.
  private func beside(_ x: String) async throws -> String {
    let was = known
    let p = called(x)
    let shown = titles.map(Web.title).filter { $0.profile == p }.map(\.page)
    for t in tabs.filter({ $0.ctx == x && $0.url.hasPrefix("http") }).sorted(by: { shown.contains($0.title) && !shown.contains($1.title) }).prefix(4)
    {
      guard let g = try? await sheet(t.id) else { continue }
      _ = try? await js(
        g,
        "(() => { const a = document.createElement('a'); a.href = 'about:blank'; a.rel = 'noopener'; a.dispatchEvent(new MouseEvent('click', { metaKey: true, cancelable: true })) })()",
        timeout: 1.5)
      for _ in 0..<50 {
        if let n = l.withLock({ list.values.first { $0.ctx == x && $0.type == "page" && !was.contains($0.id) && Web.blank($0.url) } }) {
          log("a tab at the back of \(p)")
          return n.id
        }
        try await Task.sleep(nanoseconds: 20_000_000)
      }
    }
    throw Oops("no page could be opened in the browser profile \(p)")
  }

  // MARK: inside a tab
  /// With work the page is held, awake, until free() of the sheet: nobody puts it to sleep or away in the middle.
  func sheet(_ tab: String, own: Bool = false, work: Bool = true, hold: Bool = false) async throws -> Sheet {
    let (old, woke) = l.withLock { () -> (Sheet?, Bool) in
      guard let g = pages.values.first(where: { $0.tab == tab }) else { return (nil, false) }
      if work { g.used = Date() }
      if hold { g.hold() }
      let w = own && work && !g.lit
      if w {
        g.lit = true
        g.woke = Date()
      }
      return (g, w)
    }
    if let old {
      if woke { focus(old, true) }
      return old
    }
    let s = (try await send("Target.attachToTarget", ["targetId": tab, "flatten": true]))["sessionId"] as? String ?? ""
    let g = Sheet(s, tab)
    if hold { g.hold() }
    if !work { g.used = .distantPast }
    l.withLock { pages[s] = g }
    post("Page.enable", in: s)
    post("Log.enable", in: s)
    post("Network.enable", ["maxTotalBufferSize": 4 << 20, "maxResourceBufferSize": 1 << 20, "maxPostDataSize": 100_000], in: s)
    if own, self.tab(tab)?.type != "page" {
      post("Emulation.setDeviceMetricsOverride", ["width": 1440, "height": 900, "deviceScaleFactor": 1, "mobile": false], in: s)
    }  // a page without a window has no size of its own: sites would lay themselves out for nothing, and there would be no picture
    if own {
      if work { focus(g, true) }
      post("Page.addScriptToEvaluateOnNewDocument", ["source": "window.open = u => { if (u) location.href = u; return window }"], in: s)
    }  // a page of their own never opens a window on the user's screen
    post("Page.addScriptToEvaluateOnNewDocument", ["source": Self.script, "worldName": "claudi", "runImmediately": true], in: s)
    let f = try await send("Page.getFrameTree", in: s)
    g.frame = ((f["frameTree"] as? Obj)?["frame"] as? Obj)?["id"] as? String ?? ""
    return g
  }
  func focus(_ g: Sheet, _ on: Bool) {
    g.lit = on
    post("Emulation.setFocusEmulationEnabled", ["enabled": on], in: g.session)
  }  // a page nobody looks at behaves as if it were in front; never while only reading one of the user's (a chat would count as read)
  func rest(_ after: Double = 600) {
    let old = l.withLock { () -> [String] in
      let k = pages.filter { p in Date().timeIntervalSince(p.value.used) > after && !p.value.held && !mine.values.contains(p.value.tab) }
      k.keys.forEach { pages[$0] = nil }
      return Array(k.keys)
    }
    old.forEach { post("Target.detachFromTarget", ["sessionId": $0]) }
  }
  private func world(_ g: Sheet) async throws -> Int {
    if let w = g.world { return w }
    let w =
      (try await send("Page.createIsolatedWorld", ["frameId": g.frame, "worldName": "claudi"], in: g.session))["executionContextId"] as? Int ?? 0
    let r = try await send("Runtime.evaluate", ["expression": "typeof C", "contextId": w, "returnByValue": true], in: g.session)
    if (r["result"] as? Obj)?["value"] as? String != "object" {
      try await send("Runtime.evaluate", ["expression": Self.script, "contextId": w], in: g.session)
    }
    g.world = w
    return w
  }
  @discardableResult func js(_ g: Sheet, _ code: String, timeout: Double = 8, object: Bool = false) async throws -> Any? {
    var last: Error = Oops("the page is not ready")
    let t0 = Date()
    while Date().timeIntervalSince(t0) < timeout {
      do {
        let r = try await send(
          "Runtime.evaluate",
          ["expression": code, "contextId": try await world(g), "awaitPromise": true, "returnByValue": !object, "userGesture": true], in: g.session,
          timeout: timeout)
        if let x = r["exceptionDetails"] as? Obj {
          let e = (x["exception"] as? Obj)?["description"] as? String ?? x["text"] as? String ?? "error"
          throw Oops("in the page: " + String(e.split(separator: "\n").first ?? ""))
        }
        let v = r["result"] as? Obj
        return object ? v?["objectId"] : v?["value"]
      } catch let e as Oops
        where e.text.range(of: "context|navigated|frame with the given|No frame", options: [.regularExpression, .caseInsensitive]) != nil
        && !e.text.hasPrefix("in the page")
      {
        g.world = nil
        last = e
        try await Task.sleep(nanoseconds: 20_000_000)  // it has just moved to another page
        if let f = try? await send("Page.getFrameTree", in: g.session), let id = ((f["frameTree"] as? Obj)?["frame"] as? Obj)?["id"] as? String {
          g.frame = id
        }
      }
    }
    throw last
  }
}

// Sheet: what is known about one page from the outside: the requests it makes, a question it has put up, whether it is still loading.
final class Sheet: @unchecked Sendable {
  struct Call {
    let method: String, url: String
    var status = 0, size = 0, type = ""
    let at = Date()
  }
  let session: String, tab: String
  private let l = NSLock()
  private var _world: Int?, _frame = "", _dialog: (kind: String, text: String)?, _loading = false, _used = Date(),
    flying: [String: (at: Date, write: Bool)] = [:], calls: [String: Call] = [:], order: [String] = [], heads: [String: [String: String]] = [:],
    bad: [String] = [], _moved = Date.distantPast
  private var _lit = false, _woke = Date.distantPast, _held = 0, writes: [(id: String, at: Double, url: String, body: String, code: Int)] = []
  init(_ s: String, _ t: String) {
    session = s
    tab = t
  }
  var world: Int? {
    get { l.withLock { _world } }
    set { l.withLock { _world = newValue } }
  }
  var frame: String {
    get { l.withLock { _frame } }
    set { l.withLock { _frame = newValue } }
  }
  var used: Date {
    get { l.withLock { _used } }
    set { l.withLock { _used = newValue } }
  }
  var lit: Bool {
    get { l.withLock { _lit } }
    set { l.withLock { _lit = newValue } }
  }  // made to behave as if it were in front
  var woke: Date {
    get { l.withLock { _woke } }
    set { l.withLock { _woke = newValue } }
  }  // when it was last brought back from sleep
  var held: Bool { l.withLock { _held > 0 } }  // somebody works in it now
  func hold() { l.withLock { _held += 1 } }
  func free() {
    l.withLock {
      _held = max(0, _held - 1)
      _used = Date()
    }
  }
  /// What the page has sent, and was answered well: page.js compares it with what was typed. It goes nowhere but into the page it came from.
  var sent: [Obj] { l.withLock { writes.filter { (200..<400).contains($0.code) }.map { ["at": $0.at, "u": $0.url, "b": $0.body] } } }
  /// Something it is sending has not been answered or has not ended yet: an upload, an answer that is still coming in.
  var sending: Bool { l.withLock { flying.values.contains { $0.write && Date().timeIntervalSince($0.at) < 1800 } } }
  var dialog: (kind: String, text: String)? { l.withLock { _dialog } }
  var loading: Bool { l.withLock { _loading } }
  var moved: Date { l.withLock { _moved } }  // when the page was last replaced by another
  func busy(since t: Date) -> (reads: Int, writes: Int) {
    l.withLock {
      let f = flying.values.filter { $0.at >= t && Date().timeIntervalSince($0.at) < 6 }
      let w = f.filter(\.write).count
      return (f.count - w, w)
    }
  }
  func began(since t: Date) -> Bool { l.withLock { _moved >= t || _loading || calls.values.contains { $0.at >= t } } }
  static let plain: Set<String> = [
    "accept", "accept-language", "accept-encoding", "content-type", "content-length", "user-agent", "referer", "origin", "cookie", "host",
    "connection", "priority", "pragma", "cache-control", "if-none-match", "if-modified-since", "range", "x-requested-with",
  ]
  func take(_ m: String, _ p: Obj) {
    let id = p["requestId"] as? String ?? ""
    l.withLock {
      switch m {
      case "Page.frameNavigated":
        if let f = p["frame"] as? Obj, f["parentId"] == nil {
          _frame = f["id"] as? String ?? _frame
          _world = nil
          _loading = true
          _moved = Date()
          calls = calls.filter { Date().timeIntervalSince($0.value.at) < 3 }
          order = order.filter { calls[$0] != nil }
          bad = []
        }
      case "Page.domContentEventFired", "Page.loadEventFired", "Page.frameStoppedLoading":
        if m != "Page.frameStoppedLoading" || p["frameId"] as? String == _frame { _loading = false }
      case "Page.javascriptDialogOpening": _dialog = (p["type"] as? String ?? "", p["message"] as? String ?? "")
      case "Page.javascriptDialogClosed": _dialog = nil
      case "Network.requestWillBeSent":
        guard let r = p["request"] as? Obj, let u = r["url"] as? String, ["XHR", "Fetch", "Document"].contains(p["type"] as? String ?? "") else {
          return
        }
        let w = !["GET", "HEAD"].contains(r["method"] as? String ?? "GET")
        flying[id] = (Date(), w)
        if let b = p["redirectResponse"] as? Obj, let i = writes.lastIndex(where: { $0.id == id && $0.code == 0 }) {
          writes[i].code = b["status"] as? Int ?? 0
        }
        if w {
          writes.append(
            (id, ((p["wallTime"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970) * 1000, u, r["postData"] as? String ?? "", 0))
          if writes.count > 12 { writes.removeFirst() }
        }
        if p["type"] as? String == "Document" { return }
        if calls[id] == nil { order.append(id) }
        calls[id] = Call(method: r["method"] as? String ?? "GET", url: u)
        if order.count > 200 { calls[order.removeFirst()] = nil }
        if let h = r["headers"] as? [String: String], let o = URL(string: u).flatMap(Self.origin) {
          let own = h.filter { !Self.plain.contains($0.key.lowercased()) && !$0.key.lowercased().hasPrefix("sec-") && !$0.key.hasPrefix(":") }
          if !own.isEmpty { heads[o, default: [:]].merge(own) { $1 } }
        }
      case "Network.responseReceived":
        if let i = writes.lastIndex(where: { $0.id == id && $0.code == 0 }), let b = p["response"] as? Obj {
          writes[i].code = b["status"] as? Int ?? 0
        }
        if var c = calls[id], let r = p["response"] as? Obj {
          c.status = r["status"] as? Int ?? 0
          c.type = r["mimeType"] as? String ?? ""
          calls[id] = c
        }
      case "Network.loadingFinished":
        flying[id] = nil
        calls[id]?.size = Int((p["encodedDataLength"] as? NSNumber)?.doubleValue ?? 0)
      case "Network.loadingFailed":
        flying[id] = nil
        if p["canceled"] as? Bool != true, let c = calls[id] {
          bad.append("\(c.method) \(c.url.prefix(120)): \(p["errorText"] as? String ?? "failed")")
        }
      case "Log.entryAdded":
        if let e = p["entry"] as? Obj, e["level"] as? String == "error" {
          bad.append(String("\(e["text"] as? String ?? "") \((e["url"] as? String ?? "").prefix(120))".prefix(260)))
          if bad.count > 20 { bad.removeFirst() }
        }
      default: break
      }
    }
  }
  static func origin(_ u: URL) -> String? { u.host.map { "\(u.scheme ?? "https")://\($0)\(u.port.map { ":\($0)" } ?? "")" } }
  func heads(for u: URL) -> [String: String] { Self.origin(u).flatMap { o in l.withLock { heads[o] } } ?? [:] }  // what the page sends with its own requests (signed-in key and the like); stays here, Claude never sees it
  var origins: Set<String> { l.withLock { Set(calls.values.compactMap { URL(string: $0.url).flatMap(Self.origin) }) } }
  var requests: [Call] { l.withLock { order.compactMap { calls[$0] } } }
  var errors: [String] { l.withLock { bad } }
}
