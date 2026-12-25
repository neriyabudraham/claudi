// Mine: what is theirs. The account that joins their Macs, and everything Claudi keeps about them: on show, correctable, erasable.
import AppKit
import AuthenticationServices
import CryptoKit
import SwiftUI
import SystemConfiguration

extension Shared {
  /// Checks and tools (any argument) get an empty folder: they never touch what the user really keeps.
  static let shared: Shared = {
    var dir = Config.dir
    if CommandLine.arguments.count > 1 {
      dir = FileManager.default.temporaryDirectory.appendingPathComponent("claudi-" + UUID().uuidString)
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    let s = Shared(dir)
    s.wire = { m, p, b in try await Account.wire(m, p, b) }
    s.onCut = { Config.setSecret("claudi", "") }
    s.onChange = { DispatchQueue.main.async { Account.shared.objectWillChange.send() } }
    return s
  }()
}

/// The way in and out of the account. Without it nothing leaves this Mac.
final class Account: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
  static let shared = Account()
  @Published private(set) var going = false
  @Published var trouble: String?
  private var session: ASWebAuthenticationSession?, state = "", verifier = ""

  static let base: String = {
    let s = UserDefaults.standard.string(forKey: "cloud") ?? ""
    return s.hasPrefix("https://") ? s : "https://my-claudi.botomat.co.il"
  }()
  static func page(_ p: String) -> URL { URL(string: base + p)! }

  // MARK: The line to it
  private final class Straight: NSObject, URLSessionTaskDelegate {  // the key goes to one address only: no answer may send it on to another
    func urlSession(
      _ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest,
      completionHandler done: @escaping (URLRequest?) -> Void
    ) { done(nil) }
  }
  private static let net: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = 15
    c.timeoutIntervalForResource = 40
    c.httpShouldSetCookies = false
    c.httpCookieStorage = nil
    c.urlCache = nil
    return URLSession(configuration: c, delegate: Straight(), delegateQueue: nil)
  }()
  static func wire(_ m: String, _ p: String, _ b: [String: Any]?) async throws -> (code: Int, body: [String: Any]) {
    let key = Config.secret("claudi")
    if key.isEmpty {
      if Config.unreadable.contains("claudi") { throw URLError(.userAuthenticationRequired) }
      return (401, [:])
    }  // a locked keychain is not a cancelled key
    return try await call(m, "/api/v1/me" + (p.isEmpty ? "" : "/" + p), b, key)
  }
  /// Only the service itself answers in JSON. Anything else (a page of someone on the way) counts as no connection, so it can neither cut the Mac off nor swallow a change.
  static func call(_ m: String, _ p: String, _ b: [String: Any]?, _ key: String?) async throws -> (code: Int, body: [String: Any]) {
    guard let u = URL(string: base + p) else { throw URLError(.badURL) }
    var q = URLRequest(url: u)
    q.httpMethod = m
    if let key { q.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
    if let b {
      q.httpBody = try JSONSerialization.data(withJSONObject: b)
      q.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    let (d, r) = try await net.data(for: q)
    guard let h = r as? HTTPURLResponse, let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else {
      throw URLError(.cannotParseResponse)
    }
    return (h.statusCode, o)
  }

  // MARK: In
  enum Door: Equatable {
    case left, strange
    case code(String)
  }  // what came back from the browser
  static func door(_ u: URL, _ state: String) -> Door {
    let q = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func v(_ n: String) -> String { q.first { $0.name == n }?.value ?? "" }
    guard u.scheme == "claudi", u.host == "linked", !state.isEmpty, v("state") == state else { return .strange }
    if !v("error").isEmpty { return .left }
    return v("code").isEmpty ? .strange : .code(v("code"))
  }
  static func plain(_ d: Data) -> String {
    d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }
  private static func token(_ n: Int) -> String {
    var b = [UInt8](repeating: 0, count: n)
    return SecRandomCopyBytes(kSecRandomDefault, n, &b) == errSecSuccess ? plain(Data(b)) : ""
  }
  static func way(_ verifier: String, _ state: String, _ name: String) -> URL {
    var u = URLComponents(string: base + "/connect")!
    let sum = plain(Data(SHA256.hash(data: Data(verifier.utf8))))
    u.queryItems = [
      URLQueryItem(name: "challenge", value: sum), URLQueryItem(name: "state", value: state), URLQueryItem(name: "kind", value: "mac"),
      URLQueryItem(name: "name", value: Shared.tidy(name, 40)),
    ]
    u.percentEncodedQuery = u.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    return u.url!
  }
  static var computer: String { (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac" }

  /// In the browser of the user, where they are already signed in. Claudi never sees a password.
  func enter() {
    guard !going else { return }
    trouble = nil
    verifier = Self.token(32)
    state = Self.token(18)
    guard !verifier.isEmpty, !state.isEmpty else {
      trouble = "המק לא נתן מספר אקראי, ובלעדיו הכניסה לא בטוחה. אפשר לנסות שוב."
      return
    }
    let s = ASWebAuthenticationSession(url: Self.way(verifier, state, Self.computer), callback: .customScheme("claudi")) { u, e in
      Task { @MainActor in await Account.shared.back(u, e) }
    }
    s.presentationContextProvider = self
    session = s
    going = s.start()
    if !going {
      session = nil
      trouble = "הדפדפן לא נפתח. אפשר לנסות שוב."
    }
  }
  func giveUp() {
    session?.cancel()
    session = nil
    going = false
    state = ""
  }
  func presentationAnchor(for s: ASWebAuthenticationSession) -> ASPresentationAnchor { App.shared?.window ?? ASPresentationAnchor() }

  @MainActor private func back(_ u: URL?, _ e: Error?) async {
    guard !state.isEmpty else { return }  // given up in the meantime
    defer {
      going = false
      session = nil
      state = ""
      verifier = ""
    }
    guard let u else {
      if (e as? ASWebAuthenticationSessionError)?.code != .canceledLogin {
        log("account: \(e?.localizedDescription ?? "no answer")")
        trouble = "הכניסה לא הושלמה. אפשר לנסות שוב."
      }
      return
    }
    switch Self.door(u, state) {
    case .left: return
    case .strange: trouble = "התשובה לא שייכת לכניסה הזאת. אפשר לנסות שוב."
    case .code(let c): await finish(c)
    }
  }
  @MainActor private func finish(_ code: String) async {
    guard let r = try? await Self.call("POST", "/api/v1/pair/finish", ["code": code, "verifier": verifier], nil) else {
      trouble = "אין חיבור לשרת כרגע. אפשר לנסות שוב."
      return
    }
    guard r.code == 200, let key = r.body["key"] as? String, key.hasPrefix("clk_") else {
      log("account: refused \(r.code)")
      trouble = "הכניסה פגה לפני שהושלמה. אפשר לנסות שוב."
      return
    }
    guard Config.setSecret("claudi", key) else {
      _ = try? await Self.call("DELETE", "/api/v1/me/devices/this", nil, key)
      Config.setSecret("claudi", "")
      trouble = "המפתח לא נשמר בצרור המפתחות של המק, ולכן החיבור לא הושלם."
      return
    }
    Shared.shared.join()
    log("account: joined")
  }
  /// Out. What is on this Mac stays on it.
  @MainActor func leave() async {
    trouble =
      await Shared.shared.leave()
      ? nil : "המחשב נותק, אבל לא הייתה תקשורת עם החשבון. הוא עדיין מופיע שם ברשימת המכשירים, ואפשר להסיר אותו בדף החשבון."
  }
}

// MARK: Pieces of the window
enum Page { case home, rules, notes, turns, machines, tools }
extension Color { static let coral = Color(red: 0.70, green: 0.29, blue: 0.18) }

extension View {
  func slab(_ r: CGFloat = 10) -> some View {
    background(RoundedRectangle(cornerRadius: r, style: .continuous).fill(Color.primary.opacity(0.045)))
      .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
  }
}

struct Card<V: View>: View {
  let title: String
  @ViewBuilder let inside: () -> V
  var body: some View {
    VStack(alignment: .leading, spacing: 11) {
      Text(title).font(.headline).accessibilityAddTraits(.isHeader)
      inside()
    }
    .frame(maxWidth: .infinity, alignment: .leading).padding(16).slab(14)
  }
}
/// Writing starts at the right. On a Mac whose own language runs the other way, SwiftUI leaves a field to that language and the Hebrew in it leans left, also inside a page that runs from the right.
extension View { func fromRight() -> some View { multilineTextAlignment(.trailing).environment(\.layoutDirection, .leftToRight) } }
struct Hint: View {  // a quiet line that is never cut
  let text: String
  init(_ t: String) { text = t }
  var body: some View { Text(verbatim: text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}
struct Way: View {  // a line that opens a page
  let title: String, note: String, go: () -> Void
  var body: some View {
    Button(action: go) {
      HStack {
        Text(title)
        Spacer()
        Text(verbatim: note).foregroundStyle(.secondary)
        Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
      }
      .padding(.vertical, 5).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}
struct Sure: View {  // a question in the place it is about, never a window on top
  let ask: String, yes: String, go: () -> Void, no: () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      Text(verbatim: ask).fixedSize(horizontal: false, vertical: true)
      HStack {
        Button(yes, role: .destructive, action: go)
        Button("ביטול", action: no).keyboardShortcut(.cancelAction)
      }
    }.padding(12).frame(maxWidth: .infinity, alignment: .leading).overlay(
      RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.coral.opacity(0.55)))
  }
}
struct Icon: View {  // a small button with a name for whoever does not see it
  let name: String, sign: String, go: () -> Void
  init(_ n: String, _ s: String, _ g: @escaping () -> Void) {
    name = n
    sign = s
    go = g
  }
  var body: some View {
    Button(action: go) { Image(systemName: sign).frame(width: 24, height: 24).contentShape(Rectangle()) }.buttonStyle(.borderless).help(name)
      .accessibilityLabel(name)
  }
}
func count(_ n: Int, _ one: String, _ many: String) -> String { n == 0 ? "אין עדיין" : n == 1 ? one : "\(n) " + many }

// MARK: The cards
struct AccountCard: View {
  @Binding var page: Page
  @ObservedObject var a = Account.shared
  @State private var asking = false
  private var s: Shared { Shared.shared }
  var body: some View { Card(title: "החשבון שלך") { if s.joined { joined } else { alone } } }
  @ViewBuilder private var alone: some View {
    Text("בלי חשבון הכול נשאר במחשב הזה. עם חשבון, ההנחיות, הזיכרון וההיסטוריה יופיעו בכל מק שמחובר אליו.").fixedSize(
      horizontal: false, vertical: true)
    if a.going {
      HStack(spacing: 10) {
        ProgressView().controlSize(.small)
        Text("ממשיכים בדפדפן")
        Button("ביטול") { a.giveUp() }
      }
    } else {
      Button("כניסה עם Google") { a.enter() }.buttonStyle(.borderedProminent).tint(.coral)
    }
    if let t = a.trouble ?? s.trouble { Text(verbatim: t).foregroundStyle(Color.coral).fixedSize(horizontal: false, vertical: true) }
    HStack(spacing: 14) {
      Hint("לא נשמרים שם הקלטות, צילומי מסך או מפתחות.")
      SwiftUI.Link("מה נשמר ואיך", destination: Account.page("/privacy")).font(.callout)
    }
  }
  private var state: String { s.trouble ?? (s.busy || s.waiting > 0 ? "שומר…" : "הכול מסונכרן") }
  private var again: Bool { a.going || Config.unreadable.contains("claudi") }  // the key was saved by a copy of Claudi with another signature
  @ViewBuilder private var joined: some View {
    HStack {
      Text(verbatim: s.owner.isEmpty ? "מחובר" : "\u{2066}" + s.owner + "\u{2069}").textSelection(.enabled)
      Spacer()
      if s.trouble == nil { Text(state).foregroundStyle(.secondary) }
    }
    if again { More(a: a) } else if let t = a.trouble ?? s.trouble { Hint(t) }
    Toggle("לשמור גם את ההיסטוריה בחשבון", isOn: Binding(get: { s.history }, set: { s.share($0) }))
    if !s.history { Hint("שיחות חדשות נשמרות רק במחשב הזה. מה שכבר בחשבון נשאר שם עד שמוחקים אותו.") }
    Way(title: "מכשירים", note: count(s.machines.count, "רק המחשב הזה", "מחוברים")) { page = .machines }
    HStack(spacing: 14) {
      Button("ניתוק המחשב הזה") { asking = true }
      SwiftUI.Link("הורדת הכול או מחיקת החשבון", destination: Account.page("/")).font(.callout)
    }
    if asking {
      Sure(
        ask: "לנתק את המחשב הזה מהחשבון? מה שכבר נמצא במחשב יישאר בו.", yes: "לנתק",
        go: {
          asking = false
          Task { await a.leave() }
        }, no: { asking = false })
    }
  }
}
private struct More: View {
  @ObservedObject var a: Account
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("צריך להיכנס שוב לחשבון, פעם אחת. המק לא נתן לקלודי לקרוא את מפתח הכניסה הקודם. מה שנשמר במחשב ובחשבון נשאר.").fixedSize(
        horizontal: false, vertical: true)
      if a.going {
        HStack(spacing: 10) {
          ProgressView().controlSize(.small)
          Text("ממשיכים בדפדפן")
          Button("ביטול") { a.giveUp() }
        }
      } else {
        Button("כניסה עם Google") { a.enter() }.buttonStyle(.borderedProminent).tint(.coral)
      }
      if let t = a.trouble { Text(verbatim: t).foregroundStyle(Color.coral).fixedSize(horizontal: false, vertical: true) }
    }
  }
}
struct KnownCard: View {
  @Binding var page: Page
  @ObservedObject var a = Account.shared
  private var s: Shared { Shared.shared }
  var body: some View {
    Card(title: "מה קלודי יודע עליך") {
      Way(title: "הנחיות קבועות", note: count(s.rules.count, "אחת", "הנחיות")) { page = .rules }
      Divider()
      Way(title: "זיכרון", note: count(s.notes.count, "דבר אחד", "דברים")) { page = .notes }
      Divider()
      Way(title: "היסטוריה", note: count(s.turns.count, "בקשה אחת", "בקשות")) { page = .turns }
    }
  }
}

// MARK: The pages
struct PageView: View {
  @Binding var page: Page
  private var title: String {
    switch page {
    case .rules: "הנחיות קבועות"
    case .notes: "זיכרון"
    case .turns: "היסטוריה"
    case .machines: "מכשירים"
    case .tools: "כלים"
    case .home: ""
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Button {
        page = .home
      } label: {
        HStack(spacing: 5) {
          Image(systemName: "chevron.backward").accessibilityHidden(true)
          Text("חזרה")
        }
      }.keyboardShortcut("[", modifiers: .command)
      Text(title).font(.system(size: 24, weight: .bold)).accessibilityAddTraits(.isHeader)
      switch page {
      case .rules: LinesPage(what: .rules)
      case .notes: LinesPage(what: .notes)
      case .turns: TurnsPage()
      case .machines: MachinesPage()
      case .tools: ToolsPage()
      case .home: EmptyView()
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct LinesPage: View {  // the standing instructions, or the memory
  let what: Shared.What
  @ObservedObject var a = Account.shared
  @State private var fresh = ""
  @State private var editing: String?
  @State private var draft = ""
  @State private var gone: Kept?
  @State private var word: String?
  @State private var asking = false
  private var s: Shared { Shared.shared }
  private var all: [Kept] { what == .rules ? s.rules : s.notes }
  private var about: String {
    let place = s.joined ? "בכל המכשירים המחוברים" : "במחשב הזה"
    return what == .rules
      ? "מה שכתוב כאן תקף \(place), עד שמבטלים. אפשר גם להגיד לקלודי, למשל: מעכשיו תענה לי בקצרה."
      : "דברים שקלודי זוכר \(place). אפשר לתקן, להוסיף ולמחוק."
  }
  private var hint: String { what == .rules ? "למשל: לענות בקצרה" : "למשל: המשרד שלי בחיפה" }
  var body: some View {
    Hint(about)
    HStack(alignment: .top) {
      TextField(hint, text: $fresh, axis: .vertical).lineLimit(1...5).textFieldStyle(.roundedBorder).fromRight().onSubmit(add).accessibilityLabel(
        what == .rules ? "הנחיה חדשה" : "דבר חדש לזכור")
      Button("הוספה", action: add).disabled(Shared.tidy(fresh, 9).isEmpty)
    }
    if let word { Hint(word) }
    if let g = gone {
      HStack {
        Text(verbatim: "נמחק: " + g.text).lineLimit(1).foregroundStyle(.secondary)
        Button("החזרה") {
          s.add(what, g.text)
          gone = nil
        }
      }
    }
    if all.isEmpty { Text(what == .rules ? "אין עדיין הנחיות." : "אין עדיין דברים בזיכרון.").foregroundStyle(.secondary).padding(.vertical, 8) }
    VStack(alignment: .leading, spacing: 8) { ForEach(all.reversed()) { k in line(k) } }
    if what == .notes, all.count > 1 {
      if asking {
        Sure(
          ask: "למחוק את כל \(all.count) הדברים שבזיכרון\(s.joined ? ", בכל המכשירים" : "")? אי אפשר להחזיר.", yes: "למחוק הכול",
          go: {
            s.wipeNotes()
            gone = nil
            asking = false
          }, no: { asking = false })
      } else {
        Button("מחיקת כל הזיכרון") { asking = true }
      }
    }
  }
  private func add() {
    switch s.add(what, fresh) {
    case .saved:
      fresh = ""
      word = nil
    case .known:
      fresh = ""
      word = "זה כבר רשום."
    case .full: word = "יש מקום ל-\(what.most) שורות. כדי להוסיף צריך למחוק אחת."
    case .empty: word = nil
    }
  }
  private func line(_ k: Kept) -> some View {
    HStack(alignment: .top, spacing: 6) {
      if editing == k.id {
        TextField("", text: $draft, axis: .vertical).lineLimit(1...8).textFieldStyle(.roundedBorder).fromRight().onSubmit { save(k) }
          .accessibilityLabel("עריכה")
        Button("שמירה") { save(k) }.disabled(Shared.tidy(draft, 9).isEmpty)
        Button("ביטול") { editing = nil }
      } else {
        Text(verbatim: k.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
          .padding(.top, 3)
        Icon("עריכה", "pencil") {
          draft = k.text
          editing = k.id
        }
        Icon("מחיקה", "trash") {
          gone = k
          s.drop(what, k.id)
        }
      }
    }.padding(12).slab()
  }
  private func save(_ k: Kept) {
    if !Shared.tidy(draft, 9).isEmpty { s.edit(what, k.id, draft) }
    editing = nil
  }
}

struct TurnsPage: View {
  @ObservedObject var a = Account.shared
  @State private var find = ""
  @State private var open: Set<String> = []
  @State private var asking = false
  @State private var last: String?  // the one about to be erased
  private var s: Shared { Shared.shared }
  struct Day: Identifiable { let id: String, turns: [Turn] }
  static func days(_ all: [Turn], _ find: String, now: Date = Date()) -> [Day] {
    let f = Shared.tidy(find, 200)
    let he = Locale(identifier: "he")
    let c = Calendar.current
    var out: [Day] = []
    for t in all where f.isEmpty || t.asked.localizedCaseInsensitiveContains(f) || t.answer.localizedCaseInsensitiveContains(f) {
      let near = c.dateComponents([.day], from: c.startOfDay(for: t.day), to: c.startOfDay(for: now)).day ?? 9
      let style = Date.FormatStyle(locale: he).weekday(.wide).day().month(.wide)
      let name =
        near == 0
        ? "היום"
        : near == 1
          ? "אתמול" : c.component(.year, from: t.day) == c.component(.year, from: now) ? t.day.formatted(style) : t.day.formatted(style.year())
      if let i = out.indices.last, out[i].id == name {
        out[i] = Day(id: name, turns: out[i].turns + [t])
      } else {
        out.append(Day(id: name, turns: [t]))
      }
    }
    return out
  }
  var body: some View {
    let days = Self.days(s.turns, find)
    Hint(s.joined && s.history ? "500 הבקשות האחרונות, מכל המכשירים המחוברים." : "500 הבקשות האחרונות. הן נשמרות רק במחשב הזה.")
    if !s.turns.isEmpty { TextField("חיפוש", text: $find).textFieldStyle(.roundedBorder).fromRight() }
    if days.isEmpty { Text(s.turns.isEmpty ? "אין עדיין בקשות." : "לא נמצאה בקשה כזאת.").foregroundStyle(.secondary).padding(.vertical, 8) }
    LazyVStack(alignment: .leading, spacing: 8) {
      ForEach(days) { d in
        Text(verbatim: d.id).font(.headline).padding(.top, 8).accessibilityAddTraits(.isHeader)
        ForEach(d.turns) { t in turn(t) }
      }
    }
    if s.turns.count > 1 {
      if asking {
        Sure(
          ask: "למחוק את כל ההיסטוריה\(s.joined && s.history ? ", בכל המכשירים" : "")? אי אפשר להחזיר.", yes: "למחוק הכול",
          go: {
            s.forget(nil)
            asking = false
          }, no: { asking = false })
      } else {
        Button("מחיקת כל ההיסטוריה") { asking = true }
      }
    }
  }
  private func turn(_ t: Turn) -> some View {
    let wide = open.contains(t.id)
    let time = "\u{2066}" + t.day.formatted(Date.FormatStyle(locale: Locale(identifier: "he")).hour(.twoDigits(amPM: .omitted)).minute()) + "\u{2069}"
    return VStack(alignment: .leading, spacing: 7) {
      Button {
        if wide { open.remove(t.id) } else { open.insert(t.id) }
      } label: {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Text(verbatim: time).font(.callout).monospacedDigit().foregroundStyle(.secondary)
          Text(verbatim: t.asked).lineLimit(wide ? nil : 2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: wide ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityHint(wide ? "סגירה" : "פתיחת התשובה")
      if wide {
        Text(verbatim: t.answer.isEmpty ? "אין תשובה כתובה." : t.answer).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
          .foregroundStyle(t.answer.isEmpty ? .secondary : .primary)
        HStack {
          if !t.from.isEmpty, t.by != s.this { Hint(t.from) }
          Spacer()
          if last != t.id { Icon("מחיקה", "trash") { last = t.id } }
        }
        if last == t.id {
          Sure(
            ask: "למחוק את הבקשה הזאת מההיסטוריה?", yes: "למחוק",
            go: {
              s.forget(t.id)
              last = nil
            }, no: { last = nil })
        }
      }
    }.padding(12).slab()
  }
}

struct MachinesPage: View {
  @ObservedObject var a = Account.shared
  @State private var editing: String?
  @State private var draft = ""
  @State private var last: String?
  @State private var word: String?
  private var s: Shared { Shared.shared }
  static func seen(_ ms: Double, now: Date = Date()) -> String {
    let d = Date(timeIntervalSince1970: ms / 1000)
    if ms <= 0 { return "עוד לא התחבר" }
    if now.timeIntervalSince(d) < 90 { return "מחובר עכשיו" }
    let f = RelativeDateTimeFormatter()
    f.locale = Locale(identifier: "he")
    return "חיבור אחרון " + f.localizedString(for: d, relativeTo: now)
  }
  var body: some View {
    Hint("כל מכשיר מחזיק מפתח משלו. הסרה מבטלת את המפתח מיד, ומה שכבר נמצא באותו מכשיר נשאר בו.")
    if let word { Hint(word) }
    VStack(alignment: .leading, spacing: 8) { ForEach(s.machines) { m in row(m) } }
    Hint("כדי לצרף מק נוסף: מתקינים בו את קלודי ונכנסים מתוכו לאותו חשבון.")
  }
  private func row(_ m: Machine) -> some View {
    let me = m.id == s.this
    return VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 10) {
        Image(systemName: m.kind == "mac" ? "laptopcomputer" : m.kind == "windows" ? "pc" : "iphone").frame(width: 26).accessibilityHidden(true)
        if editing == m.id {
          TextField("", text: $draft).textFieldStyle(.roundedBorder).fromRight().onSubmit { save(m) }.accessibilityLabel("שם המכשיר")
          Button("שמירה") { save(m) }.disabled(Shared.tidy(draft, 9).isEmpty)
          Button("ביטול") { editing = nil }
        } else {
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: m.name)
            Hint(me ? "המחשב הזה" : Self.seen(m.seen))
          }
          Spacer()
          Icon("שינוי שם", "pencil") {
            draft = m.name
            editing = m.id
          }
          if !me { Icon("הסרה", "trash") { last = m.id } }
        }
      }
      if last == m.id {
        Sure(
          ask: "להסיר את \(m.name) מהחשבון? כדי לחזור צריך להיכנס ממנו שוב.", yes: "להסיר",
          go: {
            last = nil
            Task {
              let ok = await s.remove(m.id)
              word = ok ? nil : "ההסרה לא הצליחה. אפשר לנסות שוב."
            }
          }, no: { last = nil })
      }
    }.padding(12).slab()
  }
  private func save(_ m: Machine) {
    let n = Shared.tidy(draft, 40)
    editing = nil
    guard !n.isEmpty, n != m.name else { return }
    Task {
      let ok = await s.rename(m.id, n)
      word = ok ? nil : "השם לא נשמר. אפשר לנסות שוב."
    }
  }
}
