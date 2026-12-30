// The connections of this computer: which there are, what each of them can do, and using one. The list is a small file; what a system offers is remembered, so a conversation starts at once.
import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class Links: @unchecked Sendable {
  static let shared = Links()
  enum State: Equatable {
    case idle, checking, ready
    case trouble(LinkTrouble)
  }
  struct Known: Codable, Equatable { var tools: [LinkTool] = [], about = "", at = 0.0 }
  struct Job {
    let link: Link, tool: LinkTool, args: [String: Any], risk: String
    var name: String { link.id + "." + tool.name }
    var what: String { name + " " + Links.steady(args) }
  }
  enum Plan {
    case go(Job)
    case wrong(String)
  }
  var changed: () -> Void = {}, visit: (URL) -> Void = { _ in }, port: () -> Int = { 47970 }
  var mac: (_ id: String, _ tool: String, _ args: [String: Any]) async throws -> LinkOut = { _, _, _ in throw LinkTrouble(.missing) },
    macTools: (String) -> [LinkTool] = { _ in [] }, extras: () -> String = { "" }
  private let l = NSLock()
  private var links: [Link] = [], known: [String: Known] = [:], states: [String: State] = [:], wires: [String: LinkWire] = [:],
    used: [String: Date] = [:], last: [(key: String, text: String, at: Date)] = [], shell: Task<String, Never>?
  var signing: [String: CheckedContinuation<[String: String], Error>] = [:]
  var renewing: [String: Task<String, Error>] = [:]
  let door = NSLock()  // sign-ins that wait for the browser, and keys on their way (LinkSign)

  // MARK: the list
  var all: [Link] { l.withLock { links } }
  func link(_ id: String) -> Link? { l.withLock { links.first { $0.id == id } } }
  func state(_ id: String) -> State { l.withLock { states[id] ?? .idle } }
  func tools(_ id: String) -> [LinkTool] {
    guard let k = link(id) else { return [] }
    if k.kind == .mac { return macTools(id) }
    let t = l.withLock { known[id]?.tools ?? [] }
    return k.kind == .api ? [Self.request] + t : t
  }
  private static func file(_ n: String) -> URL { Config.dir.appendingPathComponent(n) }
  func load() {
    let raw = (try? Data(contentsOf: Self.file("links.json"))).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]] ?? []
    let d = JSONDecoder()
    let ls = raw.compactMap { o in (try? JSONSerialization.data(withJSONObject: o)).flatMap { try? d.decode(Link.self, from: $0) } }  // one that cannot be read does not take the others along
    let ks = (try? Data(contentsOf: Self.file("links-cache.json"))).flatMap { try? d.decode([String: Known].self, from: $0) } ?? [:]
    l.withLock {
      links = ls
      known = ks.filter { k in ls.contains { $0.id == k.key } }
    }
    // Up to 1.2 a pasted program was kept without a name of its own, so the next one took its place: it gets one, and its key moves along
    guard let bare = ls.first(where: { $0.id.isEmpty }) else { return }
    let n = id(bare.name)
    let key = Config.secret("tool:")
    if !key.isEmpty {
      guard Config.setSecret("tool:" + n, key) else { return }
      _ = Config.setSecret("tool:", "")
    }
    l.withLock {
      links = links.map {
        var x = $0
        if x.id.isEmpty { x.id = n }
        return x
      }
      if let k = known.removeValue(forKey: "") { known[n] = k }
    }
    save()
  }
  /// Made-up services, for the pictures of the pages. From here on nothing is written.
  private var posing = false
  func pose(_ a: [(Link, Known, State)]) {
    l.withLock {
      posing = true
      links = a.map { $0.0 }
      known = Dictionary(uniqueKeysWithValues: a.map { ($0.0.id, $0.1) })
      states = Dictionary(uniqueKeysWithValues: a.map { ($0.0.id, $0.2) })
    }
    changed()
  }
  private func save() {
    if l.withLock({ posing }) { return }
    let (a, b) = l.withLock { (links, known) }
    let e = JSONEncoder()
    e.outputFormatting = [.sortedKeys]
    try? e.encode(a).write(to: Self.file("links.json"), options: .atomic)
    try? e.encode(b).write(to: Self.file("links-cache.json"), options: .atomic)
  }
  private func set(_ id: String, _ s: State) {
    l.withLock { states[id] = s }
    changed()
  }
  @discardableResult func add(_ k: Link, secret: String = "", tools t: Known? = nil) -> Bool {
    // A new address under an old name starts clean: the old key never goes to it, and the old line is closed
    let was = link(k.id)
    let moved = was != nil && (was?.url != k.url || was?.command != k.command)
    if moved, secret.isEmpty {
      _ = Config.setSecret("tool:" + k.id, "")
      guard Config.secret("tool:" + k.id).isEmpty else { return false }
    }
    guard secret.isEmpty || Config.setSecret("tool:" + k.id, secret) else { return false }
    let old = l.withLock { () -> LinkWire? in
      links.removeAll { $0.id == k.id }
      links.append(k)
      known[k.id] = t ?? (moved ? nil : known[k.id])
      states[k.id] = t == nil ? .idle : .ready
      return k.kind == .server ? nil : wires.removeValue(forKey: k.id)
    }
    old?.close()
    save()
    changed()
    return true
  }
  func drop(_ id: String) {
    l.withLock { () -> LinkWire? in
      links.removeAll { $0.id == id }
      known[id] = nil
      states[id] = nil
      return wires.removeValue(forKey: id)
    }?.close()
    _ = Config.setSecret("tool:" + id, "")
    save()
    changed()
  }
  func turn(_ id: String, on: Bool) {
    let w = l.withLock { () -> LinkWire? in
      if let i = links.firstIndex(where: { $0.id == id }) { links[i].on = on }
      guard !on, links.first(where: { $0.id == id })?.kind != .server else { return nil }
      states[id] = .idle
      return wires.removeValue(forKey: id)
    }
    w?.close()
    save()
    changed()
    if on { Task { await refresh(id) } }
  }
  func rename(_ id: String, _ name: String) {
    l.withLock { if let i = links.firstIndex(where: { $0.id == id }) { links[i].name = name } }
    save()
    changed()
  }
  // A short name for Claude: "https://mcp.notion.com/mcp" is notion
  func id(_ from: String) -> String {
    let s = from.lowercased()
    var w: String
    if let h = URLComponents(string: s)?.host {
      let p = h.split(separator: ".").map(String.init).filter {
        !["mcp", "api", "www", "app", "com", "co", "il", "org", "net", "io", "dev", "ai", "local"].contains($0)
      }
      w = p.last ?? h
    } else {
      w = s.split(separator: "/").last.map(String.init) ?? s
      for x in ["mcp-server-", "server-", "mcp-", "-mcp-server", "-mcp", "-server"] { w = w.replacingOccurrences(of: x, with: "") }
    }
    w = String(
      w.unicodeScalars.filter { ("a"..."z").contains(Character($0)) || ("0"..."9").contains(Character($0)) || $0 == "-" || $0 == "_" }.map(
        Character.init
      ).prefix(24))
    if w.isEmpty { w = "tool" }
    let have = Set(all.map(\.id))
    if !have.contains(w) { return w }
    for i in 2... where !have.contains("\(w)\(i)") { return "\(w)\(i)" }
    return w
  }

  // MARK: what each can do
  func warm() {  // in the background, and a program is not started just for this more than once in three days
    let now = Date().timeIntervalSince1970
    for k in all where k.on && k.kind != .server && k.kind != .mac && now - (l.withLock { known[k.id]?.at } ?? 0) > (k.kind == .local ? 72 : 6) * 3600
    { Task.detached(priority: .utility) { await self.refresh(k.id) } }
  }
  @discardableResult func refresh(_ id: String) async -> State {
    guard let k = link(id), k.on else { return .idle }
    set(id, .checking)
    do {
      let n = try await learn(k)
      l.withLock { known[id] = n }
      save()
      set(id, .ready)
      return .ready
    } catch {
      let t = error as? LinkTrouble ?? LinkTrouble(.offline)
      log("tool \(id): \(t.code.rawValue)")
      set(id, .trouble(t))
      return .trouble(t)
    }
  }
  func learn(_ k: Link, over given: LinkWire? = nil) async throws -> Known {
    let now = Date().timeIntervalSince1970
    if k.kind == .mac { return Known(at: now) }
    if k.kind == .api { return k.note.isEmpty ? Known(at: now) : Known(tools: try await Self.described(k.note).tools, at: now) }
    let w: LinkWire
    if let given { w = given } else { w = try await wire(k) }
    var out: [LinkTool] = []
    var next: String?
    for _ in 0..<40 {
      let r = try await w.call("tools/list", next.map { ["cursor": $0] } ?? [:], limit: 40)
      out += (r["tools"] as? [[String: Any]] ?? []).compactMap(Self.tool)
      next = r["nextCursor"] as? String
      if next == nil || next == "" || out.count > 2000 { break }
    }
    return Known(tools: out, about: Self.short(w.hello["instructions"] as? String ?? "", 1200), at: now)
  }
  static func tool(_ t: [String: Any]) -> LinkTool? {
    guard let n = t["name"] as? String, !n.isEmpty, n.count <= 128 else { return nil }
    let a = t["annotations"] as? [String: Any] ?? [:]
    var s = json(slim(t["inputSchema"] ?? [String: Any](), words: true))
    if s.count > 9000 { s = json(slim(t["inputSchema"] ?? [String: Any](), words: false)) }
    return LinkTool(
      name: n, about: String((t["description"] as? String ?? t["title"] as? String ?? "").prefix(1500)), schema: s,
      read: a["readOnlyHint"] as? Bool ?? false, harsh: a["destructiveHint"] as? Bool ?? false)
  }
  static func slim(_ o: Any, words: Bool, _ depth: Int = 0) -> Any {
    if let d = o as? [String: Any] {
      if depth > 7 { return ["type": d["type"] ?? "object"] }
      var r: [String: Any] = [:]
      for (k, v) in d
      where !["$schema", "examples", "example"].contains(k) && !(k == "title" && v is String) && (words || !(k == "description" && v is String)) {
        r[k] = slim(v, words: words, depth + 1)
      }
      return r
    }
    if let a = o as? [Any] { return a.map { slim($0, words: words, depth + 1) } }
    if let s = o as? String, s.count > 400 { return String(s.prefix(400)) + "…" }
    return o
  }
  static func short(_ s: String, _ n: Int) -> String {
    let t = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    if let r = t.range(of: ". "), t.distance(from: t.startIndex, to: r.lowerBound) <= n, n < 400 { return String(t[..<r.lowerBound]) }
    if t.count <= n { return t }
    let c = t.prefix(n)
    return (c.lastIndex(of: " ").map { String(c[..<$0]) } ?? String(c)) + "…"
  }

  // MARK: what Claude reads about them
  func card(_ limit: Int = 6000) -> String {
    let on = all.filter { $0.on && !(self.state($0.id) == .idle && $0.kind != .mac && self.tools($0.id).isEmpty) }
    let also = extras()
    guard !on.isEmpty else { return also }
    func draw(_ k: Link, _ level: Int, _ room: Int) -> String {
      var head = "\(k.id) (\(k.name))"
      if case .trouble(let t) = state(k.id) { head += ", right now " + t.text }
      let ts = tools(k.id)
      switch level {
      case 0, 1:
        return
          ([head + ":"]
          + ts.map { t in
            let a = Self.short(t.about, level == 0 ? 110 : 50)
            return "- " + t.sign + (a.isEmpty ? "" : ": " + a)
          }).joined(separator: "\n")
      case 2: return head + ": " + ts.map(\.sign).joined(separator: "; ")
      default:
        var n = 0
        var s = head + ": "
        for t in ts {
          if s.count + t.name.count > room { break }
          s += (n == 0 ? "" : ", ") + t.name
          n += 1
        }
        return n < ts.count ? s + ", and \(ts.count - n) more, found with `tools`" : s
      }
    }
    var level = on.map { _ in 0 }
    var text = on.map { draw($0, 0, 0) }
    let room = max(300, limit / on.count)
    while text.reduce(0, { $0 + $1.count }) > limit, let i = text.indices.filter({ level[$0] < 3 }).max(by: { text[$0].count < text[$1].count }) {
      level[i] += 1
      text[i] = draw(on[i], level[i], room)
    }
    return (text + (also.isEmpty ? [] : [also])).joined(separator: "\n")
  }
  func find(_ words: String) -> String {
    let want = words.lowercased().trimmingCharacters(in: .whitespaces)
    let q = want.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    var hits: [(n: Int, k: Link, t: LinkTool)] = []
    for k in all where k.on {
      for t in tools(k.id) {
        let name = (k.id + "." + t.name).lowercased()
        let body = (k.name + " " + t.about + " " + t.sign + " " + t.route).lowercased()
        if name == want {
          hits.append((1000, k, t))
          continue
        }
        var n = 0
        for w in q { if name.contains(w) { n += 5 } else if body.contains(w) { n += 2 } else if w.count > 4, body.contains(w.dropLast()) { n += 1 } }
        if n > 0 { hits.append((n, k, t)) }
      }
    }
    hits.sort { $0.n > $1.n }
    if hits.isEmpty {
      let c = card()
      return c.isEmpty ? "Nothing is connected yet" : "Nothing matches these words. This is what there is:\n" + c
    }
    let best = hits.prefix(hits[0].n == 1000 ? 1 : 8)
    let more = hits.count - best.count
    var out = best.map { h in "\(h.k.id).\(h.t.name): \(h.t.about.prefix(700))\nargs: \(h.t.schema.prefix(h.n == 1000 ? 9000 : 2600))" }
    for k in Set(best.map(\.k.id)).sorted() {
      let a = l.withLock { known[k]?.about ?? "" }
      if !a.isEmpty { out.append("What the makers of \(k) say about using it: \(a)") }
    }
    return out.joined(separator: "\n\n") + (more > 0 ? "\n\n(\(more) more match: narrower words find them)" : "")
  }

  // MARK: using one
  func plan(_ name: String, _ given: Any?) -> Plan {
    var n = name.trimmingCharacters(in: .whitespaces)
    var a = given as? [String: Any] ?? [:]
    if let s = given as? String { a = Mcp.object(s) ?? [:] }
    if let r = n.range(of: "/"), link(String(n[..<r.lowerBound])) != nil { n.replaceSubrange(r, with: ".") }
    let ls = all
    let i = n.firstIndex(of: ".")
    var k = i.flatMap { i in ls.first { $0.id == n[..<i] } }
    var t = k.flatMap { k in tools(k.id).first { $0.name == n[n.index(after: i!)...] } }
    if t == nil {
      let same = ls.filter(\.on).flatMap { k in
        tools(k.id).filter { $0.name == n || $0.name.lowercased() == n[(i.map { n.index(after: $0) } ?? n.startIndex)...].lowercased() }.map {
          (k, $0)
        }
      }
      if same.count == 1 { (k, t) = same[0] }
    }
    guard let k else { return .wrong("NOT DONE: no connection has a tool called \(n). " + find(n.replacingOccurrences(of: ".", with: " "))) }
    guard k.on else { return .wrong("NOT DONE: the user switched \(k.name) off, in the settings of Claudi under Tools") }
    guard let t else { return .wrong("NOT DONE: \(k.id) has no such tool. " + find(n.replacingOccurrences(of: ".", with: " "))) }
    let f = Self.fit(a, t)
    if let w = f.wrong { return .wrong("NOT DONE: \(w). It is \(k.id).\(t.sign)\nargs: \(t.schema.prefix(3000))") }
    return .go(Job(link: k, tool: t, args: f.args, risk: Self.risk(k, t, f.args)))
  }
  static func fit(_ a: [String: Any], _ t: LinkTool) -> (args: [String: Any], wrong: String?) {  // a slip is caught here, before anything goes out
    let s = t.shape
    let p = s["properties"] as? [String: Any] ?? [:]
    guard !p.isEmpty else { return (a, nil) }
    let need = (s["required"] as? [String] ?? []).filter { a[$0] == nil || a[$0] is NSNull }
    if !need.isEmpty { return (a, "missing " + need.joined(separator: ", ")) }
    let free = (s["additionalProperties"] as? Bool) == true || s["additionalProperties"] is [String: Any]
    let odd = a.keys.filter { p[$0] == nil }.sorted()
    if !free, !odd.isEmpty { return (a, "it does not know " + odd.joined(separator: ", ")) }
    var r = a
    for (k, v) in a {
      guard let x = v as? String, let q = p[k] as? [String: Any], let y = q["type"] as? String else { continue }
      switch y {
      case "integer": if let n = Int(x) { r[k] = n }
      case "number": if let n = Double(x) { r[k] = n }
      case "boolean": if x == "true" || x == "false" { r[k] = x == "true" }
      case "array", "object": if let o = try? JSONSerialization.jsonObject(with: Data(x.utf8)) { r[k] = o } else if y == "array" { r[k] = [x] }
      default: break
      }
    }
    return (r, nil)
  }
  static func steady(_ a: [String: Any]) -> String {
    (try? JSONSerialization.data(withJSONObject: a, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) }
      ?? "{}"
  }
  func run(_ j: Job, from: Int = 0, confirmed: Bool = false) async -> LinkOut {
    let key = j.what
    if from > 0, let t = l.withLock({ last.last { $0.key == key && Date().timeIntervalSince($0.at) < 600 }?.text }) {
      return LinkOut(text: Self.part(t, from))
    }
    if from > 0, !j.risk.isEmpty { return LinkOut(text: "That answer is not kept any more, and doing it again would do it twice", bad: true) }
    do {
      var r: LinkOut
      switch j.link.kind {
      case .api: r = try await request(j)
      case .mac:
        var a = j.args
        a["claudi/confirmed"] = confirmed ? true : nil
        r = try await mac(j.link.id, j.tool.name, a)
      default:
        var p: [String: Any] = ["name": j.tool.name, "arguments": j.args]
        if confirmed { p["_meta"] = ["claudi/confirmed": true] }
        do { r = Self.read(try await wire(j.link).call("tools/call", p, limit: 100)) } catch let e as LinkTrouble
          where e.code == .ended && j.risk.isEmpty && j.link.kind == .local
        {
          r = Self.read(try await wire(j.link).call("tools/call", p, limit: 100))  // its program stopped before a question that changes nothing: once more
        }
      }
      if state(j.link.id) != .ready { set(j.link.id, .ready) }
      let t = Self.tight(r.text)
      l.withLock {
        last.removeAll { $0.key == key }
        last.append((key, t, Date()))
        if last.count > 6 { last.removeFirst() }
      }
      r.text = Self.part(t, from)
      return r
    } catch {
      let t = error as? LinkTrouble ?? LinkTrouble(.offline)
      log("tool \(j.name): \(t.code.rawValue)")
      if [.key, .offline, .missing, .ended].contains(t.code) { set(j.link.id, .trouble(t)) }
      let open = !j.risk.isEmpty && [.quiet, .offline, .broken, .ended, .odd].contains(t.code)
      return LinkOut(
        text: (open ? "NOT KNOWN whether it was done: \(j.name) " : "NOT DONE: \(j.name) ") + t.text
          + (open ? ". Look whether it happened before trying again" : ""), bad: true)
    }
  }
  static func read(_ r: [String: Any]) -> LinkOut {
    var t: [String] = []
    var pic: Data?
    for c in r["content"] as? [[String: Any]] ?? [] {
      switch c["type"] as? String ?? "" {
      case "text": t.append(c["text"] as? String ?? "")
      case "image":
        if pic == nil, let d = (c["data"] as? String).flatMap({ Data(base64Encoded: $0) }) { pic = d } else { t.append("[one more picture]") }
      case "resource":
        let o = c["resource"] as? [String: Any] ?? [:]
        t.append(o["text"] as? String ?? "[file \(o["uri"] as? String ?? "")]")
      case "resource_link": t.append("[\(c["name"] as? String ?? "file"): \(c["uri"] as? String ?? "")]")
      case let x: t.append("[\(x)]")
      }
    }
    if t.joined().isEmpty, let s = r["structuredContent"] as? [String: Any] { t = [json(s)] }
    let q = (r["_meta"] as? [String: Any])?["claudi/ask"] as? [String: Any]
    let ask = q.map { (word: $0["word"] as? String ?? "change", what: $0["what"] as? String ?? "") }
    return LinkOut(text: t.joined(separator: "\n"), picture: pic, bad: r["isError"] as? Bool ?? false, ask: ask)
  }
  static func part(_ t: String, _ from: Int, _ n: Int = 16000) -> String {
    if from == 0, t.count <= n { return t.isEmpty ? "Done. It answered nothing" : t }
    let c = t.dropFirst(from).prefix(n)
    let end = from + c.count
    return c.isEmpty
      ? "That was all of it" : c + (end < t.count ? "\n[\(end) of \(t.count) characters. The rest: the same call with from: \(end)]" : "")
  }
  static func tight(_ s: String) -> String {  // JSON without its empty space: the same answer, a third shorter
    guard s.count > 400, let c = s.first(where: { !$0.isWhitespace }), c == "{" || c == "[",
      (try? JSONSerialization.jsonObject(with: Data(s.utf8))) != nil
    else { return s }
    var o: [UInt8] = []
    var text = false
    var skip = false
    o.reserveCapacity(s.utf8.count)
    for b in s.utf8 {
      if text {
        o.append(b)
        if skip { skip = false } else if b == 92 { skip = true } else if b == 34 { text = false }
      } else if b == 34 {
        text = true
        o.append(b)
      } else if b != 32, b != 10, b != 13, b != 9 {
        o.append(b)
      }
    }
    return String(decoding: o, as: UTF8.self)
  }

  // MARK: what a call does to the world: "" only looks. Otherwise the word of the question the user is asked first
  private static let looks: Set<String> = [
    "get", "list", "search", "find", "read", "fetch", "lookup", "look", "check", "show", "view", "describe", "count", "query", "export", "download",
    "status", "stats", "preview", "validate", "verify", "whoami", "info", "help", "explain", "compare", "calculate", "convert", "translate",
    "summarize", "analyze", "suggest", "browse", "retrieve", "resolve", "inspect", "history", "report", "brief", "inbox", "is", "has",
  ]
  private static let
    sends: Set<String> = [
      "send", "post", "publish", "reply", "respond", "forward", "broadcast", "share", "notify", "invite", "comment", "tweet", "email", "submit",
      "announce", "call", "dial",
    ],
    ends: Set<String> = [
      "delete", "remove", "erase", "purge", "clear", "cancel", "revoke", "leave", "reset", "destroy", "drop", "trash", "wipe", "kick", "ban",
      "uninstall", "terminate", "disconnect",
    ]
  private static let
    pays: Set<String> = ["pay", "charge", "purchase", "buy", "refund", "checkout", "transfer", "order", "donate", "withdraw", "payout"],
    alters: Set<String> = [
      "create", "add", "update", "set", "edit", "change", "insert", "upsert", "write", "save", "move", "rename", "enable", "disable", "start", "stop",
      "run", "execute", "trigger", "deploy", "merge", "approve", "schedule", "book", "assign", "complete", "close", "open", "mark", "import",
      "upload", "restore", "restart", "sync", "make", "put", "patch", "new", "copy", "duplicate", "install", "connect",
    ]
  private static let loud: Set<String> = [
    "send", "publish", "delete", "remove", "destroy", "erase", "purge", "pay", "charge", "buy", "purchase", "refund", "cancel", "broadcast",
  ]
  static func words(_ s: String) -> [String] {
    var out: [String] = []
    var w = ""
    var low = false
    for c in s {
      if c.isLetter || c.isNumber {
        if c.isUppercase, low {
          out.append(w)
          w = ""
        }
        w += c.lowercased()
        low = c.isLowercase || c.isNumber
      } else {
        if !w.isEmpty { out.append(w) }
        w = ""
        low = false
      }
    }
    return w.isEmpty ? out : out + [w]
  }
  private static let things: Set<String> = ["status", "stats", "history", "report", "inbox", "info", "help", "brief", "view", "is", "has"]  // POST /status makes one, POST /search looks
  private static let
    letters: Set<String> = [
      "message", "messages", "sms", "whatsapp", "email", "emails", "mail", "mails", "comment", "comments", "reply", "tweet", "notification",
      "notifications", "broadcast",
    ],
    beside: Set<String> = ["draft", "drafts", "template", "templates", "label", "labels", "folder", "list", "settings", "contact", "contacts"]
  static func kind(_ ws: [String]) -> String? {
    if ws.count > 2, ws[0] == "api", ["get", "post", "put", "patch", "delete"].contains(ws[1]) {
      return kind(
        ["post", "put", "patch"].contains(ws[1])
          ? (ws.dropFirst(2) + [ws[1] == "post" ? "" : "update"]).filter { !$0.isEmpty } : Array(ws.dropFirst()))
    }  // API-post-search is the name of a door, nothing is posted
    if let v = ws.first, ["create", "add", "new", "make"].contains(v), ws.contains(where: letters.contains) {
      return ws.contains(where: beside.contains) ? "change" : "send"
    }  // create_message reaches a person
    func of(_ w: String) -> String? {
      pays.contains(w)
        ? "pay" : ends.contains(w) ? "delete" : sends.contains(w) ? "send" : alters.contains(w) ? "change" : looks.contains(w) ? "" : nil
    }
    guard let first = ws.compactMap(of).first else { return nil }
    let all = ws.compactMap(of)
    if first.isEmpty {
      guard let i = ws.firstIndex(where: { $0 == "and" || $0 == "or" || $0 == "then" }) else { return "" }
      return ws[i...].compactMap(of).first { !$0.isEmpty } ?? ""
    }  // list_sent_messages looks, find_and_delete does not
    return ["pay", "delete", "send", "change"].first { all.contains($0) } ?? first
  }
  private static func route(_ m: String, _ path: String, _ name: String) -> [String] {  // POST /clients named post_clients: "post" is only the method. POST /messages reaches a person
    let p = words(String(path.split(separator: "?").first ?? ""))
    var n = words(name)
    if n.first == m.lowercased(), n.dropFirst().allSatisfy({ p.contains($0) || p.contains($0 + "s") }) { n.removeFirst() }
    return p + n + (m == "POST" && p.last.map { letters.contains($0) } == true ? ["send"] : [])
  }
  static func risk(_ k: Link, _ t: LinkTool, _ a: [String: Any]) -> String {
    if k.kind == .api {
      let r = t.route.split(separator: " ", maxSplits: 1).map(String.init)
      let m = (r.first ?? a["method"] as? String ?? "GET").uppercased()
      let path = r.count > 1 ? r[1] : a["path"] as? String ?? ""
      let ws = Self.route(m, path, r.isEmpty ? "" : t.name)
      if ["GET", "HEAD", "OPTIONS"].contains(m) { return ws.contains(where: loud.contains) ? kind(ws.filter(loud.contains)) ?? "" : "" }
      let w = kind(ws)
      if m == "DELETE" { return w == "pay" ? "pay" : "delete" }
      if m == "POST", w == "" && ws.contains(where: { looks.contains($0) && !things.contains($0) }) || ws.last == "graphql" {
        return writes(a["body"] as? [String: Any] ?? a)
      }
      return w == nil || w == "" ? "change" : w!
    }
    // One tool may do many things by what it is told: manage(action: remove), run_sql("drop table …")
    let told = ["action", "operation", "op", "method", "mode"].lazy.compactMap { a[$0] as? String }.first.flatMap { kind(words($0)) }
    let inside = writes(a)
    var w = kind(words(t.name)) ?? told ?? (t.read && !t.harsh ? "" : "change")
    if let told { w = worse(w, told) }
    if w == "change", inside.isEmpty, t.read && !t.harsh || onlyAsks(t, a) { w = "" }
    return w.isEmpty || w == "change" ? worse(w, inside) : w
  }
  private static func worse(_ a: String, _ b: String) -> String {
    let o = ["", "change", "send", "delete", "pay"]
    return (o.firstIndex(of: a) ?? 1) >= (o.firstIndex(of: b) ?? 1) ? a : b
  }
  private static func onlyAsks(_ t: LinkTool, _ a: [String: Any]) -> Bool {  // run_sql with a plain question in it
    let ws = words(t.name)
    guard ws.contains("sql") || ws.contains("query") || ws.contains("graphql") else { return false }
    return a.values.contains {
      ($0 as? String)?.range(
        of: #"^\s*(select|with|explain|show|describe|query)\b[^;]*;?\s*$|^\s*\{[^;]*$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
  }
  static func writes(_ a: [String: Any]) -> String {  // a question in a database language can hide a change
    let s = a.values.compactMap { $0 as? String }.joined(separator: " ; ")
    let o: String.CompareOptions = [.regularExpression, .caseInsensitive]
    if s.range(of: #"\b(delete\s+from|drop\s+(table|database|schema|index|view|user|role)|truncate\s+(table\s+)?\w)"#, options: o) != nil {
      return "delete"
    }
    return s.range(
      of:
        #"\b(insert\s+into|update\s+\S+\s+set|alter\s+\w|grant\s+\w|create\s+(or\s+replace\s+)?(table|index|database|user|role|view|function))\b|(^|[;}\s])mutation\b[^;]*\{"#,
      options: o) != nil ? "change" : ""
  }

  // MARK: reaching them
  func path() async -> String {
    let t = l.withLock { () -> Task<String, Never> in
      if let s = shell { return s }
      let s = Task<String, Never> { await withCheckedContinuation { c in DispatchQueue.global().async { c.resume(returning: Program.path()) } } }
      shell = s
      return s
    }
    return await t.value
  }
  private func wire(_ k: Link) async throws -> LinkWire {
    if let w = l.withLock({ wires[k.id] }), (w as? LineWire)?.over != true {
      touch(k)
      return w
    }
    let made: () throws -> LinkWire
    switch k.kind {
    case .mcp:
      guard let u = Self.address(k.url, k.auth == .query ? [(k.field, Config.secret("tool:" + k.id))] : []) else { throw LinkTrouble(.unsafe) }
      made = { WebWire(u) { [weak self] fresh in try await self?.head(k, fresh) ?? [:] } }
    case .local:
      let p = await path()
      let env = (Mcp.object(Config.secret("tool:" + k.id)) ?? [:]).compactMapValues { $0 as? String }
      made = { do { return try Program(k.command, env: env, path: p).wire } catch { throw LinkTrouble(.ended) } }
    default: throw LinkTrouble(.offline)
    }
    let w = try l.withLock { () throws -> LinkWire in
      if let w = wires[k.id], (w as? LineWire)?.over != true { return w }
      let w = try made()
      wires[k.id] = w
      return w
    }
    touch(k)
    return w
  }
  private func touch(_ k: Link) {  // a program that nobody needs for ten minutes is closed
    guard k.kind == .local else { return }
    l.withLock { used[k.id] = Date() }
    DispatchQueue.global().asyncAfter(deadline: .now() + 600) { [weak self] in
      self?.l.withLock { () -> LinkWire? in
        (self?.used[k.id].map { Date().timeIntervalSince($0) > 590 } ?? false) ? self?.wires.removeValue(forKey: k.id) : nil
      }?.close()
    }
  }
  func rest() {
    let ws = l.withLock { () -> [LinkWire] in
      defer { wires = [:] }
      return Array(wires.values)
    }
    ws.forEach { $0.close() }
  }
  func line(_ w: LineWire?, id: String, name: String) {  // the server that lends its Claude also lends its tools
    l.withLock {
      wires[id] = w
      if w != nil, !links.contains(where: { $0.id == id }) { links.append(Link(id: id, name: name, kind: .server)) }
    }
    if w == nil { if link(id) != nil { set(id, .trouble(LinkTrouble(.offline))) } } else { Task { await refresh(id) } }
  }
  func head(_ k: Link, _ fresh: Bool) async throws -> [String: String] {
    switch k.auth {
    case .none, .query: return [:]
    case .oauth: return ["Authorization": "Bearer " + (try await pass(k, fresh: fresh))]
    case .bearer, .header:
      let s = Config.secret("tool:" + k.id)
      if s.isEmpty { throw LinkTrouble(.key) }
      return k.auth == .bearer
        ? ["Authorization": "Bearer " + s] : k.field.isEmpty ? (Mcp.object(s) ?? [:]).compactMapValues { $0 as? String } : [k.field: s]
    }
  }
  // Only over a secured line, except inside this computer and the home network
  static func safe(_ u: URLComponents) -> Bool {
    guard let h = u.host?.lowercased(), !h.isEmpty, u.user == nil, u.password == nil else { return false }
    if u.scheme == "https" { return true }
    guard u.scheme == "http" else { return false }
    return h == "localhost" || h == "[::1]" || h == "::1" || h.hasSuffix(".local")
      || h.range(of: #"^(127|10)\.\d+\.\d+\.\d+$|^192\.168\.\d+\.\d+$|^172\.(1[6-9]|2\d|3[01])\.\d+\.\d+$"#, options: .regularExpression) != nil
  }
  static func address(_ base: String, _ path: String = "", _ q: [(String, String)] = []) -> URL? {
    guard var c = URLComponents(string: base), safe(c) else { return nil }
    let host = c.host
    let port = c.port
    let scheme = c.scheme
    if !path.isEmpty {
      let p = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
      let low = p[0].lowercased().replacingOccurrences(of: "%2e", with: ".")
      guard p[0].hasPrefix("/"), !p[0].hasPrefix("//"), !low.contains("/.."), !low.contains("\\") else { return nil }
      var ok = CharacterSet.urlPathAllowed
      ok.insert("%")
      guard let e = p[0].addingPercentEncoding(withAllowedCharacters: ok) else { return nil }
      var root = c.percentEncodedPath
      while root.hasSuffix("/") { root.removeLast() }
      c.percentEncodedPath = root + e
      c.query = nil
      if p.count > 1 {
        var o = CharacterSet.urlQueryAllowed
        o.insert("%")
        c.percentEncodedQuery = p[1].addingPercentEncoding(withAllowedCharacters: o)
      }
    }
    if !q.isEmpty {
      var o = CharacterSet.alphanumerics
      o.insert(charactersIn: "-._~,:")
      let e = q.map {
        ($0.0.addingPercentEncoding(withAllowedCharacters: o) ?? "") + "=" + ($0.1.addingPercentEncoding(withAllowedCharacters: o) ?? "")
      }.joined(separator: "&")
      c.percentEncodedQuery = (c.percentEncodedQuery.map { $0.isEmpty ? "" : $0 + "&" } ?? "") + e
    }
    guard let u = c.url, u.host == host, u.port == port, u.scheme == scheme else { return nil }
    return u
  }
  static func address(_ base: String, _ q: [(String, String)]) -> URL? { address(base, "", q) }

  // MARK: a plain web API
  static let request = LinkTool(
    name: "request", about: "One request to this API, by its own documentation. The key is added by itself",
    schema:
      #"{"type":"object","properties":{"method":{"type":"string","enum":["GET","POST","PUT","PATCH","DELETE"]},"path":{"type":"string","description":"begins with /"},"query":{"type":"object"},"body":{"type":"object"}},"required":["path"]}"#
  )
  static func value(_ v: Any) -> String {
    if let s = v as? String { return s }
    return String(json([v]).dropFirst().dropLast())
  }
  private func request(_ j: Job) async throws -> LinkOut {
    let k = j.link
    let key = k.auth == .none ? "" : Config.secret("tool:" + k.id)
    var method = "GET"
    var path = ""
    var q: [(String, String)] = []
    var extra: [String: String] = [:]
    var body: Any?
    func pairs(_ n: String, _ v: Any) {
      if let a = v as? [Any] { a.forEach { q.append((n, Self.value($0))) } } else if !(v is NSNull) { q.append((n, Self.value(v))) }
    }
    if j.tool.route.isEmpty {
      method = (j.args["method"] as? String ?? "GET").uppercased()
      path = j.args["path"] as? String ?? "/"
      for (n, v) in (j.args["query"] as? [String: Any] ?? [:]).sorted(by: { $0.key < $1.key }) { pairs(n, v) }
      body = j.args["body"]
    } else {
      let r = j.tool.route.split(separator: " ", maxSplits: 1).map(String.init)
      let p = j.tool.shape["properties"] as? [String: Any] ?? [:]
      method = r[0]
      path = r[1]
      var whole: [String: Any] = [:]
      var o = CharacterSet.alphanumerics
      o.insert(charactersIn: "-._~")
      for (n, v) in j.args.sorted(by: { $0.key < $1.key }) {
        switch (p[n] as? [String: Any])?["x-in"] as? String {
        case "path": path = path.replacingOccurrences(of: "{\(n)}", with: Self.value(v).addingPercentEncoding(withAllowedCharacters: o) ?? "")
        case "query": pairs(n, v)
        case "header": extra[n] = Self.value(v)
        case "whole": body = v
        default: whole[n] = v
        }
      }
      if body == nil, !whole.isEmpty { body = whole }
    }
    if k.auth != .none, key.isEmpty { throw LinkTrouble(.key) }
    if k.auth == .query { q.append((k.field, key)) }
    guard let u = Self.address(k.url, path, q) else { throw LinkTrouble(.unsafe) }
    var r = URLRequest(url: u)
    r.httpMethod = method
    r.setValue("application/json", forHTTPHeaderField: "Accept")
    for (n, v) in extra where !["authorization", "cookie", "host", k.field.lowercased()].contains(n.lowercased()) {
      r.setValue(v, forHTTPHeaderField: n)
    }
    for (n, v) in try await head(k, false) { r.setValue(v, forHTTPHeaderField: n) }
    if let body, method != "GET" {
      r.httpBody = Data(Self.value(body).utf8)
      r.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    let a = try await Net.shared.send(r, limit: 60)
    let type = a.head["content-type"]?.lowercased() ?? ""
    if a.code == 401 { throw LinkTrouble(.key) }
    if a.code == 429 { throw LinkTrouble(.busy) }
    if a.code < 300, type.hasPrefix("image/") { return LinkOut(text: "", picture: a.body) }
    var t = String(data: a.body, encoding: .utf8) ?? ""
    if t.isEmpty, !a.body.isEmpty { t = Self.keep(a.body, type) }
    if key.count > 5 { t = t.replacingOccurrences(of: key, with: "•••") }
    return a.code < 400
      ? LinkOut(text: t) : LinkOut(text: "HTTP \(a.code): " + (type.contains("html") ? "a page, not data" : String(t.prefix(3000))), bad: true)
  }
  static func keep(_ d: Data, _ type: String) -> String {  // an answer that is a file is put aside, for `shell` and for the user
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Claudi")
    let end = ["application/pdf": "pdf", "application/zip": "zip", "audio/mpeg": "mp3"].first { type.hasPrefix($0.key) }?.value ?? "bin"
    let f = dir.appendingPathComponent("answer-\(Int(Date().timeIntervalSince1970 * 1000)).\(end)")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return (try? d.write(to: f)) == nil ? "[a file that could not be saved]" : "[a file of \(max(1, d.count >> 10)) KB, saved at \(f.path)]"
  }
}
