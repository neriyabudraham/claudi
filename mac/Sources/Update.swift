// Update: is there a newer Claudi. Asked once a day, from the menu, from the settings, or by saying "תעדכן את עצמך". What comes is checked twice before it takes this one's place: its sum, and that the same maker signed it.
import AppKit
import CryptoKit
import Security
import SwiftUI

final class Update: ObservableObject {
  static let shared = Update()
  struct Next: Equatable {
    let version: String, build: Int, url: URL, sum: String
    var what = ""
  }
  enum Seen { case current, failed }
  enum Bad: Error { case answer, sum, maker }
  @Published var next: Next?
  @Published private(set) var able = false  // this copy can be updated
  @Published private(set) var busy = false
  @Published private(set) var word: String?
  @Published private(set) var seen: Seen?  // what the last look found, when it was not a newer one
  @Published private(set) var looking = false
  @Published var alone = UserDefaults.standard.bool(forKey: "updatesAlone") {
    didSet {
      UserDefaults.standard.set(alone, forKey: "updatesAlone")
      if alone, able, next != nil { install() }
    }
  }
  @Published var daily = UserDefaults.standard.object(forKey: "daily") as? Bool ?? true {
    didSet {
      UserDefaults.standard.set(daily, forKey: "daily")
      if daily { Task { _ = await look() } }
    }
  }

  static let news = URL(string: "https://claudi.botomat.co.il/mac/latest.json")!
  /// Who signed this copy, asked of the copy itself. What replaces it has to come from the same hands, through Apple's Developer ID.
  static let maker: String? = {
    var me: SecCode?
    var copy: SecStaticCode?
    var info: CFDictionary?
    guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &copy) == errSecSuccess, let copy,
      SecCodeCopySigningInformation(copy, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess
    else { return nil }
    guard let team = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
      team.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil
    else { return nil }
    return
      "anchor apple generic and identifier \"co.botomat.claudi\" and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"\(team)\""
  }()
  static func build(_ b: Bundle?) -> Int { Int(b?.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0 }
  static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
  static let mine = signed(Bundle.main.bundleURL)  // the signed release. Whoever built from the source updates from the source

  static func signed(_ u: URL) -> Bool {
    var c: SecStaticCode?
    var r: SecRequirement?
    guard let maker, SecStaticCodeCreateWithPath(u as CFURL, [], &c) == errSecSuccess, let c,
      SecRequirementCreateWithString(maker as CFString, [], &r) == errSecSuccess, let r
    else { return false }
    return SecStaticCodeCheckValidity(c, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate), r)
      == errSecSuccess
  }
  /// Only a newer one, only from our page or from GitHub.
  static func read(_ d: Data, now: Int) -> Next? {
    guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let v = o["version"] as? String, let b = o["build"] as? Int,
      b > now, let s = (o["sha256"] as? String)?.lowercased(), s.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
      let u = (o["url"] as? String).flatMap(URL.init), u.scheme == "https",
      u.host == "claudi.botomat.co.il" || (u.host == "github.com" && u.path.hasPrefix("/neriyabudraham/claudi/") && !u.path.contains(".."))
    else { return nil }
    return Next(version: Shared.tidy(v, 20), build: b, url: u, sum: s, what: Shared.tidy(o["what"] as? String ?? "", 240))
  }
  private static let net: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.httpShouldSetCookies = false
    c.httpCookieStorage = nil
    c.urlCache = nil
    c.timeoutIntervalForRequest = 30
    c.httpAdditionalHeaders = ["User-Agent": "Claudi"]
    return URLSession(configuration: c)
  }()

  func start() {
    let d = UserDefaults.standard
    let now = Self.build(.main)
    let before = d.integer(forKey: "lastBuild")
    d.set(now, forKey: "lastBuild")
    if before > 0, now > before { Conductor.shared.notice("עודכנתי לגרסה \(Self.version).") }
    Task.detached(priority: .utility) {
      guard Self.mine else { return }
      await MainActor.run { self.able = true }
      while true {
        if await MainActor.run(body: { self.daily }) { await self.daybreak() }
        try? await Task.sleep(for: .seconds(24 * 3600))
      }
    }
  }
  /// The daily look. It speaks up once for every version, and does it alone only for those who chose that.
  @MainActor private func daybreak() async {
    await look()
    guard let n = next, able else { return }
    if alone {
      install()
      return
    }
    let d = UserDefaults.standard
    if d.integer(forKey: "toldBuild") < n.build {
      d.set(n.build, forKey: "toldBuild")
      Conductor.shared.notice("יש לי גרסה חדשה, \(n.version). אפשר להגיד ״תעדכן את עצמך״, או ללחוץ על השמש למעלה.")
    }
  }
  /// Look now, whoever built this copy. What it found is in next or in seen.
  @discardableResult @MainActor func look() async -> Next? {
    if busy || looking { return next }
    looking = true
    defer { looking = false }
    guard let (d, r) = try? await Self.net.data(from: Self.news), (r as? HTTPURLResponse)?.statusCode == 200,
      (try? JSONSerialization.jsonObject(with: d)) is [String: Any]
    else {
      seen = .failed
      return next
    }
    next = Self.read(d, now: Self.build(.main))
    seen = next == nil ? .current : nil
    word = nil
    return next
  }
  static func words(_ n: Next?, _ s: Seen?, able: Bool, version: String) -> String {
    if let n {
      return able
        ? "יש גרסה חדשה, \(n.version). אפשר להגיד ״תעדכן את עצמך״." : "יש גרסה חדשה, \(n.version). העותק הזה לא מתעדכן לבד, צריך להוריד אותה מהאתר."
    }
    return s == .failed ? "לא הצלחתי לבדוק עכשיו אם יש גרסה חדשה. אפשר לנסות שוב בעוד רגע." : "זאת הגרסה האחרונה, \(version)."
  }
  /// Asked for in words or from the menu: look, and with go also do it. Returns what to say.
  @MainActor func asked(go: Bool) async -> String {
    let n = await look()
    if !go || n == nil { return Self.words(n, seen, able: able, version: Self.version) }
    if !able {
      NSWorkspace.shared.open(Self.page)
      return "העותק הזה לא מתעדכן לבד. פתחתי את דף ההורדה של גרסה \(n!.version)."
    }
    install()
    return "מתעדכן לגרסה \(n!.version). חוזר בעוד רגע."
  }
  static let page = URL(string: "https://claudi.botomat.co.il")!
  @MainActor private static var occupied: Bool {
    Conductor.shared.busy || Conductor.shared.mouth.speaking || Crew.shared.active || Runs.shared.active
  }

  func install() {
    guard let n = next, able, !busy else { return }
    busy = true
    word = nil
    Task.detached {
      do {
        let app = try await Self.fetch(n)
        let here = Bundle.main.bundleURL
        while await Self.occupied {
          await MainActor.run { self.word = "הגרסה החדשה כאן. מחכה לסוף העבודה ומפעיל מחדש." }
          try? await Task.sleep(for: .seconds(1))
        }  // never in the middle of something
        _ = try FileManager.default.replaceItemAt(here, withItemAt: app)
        log("update: \(n.version) (\(n.build))")
        await MainActor.run { Place.reopen(here) }
      } catch {
        log("update: \(error)")
        let why =
          error is Bad
          ? "הקובץ שהגיע לא זהה לזה שפרסמנו, ולכן הוא לא הותקן."
          : (error as? URLError) != nil ? "ההורדה נקטעה. אפשר לנסות שוב." : "אין הרשאה להחליף את הקובץ. אפשר להוריד את הגרסה החדשה מהאתר."
        await MainActor.run {
          self.busy = false
          self.word = why
          Conductor.shared.notice("העדכון לא הצליח. \(why)")
        }
      }
    }
  }
  private static func fetch(_ n: Next) async throws -> URL {
    let (f, r) = try await net.download(from: n.url)
    guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    guard SHA256.hash(data: try Data(contentsOf: f, options: .mappedIfSafe)).map({ String(format: "%02x", $0) }).joined() == n.sum else {
      throw Bad.sum
    }
    let room = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: Bundle.main.bundleURL, create: true)
    guard await Cli.aside("/usr/bin/ditto", ["-x", "-k", f.path, room.path], 120).code == 0 else { throw Bad.answer }
    let app = room.appendingPathComponent("Claudi.app")
    guard signed(app), build(Bundle(url: app)) == n.build else { throw Bad.maker }
    return app
  }
}

struct UpdateView: View {
  @ObservedObject var u = Update.shared
  var body: some View {
    if let n = u.next {
      Card(title: "גרסה חדשה") {
        HStack {
          Text(verbatim: "גרסה \u{2066}\(n.version)\u{2069} מוכנה.")
          Spacer()
          if u.busy {
            ProgressView().controlSize(.small).accessibilityLabel("מתעדכן")
          } else if u.able {
            Button("עדכון והפעלה מחדש") { u.install() }.buttonStyle(.borderedProminent).tint(Color.coral)
          } else {
            SwiftUI.Link("להורדה מהאתר", destination: Update.page)
          }
        }
        if !n.what.isEmpty { Text(verbatim: n.what).fixedSize(horizontal: false, vertical: true) }
        if let w = u.word {
          Hint(w)
          if !u.busy { SwiftUI.Link("להורדה מהאתר", destination: Update.page).font(.callout) }
        } else if !u.able {
          Hint("העותק הזה נבנה מהקוד, ולכן הוא לא מתעדכן לבד.")
        }
      }
    }
  }
}

// Always there: which version this is, and a look whenever they like.
struct VersionLine: View {
  @ObservedObject var u = Update.shared
  private var line: String {
    if let n = u.next { return "גרסה \u{2066}\(Update.version)\u{2069}. גרסה \u{2066}\(n.version)\u{2069} מוכנה." }
    switch u.seen {
    case .current?: return "גרסה \u{2066}\(Update.version)\u{2069}. זאת הגרסה האחרונה."
    case .failed?: return "גרסה \u{2066}\(Update.version)\u{2069}. הבדיקה לא הצליחה, אפשר לנסות שוב."
    case nil: return "גרסה \u{2066}\(Update.version)\u{2069}"
    }
  }
  var body: some View {
    HStack {
      Text(verbatim: line)
      Spacer()
      if u.looking || u.busy {
        ProgressView().controlSize(.small).accessibilityLabel(u.busy ? "מתעדכן" : "בודק")
      } else if u.next != nil, u.able {
        Button("עדכון עכשיו") { u.install() }
      } else {
        Button("בדיקת עדכון") { Task { await u.look() } }
      }
    }
    if u.able {
      Toggle("לבדוק פעם ביום אם יש גרסה חדשה", isOn: $u.daily)
      if u.daily { Toggle("להתעדכן לבד כשאין עבודה פתוחה", isOn: $u.alone) }
    }
  }
}
