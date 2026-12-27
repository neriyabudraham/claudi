// Know.swift: what Claudi knows about their world, in plain files on this Mac: systems.md (their systems), pages.tsv (their pages, hidden ones too),
// sites.md (what was learned about a site while working in it). What is known about them, and what they told Claudi to hold to, is in Shared.swift.
// Searching is local; only the lines that match reach Claude.
import AppKit
import SQLite3

enum Know {
  struct System {
    let name: String, aliases: [String], url: String, about: String
    var host: String { URL(string: url)?.host ?? "" }
  }
  struct Page {
    let url: String, title: String
    var place = "", visits = 0, last = 0.0
  }
  private static let lock = NSLock()
  private static var cache: (Date, [System]) = (.distantPast, []), told: Set<String> = [], ways: [String: String] = [:]
  static func text(_ f: String) -> String { (try? String(contentsOf: Config.dir.appendingPathComponent(f), encoding: .utf8)) ?? "" }
  private static func date(_ f: String) -> Date {
    ((try? FileManager.default.attributesOfItem(atPath: Config.dir.appendingPathComponent(f).path))?[.modificationDate] as? Date) ?? .distantPast
  }

  // systems.md: "- name (other name, other name) https://… what it is", and indented lines with its important places.
  static var systems: [System] {
    let d = date("systems.md")
    if let c = lock.withLock({ cache.0 == d ? cache.1 : nil }) { return c }
    let s = text("systems.md").components(separatedBy: "\n").compactMap(parse)
    lock.withLock { cache = (d, s) }
    return s
  }
  static func parse(_ l: String) -> System? {
    guard l.hasPrefix("- "), let u = l.range(of: "https?://\\S+", options: .regularExpression) else { return nil }
    var head = l[l.index(l.startIndex, offsetBy: 2)..<u.lowerBound].trimmingCharacters(in: .whitespaces)
    var al: [String] = []
    if let p = head.range(of: "\\([^()]*\\)$", options: .regularExpression) {
      al = head[p].dropFirst().dropLast().components(separatedBy: ",").map(Quick.norm).filter { !$0.isEmpty }
      head = String(head[..<p.lowerBound]).trimmingCharacters(in: .whitespaces)
    }
    return System(
      name: head, aliases: [Quick.norm(head)] + al, url: String(l[u]),
      about: l[u.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " —-:")))
  }
  static func system(_ n: String) -> System? { systems.first { $0.aliases.contains(n) } }
  static var names: [String] { systems.flatMap { [$0.name] + $0.aliases.dropFirst() }.filter { $0.count > 2 }.prefix(70).map { $0 } }
  static var card: String {  // goes into the system prompt
    let t = text("systems.md").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return "" }
    return String(t.prefix(11_000))
  }

  // What was learned about a site is shown when they get there, once in a conversation.
  static func fresh() { lock.withLock { told = [] } }

  // The browser profile in which they are signed in to a site. Learned only where one profile asks for a login and another does not.
  private static var places: [String: String]?
  private static func known() -> [String: String] {
    if places == nil { places = (try? JSONSerialization.jsonObject(with: Data(text("profiles.json").utf8))) as? [String: String] ?? [:] }
    return places!
  }
  static func place(_ host: String) -> String { lock.withLock { known()[host] ?? "" } }
  static func settle(_ host: String, _ profile: String) {
    guard !host.isEmpty, !profile.isEmpty, place(host) != profile else { return }
    log("\(host) works in \(profile)")
    lock.withLock {
      places![host] = profile
      if let d = try? JSONSerialization.data(withJSONObject: places!, options: [.prettyPrinted, .sortedKeys]) {
        try? d.write(to: Config.dir.appendingPathComponent("profiles.json"), options: .atomic)
      }
    }
  }
  static func arrive(_ url: String) -> String {
    guard let h = URL(string: url)?.host?.replacingOccurrences(of: "www.", with: ""), !h.isEmpty, lock.withLock({ told.insert(h).inserted }) else {
      return ""
    }
    let n = text("sites.md").components(separatedBy: "\n").filter { l in
      guard let c = l.firstIndex(of: ":"), l.hasPrefix("- ") else { return false }
      let k = l[l.index(l.startIndex, offsetBy: 2)..<c]
      return h == k || h.hasSuffix("." + k)
    }.suffix(12)
    let w = lock.withLock { ways[h] }.map { ["- he " + $0] } ?? []
    return n.isEmpty && w.isEmpty ? "" : "What you know about \(h):\n" + (n + w).joined(separator: "\n") + "\n\n"
  }
  static func remember(_ a: [String: Any], lane: String, spoke: String) -> String {
    let site = (a["site"] as? String ?? "").trimmingCharacters(in: .whitespaces)
    if site.isEmpty {
      return Tools.front(lane)
        ? Shared.shared.keep(a, spoke: spoke) : "not saved: a helper keeps only what it learned about a site. Say the rest in your answer"
    }
    let f = Shared.tidy(a["fact"] as? String ?? "", 400)
    let h = (URL(string: site.contains("://") ? site : "https://" + site)?.host ?? site).replacingOccurrences(of: "www.", with: "")
    let line = "- \(h): \(f)"
    guard f.count > 3 else { return "nothing to save" }
    var l = text("sites.md").components(separatedBy: "\n").filter { !$0.isEmpty }
    if l.contains(line) { return "already known" }
    if let i = (a["instead"] as? String)?.trimmingCharacters(in: .whitespaces), i.count > 5 {
      l.removeAll { $0.hasPrefix("- \(h):") && $0.contains(i) }
    }
    do {
      try ((l + [line]).joined(separator: "\n") + "\n").write(to: Config.dir.appendingPathComponent("sites.md"), atomically: true, encoding: .utf8)
      return "saved"
    } catch { return "could not save: \(error.localizedDescription)" }
  }

  // Finding a page: their systems' own pages, and where they have been in any Chrome profile.
  static func find(_ q: String) -> String {
    let words = Array(Quick.norm(q).split(separator: " ").map(String.init).filter { $0.count > 1 }.prefix(8))
    guard !words.isEmpty else { return "say what to look for" }
    let forms = words.map { w in ([w] + ["ה", "ל", "ב", "ו", "מ", "ש"].filter { w.hasPrefix($0) && w.count > 3 }.map { _ in String(w.dropFirst()) }) }
    var all = text("pages.tsv").components(separatedBy: "\n").compactMap { l -> Page? in
      let c = l.components(separatedBy: "\t")
      return c.count >= 3 ? Page(url: c[0], title: c[1], place: c[2]) : nil
    }
    if Config.shared.history {
      let like = forms.flatMap { $0 }.map { w in
        let e = w.replacingOccurrences(of: "'", with: "''").replacingOccurrences(of: "%", with: "")
        return "title LIKE '%\(e)%' OR url LIKE '%\(e)%'"
      }.joined(separator: " OR ")
      for p in profiles() {
        all += rows(
          p.dir, "SELECT url,title,visit_count,last_visit_time FROM urls WHERE url LIKE 'http%' AND (\(like)) ORDER BY visit_count DESC LIMIT 150"
        ).map { Page(url: $0.url, title: $0.title, place: "Chrome profile «\(p.name)»", visits: $0.visits, last: $0.last) }
      }
    }
    let now = Date().timeIntervalSince1970
    let best = all.map { p -> (Double, Page) in
      let t = Quick.norm(p.title)
      let u = p.url.lowercased()
      let pl = p.place.lowercased()
      let hit = forms.map { f in f.map { w in (t.contains(w) ? 1.0 : 0) + (u.contains(w) ? 0.8 : 0) + (pl.contains(w) ? 0.5 : 0) }.max()! }
      let n = Double(hit.filter { $0 > 0 }.count)
      if n == 0 { return (0, p) }
      return (n * 3 + hit.reduce(0, +) + (p.visits > 0 ? min(2, log10(Double(p.visits) + 1)) + max(0, 1 - (now - p.last) / 2_600_000) : 0.6), p)
    }.filter { $0.0 > 0 }.sorted { $0.0 > $1.0 }
    var seen = Set<String>()
    var out: [String] = []
    for (_, p) in best {
      let u = clean(p.url)
      guard seen.insert(u).inserted else { continue }
      out.append("\(p.title.isEmpty ? "(no title)" : String(p.title.prefix(90))) · \(u) · \(p.place)\(p.visits > 0 ? ", \(p.visits) visits" : "")")
      if out.count == 12 { break }
    }
    return out.isEmpty ? "nothing matches; try other words (Hebrew and English)" : out.joined(separator: "\n")
  }
  static func clean(_ u: String) -> String {  // an address without the secrets that sometimes hide in it
    guard let q = u.firstIndex(of: "?") else { return String(u.prefix(200)) }
    let s = u[q...]
    return s.count > 90 || s.range(of: "token|key=|code=|secret|auth|sig=|session|pass|otp", options: [.regularExpression, .caseInsensitive]) != nil
      ? String(u[..<q].prefix(200)) : String(u.prefix(200))
  }
  static var chrome: URL { Chrome.folder }
  static var readable: Bool { (try? FileHandle(forReadingFrom: chrome.appendingPathComponent("Local State"))) != nil }  // macOS opens Chrome's folder only to who has "Full Disk Access"
  static func profiles() -> [(dir: String, name: String)] {
    guard let d = try? Data(contentsOf: chrome.appendingPathComponent("Local State")),
      let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
      let c = (j["profile"] as? [String: Any])?["info_cache"] as? [String: [String: Any]]
    else { return [] }
    return c.map { ($0.key, ($0.value["name"] as? String) ?? $0.key) }.sorted { $0.dir < $1.dir }
  }
  private static func rows(_ dir: String, _ sql: String) -> [(url: String, title: String, visits: Int, last: Double)] {
    var db: OpaquePointer?
    var st: OpaquePointer?
    var o: [(url: String, title: String, visits: Int, last: Double)] = []
    guard let f = chrome.appendingPathComponent(dir + "/History").path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
      return []
    }
    defer {
      sqlite3_finalize(st)
      sqlite3_close(db)
    }  // immutable: read while Chrome is open, without its lock
    guard sqlite3_open_v2("file:\(f)?immutable=1", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK,
      sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK
    else { return [] }
    let s = { (i: Int32) in sqlite3_column_text(st, i).map { String(cString: $0) } ?? "" }
    while sqlite3_step(st) == SQLITE_ROW {
      o.append((s(0), s(1), Int(sqlite3_column_int(st, 2)), Double(sqlite3_column_int64(st, 3)) / 1e6 - 11_644_473_600))
    }
    return o
  }

  // How they work: in which profile they use each of their systems, and which of its pages. From history, on this Mac, for their own systems only.
  static func learn() {
    guard Config.shared.history else { return }
    let hosts = Set(systems.map(\.host)).subtracting([""])
    guard !hosts.isEmpty else { return }
    let since = Int((Date().timeIntervalSince1970 - 60 * 86400 + 11_644_473_600) * 1e6)
    var by: [String: [String: (Int, String)]] = [:]
    var prof: [String: [String: Int]] = [:]
    for p in profiles() {
      let w = hosts.map { "url LIKE 'https://\($0)/%'" }.joined(separator: " OR ")
      for r in rows(
        p.dir,
        "SELECT url,title,visit_count,last_visit_time FROM urls WHERE last_visit_time > \(since) AND (\(w)) ORDER BY visit_count DESC LIMIT 1500")
      {
        guard let u = URL(string: r.url), let h = u.host else { continue }
        let path = u.path.split(separator: "/").map { s in
          s.range(of: "^(?=.*\\d)[0-9a-zA-Z_-]{5,}$|^\\d+$|^[0-9a-zA-Z_-]{24,}$", options: .regularExpression) != nil ? "*" : String(s)
        }.joined(separator: "/")
        prof[h, default: [:]][p.name, default: 0] += r.visits
        guard !path.isEmpty, path.range(of: "login|auth|callback", options: .regularExpression) == nil else { continue }
        let old = by[h]?[path] ?? (0, "")
        by[h, default: [:]][path] = (old.0 + r.visits, old.1.isEmpty ? r.title : old.1)
      }
    }
    var o: [String: String] = [:]
    for (h, ps) in prof {
      let who = ps.sorted { $0.value > $1.value }.prefix(2).map { "«\($0.key)»" }.joined(separator: ", then ")
      let top = (by[h] ?? [:]).filter { $0.value.0 > 2 }.sorted { $0.value.0 > $1.value.0 }.prefix(8).map { "/\($0.key)" }
      o[h] = "uses it in the Chrome profile \(who)\(top.isEmpty ? "" : ", mostly these pages: " + top.joined(separator: " "))"
    }
    lock.withLock { ways = o }
    log("learned \(o.count) sites from history")
  }
}
