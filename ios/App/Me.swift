// Me: what all of his devices share. Standing instructions, memory, the devices themselves, the voice he chose.
// Every change is answered by the server with the whole picture, so nothing here has to guess.
import SwiftUI

struct Kept: Identifiable, Equatable {
  let id: String, text: String
  init?(_ o: [String: Any]) {
    guard let id = o["id"] as? String, let t = o["text"] as? String else { return nil }
    self.id = id
    text = t
  }
}
struct Device: Identifiable, Equatable {
  let id: String, name: String, kind: String, seen: Date?, mac: Bool, whose: String
  init?(_ o: [String: Any]) {
    guard let id = o["id"] as? String else { return nil }
    self.id = id
    name = o["name"] as? String ?? ""
    kind = o["kind"] as? String ?? ""
    mac = o["mac"] as? Bool ?? false
    whose = o["whose"] as? String ?? ""
    let ms = o["seen"] as? Double ?? 0
    seen = ms > 0 ? Date(timeIntervalSince1970: ms / 1000) : nil
  }
  var icon: String {
    switch kind {
    case "mac": "laptopcomputer"
    case "windows": "desktopcomputer"
    case "web": "globe"
    case "android": "candybarphone"
    default: "iphone"
    }
  }
}
struct Invite: Equatable {
  let id: String, url: URL, until: Date
  init?(_ o: [String: Any]) {
    guard let id = o["id"] as? String, let u = (o["url"] as? String).flatMap(URL.init(string:)), let ms = o["until"] as? Double else { return nil }
    self.id = id
    url = u
    until = min(Date(timeIntervalSince1970: ms / 1000), Date().addingTimeInterval(600))  // a phone whose clock is behind shows ten minutes, not an hour
  }
}

@MainActor @Observable final class Me {
  static let shared = Me()
  private(set) var known = false
  private(set) var rev = -1
  private(set) var owner = UserDefaults.standard.object(forKey: "owner") as? Bool ?? true {
    didSet { UserDefaults.standard.set(owner, forKey: "owner") }
  }
  private(set) var this = UserDefaults.standard.string(forKey: "this") ?? "" { didSet { UserDefaults.standard.set(this, forKey: "this") } }
  private(set) var rules: [Kept] = []
  private(set) var notes: [Kept] = []
  private(set) var devices: [Device] = []
  private(set) var month = 0.0  // seconds of the natural voice this month, all devices together
  private(set) var trouble = ""
  @ObservationIgnored private var asked = -1e9
  /// He changed the voice while there was no connection: it is told to the server before anything is taken from there.
  private var untold: Bool {
    get { UserDefaults.standard.bool(forKey: "untold") }
    set { UserDefaults.standard.set(newValue, forKey: "untold") }
  }

  private func take(_ o: [String: Any]) {
    guard let r = o["rev"] as? Int else { return }
    func list(_ k: String) -> [[String: Any]] { o[k] as? [[String: Any]] ?? [] }
    let r2 = list("rules").compactMap(Kept.init)
    let n2 = list("notes").compactMap(Kept.init)
    let d2 = list("devices").compactMap(Device.init)
    withAnimation(known ? Talk.move : nil) {
      rules = r2
      notes = n2
      devices = d2
    }
    known = true
    rev = r
    owner = o["owner"] as? Bool ?? false
    this = o["this"] as? String ?? ""
    trouble = ""
    month = (o["natural"] as? [String: Any])?["seconds"] as? Double ?? 0
    let p = o["prefs"] as? [String: Any] ?? [:]
    let d = UserDefaults.standard
    if !owner { Mouth.natural = false } else if let n = p["natural"] as? Bool { Mouth.natural = n } else if Mouth.natural { untold = true }
    if let x = p["pace"] as? Double {
      Mouth.rate = Float(min(1.2, max(0.76, x)) * 0.55)
    } else if d.object(forKey: "rate") != nil, abs(Mouth.rate - 0.55) > 0.01 {
      untold = true
    }
  }
  /// May this phone see the Mac and act on it. Before the first look: only a phone of the owner.
  var mac: Bool { devices.first { $0.id == this }?.mac ?? owner }
  /// Now, or only if the last look is more than a minute old.
  func load(now: Bool = true) async {
    #if DEBUG
    if made { return }
    #endif
    guard Vault.key != nil, now || Ears.now - asked > 60 else { return }
    asked = Ears.now
    do {
      if untold {
        try await tell()
      } else {
        take(try await Mind.call("GET", "me"))
        if untold { try await tell() }
      }
    } catch { fell(error) }
  }
  private func tell() async throws {
    let o = try await Mind.call("PUT", "me/prefs", ["natural": Mouth.natural, "pace": Double(Mouth.rate) / 0.55])
    untold = false
    take(o)
  }
  /// The voice he chose here is the voice everywhere.
  func prefer() {
    untold = true
    Task { do { try await tell() } catch { note("prefs: \(error.localizedDescription)") } }
  }

  /// One change. False: it did not happen, and `trouble` says why.
  @discardableResult func change(_ method: String, _ path: String, _ body: [String: Any]? = nil) async -> Bool {
    trouble = ""
    do {
      take(try await Mind.call(method, "me/" + path, body))
      return true
    } catch {
      fell(error)
      return false
    }
  }
  /// A link for one more device. Nil: there is none, and `trouble` says why.
  /// Something that went wrong on the phone itself, before the server was asked.
  func tell(_ words: String) { trouble = words }
  func invite(_ body: [String: Any]) async -> Invite? {
    trouble = ""
    do {
      let i = Invite(try await Mind.call("POST", "me/invite", body))
      if i == nil { trouble = "הקישור לא נוצר. אפשר לנסות שוב." }
      return i
    } catch {
      fell(error)
      return nil
    }
  }
  /// The link stops working. False: it may still be good, and `trouble` says why.
  func revoke(_ i: Invite) async -> Bool {
    trouble = ""
    do {
      _ = try await Mind.call("DELETE", "me/invite/" + i.id)
      return true
    } catch {
      fell(error)
      return false
    }
  }
  private func fell(_ e: Error) {
    if e is CancellationError { return }
    if case MindError.badKey = e {
      Talk.shared.unlinked()
      return
    }
    trouble = e.localizedDescription
  }
  /// This phone goes: the server forgets its key, and nothing of him stays here.
  func leave() async {
    _ = try? await Mind.call("DELETE", "me/devices/this", patience: 6)
    Talk.shared.unlinked()
  }
  func clear() {
    known = false
    rev = -1
    owner = true
    this = ""
    rules = []
    notes = []
    devices = []
    month = 0
    trouble = ""
    asked = -1e9
    untold = false
  }

  #if DEBUG
  @ObservationIgnored private var made = false
  /// Made-up lines and devices for pictures, so nobody's own notes are ever in one.
  func pretend(guest: Bool = false, empty: Bool = false) {
    made = true
    func at(_ m: Double) -> Double { (Date().timeIntervalSince1970 - m * 60) * 1000 }
    let all: [[String: Any]] = [
      ["id": "a", "name": "אייפון", "kind": "ios", "seen": at(0), "mac": true],
      ["id": "b", "name": "דפדפן במחשב", "kind": "web", "seen": at(190), "mac": true],
      ["id": "c", "name": "אייפון שני", "kind": "ios", "seen": at(1500), "mac": false],
      ["id": "d", "name": "אנדרואיד", "kind": "android", "seen": at(5000), "mac": false, "whose": "דנה"],
    ]
    take([
      "rev": 3, "owner": !guest, "this": "a", "devices": guest ? [all[0]] : all, "natural": ["seconds": 260.0],
      "rules": empty
        ? []
        : [
          ["id": "r1", "text": "לענות בקצרה, ובלי להקדים הסברים"], ["id": "r2", "text": "לנווט תמיד עם ווייז"],
          ["id": "r3", "text": "הודעות לעבודה לכתוב בטון רשמי, והודעות למשפחה רגיל, בלי נקודה בסוף"],
        ],
      "notes": empty ? [] : [["id": "n1", "text": "הגן נסגר בארבע"], ["id": "n2", "text": "הרכב חונה בקומה מינוס 2, ליד המעלית"]],
    ])
  }
  #endif
}
