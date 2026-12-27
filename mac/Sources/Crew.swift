// Crew: helpers. Up to four more Claudes, each with a task of its own, in background tabs and the shell, while the user goes on with whatever they are doing.
import SwiftUI

struct Seat {  // whose conversation it is: the one who talks to the user, or a helper
  let lane: String
  static let main = Seat(lane: "main")
  var helper: Bool { lane != "main" }
  var model: String { helper ? Config.shared.helper : Config.shared.model }
  var effort: String { helper ? "low" : Config.shared.effort }
  var system: String { helper ? Prompt.worker(Int(lane.dropFirst()) ?? 1) : Prompt.system }
  func brain(_ ev: BrainEvents) -> Brain {
    switch Config.shared.brain {
    case .api: return ApiBrain(ev, self)
    case .local: return LocalBrain(ev, self)
    case .app: return AppBrain(ev)
    case .cli: return CodeBrain(ev, self) { ProcessPipe(self) }
    case .ssh: return CodeBrain(ev, self) { ProcessPipe(self, ssh: Config.shared.sshTarget) }
    case .bridge: return CodeBrain(ev, self) { BridgePipe(self) }
    }
  }
}

final class Crew: ObservableObject {  // everything here runs on the main thread, except the three static questions
  static let shared = Crew(), most = 4
  struct Job: Identifiable {
    let id: Int, title: String, tell: Bool, at = Date()
    var lane: String { "w\(id)" }
  }
  private final class Desk { var brain: Brain!, piece = "", trouble: String?, sign = Date(), nudges = 0 }
  private struct Order { let title: String, task: String, tell: Bool, said: [String] }
  @Published private(set) var jobs: [Job] = []
  private var desks: [Int: Desk] = [:], line: [Order] = [], watching = false

  private static let l = NSLock()
  private static var off: Set<String> = [], said: [String: [String]] = [:]
  static func halted(_ lane: String) -> Bool { Tools.front(lane) ? Hands.shared.stopped : l.withLock { off.contains(lane) } }
  static func words(_ lane: String) -> [String] { l.withLock { said[lane] ?? [] } }  // what the user said when they handed the task over: their consent, if any
  var active: Bool { !jobs.isEmpty }
  var note: String {
    jobs.isEmpty
      ? ""
      : "Helpers at work: " + jobs.map { "«\($0.title)» \(Int(-$0.at.timeIntervalSinceNow)) s" }.joined(separator: ", ")
        + (line.isEmpty ? "" : ", \(line.count) waiting")
  }

  func asked(_ a: [String: Any], said: [String]) -> ToolOut {
    func s(_ k: String) -> String { ((a[k] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    if !s("stop").isEmpty { return ToolOut(text: stop(s("stop") == "all" ? nil : s("stop"))) }
    if s("task").isEmpty { return ToolOut(text: "nothing to do: `task` is empty", isError: true) }
    return ToolOut(
      text: start(
        Order(title: s("title").isEmpty ? "משימה" : String(s("title").prefix(40)), task: s("task"), tell: s("then") != "return", said: said)))
  }
  private func start(_ o: Order) -> String {
    let free = (1...Self.most).filter { n in !jobs.contains { $0.id == n } }
    guard let n = free.first(where: { desks[$0] != nil }) ?? free.first else {
      line.append(o)
      return "«\(o.title)» waits in line: \(Self.most) are already at work"
    }
    let j = Job(id: n, title: o.title, tell: o.tell)
    let d = desk(n)
    Self.l.withLock {
      Self.off.remove(j.lane)
      Self.said[j.lane] = o.said
    }
    jobs.append(j)
    d.sign = Date()
    d.brain.say(o.task + (o.said.isEmpty ? "" : "\n\n[The user's own words: \(o.said.joined(separator: " / "))]"))
    log("helper \(n) starts")
    if !watching {
      watching = true
      watch()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.ready() }
    return "«\(o.title)» is under way. "
      + (o.tell ? "Its answer goes straight to the user; you will be told what it was." : "Its answer comes back to you.")
      + " Stay free for the user."
  }
  func ready() {  // one helper sits waiting, so that the next task starts at once
    guard ![.api, .local, .app].contains(Config.shared.brain), let n = (1...Self.most).first(where: { n in !jobs.contains { $0.id == n } }),
      !desks.keys.contains(where: { n in !jobs.contains { $0.id == n } })
    else { return }
    _ = desk(n)
  }
  func rest() { for n in Array(desks.keys) where !jobs.contains(where: { $0.id == n }) { close(n) } }  // idle ones start afresh, with what has been learned since
  private func desk(_ n: Int) -> Desk {
    if let d = desks[n] { return d }
    let d = Desk()
    desks[n] = d
    d.brain = Seat(lane: "w\(n)").brain(
      BrainEvents(
        text: { [weak d] in d?.piece += $0 }, tool: { [weak d] _ in d?.piece = "" },
        done: { [weak self, weak d] in if let self, let d { self.finish(n, d) } }, alive: { [weak d] in d?.sign = Date() },
        state: { [weak self, weak d] s in
          guard let self, let d else { return }
          d.trouble = s
          if let s {
            log("helper \(n): \(s)")
            if self.desks[n] === d, !self.jobs.contains(where: { $0.id == n }) { self.close(n) }
          }
        }))
    d.brain.open()
    return d
  }
  private func close(_ n: Int) {
    let lane = "w\(n)"
    Self.l.withLock { _ = Self.off.insert(lane) }
    desks.removeValue(forKey: n)?.brain.close()
    Act.drop(all: true, lane: lane)
    Calls.shared.end(lane: lane)
    Chrome.shared.drop(lane)
  }
  private func finish(_ n: Int, _ d: Desk) {
    guard desks[n] === d, let i = jobs.firstIndex(where: { $0.id == n }) else { return }
    let j = jobs.remove(at: i)
    let out = Conductor.plain(d.piece)
    let said = Self.words(j.lane)
    close(n)
    log("helper \(n) done after \(Int(-j.at.timeIntervalSinceNow)) s, \(out.count) chars")
    Conductor.shared.helped(j.title, out.isEmpty ? "לא הצלחתי לסיים" + (d.trouble.map { ": " + $0 } ?? "") + "." : out, tell: j.tell, said: said)
    next()
  }
  private func next() { if !line.isEmpty, jobs.count < Self.most { _ = start(line.removeFirst()) } }
  @discardableResult func stop(_ name: String?) -> String {  // nil = all of them
    let hit = jobs.filter { j in name.map { j.title == $0 || j.title.contains($0) || $0.contains(j.title) } ?? true }
    let before = line.count
    line.removeAll { o in name.map { o.title.contains($0) } ?? true }
    for j in hit { end(j.id) }
    return hit.isEmpty && before == line.count
      ? "no helper by that name"
      : "stopped: " + (hit.map(\.title) + (before > line.count ? ["\(before - line.count) that waited"] : [])).joined(separator: ", ")
  }
  func end(_ n: Int) {
    jobs.removeAll { $0.id == n }
    close(n)
    log("helper \(n) stopped")
    next()
  }
  private func watch() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [self] in
      guard active else {
        watching = false
        return
      }
      for j in jobs {
        guard let d = desks[j.id] else { continue }
        if Tools.running(j.lane) > 0 { d.sign = Date() }
        let quiet = -d.sign.timeIntervalSinceNow
        if quiet > 40, d.nudges < 3, d.brain.again() {
          d.nudges += 1
          d.sign = Date()
          d.piece = ""
          log("helper \(j.id): asked again")
        } else if quiet > 120 {
          d.piece = ""
          d.trouble = "קלוד לא ענה"
          finish(j.id, d)
        }
      }
      watch()
    }
  }
}

// What they see of them: a small row beside the character for each, with its own stop button.
struct Chips: View {
  static let row = CGFloat(32), gap = CGFloat(6), font = NSFont.systemFont(ofSize: 13, weight: .semibold)
  struct Row: Identifiable { let id: String, title: String, end: () -> Void }
  static var rows: [Row] {
    Calls.shared.all.map { c in Row(id: "c\(c.id)", title: c.title) { Calls.shared.end(c.id) } }
      + Crew.shared.jobs.map { j in Row(id: "w\(j.id)", title: j.title) { Crew.shared.end(j.id) } }
      + Runs.shared.all.map { r in Row(id: "r\(r.id)", title: r.title) { Runs.shared.end(r.id) } }
  }
  static func size(_ jobs: [Row]) -> CGSize {
    CGSize(
      width: ceil(jobs.map { ($0.title as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0) + 74,
      height: CGFloat(jobs.count) * (row + gap))
  }
  @ObservedObject var crew = Crew.shared
  @ObservedObject var runs = Runs.shared
  @ObservedObject var calls = Calls.shared
  @State private var up = false
  @Environment(\.accessibilityReduceMotion) private var calm
  var body: some View {
    VStack(alignment: .leading, spacing: Self.gap) {
      ForEach(Self.rows) { j in
        HStack(spacing: 7) {
          Circle().fill(Color(nsColor: Character3D.coral)).frame(width: 8, height: 8).opacity(calm || up ? 1 : 0.35).accessibilityHidden(true)
          Text(j.title).font(Font(Self.font)).lineLimit(1).foregroundStyle(Color(red: 0.16, green: 0.1, blue: 0.09))
          Button(action: j.end) {
            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Color(red: 0.35, green: 0.22, blue: 0.19)).frame(
              width: 24, height: 24
            ).contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityLabel("לעצור את: \(j.title)").help("לעצור")
        }.padding(.leading, 11).padding(.trailing, 5).frame(height: Self.row)
          .background(Capsule().fill(Color(red: 1, green: 0.965, blue: 0.94))).overlay(
            Capsule().strokeBorder(Color(nsColor: Character3D.coral).opacity(0.4)))
      }
    }.padding(.vertical, Self.gap / 2).environment(\.layoutDirection, .rightToLeft).onAppear {
      withAnimation(.easeInOut(duration: 0.9).repeatForever()) { up = true }
    }
  }
}
final class ChipPanel {
  private let w = Stage.floating(NSRect(x: 0, y: 0, width: 200, height: 40))
  private var shown = 0
  init() { w.contentView = NSHostingView(rootView: Chips()) }
  func follow(_ body: NSRect) {
    let jobs = Chips.rows
    if jobs.isEmpty {
      if w.isVisible { w.orderOut(nil) }
      return
    }
    let s = (NSScreen.screens.first { $0.frame.contains(CGPoint(x: body.midX, y: body.midY)) } ?? NSScreen.main!).visibleFrame
    let z = Chips.size(jobs)
    let left = body.midX > s.midX
    let r = NSRect(
      x: left ? body.minX - z.width - 2 : body.maxX + 2, y: max(s.minY + 4, min(s.maxY - z.height - 4, body.midY - z.height / 2)), width: z.width,
      height: z.height)
    if w.frame != r { w.setFrame(r, display: true) }
    w.ignoresMouseEvents = Hands.shared.busy
    if !w.isVisible { w.orderFrontRegardless() }
  }
}

final class Touch {  // a click without the mouse: a small ring where it happened, and the character looks there
  private let w = Stage.floating(NSRect(x: 0, y: 0, width: 46, height: 46)), ring = CAShapeLayer()
  private var spot = CGPoint.zero, until = Date.distantPast
  init() {
    let v = NSView(frame: NSRect(x: 0, y: 0, width: 46, height: 46))
    v.wantsLayer = true
    w.contentView = v
    w.ignoresMouseEvents = true
    ring.frame = v.bounds
    ring.path = CGPath(ellipseIn: v.bounds.insetBy(dx: 5, dy: 5), transform: nil)
    ring.fillColor = nil
    ring.strokeColor = Character3D.coral.cgColor
    ring.lineWidth = 3
    ring.opacity = 0
    v.layer?.addSublayer(ring)
  }
  var eye: CGPoint? { Date() < until ? spot : nil }
  func at(_ p: CGPoint) {  // screen coordinates from the top left
    guard let h = NSScreen.screens.first?.frame.height, p.x.isFinite, p.y.isFinite else { return }
    spot = CGPoint(x: p.x, y: h - p.y)
    until = Date().addingTimeInterval(0.7)
    w.setFrameOrigin(CGPoint(x: spot.x - 23, y: spot.y - 23))
    w.orderFrontRegardless()
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 1
    fade.toValue = 0
    let grow = CABasicAnimation(keyPath: "transform.scale")
    grow.fromValue = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : 0.35
    grow.toValue = 1
    let g = CAAnimationGroup()
    g.animations = [fade, grow]
    g.duration = 0.4
    g.timingFunction = CAMediaTimingFunction(name: .easeOut)
    ring.add(g, forKey: "touch")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { if Date() >= self.until { self.w.orderOut(nil) } }
  }
}
