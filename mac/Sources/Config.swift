// Config: settings (UserDefaults) and secrets (Keychain). A provision.json dropped by an installer is imported once and deleted.
import Foundation
import Security

enum BrainKind: String, CaseIterable, Identifiable {
  case cli, app, local, api, ssh, bridge
  var id: String { rawValue }
  var title: String {
    switch self {
    case .bridge: "השרת שלי (צינור הפוך)"
    case .cli: "קלוד קוד במחשב הזה"
    case .ssh: "קלוד בשרת דרך SSH"
    case .api: "מפתח API של Anthropic"
    case .app: "האפליקציה של קלוד, גם בחשבון חינמי"
    case .local: "מודל מקומי במחשב, בלי תשלום"
    }
  }
}

final class Config: ObservableObject {
  static let shared = Config()
  private let d = UserDefaults.standard
  static let dir: URL = {
    let u = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Claudi")
    try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    return u
  }()

  @Published var brain: BrainKind { didSet { d.set(brain.rawValue, forKey: "brain") } }
  @Published var model: String { didSet { d.set(model, forKey: "model") } }
  @Published var localURL: String { didSet { d.set(localURL, forKey: "localURL") } }  // empty: this computer
  @Published var localModel: String { didSet { d.set(localModel, forKey: "localModel") } }  // server|model, empty: Claudi chooses
  @Published var effort: String { didSet { d.set(effort, forKey: "effort") } }
  @Published var voice: String {
    didSet {
      d.set(voice, forKey: "voice")
      if !quiet { d.set(voice, forKey: "lastVoice") }
    }
  }  // "off" = text only, "system" = Apple, otherwise an OpenAI voice
  @Published var speed: Double { didSet { d.set(speed, forKey: "speed") } }
  @Published var linger: Double { didSet { d.set(linger, forKey: "linger") } }  // seconds they may keep talking without the wake word
  @Published var size: Double { didSet { d.set(size, forKey: "size") } }
  @Published var userName: String { didSet { d.set(userName, forKey: "userName") } }
  @Published var sshTarget: String { didSet { d.set(sshTarget, forKey: "sshTarget") } }
  @Published var askBeforeRisky: Bool { didSet { d.set(askBeforeRisky, forKey: "askBeforeRisky") } }
  @Published var captions: Bool { didSet { d.set(captions, forKey: "captions") } }
  @Published var history: Bool {
    didSet {
      d.set(history, forKey: "history")
      if history { Task.detached(priority: .utility) { Know.learn() } }
    }
  }  // may read Chrome's history, on this Mac only
  @Published var pointer: Pointer { didSet { d.set(pointer.rawValue, forKey: "pointer") } }  // when Claudi moves the mouse
  @Published var helper: String { didSet { d.set(helper, forKey: "helper") } }  // the helpers' model
  @Published var remote: Bool { didSet { d.set(remote, forKey: "remote") } }  // answers their phone, the API and the MCP
  func speak(_ on: Bool) {
    if on != quiet { return }
    voice = on ? d.string(forKey: "lastVoice") ?? (Self.secret("openai").isEmpty ? "system" : "marin") : "off"
  }  // back to the voice they had
  var quiet: Bool { voice == "off" }  // nothing is spoken; the bubble carries the answer
  let port: UInt16, pack: Int  // pack: past this many tokens the conversation is summed up while they are away

  private init() {
    d.register(defaults: [
      "brain": "cli", "model": "claude-opus-5-6", "effort": "low", "voice": "off", "speed": 1.12, "linger": 7.0, "size": 132.0, "userName": "",
      "sshTarget": "", "localURL": "", "localModel": "", "askBeforeRisky": true, "captions": true, "history": false, "helper": "claude-opus-5-6",
      "remote": false, "port": 47970, "pack": 150_000,
    ])
    brain = BrainKind(rawValue: d.string(forKey: "brain") ?? "") ?? .cli
    model = d.string(forKey: "model")!
    effort = d.string(forKey: "effort")!
    localURL = d.string(forKey: "localURL")!
    localModel = d.string(forKey: "localModel")!
    voice = d.string(forKey: "voice")!
    speed = d.double(forKey: "speed")
    linger = d.double(forKey: "linger")
    size = d.double(forKey: "size")
    userName = d.string(forKey: "userName")!
    sshTarget = d.string(forKey: "sshTarget")!
    askBeforeRisky = d.bool(forKey: "askBeforeRisky")
    captions = d.bool(forKey: "captions")
    history = d.bool(forKey: "history")
    pointer = Pointer(rawValue: d.string(forKey: "pointer") ?? "") ?? (d.object(forKey: "inside") as? Bool == false ? .show : .smart)
    helper = d.string(forKey: "helper")!
    remote = d.bool(forKey: "remote")
    port = UInt16(d.integer(forKey: "port"))
    pack = d.integer(forKey: "pack")
    for f in (try? FileManager.default.contentsOfDirectory(atPath: Self.dir.path)) ?? [] where f.hasPrefix("hands-") {
      try? FileManager.default.removeItem(at: Self.dir.appendingPathComponent(f))
    }  // left behind when the app was cut off
    SecKeychainSetUserInteractionAllowed(false)  // macOS never opens a password window because of Claudi: a key that cannot be read is reported instead
    let p = Self.dir.appendingPathComponent("provision.json")
    if CommandLine.arguments.count == 1 || CommandLine.arguments.contains("--hear"), let data = try? Data(contentsOf: p),
      let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    {
      var saved = true
      for k in ["openai", "anthropic", "bridge", "remote"] {
        if let v = j[k] as? String {
          if k == "remote", !Self.has(k) {
            remote = true
            d.set(true, forKey: "remote")
          }
          saved = Self.setSecret(k, v) && saved
        }
      }
      if let b = (j["brain"] as? String).flatMap(BrainKind.init) {
        brain = b
        d.set(b.rawValue, forKey: "brain")
      }
      if let n = j["userName"] as? String {
        userName = n
        d.set(n, forKey: "userName")
      }
      if saved { try? FileManager.default.removeItem(at: p) }
    }
    if brain == .bridge { d.set(true, forKey: "bridged") }
    if CommandLine.arguments.count == 1, Self.secret("bridge").isEmpty, !Self.unreadable.contains("bridge") {
      Self.setSecret("bridge", Self.random())
    }
  }
  var bridged: Bool { brain == .bridge || d.bool(forKey: "bridged") }
  static func random() -> String {
    var b = [UInt8](repeating: 0, count: 24)
    _ = SecRandomCopyBytes(kSecRandomDefault, 24, &b)
    return b.map { String(format: "%02x", $0) }.joined()
  }
  private static var cache: [String: String] = [:], dark: Set<String> = [], gate = NSRecursiveLock()  // the keys are also asked for away from the main thread
  static func secret(_ k: String) -> String {
    gate.lock()
    defer { gate.unlock() }
    if let c = cache[k] { return c }
    var out: AnyObject?
    let q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "co.botomat.claudi", kSecAttrAccount: k, kSecReturnData: true]
    let st = SecItemCopyMatching(q as CFDictionary, &out)
    let v = st == errSecSuccess ? String(decoding: (out as? Data) ?? Data(), as: UTF8.self) : ""
    if st != errSecSuccess, st != errSecItemNotFound {
      if dark.insert(k).inserted { log("keychain: cannot read \(k) (\(st))") }
      return ""
    }  // locked is not missing: it is asked again next time, and never replaced
    dark.remove(k)
    cache[k] = v
    return v
  }
  static func has(_ k: String) -> Bool {
    SecItemCopyMatching([kSecClass: kSecClassGenericPassword, kSecAttrService: "co.botomat.claudi", kSecAttrAccount: k] as CFDictionary, nil)
      == errSecSuccess
  }  // looks without reading: a key of an earlier build may be replaced, not read
  static var unreadable: Set<String> { gate.withLock { dark } }
  @discardableResult static func setSecret(_ k: String, _ v: String) -> Bool {
    let q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "co.botomat.claudi", kSecAttrAccount: k]
    gate.lock()
    defer { gate.unlock() }
    cache[k] = v
    if v.isEmpty {
      SecItemDelete(q as CFDictionary)
      return true
    }
    SecItemDelete(q as CFDictionary)
    var a = q
    a[kSecValueData] = Data(v.utf8)
    let st = SecItemAdd(a as CFDictionary, nil)  // a new item belongs to this build, so macOS does not ask for a password
    if st == errSecSuccess { dark.remove(k) } else { log("keychain: cannot save \(k) (\(st))") }
    return st == errSecSuccess
  }
}

var quiet = false  // the checks do not write to their log
func log(_ s: String) {
  if quiet { return }  // ~/Library/Application Support/Claudi/claudi.log, capped at 2 MB
  let f = Config.dir.appendingPathComponent("claudi.log")
  let t = Date().formatted(.iso8601.time(includingFractionalSeconds: true))
  logQ.async {
    if let n = try? FileManager.default.attributesOfItem(atPath: f.path)[.size] as? Int, n > 2_000_000 { try? FileManager.default.removeItem(at: f) }
    if let h = try? FileHandle(forWritingTo: f) {
      h.seekToEndOfFile()
      h.write(Data("\(t) \(s)\n".utf8))
      try? h.close()
    } else {
      FileManager.default.createFile(atPath: f.path, contents: Data("\(t) \(s)\n".utf8), attributes: [.posixPermissions: 0o600])
    }
  }
}
func logged() {
  let g = DispatchGroup()
  logQ.async(group: g) {}
  _ = g.wait(timeout: .now() + 1)
}  // everything so far is in the file
private let logQ = DispatchQueue(label: "log")
