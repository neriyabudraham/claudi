// Update: once a day, is there a newer Claudi. What comes is checked twice before it takes this one's place: its sum, and that the same maker signed it.
import AppKit
import CryptoKit
import Security
import SwiftUI

final class Update: ObservableObject {
  static let shared = Update()
  struct Next: Equatable { let version: String, build: Int, url: URL, sum: String }
  enum Bad: Error { case answer, sum, maker }
  @Published var next: Next?
  @Published private(set) var able = false  // this copy can be updated
  @Published private(set) var busy = false
  @Published private(set) var word: String?
  @Published var daily = UserDefaults.standard.object(forKey: "daily") as? Bool ?? true {
    didSet {
      UserDefaults.standard.set(daily, forKey: "daily")
      if daily { look() } else { next = nil }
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
    return Next(version: Shared.tidy(v, 20), build: b, url: u, sum: s)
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
    Task.detached(priority: .utility) {
      guard Self.mine else { return }
      await MainActor.run { self.able = true }
      while true {
        await self.ask()
        try? await Task.sleep(for: .seconds(24 * 3600))
      }
    }
  }
  func look() { Task.detached(priority: .utility) { if Self.mine { await self.ask() } } }
  private func ask() async {
    guard daily, let (d, r) = try? await Self.net.data(from: Self.news), (r as? HTTPURLResponse)?.statusCode == 200 else { return }
    let n = Self.read(d, now: Self.build(.main))
    await MainActor.run { if !self.busy { self.next = n } }
  }

  func install() {
    guard let n = next, !busy else { return }
    busy = true
    word = nil
    Task.detached {
      do {
        let app = try await Self.fetch(n)
        let here = Bundle.main.bundleURL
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
            ProgressView().controlSize(.small)
          } else {
            Button("עדכון והפעלה מחדש") { u.install() }.buttonStyle(.borderedProminent).tint(Color.coral)
          }
        }
        if let w = u.word {
          Hint(w)
          Link("להורדה מהאתר", destination: URL(string: "https://claudi.botomat.co.il")!).font(.callout)
        }
      }
    }
  }
}
