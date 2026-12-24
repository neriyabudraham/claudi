// Remote: the same Claudi from afar. The server that carries their phone page, the buttons, the API and the MCP reaches /api/… here, with a token of its own that opens nothing else.
import AppKit

final class Diary {  // what happened lately, for whoever follows from afar
  static let shared = Diary()
  struct Note { let id: Int, kind: String, text: String, at = Date() }
  private let l = NSLock()
  private var notes: [Note] = [], n = Int(Date().timeIntervalSince1970 * 1000)  // ids keep growing across restarts
  @discardableResult func add(_ kind: String, _ text: String, grow: Bool = false) -> Int {  // grow: the same text a few words later takes the place of the shorter one
    l.withLock {
      n += 1
      if grow, notes.last?.kind == kind { notes.removeLast() }
      notes.append(Note(id: n, kind: kind, text: text))
      if notes.count > 240 { notes.removeFirst(60) }
      return n
    }
  }
  func after(_ id: Int) -> [Note] { l.withLock { notes.filter { $0.id > id } } }
  var last: Int { l.withLock { n } }
}

enum Remote {
  static var locked: Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }
  static func answer(_ path: String, _ post: Bool, _ a: [String: Any]) async -> (String, [String: Any]) {  // off = the switch in their menu
    Config.shared.remote ? await serve(path, post, a) : ("403 Forbidden", ["error": "off"])
  }
  static func serve(_ path: String, _ post: Bool, _ a: [String: Any]) async -> (String, [String: Any]) {
    let u = URLComponents(string: path)
    let q = Dictionary((u?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 })
    switch (post, u?.path ?? "") {
    case (false, "/api/status"): return ("200 OK", await status())
    case (false, "/api/events"):
      let id = Int(q["after"] ?? "") ?? Diary.shared.last
      let end = Date().addingTimeInterval(min(25, max(0, Double(q["wait"] ?? "") ?? 0)))
      while Diary.shared.after(id).isEmpty, Date() < end { try? await Task.sleep(for: .milliseconds(90)) }
      let t = ISO8601DateFormatter()
      let l = Diary.shared.after(id).map { ["id": $0.id, "kind": $0.kind, "text": $0.text, "at": t.string(from: $0.at)] as [String: Any] }
      return ("200 OK", ["events": l, "last": l.last?["id"] ?? max(id, 0), "busy": await MainActor.run { Conductor.shared.busy }])
    case (false, "/api/screen"):
      if locked { return ("409 Conflict", ["error": "locked"]) }
      guard let (d, _) = await Hands.shared.shot(peek: true) else { return ("503 Service Unavailable", ["error": "no picture"]) }
      return ("200 OK", ["jpeg": d.base64EncodedString()])
    case (true, "/api/say"):
      let s = String(((a["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(6000))
      if s.isEmpty { return ("400 Bad Request", ["error": "empty"]) }
      let id = Diary.shared.last
      let him = a["himself"] as? Bool == true
      await MainActor.run { Conductor.shared.remote(s, himself: him) }
      return ("200 OK", ["after": id])
    case (true, "/api/hear"):  // {wav: base64} spoken into the phone; ask: true = and do it
      guard let d = (a["wav"] as? String).flatMap({ Data(base64Encoded: $0) }), d.count > 1000 else { return ("400 Bad Request", ["error": "empty"]) }
      let t0 = Date()
      guard let s = try? await Ears.words(d) else { return ("422 Unprocessable Content", ["error": "sound"]) }
      log("from afar: \(d.count / 32000) s of speech became \(s.count) chars in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
      if s.isEmpty || a["ask"] as? Bool != true { return ("200 OK", ["text": s]) }
      let id = Diary.shared.last
      let him = a["himself"] as? Bool == true
      await MainActor.run { Conductor.shared.remote(s, himself: him) }
      return ("200 OK", ["text": s, "after": id])
    case (true, "/api/stop"):
      await MainActor.run {
        if let h = a["helper"] as? String, !h.isEmpty {
          Crew.shared.stop(h)
          for r in Runs.shared.all where r.title == h { Runs.shared.end(r.id) }
        } else {
          Conductor.shared.stop()
        }
      }
      return ("200 OK", await status())
    case (true, "/api/voice"):
      await MainActor.run {
        let c = Config.shared
        if let s = a["speed"] as? Double { c.speed = min(2, max(0.8, s)) }
        if let on = a["on"] as? Bool { c.speak(on) }
      }
      return ("200 OK", await status())
    case (true, "/api/listen"):
      await MainActor.run { if let on = a["on"] as? Bool, on != Conductor.shared.listening { Conductor.shared.setListening(on) } }
      return ("200 OK", await status())
    default: return ("404 Not Found", ["error": "unknown"])
    }
  }
  @MainActor private static func status() -> [String: Any] {
    let c = Conductor.shared
    let k = Config.shared
    return [
      "ok": true, "busy": c.busy, "awake": c.awake, "listening": c.listening, "trouble": c.trouble ?? "", "voice": !k.quiet, "speed": k.speed,
      "locked": locked, "front": NSWorkspace.shared.frontmostApplication?.localizedName ?? "", "last": Diary.shared.last,
      "helpers": (Crew.shared.jobs.map { ($0.title, $0.at) } + Runs.shared.all.map { ($0.title, $0.at) }).map {
        ["title": $0.0, "seconds": Int(-$0.1.timeIntervalSinceNow)] as [String: Any]
      }, "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
    ]
  }
}
