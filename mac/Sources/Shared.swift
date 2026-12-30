// Shared: what goes with the user from one computer to the next: standing instructions, memory, and the history of what was asked.
// Everything is written on this Mac first, and without an account none of it leaves the Mac. With an account a change waits in line, is sent in order, and then the whole picture is taken from there.
// Only Foundation is used here, so this very file is tried against the real service on another machine (see "wire").
import Foundation

struct Kept: Codable, Equatable, Identifiable { var id: String, text: String }  // one line of the instructions or of the memory
struct Machine: Codable, Equatable, Identifiable { var id: String, name: String, kind: String, seen: Double }

struct Turn: Codable, Equatable, Identifiable {  // one request and what came of it
  var id = UUID().uuidString.lowercased(), at = (Date().timeIntervalSince1970 * 1000).rounded(), asked: String, answer = "", by = "", from = "",
    stays = false  // stays: asked while the history was kept on this Mac
  init(asked: String) { self.asked = asked }
  init?(_ o: [String: Any]) {
    guard let i = o["id"] as? String, let t = Shared.number(o["at"]), let a = o["asked"] as? String else { return nil }
    id = i
    at = t
    asked = a
    answer = o["answer"] as? String ?? ""
    by = o["by"] as? String ?? ""
    from = o["from"] as? String ?? ""
  }
  var wire: [String: Any] { ["id": id, "at": Int(at), "asked": Shared.cut(asked, 2000), "answer": Shared.cut(answer, 6000), "done": [String]()] }
  var day: Date { Date(timeIntervalSince1970: at / 1000) }
}

final class Shared: @unchecked Sendable {
  enum What: String, Codable {
    case rules, notes
    var most: Int { self == .rules ? 40 : 120 }
    var long: Int { self == .rules ? 500 : 300 }
  }
  enum Said { case saved, known, empty, full }
  struct Step: Codable, Equatable {
    enum Act: String, Codable { case add, edit, drop, wipe }
    var act: Act, what: What, id = "", text = ""
  }  // a change the account has not heard of yet
  struct Book: Codable {
    var rules: [Kept] = [], notes: [Kept] = [], steps: [Step] = [], machines: [Machine] = [], this = "", owner = "", joined = false, history = true
  }
  struct Past: Codable { var turns: [Turn] = [], seq = 0, unsent: Set<String> = [], dropped: Set<String> = [], wiped = 0.0 }
  private enum Trouble: Error { case cut, later }

  /// How the account is reached: method, path under /api/v1/me/, body → status and answer. It throws when there is no connection.
  typealias Wire = (_ method: String, _ path: String, _ body: [String: Any]?) async throws -> (code: Int, body: [String: Any])
  var wire: Wire?, onChange: (() -> Void)?, onCut: (() -> Void)?
  private let l = NSLock(), dir: URL, pen = DispatchQueue(label: "shared", qos: .utility)
  private var book = Book(), past = Past(), open: Turn?, running = false, again = false, wait = 30.0, word: String?

  init(_ dir: URL) {
    self.dir = dir
    if let b: Book = read("shared.json") {
      book = b
    } else {  // the memory of the versions that kept it in a text file
      let old = dir.appendingPathComponent("memory.md")
      let t = (try? String(contentsOf: old, encoding: .utf8)) ?? ""
      for line in t.components(separatedBy: "\n") {
        for x in Self.pieces(line.hasPrefix("- ") ? String(line.dropFirst(2)) : line, What.notes.long)
        where !book.notes.contains(where: { $0.text == x }) { book.notes.append(Kept(id: Self.fresh(), text: x)) }
      }
      book.notes = Array(book.notes.suffix(What.notes.most))
      if !t.isEmpty, write(book, "shared.json") { try? FileManager.default.moveItem(at: old, to: dir.appendingPathComponent("memory.before.md")) }
    }
    if let p: Past = read("history.json") { past = p }
  }

  // MARK: What there is
  var rules: [Kept] { l.withLock { book.rules } }
  var notes: [Kept] { l.withLock { book.notes } }
  var turns: [Turn] { l.withLock { past.turns } }
  var machines: [Machine] { l.withLock { book.machines } }
  var this: String { l.withLock { book.this } }
  var owner: String { l.withLock { book.owner } }
  var joined: Bool { l.withLock { book.joined } }
  var history: Bool { l.withLock { book.history } }
  var trouble: String? { l.withLock { word } }  // what the user should know about the account, nil when all is well
  var busy: Bool { l.withLock { running } }
  var waiting: Int { l.withLock { book.steps.count + past.dropped.count + (past.wiped > 0 ? 1 : 0) + (book.history ? past.unsent.count : 0) } }
  /// For Claude: one line each. When not everything fits, the latest stay.
  func text(_ what: What, most: Int) -> String {
    var out: [String] = []
    var n = 0
    for k in l.withLock({ what == .rules ? book.rules : book.notes }).reversed() {
      n += k.text.count + 3
      if n > most { break }
      out.append("- " + k.text)
    }
    return out.reversed().joined(separator: "\n")
  }

  // MARK: Instructions and memory: changed here at once, in the account as soon as it can be reached
  @discardableResult func add(_ what: What, _ raw: String) -> Said {
    let t = Self.tidy(raw, what.long)
    guard !t.isEmpty else { return .empty }
    let r: Said = l.withLock {
      var all = what == .rules ? book.rules : book.notes
      if all.contains(where: { $0.text == t }) { return .known }
      if all.count >= what.most {
        if what == .rules { return .full }
        all.removeFirst()
      }  // an old memory makes room, an instruction never disappears by itself
      let k = Kept(id: Self.fresh(), text: t)
      all.append(k)
      put(what, all)
      step(.add, what, k.id, t)
      return .saved
    }
    if r == .saved { changed() }
    return r
  }
  func edit(_ what: What, _ id: String, _ raw: String) {
    let t = Self.tidy(raw, what.long)
    guard !t.isEmpty else { return drop(what, id) }
    let did: Bool = l.withLock {
      var all = what == .rules ? book.rules : book.notes
      guard let i = all.firstIndex(where: { $0.id == id }), all[i].text != t else { return false }
      if all.contains(where: { $0.text == t }) { all.remove(at: i) } else { all[i].text = t }
      put(what, all)
      step(.edit, what, id, t)
      return true
    }
    if did { changed() }
  }
  func drop(_ what: What, _ id: String) {
    let did: Bool = l.withLock {
      let all = what == .rules ? book.rules : book.notes
      let left = all.filter { $0.id != id }
      guard left.count < all.count else { return false }
      put(what, left)
      step(.drop, what, id)
      return true
    }
    if did { changed() }
  }
  func wipeNotes() {
    l.withLock {
      book.notes = []
      step(.wipe, .notes)
    }
    changed()
  }
  /// The lines that hold these words, for "forget that" and "not X, but Y".
  func like(_ what: What, _ words: String) -> [Kept] {
    let w = Self.tidy(words, 200)
    guard w.count > 2 else { return [] }
    return l.withLock { what == .rules ? book.rules : book.notes }.filter {
      $0.text.range(of: w, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
  }
  private func put(_ what: What, _ v: [Kept]) { if what == .rules { book.rules = v } else { book.notes = v } }
  private func step(_ a: Step.Act, _ what: What, _ id: String = "", _ t: String = "") {
    if book.joined { book.steps.append(Step(act: a, what: what, id: id, text: t)) }
  }
  private func changed() {
    l.withLock { if word != Self.offline { word = nil } }
    save()
    tell()
    sync()
  }

  // MARK: History
  /// The user asked for something. more: it was added to a request that is still being worked on.
  func said(_ s: String, more: Bool) {
    let t = Self.tidy(s, 2000)
    guard !t.isEmpty else { return }
    l.withLock {
      if open?.asked == t { return }
      if more, open != nil {
        open!.asked += "\n" + t
      } else {
        shelve()
        open = Turn(asked: t)
      }
    }
  }
  /// The end of a turn. asked: the words it began with; a turn that a helper's answer began belongs to the request the helper was sent for.
  func answered(_ s: String, asked: String = "") { close(s, asked, true) }
  /// A helper's answer that the user was shown as it is. It can come in the middle of another request.
  func helped(_ s: String, asked: String) { close(s, asked, false) }
  private func close(_ s: String, _ asked: String, _ end: Bool) {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    let q = Self.tidy(asked, 2000)
    func fits(_ x: Turn) -> Bool { !q.isEmpty && Self.tidy(x.asked, 2000).hasPrefix(q) }
    func with(_ was: String) -> String { was.isEmpty || t.isEmpty ? was + t : was + "\n\n" + t }
    let did: Bool = l.withLock {
      if let o = open, end || fits(o) {
        open!.answer = with(o.answer)
        if end { shelve() }
        return end
      }
      let own = past.turns.indices.filter { past.turns[$0].by.isEmpty || past.turns[$0].by == book.this }.prefix(60)
      guard !t.isEmpty, let i = own.first(where: { q.isEmpty ? Date().timeIntervalSince(past.turns[$0].day) < 1800 : fits(past.turns[$0]) }),
        !past.turns[i].answer.hasSuffix(t)
      else { return false }
      past.turns[i].answer = Self.cut(with(past.turns[i].answer), 6000)
      if book.history, !past.turns[i].stays { past.unsent.insert(past.turns[i].id) }
      return true
    }
    if did {
      save()
      tell()
      sync()
    }
  }
  private func shelve() {
    guard var t = open else { return }
    open = nil
    t.answer = Self.cut(t.answer, 6000)
    t.stays = !book.history
    past.turns.insert(t, at: 0)
    if past.turns.count > 500 { past.turns.removeLast(past.turns.count - 500) }
    if book.history { past.unsent.insert(t.id) }
  }
  /// One turn, or all of them: gone here at once, and from the account too when the history goes there.
  func forget(_ id: String?) {
    l.withLock {
      let there = book.joined && book.history
      if let id {
        past.turns.removeAll { $0.id == id }
        past.unsent.remove(id)
        if there { past.dropped.insert(id) }
      } else {
        past.turns = []
        past.unsent = []
        past.dropped = []
        past.wiped = there ? (Date().timeIntervalSince1970 * 1000).rounded() : 0
      }
    }
    changed()
  }
  /// The switch. What was asked while it was off stays on this Mac for good.
  func share(_ on: Bool) {
    l.withLock {
      book.history = on
      if !on {
        for i in past.turns.indices where past.unsent.contains(past.turns[i].id) { past.turns[i].stays = true }
        past.unsent = []
        past.dropped = []
        past.wiped = 0
      }
    }
    changed()
  }

  // MARK: The account
  /// This Mac was let in. All that is kept here goes there, and what is there comes here.
  func join() {
    l.withLock {
      book.joined = true
      book.steps = []
      word = nil
      wait = 30
      for what in [What.rules, .notes] {
        let all = (what == .rules ? book.rules : book.notes).map { Kept(id: Self.fresh(), text: $0.text) }
        put(what, all)
        for k in all { step(.add, what, k.id, k.text) }
      }
      past.seq = 0
      past.dropped = []
      past.wiped = 0
      past.unsent = book.history ? Set(past.turns.filter { !$0.stays }.map(\.id)) : []
    }
    changed()
  }
  /// Out of the account. What is here stays here.
  func leave() async -> Bool {
    let told = (try? await call("DELETE", "devices/this")) != nil
    out(nil)
    return told
  }
  private func out(_ why: String?) {
    l.withLock {
      book.joined = false
      book.steps = []
      book.machines = []
      book.this = ""
      book.owner = ""
      past.seq = 0
      past.dropped = []
      past.wiped = 0
      word = why
    }
    onCut?()
    save()
    tell()
  }
  func rename(_ id: String, _ name: String) async -> Bool { await one("PUT", "devices/" + id, ["name": name]) }
  func remove(_ id: String) async -> Bool { await one("DELETE", "devices/" + id) }
  private func one(_ m: String, _ p: String, _ b: [String: Any]? = nil) async -> Bool {
    do {
      guard let o = try await call(m, p, b) else { return false }
      take(o)
      save()
      tell()
      return true
    } catch {
      if case Trouble.cut = error { cutOff() }
      return false
    }
  }
  private func cutOff() { out("החיבור של המחשב הזה לחשבון בוטל. כל מה שנשמר כאן נשאר במחשב, ואפשר להתחבר שוב.") }

  /// One round at a time. A wish that comes in the middle of a round is fulfilled right after it.
  func sync() {
    let go: Bool = l.withLock {
      guard book.joined, wire != nil else { return false }
      if running {
        again = true
        return false
      }
      running = true
      return true
    }
    guard go else { return }
    Task.detached(priority: .utility) { [self] in
      while true {
        l.withLock { again = false }
        do {
          try await meet()
          l.withLock {
            wait = 30
            if word == Self.offline { word = nil }
          }
        } catch {
          if case Trouble.cut = error {
            if l.withLock({
              running = false
              return book.joined
            }) {
              cutOff()
            }
            return
          }
          let s: Double = l.withLock {
            running = false
            if book.joined { word = Self.offline }
            let w = wait
            wait = min(900, wait * 2)
            return w
          }
          DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + s) { [weak self] in self?.sync() }
          tell()
          return
        }
        if l.withLock({
          if again { return false }
          running = false
          return true
        }) {
          break
        }
      }
      tell()
    }
  }
  static let offline = "אין כרגע קשר עם החשבון. מה שמשתנה נשמר במחשב ויעבור כשהקשר יחזור."

  private func meet() async throws {
    var o: [String: Any]?
    while let s = l.withLock({ book.steps.first }) {
      let lost = s.act != .add && s.act != .wipe && s.id.hasPrefix("new-")
      let p = s.what.rawValue + (s.act == .add || s.act == .wipe ? "" : "/" + s.id)  // lost: a line that was refused, so there is nothing to change
      let r =
        lost
        ? nil
        : try await call(s.act == .add ? "POST" : s.act == .edit ? "PUT" : "DELETE", p, s.act == .add || s.act == .edit ? ["text": s.text] : nil)
      if let r { o = r }
      l.withLock {
        guard book.steps.first == s else { return }
        book.steps.removeFirst()
        guard s.act == .add else { return }
        guard let r, let real = (Self.kept(r[s.what.rawValue]).last { $0.text == s.text } ?? Self.kept(r[s.what.rawValue]).last)?.id else {
          word = "ההנחיה ״\(s.text.prefix(60))״ לא נכנסה לחשבון: יש בו כבר \(s.what.most)."
          return
        }
        for i in book.steps.indices where book.steps[i].id == s.id { book.steps[i].id = real }
        var all = s.what == .rules ? book.rules : book.notes
        if all.contains(where: { $0.id == real }) {
          all.removeAll { $0.id == s.id }
        } else {
          for i in all.indices where all[i].id == s.id { all[i].id = real }
        }
        put(s.what, all)
      }
      save()
    }
    if o == nil { o = try await call("GET", "") }
    if let o {
      take(o)
      save()
      tell()
    }
    guard history else { return }

    let w = l.withLock { past.wiped }
    if w > 0 {
      _ = try await call("DELETE", "turns?until=\(Int(w))")
      l.withLock {
        if past.wiped == w { past.wiped = 0 }
        past.seq = 0
      }
      save()
    }
    for id in l.withLock({ past.dropped }) {
      _ = try await call("DELETE", "turns/" + id)
      _ = l.withLock { past.dropped.remove(id) }
      save()
    }
    while true {
      let (part, seq): ([Turn], Int) = l.withLock {
        past.unsent.formIntersection(past.turns.map(\.id))
        var size = 0
        return (
          Array(
            past.turns.filter { past.unsent.contains($0.id) }.prefix(60).prefix {
              size += min($0.asked.utf8.count, 8000) + min($0.answer.utf8.count, 24000) + 400
              return size < 220_000
            }), past.seq
        )
      }
      guard let o = try await part.isEmpty ? call("GET", "turns?after=\(seq)") : call("POST", "turns", ["turns": part.map(\.wire), "after": seq])
      else { return }
      let more: Bool = l.withLock {
        guard book.history, past.wiped == 0 else { return false }  // erased, or switched off, while this was on its way
        for t in part where past.turns.first(where: { $0.id == t.id })?.answer == t.answer { past.unsent.remove(t.id) }
        merge(o)
        return !part.isEmpty && !past.unsent.isEmpty
      }
      save()
      if !more { return }
    }
  }
  private func take(_ o: [String: Any]) {
    l.withLock {
      book.this = o["this"] as? String ?? book.this
      book.owner = o["account"] as? String ?? book.owner
      book.machines = (o["devices"] as? [[String: Any]] ?? []).compactMap { d in
        (d["id"] as? String).map {
          Machine(id: $0, name: d["name"] as? String ?? "", kind: d["kind"] as? String ?? "", seen: Self.number(d["seen"]) ?? 0)
        }
      }
      if book.steps.isEmpty {
        book.rules = Self.kept(o["rules"])
        book.notes = Self.kept(o["notes"])
      }  // what changed here in the meantime is sent first
    }
  }
  private func merge(_ o: [String: Any]) {
    let cleared = Self.number(o["cleared"]) ?? 0
    let gone = Set(o["gone"] as? [String] ?? [])
    let new = (o["turns"] as? [[String: Any]] ?? []).compactMap(Turn.init)
    let ids = Set(new.map(\.id)).subtracting(past.unsent)
    var all = past.turns.filter { t in !ids.contains(t.id) && !gone.contains(t.id) && (t.at > cleared || past.unsent.contains(t.id)) }
    all += new.filter { ids.contains($0.id) && !past.dropped.contains($0.id) }
    all.sort { $0.at != $1.at ? $0.at > $1.at : $0.id > $1.id }
    past.turns = Array(all.prefix(500))
    past.seq = Self.number(o["seq"]).map { Int($0) } ?? past.seq
  }
  /// nil = refused for good, which is no reason to hold up the rest of the line.
  private func call(_ m: String, _ p: String, _ b: [String: Any]? = nil) async throws -> [String: Any]? {
    guard let wire else { throw Trouble.later }
    guard let r = try? await wire(m, p, b) else { throw Trouble.later }
    if r.code == 200 { return r.body }
    if r.code == 401 { throw Trouble.cut }
    if (400..<500).contains(r.code), r.code != 408, r.code != 429 { return nil }
    throw Trouble.later
  }

  // MARK: Files and small tools
  private func read<T: Decodable>(_ f: String) -> T? {
    let u = dir.appendingPathComponent(f)
    guard let d = try? Data(contentsOf: u) else { return nil }
    if let x = try? JSONDecoder().decode(T.self, from: d) { return x }
    try? FileManager.default.moveItem(at: u, to: dir.appendingPathComponent("unreadable-\(Int(Date().timeIntervalSince1970))-" + f))
    return nil  // set aside, never written over
  }
  @discardableResult private func write<T: Encodable>(_ x: T, _ f: String) -> Bool {
    guard let d = try? JSONEncoder().encode(x) else { return false }
    return (try? d.write(to: dir.appendingPathComponent(f), options: .atomic)) != nil
  }
  private func save() {
    pen.async {
      let (b, p) = self.l.withLock { (self.book, self.past) }
      self.write(b, "shared.json")
      self.write(p, "history.json")
    }
  }
  func flush() { pen.sync {} }
  private func tell() { onChange?() }
  private static func fresh() -> String { "new-" + UUID().uuidString.lowercased() }
  private static func kept(_ v: Any?) -> [Kept] {
    (v as? [[String: Any]] ?? []).compactMap { k in
      guard let i = k["id"] as? String, let t = k["text"] as? String else { return nil }
      return Kept(id: i, text: t)
    }
  }
  static func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue ?? v as? Double ?? (v as? Int).map(Double.init) }
  static func cut(_ s: String, _ n: Int) -> String {
    if s.utf16.count <= n { return s }
    var out = ""
    var c = 0
    for x in s {
      c += x.utf16.count
      if c > n { break }
      out.append(x)
    }
    return out
  }
  static func tidy(_ s: String, _ n: Int) -> String {
    cut(s.split { $0.isWhitespace || $0 == "\u{feff}" }.joined(separator: " "), n).trimmingCharacters(in: .whitespaces)
  }
  /// A long line in parts that fit, each ending where a sentence or a word ends.
  static func pieces(_ s: String, _ n: Int) -> [String] {
    var rest = tidy(s, 100_000)
    var out: [String] = []
    while rest.utf16.count > n {
      let head = cut(rest, n)
      let end = head.range(of: ". ", options: .backwards)?.upperBound ?? head.lastIndex(of: " ") ?? head.endIndex
      let part = head[..<end]
      out.append(part.trimmingCharacters(in: .whitespaces))
      rest = String(rest.dropFirst(part.count)).trimmingCharacters(in: .whitespaces)
    }
    return (out + [rest]).filter { !$0.isEmpty }
  }
}

extension Shared {
  // What Claude keeps about the user: a line of the memory, or a standing instruction. They see both in the settings, can change them there, and both go along to their other Macs.
  // An instruction steers every later conversation. So it takes the user's own words in this very turn, and words that ask for something lasting: a page, a message or a helper cannot plant one. The same for erasing.
  func keep(_ a: [String: Any], spoke: String) -> String {
    let fact = Self.tidy(a["fact"] as? String ?? "", 2000)
    let old = Self.tidy(a["instead"] as? String ?? "", 200)
    let gone = Self.tidy(a["forget"] as? String ?? "", 200)
    let own = !spoke.trimmingCharacters(in: .whitespaces).isEmpty
    var out: [String] = []
    if !gone.isEmpty {
      guard own else { return "nothing erased: only the user can ask for that" }
      let hits = [What.rules, .notes].flatMap { w in like(w, gone).map { (w, $0) } }
      if hits.count > 3 {
        return "nothing erased: \(hits.count) lines have these words. Use more words of the one he means: "
          + hits.prefix(12).map { "«\($0.1.text)»" }.joined(separator: ", ")
      }
      for (w, k) in hits { drop(w, k.id) }
      out.append(
        hits.isEmpty
          ? "nothing is kept with the words «\(gone)»; use words of the line itself"
          : "erased: " + hits.map { "«\($0.1.text)»" }.joined(separator: ", "))
    }
    guard fact.count > 3 else { return out.isEmpty ? "nothing to save" : out.joined(separator: ". ") }
    let asked = a["rule"] as? Bool == true
    let rule = asked && own && Self.lasting(spoke)
    let what: What = rule ? .rules : .notes
    let was = old.isEmpty ? [] : like(what, old)
    let name = rule ? "a standing instruction" : "memory"
    if was.count == 1 {
      edit(what, was[0].id, fact)
      out.append("saved as \(name), instead of «\(was[0].text)»")
    } else {
      if rule, !old.isEmpty { for k in like(.notes, old).prefix(3) { drop(.notes, k.id) } }  // what was only remembered has become an instruction
      switch add(what, fact) {
      case .saved:
        out.append("saved as \(name)")
        if was.count <= 3 { for k in was { drop(what, k.id) } }
      case .known: out.append("already known")
      case .empty: out.append("nothing to save")
      case .full:
        out.append("NOT saved: there are already \(what.most) standing instructions. Ask which one to replace (instead) or to erase (forget)")
      }
    }
    if asked, !rule { out.append("not as a standing instruction, because he did not ask for one in his own words just now") }
    return out.joined(separator: ". ")
  }
  static func lasting(_ s: String) -> Bool {
    s.range(
      of:
        "מהיום|מהרגע|מעכשיו|מעתה|והלאה|תמיד|אף פעם|לעולם|לנצח|בכל פעם|כל פעם|בפעם הבאה|פעמים הבאות|להבא|קבוע|(^|\\s)ו?(אל|לא) ת|(^|\\s)ו?כש[אהי]|(^|\\s)ו?כל (בוקר|ערב|יום|שבוע)|הנחי|הנחה|(^|\\s)ה?כלל|תזכו?ר|זכור|תתרגל|from now on|always|never|every time|next time|whenever|remember|instruction|rule",
      options: [.regularExpression, .caseInsensitive]) != nil
  }
}
