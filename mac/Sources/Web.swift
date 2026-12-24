// Web: keeps working in the tab that is already in use, and searches with one wording after another until something is found.
import AppKit
import ApplicationServices

enum Web {
  struct Mine { var tab: AXUIElement, host: String, at: Date }  // the tab Claudi itself opened
  enum Go: Equatable { case stay, here, back, fresh }  // back = return to Claudi's own tab and go on there
  enum Found: Equatable { case hit(Int), empty, unclear }
  static let browsers: Set<String> = [
    "com.google.Chrome", "com.apple.Safari", "com.microsoft.edgemac", "com.brave.Browser", "company.thebrowser.Browser", "com.vivaldi.Vivaldi",
    "com.operasoftware.Opera", "org.chromium.Chromium", "org.mozilla.firefox",
  ]

  static func flat(_ u: String) -> String {
    var s = (u.removingPercentEncoding ?? u).lowercased()
    if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
    if s.hasPrefix("www.") { s.removeFirst(4) }
    while s.hasSuffix("/") || s.hasSuffix("#") { s.removeLast() }
    return s
  }
  /// The address bar really holds our address. Browsers complete a short address to a longer one from the history, and Return would then go there.
  static func took(_ shown: String, _ to: String) -> Bool { flat(shown) == flat(to) }
  static let slow = "still loading"
  /// "Page - Google Chrome - Name (Profile)" -> page and profile
  static func title(_ t: String) -> (page: String, profile: String) {
    guard let r = t.range(of: " [-–—] (Google Chrome( Canary| Beta)?|Chromium|Brave|Arc|Vivaldi)( [-–—] .+)?$", options: .regularExpression) else {
      return (t, "")
    }
    let tail = t[r].dropFirst(3)
    return (String(t[..<r.lowerBound]), tail.range(of: " [-–—] ", options: .regularExpression).map { String(tail[$0.upperBound...]) } ?? "")
  }
  static func host(_ u: String) -> String { String(flat(u).prefix { !"/?#".contains($0) }) }
  static func blank(_ u: String) -> Bool {
    u.isEmpty
      || u.range(of: "^(about:(blank|newtab|home)|favorites:|[a-z-]+://(newtab|new-tab-page|startpage)\\b)", options: .regularExpression) != nil
  }
  static func keeps(_ u: String) -> Bool {
    u.range(
      of:
        "docs\\.google\\.com/.+/d/|/edit\\b|/compose|[?&#]compose=|checkout|figma\\.com/(file|design)|wp-admin/post|canva\\.com/design|\\blocalhost\\b",
      options: [.regularExpression, .caseInsensitive]) != nil
  }  // work in progress: never navigate it away
  static func go(_ to: String, now: String?, onMine: Bool, hasMine: Bool, newTab: Bool) -> Go {
    guard let now else { return .fresh }
    if blank(now) { return .here }
    if newTab { return .fresh }
    if flat(to) == flat(now) { return .stay }
    if !keeps(now), onMine || host(now) == host(to) { return .here }
    return hasMine && !onMine ? .back : .fresh
  }
  static func empty(_ line: String) -> Bool {
    line.count <= 120
      && line.range(
        of:
          "לא נמצא|אין תוצאות|לא מצאנו|אין אנשי קשר|אין התאמ|אין פריטים|אין הודעות|לא קיימות|לא התקבלו תוצאות|לא תואמ|לא תאמו|(^|[^0-9])0 (תוצאות|פריטים|results|items)|no (results|match|contacts|items|messages|files)|nothing found|(not|n't) (match|find)",
        options: [.regularExpression, .caseInsensitive]) != nil
  }
  static func norm(_ s: String) -> String {
    var o = ""
    for u in s.lowercased().unicodeScalars {
      if (0x591...0x5C7).contains(u.value) && u.value != 0x5BE || "\"'׳״`".unicodeScalars.contains(u) { continue }
      o.unicodeScalars.append(["ם": "מ", "ן": "נ", "ץ": "צ", "ף": "פ", "ך": "כ", "-": " ", "־": " "][u] ?? u)
    }
    return o
  }
  static func verdict(_ lines: [String], _ q: String) -> Found {  // is what we looked for among the lines on the screen
    let want = norm(q).split(whereSeparator: \.isWhitespace).map(String.init)
    let digits = q.filter(\.isNumber)
    var hits = Set<String>()
    var none = false
    if want.isEmpty { return .unclear }
    for l in lines {
      guard let r = l.range(of: "^\\[\\d+\\] ", options: .regularExpression) else { continue }
      let body = String(l[r.upperBound...])
      if body.range(of: "^(TextField|TextArea|ComboBox|SearchField|RadioButton|Tab|MenuBarItem) ", options: .regularExpression) != nil { continue }  // the words typed, not something found
      if empty(body) {
        none = true
        continue
      }
      if body.range(of: "תוצאות|חיפוש|לחפש|חפש |results|search|did you mean|האם התכוונת", options: [.regularExpression, .caseInsensitive]) != nil {
        continue
      }
      let t = norm(body)
      if want.allSatisfy({ t.contains($0) }) || (digits.count > 6 && digits.count * 2 > q.count && body.filter(\.isNumber).contains(digits.suffix(9)))
      {
        let o = t.range(of: "^[a-z]+ ", options: .regularExpression)?.upperBound ?? t.startIndex
        hits.insert(String(t[o...].prefix(60)).replacingOccurrences(of: " = .*| \\(selected\\)", with: "", options: .regularExpression))
      }
    }
    return !hits.isEmpty ? .hit(hits.count) : none ? .empty : .unclear
  }
}

final class Once: @unchecked Sendable {
  private let l = NSLock()
  private var used = false
  func first() -> Bool {
    l.withLock {
      if used { return false }
      used = true
      return true
    }
  }
}
func limited<T>(_ s: Double, _ f: @escaping () async -> T?) async -> T? {  // a system call that never returns must not hold them up
  await withCheckedContinuation { k in
    let o = Once()
    Task.detached {
      let r = await f()
      if o.first() { k.resume(returning: r) }
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + s) { if o.first() { k.resume(returning: nil) } }
  }
}

extension Hands {
  func fail(_ m: String) -> Error { NSError(domain: "claudi", code: 6, userInfo: [NSLocalizedDescriptionKey: m]) }
  func isBrowser(_ a: NSRunningApplication?) -> Bool { Web.browsers.contains(a?.bundleIdentifier ?? "") }
  func role(_ e: AXUIElement) -> String { (attr(e, kAXRoleAttribute) as? String) ?? "" }
  func hunt(_ root: AXUIElement, _ roles: Set<String>, skip: Set<String> = [], limit: Int = 600) -> [AXUIElement] {  // breadth first
    var q = [root]
    var i = 0
    var out: [AXUIElement] = []
    while i < q.count, i < limit {
      let e = q[i]
      i += 1
      let r = role(e)
      if roles.contains(r) { out.append(e) }
      if !skip.contains(r) { q += els(e, kAXChildrenAttribute) }
    }
    return out
  }
  func area(_ w: AXUIElement) -> AXUIElement? {  // the page itself
    var q = [w]
    var i = 0
    while i < q.count, i < 400 {
      let e = q[i]
      i += 1
      if role(e) == "AXWebArea" { return e }
      q += els(e, kAXChildrenAttribute)
    }
    return nil
  }
  func page(_ w: AXUIElement) -> String? {
    if let d = attr(w, "AXDocument") as? String, !d.isEmpty { return d }
    guard let a = area(w) else { return nil }
    return (attr(a, "AXURL") as? URL)?.absoluteString ?? (attr(a, "AXURL") as? String)
  }
  func tabs(_ w: AXUIElement) -> [(e: AXUIElement, title: String, on: Bool)] {
    hunt(w, ["AXRadioButton"], skip: ["AXWebArea", "AXRadioButton", "AXToolbar"]).map {
      ($0, (attr($0, kAXTitleAttribute) as? String) ?? "", (attr($0, kAXValueAttribute) as? NSNumber)?.boolValue ?? false)
    }
  }
  func tab(_ w: AXUIElement) -> AXUIElement? { tabs(w).first { $0.on }?.e }
  func size(_ a: AXUIElement) -> Int {  // how much the page shows; -1 = this browser does not tell
    var out: AnyObject?
    let q =
      [
        "AXSearchKey": ["AXAnyTypeSearchKey"], "AXDirection": "AXDirectionNext", "AXResultsLimit": 300, "AXVisibleOnly": true,
        "AXImmediateDescendantsOnly": false,
      ] as CFDictionary
    return AXUIElementCopyParameterizedAttributeValue(a, "AXUIElementsForSearchPredicate" as CFString, q, &out) == .success
      ? ((out as? [AXUIElement])?.count ?? -1) : -1
  }
  /// The browser to work in: the one in front, otherwise the default one if it is open.
  func browser() -> (app: NSRunningApplication, ax: AXUIElement, win: AXUIElement)? {
    var f = front()
    if !isBrowser(f) {
      f = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://x.co")!).flatMap { Bundle(url: $0)?.bundleIdentifier }.flatMap {
        NSRunningApplication.runningApplications(withBundleIdentifier: $0).first
      }
    }
    guard let f, isBrowser(f) else { return nil }
    let a = app(f.processIdentifier)
    return window(a).map { (f, a, $0) }
  }
  func my(_ tab: AXUIElement) -> Web.Mine? { mine.last { CFEqual($0.tab, tab) && Date().timeIntervalSince($0.at) < 1800 } }
  func onMine(_ w: AXUIElement) -> Bool {
    guard let t = tab(w), let m = my(t), let p = page(w) else { return false }
    return Web.host(p) == m.host || Web.blank(p)
  }
  func own(_ w: AXUIElement) {
    if let t = tab(w) { mine = mine.filter { !CFEqual($0.tab, t) }.suffix(7) + [Web.Mine(tab: t, host: Web.host(page(w) ?? ""), at: Date())] }
  }
  /// Open windows, the front app's first.
  func windows(_ all: Bool = true) -> [(app: NSRunningApplication, ax: AXUIElement, win: AXUIElement, title: String)] {
    guard let f = front() else { return [] }
    return
      ([f]
      + (all ? NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != f.processIdentifier } : []))
      .flatMap { r in
        let a = AXUIElementCreateApplication(r.processIdentifier)
        AXUIElementSetMessagingTimeout(a, 0.25)
        return els(a, kAXWindowsAttribute).compactMap { w in (attr(w, kAXTitleAttribute) as? String).flatMap { $0.isEmpty ? nil : (r, a, w, $0) } }
      }
  }
  func caption(_ t: String, _ n: Int) -> String {
    let c = Web.title(t)
    return clean(c.page, n) + (c.profile.isEmpty ? "" : " [" + clean(c.profile, 32) + "]")
  }
  /// Other accounts open in the same browser: the next place to look.
  var others: [String] {
    guard let b = browser() else { return [] }
    let here = Web.title((attr(b.win, kAXTitleAttribute) as? String) ?? "").profile
    var seen: Set<String> = [here, ""]
    return els(b.ax, kAXWindowsAttribute).compactMap {
      let p = Web.title((attr($0, kAXTitleAttribute) as? String) ?? "").profile
      return seen.insert(p).inserted ? p : nil
    }
  }
  func bring(_ s: String) throws -> String {
    let want = Web.norm(s).split(whereSeparator: \.isWhitespace).map(String.init)
    let l = windows()
    guard !want.isEmpty else { throw fail("window needs text: words from its title or profile") }
    guard
      let h = l.first(where: { w in
        let t = Web.norm(w.title + " " + (w.app.localizedName ?? ""))
        return want.allSatisfy { t.contains($0) }
      })
    else { throw fail("no open window like \"\(s)\"; open now: " + l.prefix(12).map { caption($0.title, 28) }.joined(separator: " ; ")) }
    raise((h.app, h.ax, h.win))
    return "in front: " + caption(h.title, 60)
  }
  func raise(_ b: (app: NSRunningApplication, ax: AXUIElement, win: AXUIElement)) {
    func there() -> Bool { front()?.processIdentifier == b.app.processIdentifier && window(b.ax).map { CFEqual($0, b.win) } == true }
    if there() { return }
    if (attr(b.win, kAXMinimizedAttribute) as? Bool) == true {
      AXUIElementSetAttributeValue(b.win, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
    }
    AXUIElementPerformAction(b.win, kAXRaiseAction as CFString)
    AXUIElementSetAttributeValue(b.ax, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    for _ in 0..<30 {
      usleep(25_000)
      if there() { return }
    }
  }
  /// Each browser profile has windows of its own: the one with that name comes to the front.
  func raise(profile p: String) {
    func name(_ w: AXUIElement) -> String { Web.title((attr(w, kAXTitleAttribute) as? String) ?? "").profile }
    guard !p.isEmpty, let b = browser(), name(b.win) != p, let w = els(b.ax, kAXWindowsAttribute).first(where: { name($0) == p }) else { return }
    raise((b.app, b.ax, w))
  }
  func send(_ s: String) throws {  // fast typing without their clipboard
    let u = Array(s.utf16)
    var i = 0
    while i < u.count {
      try check()
      var n = min(18, u.count - i)
      if i + n < u.count, UTF16.isLeadSurrogate(u[i + n - 1]) { n -= 1 }
      let c = Array(u[i..<i + n])
      for d in [true, false] {
        let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: d)
        e?.flags = []
        e?.keyboardSetUnicodeString(stringLength: c.count, unicodeString: c)
        post(e)
      }
      i += n
      usleep(7000)
    }
  }

  /// Shows an address. Stays in the tab in use; a new tab only when the page in front is theirs.
  func visit(_ u: URL, newTab: Bool) async throws -> String {
    if let p = browser().flatMap({ page($0.win) }), Web.host(p) != Web.host(u.absoluteString) {
      raise(profile: Know.place(Web.host(u.absoluteString)))
    }
    let to = u.absoluteString
    let b = browser()
    let now = b.flatMap { page($0.win) }
    let own = b.map { onMine($0.win) } ?? false
    let ours = b.flatMap { b in tabs(b.win).compactMap { my($0.e) }.max { $0.at < $1.at } }  // our tab in this very window: another window may be another account
    var way = b == nil ? .fresh : Web.go(to, now: now, onMine: own, hasMine: ours != nil, newTab: newTab)
    if let b {
      if way == .back, let m = ours {
        raise(b)
        AXUIElementPerformAction(m.tab, kAXPressAction as CFString)
        for _ in 0..<20 {
          usleep(25_000)
          if tab(b.win).map({ CFEqual($0, m.tab) }) == true { break }
        }
        if onMine(b.win) {
          way = Web.go(to, now: page(b.win), onMine: true, hasMine: true, newTab: false)
          if way == .here, let r = try same(to, b, "your own tab", true) { return r }
          if way == .stay { return "already open" }
        }
        way = .fresh
      }
      if way == .stay {
        raise(b)
        return "already open in this tab"
      }
      if way == .here {
        raise(b)
        if let r = try same(to, b, "the same tab", own || Web.blank(now ?? "")) { return r }
      }
    }
    let was = b.flatMap { tab($0.win) }
    if let b, let home = b.app.bundleURL {
      let c = NSWorkspace.OpenConfiguration()
      c.activates = true
      _ = try? await NSWorkspace.shared.open([u], withApplicationAt: home, configuration: c)
    } else {
      _ = await MainActor.run { NSWorkspace.shared.open(u) }
    }
    for _ in 0..<100 {
      try pause(0.04)
      if let n = browser(), let t = tab(n.win), was.map({ !CFEqual($0, t) }) ?? true, let p = page(n.win), !Web.blank(p) {
        self.own(n.win)
        return "opened \(to) in a new tab"
      }
    }
    return "opened \(to)"
  }
  private enum Moved { case yes, slow, no }
  private func same(_ to: String, _ b: (app: NSRunningApplication, ax: AXUIElement, win: AXUIElement), _ place: String, _ mine: Bool) throws
    -> String?
  {
    let m = try go(to, b)
    if m == .no { return nil }
    if mine { own(b.win) }
    return m == .yes ? "opened \(to) in \(place)" : "asked for \(to) in \(place); \(Web.slow)"
  }
  /// Types an address into the browser's own address bar. A slow page stays in its tab: only a refused address or a "leave this page?" question gives up on it.
  private func go(_ to: String, _ b: (app: NSRunningApplication, ax: AXUIElement, win: AXUIElement)) throws -> Moved {
    let before = page(b.win) ?? ""
    let bar = hunt(b.win, ["AXTextField", "AXComboBox"], skip: ["AXWebArea", "AXTabGroup"]).first
    func typed() -> Bool {
      guard let bar else { return true }
      return Web.took((attr(bar, kAXValueAttribute) as? String) ?? "", to)
    }
    if let bar {
      AXUIElementSetAttributeValue(bar, kAXFocusedAttribute as CFString, kCFBooleanTrue)
      AXUIElementSetAttributeValue(bar, kAXValueAttribute as CFString, to as CFString)
      usleep(30_000)
      if (attr(bar, kAXFocusedAttribute) as? Bool) == true {
        try key("forwarddelete")
        usleep(20_000)
      }
    }  // drops the completion, and the browser stops completing
    let f = bar.map { (attr($0, kAXFocusedAttribute) as? Bool) == true } ?? false
    if !f || !typed() {
      try key("cmd+l")
      usleep(60_000)
      try key("cmd+a")
      try send(to)
      usleep(40_000)
      try key("forwarddelete")
      if !typed() {
        log("address bar did not take the address")
        try key("escape")
        return .no
      }
    }
    guard front()?.processIdentifier == b.app.processIdentifier else { throw fail("another app came to the front; try again") }
    try key("return")
    let t0 = Date()
    while Date().timeIntervalSince(t0) < 6 {
      try pause(0.03)
      let p = page(b.win) ?? ""
      if !p.isEmpty, p != before { return .yes }
      if Date().timeIntervalSince(t0) > 0.4, let w = window(b.ax),
        !CFEqual(w, b.win) || !els(w, "AXSheets").isEmpty || (attr(w, kAXSubroleAttribute) as? String) == "AXDialog"
      {
        log("the page asks something before leaving")
        try key("escape")
        usleep(80_000)
        try key("escape")
        return .no
      }  // "leave this page?" is theirs to answer
    }
    log("the page has not answered yet, \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
    return .slow
  }

  // MARK: search
  private func field(_ id: String?) -> AXUIElement? {
    if let id { return refs[id] }
    guard let f = front(), let w = window(app(f.processIdentifier)) else { return nil }
    let root = isBrowser(f) ? area(w) ?? w : w
    let all = hunt(root, ["AXTextField", "AXSearchField", "AXComboBox", "AXTextArea"], limit: 2500)
    func named(_ e: AXUIElement) -> Bool {
      let n = read(e)
      return n.sub == "AXSearchField" || n.role == "AXSearchField"
        || n.title.range(of: "חיפוש|חפש|search|find", options: [.regularExpression, .caseInsensitive]) != nil
    }
    return all.first(where: named) ?? all.first { (attr($0, kAXFocusedAttribute) as? Bool) == true } ?? (all.count == 1 ? all[0] : nil)
  }
  var found: [String] {
    let t = lastTree.components(separatedBy: "\n")
    return pageLines.map { Array(t[$0.clamped(to: 0..<t.count)]) } ?? t
  }  // the page as last read, without the browser around it
  private func judge(_ q: String, _ before: String, enter: Bool) throws -> Web.Found {  // a hit counts at once; "nothing" only after the page had its chance
    let t0 = Date()
    var none = 0
    var sent = !enter
    while true {
      try pause(0.09)
      _ = tree(max: 400)
      let v = Web.verdict(found, q)
      let t = Date().timeIntervalSince(t0)
      let changed = words != before
      if case .hit = v, changed || t > 0.5 { return v }
      if v == .empty, t > (changed ? 0.5 : 1.3) {
        none += 1
        if none >= 2 { return .empty }
      } else {
        none = 0
      }
      if !sent, t > 1.1 {
        sent = true
        try key("return")
      }
      if t > 3.4 { return v }
    }
  }
  func search(_ st: [String: Any]) async throws -> String {
    var seen = Set<String>()
    let qs = ((st["texts"] as? [String]) ?? [st["text"] as? String ?? ""]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter {
      !$0.isEmpty && seen.insert(Web.norm($0)).inserted
    }.prefix(8)
    guard !qs.isEmpty else { throw fail("search needs texts") }
    let url = st["url"] as? String
    var tried: [String] = []
    var box: AXUIElement?
    if let url, !url.contains("{q}") { throw fail("the url must contain {q} where the words go") }
    if url == nil {
      box = field(st["id"].map { "\($0)" })
      if box == nil { throw fail("no search field here; press the search button first or give a url with {q}") }
    }
    for (i, q) in qs.enumerated() {
      try check()
      Conductor.note(i == 0 ? "מחפש ״\(q)״…" : "לא נמצא. מנסה ״\(q)״…")
      let before = words
      if let url {
        guard let e = q.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
          let u = URL(string: url.replacingOccurrences(of: "{q}", with: e)), ["http", "https"].contains(u.scheme ?? "")
        else { throw fail("bad url") }
        if try await visit(u, newTab: false).hasSuffix(Web.slow) {
          throw fail("the page has not answered for 6 seconds; it is still loading in the right tab. Look again in a moment, no other tab")
        }
      } else if var b = box {
        if role(b).isEmpty, let n = field(nil) {
          b = n
          box = n
        }  // the page rebuilt its field
        if i == 0, Pointer.now != .never {
          let r = read(b).frame
          if !r.isNull, r.width > 0 {
            try click(CGPoint(x: r.midX, y: r.midY))
            usleep(60_000)
          }
        } else {
          AXUIElementSetAttributeValue(b, kAXFocusedAttribute as CFString, kCFBooleanTrue)
          usleep(30_000)
        }
        try key("cmd+a")
        try type(q)
        if (st["enter"] as? Bool) == true {
          usleep(50_000)
          try key("return")
        }
      }
      switch try judge(q, before, enter: url == nil && (st["enter"] as? Bool) != true) {
      case .hit(let n):
        let near =
          i == 0 || url == nil || others.isEmpty
          ? ""
          : ". Only a wider wording matched in this account. Unless one of these is clearly it, look for \"\(qs[0])\" in the other accounts open in this browser before you answer: "
            + others.joined(separator: ", ") + " (window step, then the same search, in one call)"
        return "searched " + (tried + ["\"\(q)\": found, \(n) matching lines on the screen"]).joined(separator: "; ") + near
      case .unclear:
        return "searched " + (tried + ["\"\(q)\": no clear match, judge from the screen"]).joined(separator: "; ")
          + (i + 1 < qs.count ? " (not tried yet: \(qs.dropFirst(i + 1).joined(separator: ", ")))" : "")
      case .empty: tried.append("\"\(q)\": nothing")
      }
    }
    throw fail(
      "nothing for " + qs.map { "\"\($0)\"" }.joined(separator: ", ")
        + "; go on by yourself with other wordings or the next likely place before you answer"
        + (url == nil || others.isEmpty
          ? ""
          : "; other accounts open in this browser: " + others.joined(separator: ", ")
            + " (a window step brings one to the front, then repeat the search)"))
  }
}
