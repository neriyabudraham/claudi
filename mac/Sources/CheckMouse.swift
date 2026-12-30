import AppKit
import Foundation

// A real try of the mouse, for a Mac nobody sits at: it opens the calculator and presses in it, first without moving the pointer and then with it.
extension Checks {
  static func mouse() async -> Bool {
    var good = 0
    var bad = 0
    func ok(_ b: Bool, _ s: String) {
      if b { good += 1 } else { bad += 1 }
      print("\(b ? "ok " : "BAD") \(s)")
    }
    func at() -> CGPoint { CGEvent(source: nil)?.location ?? CGPoint(x: -1, y: -1) }
    func far(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
    guard Perms.hands else {
      print("MOUSE not tried: this Mac did not allow it")
      return true
    }
    let h = Hands.shared
    let chosen = Pointer.now
    h.arm()
    defer { Config.shared.pointer = chosen }
    func press(_ keys: [String]) async -> String {
      for k in keys { do { _ = try await h.step(["do": "click", "text": k]) } catch { return "\(k): \(error.localizedDescription)" } }
      return ""
    }
    func shows(_ a: String) async -> Bool {
      for _ in 0..<20 {
        if h.tree(max: 400).filter({ $0.isNumber || $0.isLetter || $0.isWhitespace }).contains(a) { return true }
        try? await Task.sleep(for: .milliseconds(150))
      }
      return false
    }
    let start = at()
    ok(h.wave(), "the pointer moves")
    ok(far(start, at()) < 3, "and comes back to its place, \(Int(far(start, at()))) points away")
    do {
      let r = try await h.step(["do": "open", "app": "Calculator"])
      ok(!r.contains("still in front"), "the calculator: \(r)")
    } catch { ok(false, "the calculator opened: \(error.localizedDescription)") }
    try? await Task.sleep(for: .seconds(3))
    let calc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.calculator").first
    print(
      "    running \(calc != nil), launched \(calc?.isFinishedLaunching == true), active \(calc?.isActive == true), windows \(calc.map { h.els(AXUIElementCreateApplication($0.processIdentifier), kAXWindowsAttribute).count } ?? 0), front \(h.front()?.localizedName ?? "none") / \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "none")"
    )
    let top = Hands.topmost().flatMap { NSRunningApplication(processIdentifier: $0)?.localizedName } ?? "none"
    let live = NSWorkspace.shared.runningApplications.filter(\.isActive).compactMap(\.localizedName)
    print("    topmost window: \(top), active: \(live.joined(separator: ", "))")
    if CommandLine.arguments.count > 2 {
      let shot = Cli.errand("/usr/sbin/screencapture", ["-x", CommandLine.arguments[2]], 20)
      print("    picture: \(shot)".prefix(300))
    }
    Config.shared.pointer = .never
    let before = at()
    let first = await press(["7", "8", "9"])
    ok(first.isEmpty, "pressed without the mouse \(first)")
    ok(await shows("789"), "and the calculator shows 789")
    ok(far(before, at()) < 1, "the pointer stayed in its place")
    do {
      try h.glide(CGPoint(x: 50, y: 50))
      ok(false, "moving is refused")
    } catch { ok(far(before, at()) < 1, "moving is refused") }
    Config.shared.pointer = .show
    let then = at()
    let second = await press(["4", "5", "6"])
    ok(second.isEmpty, "pressed with the mouse \(second)")
    ok(await shows("789456"), "and the calculator shows 789456")
    ok(far(then, at()) > 5, "the pointer went there, \(Int(far(then, at()))) points")
    if bad > 0 { print(h.tree(max: 60).prefix(1800)) }
    NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.calculator").forEach { $0.terminate() }
    print("MOUSE good \(good) bad \(bad)")
    return bad == 0
  }
}
