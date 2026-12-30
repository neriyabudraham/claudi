// Act: one call of the `act` tool. Claude writes its steps one by one, and each starts on the Mac the moment it is written, while the next ones are still on their way.
import Foundation

// One mouse, one screen: whoever asked first goes first. Everything else (shell, pages in the background) runs beside it.
final class Turnstile {
  private let l = NSLock()
  private var now = 0, next = 0
  func ticket() -> Int {
    l.withLock {
      next += 1
      return next - 1
    }
  }
  func wait(_ t: Int) async { while l.withLock({ now != t }) { try? await Task.sleep(nanoseconds: 3_000_000) } }
  func give() { l.withLock { now += 1 } }
}

// Picks the finished {…} out of `"steps":[ … ]` in JSON that is still being written.
struct Scan {
  private var head: [UInt8] = [], ahead = true, depth = 0, text = false, esc = false, word: [UInt8] = [], inside = false, piece: [UInt8]?,
    broken = false
  // `tab`, when it was written before the steps
  var tab: String? {
    ahead
      ? nil
      : pick(String(decoding: head, as: UTF8.self), #""tab"\s*:\s*("(?:[^"\\]|\\.)*")"#).flatMap {
        (try? JSONSerialization.jsonObject(with: Data("[\($0)]".utf8)) as? [String])?.first
      }
  }
  mutating func feed(_ s: String) -> [[String: Any]] {
    var out: [[String: Any]] = []
    if broken { return out }
    for b in s.utf8 {
      piece?.append(b)
      if ahead { head.append(b) }
      if text {
        if esc {
          esc = false
        } else if b == 0x5C {
          esc = true
        } else if b == 0x22 {
          text = false
          continue
        }
        if depth == 1 { word.append(b) }
        continue
      }
      switch b {
      case 0x22:
        text = true
        if depth == 1 { word = [] }
      case 0x7B, 0x5B:  // { [
        if b == 0x7B, inside, depth == 2 { piece = [b] }
        if b == 0x5B, depth == 1, word == Array("steps".utf8) {
          inside = true
          ahead = false
        }
        depth += 1
      case 0x7D, 0x5D:  // } ]
        depth -= 1
        if inside, depth == 2, let p = piece {
          piece = nil
          if let o = try? JSONSerialization.jsonObject(with: Data(p)) as? [String: Any] {
            out.append(o)
          } else {
            broken = true
            return out
          }
        }
        if depth == 1 { inside = false }
      default: break
      }
    }
    return out
  }
}

final class Act {
  static let floor = Turnstile()
  private static let sl = NSLock()
  private static var open: [String: Act] = [:], cut: [String: Act] = [:], pads: [String: Turnstile] = [:]  // open = being written; cut = its message broke off before the call arrived, by conversation; pads = one line per background page
  let l = NSLock(), born = Hands.shared.turn, early: Bool, tool: String, lane: String
  var steps: [[String: Any]] = [], args: [String: Any] = [:], full = false, dead = false, yes = false, image = false, fed = Date(),
    ended = Date.distantFuture, scan = Scan(), ran: [String] = [], tab = "", place: (pad: Turnstile, n: Int)?
  private var job: Task<ToolOut, Never>!
  private init(early: Bool, _ tool: String, _ lane: String) {
    self.early = early
    self.tool = tool
    self.lane = lane
    if tool == "act" { stand("front") }
    job = Task.detached(priority: .userInitiated) { [self] in tool == "act" ? await run() : await page() }
  }
  private func stand(_ t: String) {
    tab = t
    let p =
      t.lowercased() == "front"
      ? Self.floor
      : Self.sl.withLock {
        let k = lane + " " + t.lowercased()
        if Self.pads[k] == nil { Self.pads[k] = Turnstile() }
        return Self.pads[k]!
      }
    place = (p, p.ticket())
  }  // what they do in front waits for the one screen, each page in the background has a line of its own
  var halted: Bool { Crew.halted(lane) }

  // From the stream, while Claude is writing
  static func begin(_ id: String, _ tool: String = "act", lane: String = "main") {
    let a = Act(early: true, tool, lane)
    sl.withLock { open[id] = a }
  }
  static func feed(_ id: String, _ json: String) {
    guard let a = sl.withLock({ open[id] }) else { return }
    a.l.withLock {
      a.fed = Date()
      if !a.full {
        a.steps += a.scan.feed(json)
        if a.place == nil, let t = a.scan.tab { a.stand(t) }
      }
    }
  }
  // A new answer begins, or they stopped us: whatever was written and never called is off. What it had already done is not done twice.
  static func drop(all: Bool = false, lane: String = "main") {
    for a in sl.withLock({
      let v = open.filter { $0.value.lane == lane }
      v.keys.forEach { open[$0] = nil }
      return Array(v.values)
    }) {
      a.l.withLock {
        a.dead = true
        a.ended = Date()
      }
      sl.withLock { cut[lane] = all ? nil : a }
    }
    if all { sl.withLock { cut[lane] = nil } }
  }
  // The call itself: the full list, the consent flag and the picture flag
  static func call(_ id: String?, _ a: [String: Any], _ tool: String = "act", lane: String = "main") async -> ToolOut {
    let known = id.flatMap { i in sl.withLock { open.removeValue(forKey: i) } }
    if known == nil { drop(lane: lane) }
    let act = known ?? Act(early: false, tool, lane)
    let list = parse(a["steps"])
    act.l.withLock {
      act.steps = list
      act.args = a
      if act.place == nil { act.stand(a["tab"] as? String ?? "front") }
      act.yes = (a["confirmed"] as? Bool) == true
      act.image = (a["image"] as? Bool) == true
      act.full = true
    }
    return await act.job.value
  }
  static func ran(_ id: String) -> Int { sl.withLock { open[id] }.map { a in a.l.withLock { a.ran.count } } ?? -1 }
  static func parse(_ s: Any?) -> [[String: Any]] {
    if let l = s as? [[String: Any]] { return l }
    if let o = s as? [String: Any] { return [o] }
    if let t = s as? String, let j = try? JSONSerialization.jsonObject(with: Data(t.utf8)) { return parse(j) }
    return []
  }

  func turn() async -> Bool {  // which page it is about is known, and it is its turn there
    while true {
      let (p, over) = l.withLock { (place, full || dead || Date().timeIntervalSince(fed) > 20) }
      if let p {
        await p.pad.wait(p.n)
        return true
      }
      if over || halted { return false }
      try? await Task.sleep(nanoseconds: 4_000_000)
    }
  }
  // The message before this one broke off: a step it had already done is not done again
  func before() -> Act? {
    let c = Self.sl.withLock { () -> Act? in
      defer { Self.cut[lane] = nil }
      return Self.cut[lane]
    }
    guard let c, c.tool == tool, c.tab == tab, c.born == born, !halted, c.l.withLock({ !c.ran.isEmpty && Date().timeIntervalSince(c.ended) < 20 })
    else { return nil }
    return c
  }
  func same(_ i: Int, _ s: [String: Any]) -> String? {
    l.withLock { i < ran.count && i < steps.count && NSDictionary(dictionary: steps[i]).isEqual(to: s) ? ran[i] : nil }
  }
  func at(_ i: Int) -> (step: [String: Any]?, over: Bool) {
    l.withLock { i < steps.count && !dead ? (steps[i], false) : (nil, full || dead || Date().timeIntervalSince(fed) > 20) }
  }
  func next(_ i: Int) async -> [String: Any]? {
    while true {
      let n = at(i)
      if n.step != nil || n.over || halted { return n.step }
      try? await Task.sleep(nanoseconds: 4_000_000)
    }
  }
  func whole() async -> Bool {
    while true {
      let (f, d) = l.withLock { (full, dead || Date().timeIntervalSince(fed) > 20) }
      if f { return true }
      if d || halted { return false }
      try? await Task.sleep(nanoseconds: 4_000_000)
    }
  }

  private func run() async -> ToolOut {
    _ = await turn()
    defer { place?.pad.give() }
    let h = Hands.shared
    let off = ToolOut(text: "The user stopped you. Do nothing more until told.", isError: true)
    guard var s = await next(0) else { return l.withLock({ full }) ? ToolOut(text: "no steps given", isError: true) : off }
    let t0 = Date()
    Tools.mark(1)
    defer { Tools.mark(-1) }
    let w0 = h.isBrowser(h.front()) ? h.browser()?.win : nil
    let mine = w0.map { h.onMine($0) } ?? false
    let tabs0 = mine ? h.tabs(w0!).map { $0.e } : []
    let now = h.turn
    var done: [String] = []
    var kinds: [String] = []
    var failed = false
    var i = 0
    var mark = ""
    var moves = false
    var skip = before()
    var left = { (_: Int) in "" }
    let rest = { (i: Int, n: Int) -> String in i < n ? "; steps \(i + 1)-\(n) were not done, do them next if they still fit" : "" }
    while true {
      let op = s["do"] as? String ?? ""
      kinds.append(op)
      if i > 0, h.turn != now, h.sinceTold > 2 {
        left = { "(he has just said something new\(rest(i, $0)))" }
        break
      }
      if let c = skip {
        if let line = c.same(i, s) {
          done.append(line)
          i += 1
          if let n = await next(i) {
            s = n
            continue
          }
          break
        }
        skip = nil
      }
      do {
        try h.check()
        let asked = h.label(of: s)
        var name = asked
        if ["click", "double_click", "right_click"].contains(op) {
          let hit = try h.target(s)
          if !hit.2.isEmpty { name = hit.2 }
          h.aimed = hit
        }
        if let k = Gate.risk(step: s, label: name) ?? Gate.risk(step: s, label: asked) {  // this one never runs ahead of the whole call
          guard await whole() else {
            h.aimed = nil
            return off
          }
          if !(await Gate.permitted(k, Gate.text(s), confirmed: l.withLock { yes }, asked: l.withLock { args["asked"] as? String ?? "" }, lane: lane))
          {
            h.aimed = nil
            done.append("\(i + 1). " + (await Gate.no(k.word, "this step ", lane)))
            failed = true
            break
          }
        }
        mark = h.pulse().mark
        moves = op == "click" || op == "double_click" || op == "key" || op == "open" && s["url"] == nil || (s["enter"] as? Bool) == true
        let line = "\(i + 1). " + (try await h.step(s))
        h.aimed = nil
        done.append(line)
        l.withLock { ran.append(line) }
      } catch is Said {
        h.aimed = nil
        let k = i + 1
        left = { "\(k). waiting cut short: he has just said something new\(rest(k, $0))" }
        break
      } catch is Stopped {
        h.aimed = nil
        return off
      } catch {
        h.aimed = nil
        done.append("\(i + 1). FAILED: \(error.localizedDescription)")
        failed = true
        break
      }
      i += 1
      let more = at(i)
      if more.step != nil || !more.over, moves {
        h.settle(since: mark)
        moves = false
      }
      guard let n = await next(i) else { break }
      s = n
    }
    let ahead = Date().timeIntervalSince(t0)
    guard await whole() else { return off }
    let n = l.withLock { steps.count }
    let x = left(n)
    if !x.isEmpty { done.append(x) }
    if moves { h.settle(since: mark, patience: 0.5) }
    h.calm()
    let l1 = await h.look(image: l.withLock { image }, whole: false)
    if mine, let w = h.browser()?.win, let t = h.tab(w), h.my(t) != nil || !tabs0.contains(where: { CFEqual($0, t) }) { h.own(w) }  // still our tab, or one our click opened
    if !failed, !kinds.contains("search"), kinds.contains(where: { ["open", "type", "key"].contains($0) }), Web.verdict(h.found, "\u{1}") == .empty {
      done.append("(this page says there are no results: go on by yourself with a search step and other wordings)")
    }
    log(
      "act \(kinds.joined(separator: ",")) \(Int(Date().timeIntervalSince(t0) * 1000)) ms\(early ? ", steps ran while it was written \(Int(ahead * 1000))" : "")\(failed ? ", failed: \(done.last?.prefix(120) ?? "")" : "")"
    )
    return ToolOut(text: done.joined(separator: "\n") + "\n--- screen now ---\n" + l1.text, jpeg: l1.jpeg, isError: failed)
  }
}

extension Hands {
  // A page that says it is still loading is not worth showing to Claude yet.
  func calm(_ limit: Double = 2.5) {
    let t0 = Date()
    while !stopped, Date().timeIntervalSince(t0) < limit {
      let t = tree(max: 400)
      guard t.range(of: #"(?m)^\[\d+\] (ProgressIndicator|BusyIndicator)\b|"(טוען|נטען|Loading)[^"]{0,12}""#, options: .regularExpression) != nil
      else { return }
      usleep(120_000)
    }
  }
}
