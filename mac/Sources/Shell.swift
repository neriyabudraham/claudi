// Shell: commands on the Mac that never hold them up. Their next sentence, "stop", a macOS permission window and the time limit all give control back.
import AppKit
import ApplicationServices

final class Sink: @unchecked Sendable {
  private let l = NSLock()
  private var d = Data(), end = false
  func add(_ x: Data) {
    l.withLock {
      if x.isEmpty {
        end = true
      } else {
        d.append(x)
        if d.count > 4_000_000 { d.removeSubrange(200_000..<(d.count - 1_500_000)) }
      }
    }
  }  // of a very long output the beginning and the end stay
  var data: Data { l.withLock { d } }
  var text: String { String(decoding: data, as: UTF8.self) }
  var ended: Bool { l.withLock { end } }
}

extension Hands {
  /// Ends a command with everything it started; a stuck child would otherwise live on and keep its output open.
  static func end(_ p: pid_t) {
    var all = [p]
    var i = 0
    while i < all.count, all.count < 400 {
      var b = [pid_t](repeating: 0, count: 128)
      _ = proc_listchildpids(all[i], &b, Int32(b.count * MemoryLayout<pid_t>.size))
      for x in b where x > 1 && !all.contains(x) { all.append(x) }
      i += 1
    }
    for x in all.reversed() { kill(x, SIGTERM) }
    DispatchQueue.global().asyncAfter(deadline: .now() + 1) { for x in all where kill(x, 0) == 0 { kill(x, SIGKILL) } }
  }
  static func barred(_ out: String) -> Bool { out.range(of: "operation not permitted", options: .caseInsensitive) != nil }
  /// The macOS permission window that waits for them right now, if there is one.
  func asking() -> String? {
    guard let r = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.UserNotificationCenter").first else { return nil }
    let a = AXUIElementCreateApplication(r.processIdentifier)
    AXUIElementSetMessagingTimeout(a, 0.3)
    for w in els(a, kAXWindowsAttribute) {
      if let t = hunt(w, ["AXStaticText"], limit: 60).compactMap({ attr($0, kAXValueAttribute) as? String }).first(where: { $0.count > 12 }) {
        return clean(t, 220)
      }
    }
    return nil
  }
  /// Other apps a script talks to. macOS asks them once for each, and holds the script until they answer.
  static func scripted(_ c: String) -> [String] {
    guard c.range(of: "osascript", options: .caseInsensitive) != nil,
      let r = try? NSRegularExpression(pattern: #"\bapp(?:lication)?\s*(?:id\s*)?\(?\s*\\?["'“]([^"'“”\\]{2,60})"#, options: .caseInsensitive)
    else { return [] }
    var seen = Set<String>()
    return r.matches(in: c, range: NSRange(c.startIndex..., in: c)).compactMap { Range($0.range(at: 1), in: c).map { String(c[$0]) } }.filter {
      seen.insert($0.lowercased()).inserted
    }
  }
  private static func bundle(_ n: String) -> String? {
    if n.contains("."), NSWorkspace.shared.urlForApplication(withBundleIdentifier: n) != nil { return n }
    return NSWorkspace.shared.fullPath(forApplication: n).flatMap { Bundle(path: $0)?.bundleIdentifier }
  }
  /// The first app in the script that they have not approved yet.
  func unapproved(_ c: String) -> String? {
    let before = Set(UserDefaults.standard.stringArray(forKey: "scripted") ?? [])
    for n in Self.scripted(c) {
      guard let id = Self.bundle(n), let d = NSAppleEventDescriptor(bundleIdentifier: id).aeDesc else { return n }
      let s = AEDeterminePermissionToAutomateTarget(d, typeWildCard, typeWildCard, false)
      if s != noErr, !(s == OSStatus(procNotFound) && before.contains(id)) { return n }  // an app that is not open cannot be asked about: trust what worked before
    }
    return nil
  }
  func worked(_ c: String) {
    let ids = Self.scripted(c).compactMap(Self.bundle)
    if ids.isEmpty { return }
    UserDefaults.standard.set(Array(Set((UserDefaults.standard.stringArray(forKey: "scripted") ?? []) + ids)).sorted(), forKey: "scripted")
  }

  func shell(_ cmd: String, limit: Double = 45, patience: Double = 25, title: String = "", lane: String = "main") async -> ToolOut {
    let p = Process()
    let o = Pipe()
    let sink = Sink()
    p.executableURL = URL(fileURLWithPath: "/bin/zsh")
    p.arguments = ["-lc", cmd]
    p.standardOutput = o
    p.standardError = o
    p.standardInput = FileHandle.nullDevice
    p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
    o.fileHandleForReading.readabilityHandler = { h in
      let x = h.availableData
      sink.add(x)
      if x.isEmpty { h.readabilityHandler = nil }
      withExtendedLifetime(o) {}
    }  // the pipe stays open for as long as anything still writes to it
    do { try p.run() } catch {
      o.fileHandleForReading.readabilityHandler = nil
      return ToolOut(text: error.localizedDescription, isError: true)
    }
    let pid = p.processIdentifier
    let t0 = Date()
    let now = turn
    let old = asking()
    var window: String?
    var since = 0.0
    var looked = 0.0
    var end = ""
    while p.isRunning {
      try? await Task.sleep(nanoseconds: 12_000_000)
      let t = Date().timeIntervalSince(t0)
      if Crew.halted(lane) || Task.isCancelled {
        Self.end(pid)
        end = "stopped by the user"
        break
      }
      if t > limit {
        if let n = await MainActor.run(body: { Runs.shared.keep(p, sink, title: title, command: cmd, at: t0) }) {
          end =
            "still running: it goes on by itself in the background as run \(n), and "
            + (lane == "main"
              ? "you are told the moment it ends. Go on with everything that does not depend on it; when nothing is left, say in one short sentence that it is running, and finish. Never wait for it or ask about it in a loop"
              : "its end is told to the one who talks with the user. Finish the rest, and say in your answer that it is still running")
        } else {
          Self.end(pid)
          end = "stopped after \(Int(t)) s: \(Runs.most) commands are already running in the background"
        }
        break
      }
      if t > 0.9, t - looked > 0.6 {
        looked = t
        let w = asking().flatMap { $0 == old ? nil : $0 }
        if w != nil, window == nil {
          since = t
          log("macOS asks him for permission")
          Conductor.note("המק מבקש אישור. לחיצה על ״אישור״ בחלון ואני ממשיך.")
        } else if w == nil, window != nil {
          Conductor.note("תודה, ממשיך…")
        }
        window = w
      }
      if let w = window, t - since > patience {
        Self.end(pid)
        end =
          "stopped: macOS shows him a permission window and he has not answered it: “\(w)”. Do the task on the screen without this command, or say in one sentence that the window waits for his answer"
        break
      }
      if lane == "main", turn != now, t > 1 {
        let n = await MainActor.run { Runs.shared.keep(p, sink, title: title, command: cmd, at: t0) }
        end =
          "still running after \(Int(t)) s"
          + (n.map { ", in the background as run \($0): you are told when it ends" } ?? ", left to finish by itself")
          + "; they have just said something new, so answer that now"
        break
      }
    }
    if end.isEmpty { for _ in 0..<20 where !sink.ended { try? await Task.sleep(nanoseconds: 10_000_000) } }  // the last words of the output
    var t = sink.text
    if t.count > 7000 { t = t.prefix(4500) + "\n…cut…\n" + t.suffix(2000) }
    if !end.isEmpty {
      log("shell: \(end.prefix(24))")
      return ToolOut(text: end + "\n" + t, isError: !end.hasPrefix("still"))
    }
    if Self.barred(t), !Perms.disk {
      t +=
        "\n(Claudi has no Full Disk Access, and for a protected folder that is the reason. If the task needs it, say so in one sentence: the settings of Claudi, «גישה מלאה לכונן», or just say ״תפתח גישה מלאה לכונן״. Do not try to get around it.)"
    }
    return ToolOut(text: "exit \(p.terminationStatus)\n" + t, isError: p.terminationStatus != 0)
  }
}
