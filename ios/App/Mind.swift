// Mind: the line to the server. One sentence out, a stream of words, cards and steps back.
import AuthenticationServices
import CryptoKit
import UIKit

struct Event: @unchecked Sendable {
  let o: [String: Any]
  var t: String { o["t"] as? String ?? "" }
  func s(_ k: String) -> String { o[k] as? String ?? "" }
}
enum MindError: LocalizedError {
  case noKey, badKey, offline, slow
  case other(String)
  var errorDescription: String? {
    switch self {
    case .noKey: "צריך להתחבר פעם אחת כדי שאוכל לענות."
    case .badKey: "החיבור לחשבון הסתיים. מתחברים שוב וממשיכים."
    case .offline: "אין אינטרנט כרגע."
    case .slow: "לא הגיעה תשובה. אפשר לנסות שוב."
    case .other(let s): s
    }
  }
}

enum Mind {
  /// The server this copy of the app talks to: `CLAUDI_SERVER` in Config.xcconfig. A test can point it elsewhere with `-base http://localhost:7998`.
  static let base: URL = {
    #if DEBUG
    if let s = UserDefaults.standard.string(forKey: "base"), let u = URL(string: s), u.host != nil { return u }
    #endif
    return URL(string: "https://" + Setup.value("ClaudiServer", or: "claudi.botomat.co.il"))!
  }()
  static let line: URLSession = {
    let c = URLSessionConfiguration.default
    c.timeoutIntervalForRequest = 50
    c.timeoutIntervalForResource = 600
    c.waitsForConnectivity = false
    c.urlCache = nil
    c.httpCookieStorage = nil
    c.networkServiceType = .responsiveData
    c.requestCachePolicy = .reloadIgnoringLocalCacheData
    return URLSession(configuration: c)
  }()
  private static func request(_ path: String, _ body: [String: Any], key: String? = Vault.key) -> URLRequest {
    var r = URLRequest(url: base.appendingPathComponent(path))
    r.httpMethod = "POST"
    r.setValue("application/json", forHTTPHeaderField: "Content-Type")
    r.setValue("text/event-stream, application/json", forHTTPHeaderField: "Accept")
    if let key { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
    r.httpBody = try? JSONSerialization.data(withJSONObject: body)
    return r
  }
  private static var warmed = 0.0
  /// Opens the connection and wakes the server's mind while he is still talking.
  static func warm() {
    let t = Ears.now
    guard Vault.key != nil, t - warmed > 20 else { return }
    warmed = t
    if Mouth.natural { Task.detached(priority: .userInitiated) { _ = try? await line.data(for: request("api/v1/speak", ["warm": true])) } }
    let key = Vault.key
    Task.detached(priority: .userInitiated) {
      let r = try? await line.data(for: request("api/v1/phone", ["warm": true], key: key))
      if (r?.1 as? HTTPURLResponse)?.statusCode == 401, key == Vault.key { await MainActor.run { Talk.shared.unlinked() } }
    }
  }
  /// The natural voice: sound that arrives while it is being made. 24 kHz, 16 bit, one channel.
  static func voice(_ text: String) async throws -> AsyncThrowingStream<Data, Error> {
    var r = request("api/v1/speak", ["text": String(text.prefix(600))])
    r.timeoutInterval = 7
    let (bytes, res) = try await line.bytes(for: r)
    guard (res as? HTTPURLResponse)?.statusCode == 200 else { throw MindError.other("voice \((res as? HTTPURLResponse)?.statusCode ?? 0)") }
    return AsyncThrowingStream { k in
      let job = Task {
        do {
          var d = Data()
          var piece = 9600  // a fifth of a second first, so that he does not stumble at the beginning
          for try await x in bytes {
            d.append(x)
            if d.count >= piece {
              k.yield(d)
              d = Data()
              piece = 4800
            }
          }
          if !d.isEmpty { k.yield(d) }
          k.finish()
        } catch { k.finish(throwing: error) }
      }
      k.onTermination = { _ in job.cancel() }
    }
  }
  /// One short question about the account itself: JSON there, JSON back. Without a key, only what is open to everybody.
  static func call(_ method: String, _ path: String, _ body: [String: Any]? = nil, key: String? = Vault.key, patience: Double = 20) async throws
    -> [String: Any]
  {
    guard let u = URL(string: "/api/v1/" + path, relativeTo: base) else { throw MindError.other("הבקשה לא הושלמה. אפשר לנסות שוב.") }
    var r = URLRequest(url: u)
    r.httpMethod = method
    r.timeoutInterval = patience
    r.setValue("application/json", forHTTPHeaderField: "Accept")
    if let key { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
    if let body {
      r.setValue("application/json", forHTTPHeaderField: "Content-Type")
      r.httpBody = try JSONSerialization.data(withJSONObject: body)
    }
    do {
      let (d, res) = try await line.data(for: r)
      let code = (res as? HTTPURLResponse)?.statusCode ?? 0
      let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
      if code == 401, let key {
        if key == Vault.key { throw MindError.badKey }
        throw CancellationError()
      }  // what an old key is told says nothing about the one that replaced it
      guard (200..<300).contains(code) else { throw MindError.other(o["message"] as? String ?? "השרת לא ענה (\(code)). אפשר לנסות שוב.") }
      return o
    } catch { throw tidy(error) }
  }
  /// A link made on another device, turned into a key for this phone.
  static func join(_ code: String) async throws -> String {
    let o = try await call("POST", "join", ["code": code, "kind": "ios", "name": "קלודי באייפון"], key: nil)
    guard let key = o["key"] as? String, key.hasPrefix("clk_") else { throw MindError.other("החיבור לא הושלם. אפשר לנסות שוב.") }
    return key
  }
  static var clock: String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssxxx"
    return f.string(from: Date())
  }

  static func ask(_ text: String?, got: String? = nil, here: [String: Any]? = nil, people: String? = nil) -> AsyncThrowingStream<Event, Error> {
    AsyncThrowingStream { k in
      let job = Task {
        guard Vault.key != nil else { throw MindError.noKey }
        var b: [String: Any] = [
          "stream": true, "now": clock, "here": here ?? NSNull(),
          "speaks": UserDefaults.standard.string(forKey: "speaks") ?? VoiceMode.always.rawValue,
        ]
        if let text { b["text"] = String(text.prefix(2000)) }
        if let got { b["got"] = String(got.prefix(12000)) }
        if let people, !people.isEmpty { b["people"] = String(people.prefix(1500)) }
        let (bytes, res) = try await line.bytes(for: request("api/v1/phone", b))
        let code = (res as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
          var raw = Data()
          for try await x in bytes {
            raw.append(x)
            if raw.count > 4000 { break }
          }
          let m = (try? JSONSerialization.jsonObject(with: raw) as? [String: Any])?["message"] as? String
          throw code == 401 ? MindError.badKey : MindError.other(m ?? "השרת לא ענה (\(code)). אפשר לנסות שוב.")
        }
        var ended = false
        for try await l in bytes.lines {
          guard l.hasPrefix("data:"), let d = l.dropFirst(5).trimmingCharacters(in: .whitespaces).data(using: .utf8),
            let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
          else { continue }
          let e = Event(o: o)
          k.yield(e)
          if e.t == "end" || e.t == "error" {
            ended = true
            break
          }
        }
        if !ended { throw MindError.slow }
      }
      Task {
        do {
          try await job.value
          k.finish()
        } catch { k.finish(throwing: tidy(error)) }
      }
      k.onTermination = { _ in job.cancel() }
    }
  }
  static func tidy(_ e: Error) -> Error {
    guard let u = e as? URLError else { return e }
    return switch u.code {
    case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff:
      MindError.offline
    case .timedOut: MindError.slow
    case .cancelled: CancellationError()
    default: MindError.other("החיבור לשרת לא הצליח. אפשר לנסות שוב.")
    }
  }

  /// The whole answer at once, for the window that opens over other apps.
  static func brief(_ text: String) async throws -> (say: String, cards: [Card], steps: [[String: Any]]) {
    var say = ""
    var cards: [Card] = []
    var steps: [[String: Any]] = []
    for try await e in ask(text, here: await Place.cached()) {
      switch e.t {
      case "say": say += e.s("d")
      case "fresh": say = ""
      case "card": if let c = Card.from(e.o["card"]) { cards.append(c) }
      case "error": throw MindError.other(e.s("message"))
      case "end":
        steps = e.o["steps"] as? [[String: Any]] ?? []
        if say.isEmpty { say = e.s("say") }
      default: break
      }
    }
    return (say, cards, steps)
  }

  static func finish(code: String, verifier: String) async throws {
    let (d, r) = try await line.data(for: request("api/v1/pair/finish", ["code": code, "verifier": verifier], key: nil))
    let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    guard (r as? HTTPURLResponse)?.statusCode == 200, let key = o?["key"] as? String, key.hasPrefix("clk_") else {
      throw MindError.other(o?["message"] as? String ?? "החיבור לא הושלם. אפשר לנסות שוב.")
    }
    Vault.key = key
  }
}

/// The key of this phone, in the keychain.
/// What whoever built this copy wrote in Config.xcconfig.
enum Setup {
  static func value(_ key: String, or other: String = "") -> String {
    let s = (Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "").trimmingCharacters(in: .whitespaces)
    return s.isEmpty ? other : s
  }
}

enum Vault {
  private static let who: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "co.botomat.claudi.phone", kSecAttrAccount as String: "key",
  ]
  private static var held: String?
  static var key: String? {
    get {
      if let held { return held }
      #if DEBUG
      if let k = ProcessInfo.processInfo.environment["CLAUDI_KEY"], !k.isEmpty { return k }
      #endif
      var q = who
      q[kSecReturnData as String] = true
      var out: AnyObject?
      guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
      held = String(data: d, encoding: .utf8)
      return held
    }
    set {
      SecItemDelete(who as CFDictionary)
      held = newValue
      if let v = newValue {
        var q = who
        q[kSecValueData as String] = Data(v.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
      }
    }
  }
}

/// Connecting the phone: his own sign-in page opens, he approves, and a key made only for this phone comes back.
@MainActor final class Pairing: NSObject, ASWebAuthenticationPresentationContextProviding {
  static let shared = Pairing()
  private var open: ASWebAuthenticationSession?
  private func random(_ n: Int) -> String {
    var b = [UInt8](repeating: 0, count: n)
    _ = SecRandomCopyBytes(kSecRandomDefault, n, &b)
    return url64(Data(b))
  }
  private func url64(_ d: Data) -> String {
    d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }
  func connect() async throws {
    let verifier = random(48)
    let state = random(18)
    let challenge = url64(Data(SHA256.hash(data: Data(verifier.utf8))))
    var u = URLComponents(url: Mind.base.appendingPathComponent("pair"), resolvingAgainstBaseURL: false)!
    u.queryItems = [
      .init(name: "kind", value: "ios"), .init(name: "challenge", value: challenge), .init(name: "state", value: state),
      .init(name: "name", value: "קלודי באייפון"),
    ]
    let back: URL = try await withCheckedThrowingContinuation { k in
      let s = ASWebAuthenticationSession(url: u.url!, callback: .customScheme("claudi")) { url, e in
        if let url { k.resume(returning: url) } else { k.resume(throwing: e ?? MindError.slow) }
      }
      s.presentationContextProvider = self
      s.prefersEphemeralWebBrowserSession = false
      open = s
      s.start()
    }
    let q = URLComponents(url: back, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func v(_ n: String) -> String { q.first { $0.name == n }?.value ?? "" }
    guard v("state") == state, !v("code").isEmpty else { throw MindError.other("החיבור לא הושלם. אפשר לנסות שוב.") }
    try await Mind.finish(code: v("code"), verifier: verifier)
  }
  func presentationAnchor(for s: ASWebAuthenticationSession) -> ASPresentationAnchor {
    UIApplication.shared.front?.view.window ?? ASPresentationAnchor()
  }
}

extension UIApplication {
  var front: UIViewController? {
    let w = connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }
    var v = w?.rootViewController
    while let p = v?.presentedViewController { v = p }
    return v
  }
}
