// Setup: what has to be there before the first word. Claude Code, installed and signed in by Anthropic's own tools, and the app itself in its place.
import AppKit
import SwiftUI

/// Claude Code on this Mac. Claudi starts it as it is, with the user's own subscription, and never sees how they sign in.
final class Cli: ObservableObject {
  static let shared = Cli()
  enum Stand: Equatable {
    case looking, missing, installing, out, entering, ready
    case failed(String)
  }
  @Published var stand = Stand.looking
  @Published var word: String?  // why a sign-in did not go through
  private var sent = 0  // codes given to this sign-in
  var still = false  // for pictures: nothing is really asked
  @Published var page: URL?  // the sign-in page, for when the browser did not open by itself
  private var run: Process?, keys: Pipe?, said = ""
  var alone = CommandLine.arguments.count == 1  // the app itself, which brings what is missing without being asked
  private var tried = false, bringing: Process?, round = 0, pause = 20.0
  @Published var halts = false  // what runs now can be stopped

  static let places = ["\(NSHomeDirectory())/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
  static var path: String? { places.first { FileManager.default.isExecutableFile(atPath: $0) } }
  static var env: [String: String] {
    var e = ProcessInfo.processInfo.environment
    e["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    return e
  }
  /// A short errand of another program. most: seconds until it is stopped.
  static func errand(_ bin: String, _ args: [String], _ most: Double, all: Bool = false, began: ((Process) -> Void)? = nil) -> (
    code: Int32, text: String
  ) {
    let p = Process()
    let o = Pipe()
    p.executableURL = URL(fileURLWithPath: bin)
    p.arguments = args
    p.environment = env
    p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = o
    if all { p.standardError = o } else { p.standardError = FileHandle.nullDevice }
    do { try p.run() } catch { return (-1, error.localizedDescription) }
    began?(p)
    let late = DispatchWorkItem { Hands.end(p.processIdentifier) }
    DispatchQueue.global().asyncAfter(deadline: .now() + most, execute: late)
    let d = o.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    late.cancel()
    return (p.terminationStatus, plain(String(decoding: d, as: UTF8.self)))
  }
  /// The same errand on a thread of its own. The threads that async work shares are as few as the cores of the Mac: when some of them stand and wait for a program, everything else waits too, the voice first.
  static func aside(_ bin: String, _ args: [String], _ most: Double, all: Bool = false, began: ((Process) -> Void)? = nil) async -> (
    code: Int32, text: String
  ) {
    await withCheckedContinuation { k in
      DispatchQueue.global(qos: .userInitiated).async { k.resume(returning: errand(bin, args, most, all: all, began: began)) }
    }
  }
  static func plain(_ s: String) -> String { s.replacingOccurrences(of: "\u{1b}\\[[0-9;?]*[ -/]*[@-~]", with: "", options: .regularExpression) }  // without the colours of a terminal
  /// Signed in, not signed in, or an answer that says neither.
  static func signed(_ s: String) -> Bool? {
    guard let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}"), a < b else { return nil }
    return ((try? JSONSerialization.jsonObject(with: Data(s[a...b].utf8))) as? [String: Any])?["loggedIn"] as? Bool
  }
  static func address(_ s: String) -> URL? {  // only a page of Anthropic
    for w in s.split(whereSeparator: \.isWhitespace) where w.hasPrefix("https://") {
      if let u = URL(string: String(w)), let h = u.host, u.path.contains("oauth"),
        ["claude.ai", "claude.com", "anthropic.com"].contains(where: { h == $0 || h.hasSuffix("." + $0) })
      {
        return u
      }
    }
    return nil
  }

  func look(again: Bool = false) {
    if still { return }
    if !again, stand == .installing || stand == .entering { return }
    guard let bin = Self.path else {
      missed()
      return
    }
    if stand != .ready { stand = .looking }
    Task.detached {
      let r = await Self.aside(bin, ["auth", "status", "--json"], 20)
      let on = Self.signed(r.text)
      await MainActor.run { self.settle(on, r.code) }
    }
  }
  private func settle(_ on: Bool?, _ code: Int32) {
    let was = stand
    if on == nil { log("claude: status \(code)") }
    stand = on == true ? .ready : on == false ? .out : .failed("קלוד קוד מותקן, אבל לא ענה לשאלה אם הוא מחובר. בדרך כלל עדכון פותר את זה.")
    if on == true, was != .ready, Config.shared.brain == .cli, Conductor.shared.trouble != nil { Conductor.shared.connect() }
  }

  /// It is not on this Mac, so it is brought, with nothing to press. Once: after they stopped it, or after it went wrong, it waits for them.
  func missed() {
    if still || stand == .installing { return }
    if case .failed = stand { return }
    stand = .missing
    guard alone, !tried, Config.shared.brain == .cli, !Place.wrong else { return }
    tried = true
    log("claude: not here, bringing it")
    install()
  }
  /// What a sentence gets for an answer until it is here.
  static var absent: String { shared.stand == .installing ? "קלוד קוד בהתקנה. כשהיא תסתיים אפשר לבקש שוב." : "קלוד קוד לא מותקן. ההתקנה בהגדרות." }
  /// They have stopped the installation.
  func halt() {
    guard halts else { return }
    round += 1
    halts = false
    if let p = bringing { Hands.end(p.processIdentifier) }
    bringing = nil
    stand = .missing
    log("claude: installer stopped")
  }
  /// Something else thinks now. Back here, it starts again by itself.
  func leave() {
    halt()
    tried = false
    if case .failed = stand, Self.path == nil { stand = .missing }
  }

  /// Its own update command. A copy that came with Homebrew updates through Homebrew.
  func renew() {
    guard let bin = Self.path, stand != .installing, !still else { return }
    stand = .installing
    Task.detached {
      let r = await Self.aside(bin, ["update"], 600, all: true)
      log("claude: update \(r.code)")
      await MainActor.run {
        self.stand = .looking
        self.look(again: true)
      }
    }
  }
  /// Anthropic's installer, as it is on their site. It comes whole before it runs.
  func install() {
    if still { return }
    round += 1
    let n = round
    stand = .installing
    halts = true
    Task.detached {
      let s =
        "set -e; f=$(/usr/bin/mktemp -t claude); trap '/bin/rm -f \"$f\"' EXIT; /usr/bin/curl -fsSL --proto '=https' --proto-redir '=https' -o \"$f\" https://claude.ai/install.sh; /bin/bash \"$f\""
      let r = await Self.aside("/bin/bash", ["-c", s], 1800, all: true) { p in
        DispatchQueue.main.async { if self.round == n { self.bringing = p } else { Hands.end(p.processIdentifier) } }
      }
      log("claude: installer \(r.code)")
      await MainActor.run {
        guard self.round == n else { return }
        self.bringing = nil
        self.halts = false
        if Self.path != nil {
          self.look(again: true)
          if App.shared?.window?.isVisible != true, self.alone {
            Conductor.shared.notice("קלוד קוד מותקן. אם עוד לא נכנסת לחשבון Claude, הכניסה בהגדרות.")
          }
          return
        }
        if [6, 7, 28, 35].contains(r.code), self.alone {  // no connection: again by itself, each time after a longer while
          self.stand = .failed("אין חיבור לאתר של Anthropic. ההתקנה תתחיל לבד כשהחיבור יחזור.")
          let t = self.pause
          self.pause = min(600, t * 1.6)
          DispatchQueue.main.asyncAfter(deadline: .now() + t) {
            guard self.round == n, Config.shared.brain == .cli, case .failed = self.stand else { return }
            if Self.path == nil { self.install() } else { self.look(again: true) }
          }
          return
        }
        let last = r.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty } ?? ""
        self.stand = .failed(
          [6, 7, 28, 35].contains(r.code)
            ? "אין חיבור לאתר של Anthropic, ולכן ההתקנה לא התחילה."
            : "ההתקנה לא הושלמה." + (last.isEmpty ? "" : "\n\u{2066}" + String(last.prefix(200)) + "\u{2069}"))
      }
    }
  }

  /// Claude Code opens Anthropic's page by itself and waits for the answer.
  func enter(console: Bool = false) {
    guard let bin = Self.path else {
      stand = .missing
      return
    }
    drop()
    page = nil
    said = ""
    word = nil
    sent = 0
    stand = .entering
    let p = Process()
    let o = Pipe()
    let i = Pipe()
    p.executableURL = URL(fileURLWithPath: bin)
    p.arguments = ["auth", "login"] + (console ? ["--console"] : [])
    p.environment = Self.env
    p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
    p.standardInput = i
    p.standardOutput = o
    p.standardError = o
    _ = fcntl(i.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    o.fileHandleForReading.readabilityHandler = { h in
      let d = h.availableData
      if d.isEmpty {
        h.readabilityHandler = nil
        return
      }
      let t = String(decoding: d, as: UTF8.self)
      DispatchQueue.main.async {
        guard self.run === p else { return }
        self.said = String((self.said + t).suffix(6000))
        if self.page == nil { self.page = Self.address(Self.plain(self.said)) }
        if self.sent > 0, Self.half(t) { self.word = "הקוד לא שלם. מעתיקים את כולו, כולל הסימן # שבאמצע." }
      }
    }
    p.terminationHandler = { q in
      DispatchQueue.main.async {
        guard self.run === q else { return }
        self.run = nil
        self.keys = nil
        log("claude: login \(q.terminationStatus)")
        if q.terminationStatus != 0 {
          self.word = self.sent > 0 ? "הקוד לא התקבל. מתחילים את הכניסה שוב, והדף ייתן קוד חדש." : "הכניסה לא הושלמה. אפשר לנסות שוב."
        }
        self.look(again: true)
      }
    }
    do {
      try p.run()
      run = p
      keys = i
    } catch {
      stand = .failed(error.localizedDescription)
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 600) { if self.run === p { self.giveUp() } }
  }
  /// The page may show a code instead of coming back.
  func code(_ s: String) {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty, let p = run else { return }
    sent += 1
    word = nil
    let n = sent
    try? keys?.fileHandleForWriting.write(contentsOf: Data((t + "\n").utf8))
    DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
      if self.run === p, self.sent == n, self.word == nil { self.word = "אין עדיין תשובה על הקוד. אם הוא הועתק חלקית, מעתיקים שוב את כולו." }
    }
  }
  static func half(_ t: String) -> Bool {
    let p = plain(t).lowercased()
    return p.contains("full code") || p.contains("the # in")
  }
  func giveUp() {
    drop()
    word = nil
    stand = .looking
    look(again: true)
  }
  private func drop() {
    let p = run
    run = nil
    keys = nil
    if p?.isRunning == true { p?.terminate() }
  }
}

struct CliView: View {
  @ObservedObject var cli = Cli.shared
  var refused = false  // Claude Code says it is signed in, and Claude does not take it
  @State private var code = ""
  static let help = URL(string: "https://code.claude.com/docs/en/setup")!
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      switch cli.stand {
      case .looking: wait("בודקים את קלוד קוד במחשב")
      case .missing: missing
      case .installing: installing
      case .out: out
      case .entering: entering
      case .ready:
        if !refused {
          HStack {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true)
            Text("קלוד קוד מחובר")
          }
        }
      case .failed(let t):
        Text(verbatim: t).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 14) {
          Button("ניסיון נוסף") { if Cli.path == nil { cli.install() } else { cli.look(again: true) } }
          if Cli.path != nil { Button("עדכון קלוד קוד") { cli.renew() } }
          SwiftUI.Link("ההוראות של Anthropic", destination: Self.help).font(.callout)
        }
      }
    }.onAppear { cli.look() }
  }
  private func wait(_ t: String) -> some View {
    HStack(spacing: 10) {
      ProgressView().controlSize(.small)
      Text(verbatim: t)
    }
  }
  @ViewBuilder private var installing: some View {
    if cli.halts {
      Text("קלודי חושב בעזרת קלוד קוד, התוכנה של Anthropic. היא לא הייתה במחשב הזה, ולכן קלודי מתקין אותה עכשיו.").fixedSize(
        horizontal: false, vertical: true)
      HStack(spacing: 10) {
        ProgressView().controlSize(.small)
        Text("מתקינים את קלוד קוד")
        Button("ביטול") { cli.halt() }.accessibilityLabel("ביטול ההתקנה")
      }
      free
    } else {
      wait("מעדכנים את קלוד קוד")
    }
  }
  private var free: some View {
    Hint(
      "ההתקנה יורדת מ-claude.ai, האתר של Anthropic. אין מנוי? ב״חיבור אחר״ יש שתי דרכים בלי תשלום: האפליקציה של קלוד בחשבון חינמי, או מודל שרץ במחשב."
    )
  }
  @ViewBuilder private var missing: some View {
    Text("קלודי חושב בעזרת קלוד קוד, התוכנה של Anthropic, עם המנוי שלך ל-Claude. היא עוד לא מותקנת במחשב הזה.").fixedSize(
      horizontal: false, vertical: true)
    HStack(spacing: 14) {
      Button("התקנת קלוד קוד") { cli.install() }.buttonStyle(.borderedProminent).tint(Color.coral)
      SwiftUI.Link("ההוראות של Anthropic", destination: Self.help).font(.callout)
    }
    free
  }
  @ViewBuilder private var out: some View {
    Text("קלוד קוד מותקן. נשאר להיכנס לחשבון Claude שלך.")
    said
    HStack(spacing: 14) {
      Button("כניסה לחשבון Claude") { cli.enter() }.buttonStyle(.borderedProminent).tint(Color.coral)
      Button("חשבון Console, לפי שימוש") { cli.enter(console: true) }
    }
    Hint("הכניסה היא בדף של Anthropic. קלודי לא רואה סיסמה ולא שומר אותה.")
  }
  @ViewBuilder private var said: some View {
    if let w = cli.word { Text(verbatim: w).foregroundStyle(Color.coral).fixedSize(horizontal: false, vertical: true) }
  }
  @ViewBuilder private var entering: some View {
    HStack(spacing: 10) {
      ProgressView().controlSize(.small)
      Text("ממשיכים בדפדפן")
      Button("ביטול") { cli.giveUp() }
    }
    if let p = cli.page {
      SwiftUI.Link("הדף לא נפתח? פתיחה מכאן", destination: p).font(.callout)
      HStack {
        TextField("אם הדף נתן קוד, מדביקים אותו כאן", text: $code).textFieldStyle(.roundedBorder).fromRight().onSubmit {
          cli.code(code)
          code = ""
        }
        Button("שליחה") {
          cli.code(code)
          code = ""
        }.disabled(code.isEmpty)
      }
      said
    }
  }
}

/// Where the app lies. Opened from inside the downloaded disk, macOS runs it from a hidden place, and every permission would go to a copy that is gone tomorrow.
enum Place {
  static func passing(_ p: String) -> Bool { p.contains("/AppTranslocation/") || p.hasPrefix("/Volumes/") }
  static var wrong: Bool { passing(Bundle.main.bundlePath) }
  static var inHome: Bool { Bundle.main.bundlePath.hasPrefix(NSHomeDirectory()) }
  /// The words that stand in Finder and in the lists of the permissions. The app has one name everywhere, but the folder of the apps is called in the language of the Mac, and macOS would tell this app its Hebrew name on any Mac.
  static func called(_ p: String) -> String {
    let n = FileManager.default.displayName(atPath: p)
    return n.hasSuffix(".app") ? String(n.dropLast(4)) : n
  }
  static func apps(_ languages: [String]) -> String {
    let l = languages.first ?? ""
    return l.hasPrefix("he") || l.hasPrefix("iw") ? "יישומים" : "Applications"
  }
  static let name = called(Bundle.main.bundlePath), folder = apps(Locale.preferredLanguages)
  /// Into Applications and on from there. What it returns is why not.
  static func settle() -> String? {
    let fm = FileManager.default
    let me = Bundle.main.bundleURL
    var room = URL(fileURLWithPath: "/Applications")
    if !fm.isWritableFile(atPath: room.path) {
      room = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
      try? fm.createDirectory(at: room, withIntermediateDirectories: true)
    }
    let home = room.appendingPathComponent("Claudi.app")
    let new = room.appendingPathComponent(".Claudi-\(getpid()).app")
    for a in NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "") where a.processIdentifier != getpid()
    { a.terminate() }
    do {
      try? fm.removeItem(at: new)
      try fm.copyItem(at: me, to: new)
      if Update.mine, !Update.signed(new) {
        try? fm.removeItem(at: new)
        return "ההעתק לא יצא שלם. אפשר להוריד את קלודי שוב."
      }
      _ = Cli.errand("/usr/bin/xattr", ["-dr", "com.apple.quarantine", new.path], 30)  // it was already approved when this one opened
      if fm.fileExists(atPath: home.path) { _ = try fm.replaceItemAt(home, withItemAt: new) } else { try fm.moveItem(at: new, to: home) }
    } catch {
      log("place: \(error)")
      try? fm.removeItem(at: new)
      return "ההעברה לא הצליחה. אפשר לגרור את קלודי לתיקיית \(folder) ולפתוח אותו משם."
    }
    reopen(home)
    return nil
  }
  /// The app at this place opens when this one is gone. Right after a replacement the Mac can refuse to open it, so it is asked again until the app runs.
  static func reopen(_ app: URL) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = [
      "-c",
      "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; for i in 1 2 3 4 5 6 7 8; do /usr/bin/open \"$0\"; for j in 1 2 3 4 5 6; do /bin/ps -x -U \"$(/usr/bin/id -u)\" -o args= | /usr/bin/grep -q '/MacOS/[C]laudi *$' && exit 0; /bin/sleep 0.5; done; done",
      app.path, "\(getpid())",
    ]
    try? p.run()
    NSApp.terminate(nil)
  }
}
struct PlaceView: View {
  @State private var word: String?
  @State private var face = Character3D.snapshot(.listening, 240)
  var body: some View {
    VStack(spacing: 16) {
      Image(nsImage: face).resizable().frame(width: 120, height: 120).accessibilityHidden(true)
      Text("קודם מעבירים את קלודי למקום שלו").font(.system(size: 22, weight: .bold)).accessibilityAddTraits(.isHeader)
      Text(verbatim: "קלודי נפתח מתוך הקובץ שהורדת. כדי שההרשאות וההגדרות יישמרו, הוא צריך להיות בתיקיית \(Place.folder).").multilineTextAlignment(
        .center
      ).fixedSize(horizontal: false, vertical: true)
      Button("העברה ופתיחה") { word = Place.settle() }.buttonStyle(.borderedProminent).controlSize(.large).tint(Color.coral).keyboardShortcut(
        .defaultAction)
      if let word { Text(verbatim: word).foregroundStyle(Color.coral).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
    }.padding(30).frame(width: 440).environment(\.layoutDirection, .rightToLeft)
  }
}
