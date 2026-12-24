// Runs: commands that go on by themselves. A build, a download or a test does not hold Claudi up, is not cut off in the middle, and its end is never lost: Claude hears about it at once and goes on from there.
import AppKit

final class Runs: ObservableObject {  // main thread
  static let shared = Runs(), most = 6, longest = 3 * 3600.0
  struct Run: Identifiable { let id: Int, title: String, command: String, said: [String], far: Bool, at: Date }
  private struct Wire { let p: Process, sink: Sink }
  @Published private(set) var all: [Run] = []
  private var wires: [Int: Wire] = [:], last = 0, ended: [Int: String] = [:]
  var active: Bool { !all.isEmpty }
  var note: String {
    all.isEmpty
      ? ""
      : "Commands running in the background: " + all.map { "\($0.id) «\($0.title)» \(Int(-$0.at.timeIntervalSinceNow)) s" }.joined(separator: ", ")
  }

  /// A command that has started and is not over yet stays with us from here on. `at` = when it began.
  func keep(_ p: Process, _ sink: Sink, title: String, command: String, at: Date) -> Int? {
    guard all.count < Self.most else { return nil }
    last += 1
    let n = last
    let c = Conductor.shared
    all.append(Run(id: n, title: Self.name(title, command), command: command, said: c.turn, far: c.away, at: at))
    wires[n] = Wire(p: p, sink: sink)
    log("run \(n) goes on in the background")
    watch(n)
    return n
  }
  static func name(_ title: String, _ c: String) -> String {
    let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
    if !t.isEmpty { return String(t.prefix(40)) }
    return "פקודה ברקע"
  }
  private func watch(_ n: Int) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in
      guard let w = wires[n], let r = all.first(where: { $0.id == n }) else { return }
      let long = -r.at.timeIntervalSinceNow
      if w.p.isRunning, long < Self.longest {
        watch(n)
        return
      }
      let over = w.p.isRunning
      if over { Hands.end(w.p.processIdentifier) }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in  // the last words of its output
        guard drop(n) != nil else { return }
        let end = over ? "stopped after 3 hours" : "exit \(w.p.terminationStatus)"
        let out = Self.cut(w.sink.text, 6000)
        ended[n] = "\(end)\n\(out)"
        log("run \(n) \(end) after \(Int(long)) s")
        Conductor.shared.ran(r, ok: !over && w.p.terminationStatus == 0, end, out)
      }
    }
  }
  @discardableResult private func drop(_ n: Int) -> Wire? {
    all.removeAll { $0.id == n }
    return wires.removeValue(forKey: n)
  }
  func end(_ n: Int) {
    if let w = drop(n) {
      Hands.end(w.p.processIdentifier)
      ended[n] = "stopped\n" + Self.cut(w.sink.text, 3000)
      log("run \(n) stopped")
    }
  }
  func stopAll() { for r in all { end(r.id) } }
  /// What it has written so far, or what it ended with.
  func read(_ n: Int) -> String {
    if let w = wires[n], let r = all.first(where: { $0.id == n }) {
      return "run \(n) «\(r.title)» still running after \(Int(-r.at.timeIntervalSinceNow)) s\n" + Self.cut(w.sink.text, 5000)
    }
    return ended[n].map { "run \(n) is over: \($0)" } ?? "no run by that number"
  }
  static func cut(_ t: String, _ most: Int) -> String { t.count <= most ? t : t.prefix(most / 3) + "\n…cut…\n" + t.suffix(most * 2 / 3) }
}
