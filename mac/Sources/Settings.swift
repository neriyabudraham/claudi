import AVFoundation
// Settings: the window. Three steps the first time, and one page of cards ever after.
import AppKit
import ScreenCaptureKit
import ServiceManagement
import SwiftUI

enum Perms {
  static var mic: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
  static var hands: Bool { AXIsProcessTrusted() }
  static var eyes: Bool { CGPreflightScreenCaptureAccess() }
  static var all: Bool { (mic || Ears.deaf) && hands && eyes }
  static func askEyes() {  // a real capture request puts Claudi in the list first; the pane opens after it, already up to date
    if CGRequestScreenCaptureAccess() { return }
    Task.detached {
      _ = await limited(1.5) { try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) }
      await MainActor.run { if !eyes { pane("ScreenCapture") } }
    }
  }
  /// "Full Disk Access". macOS puts an app in that list only after it tried to open something protected, so trying is also how one asks. Nothing is read.
  static var disk: Bool { reach([NSHomeDirectory() + "/Library/Safari", "/Library/Preferences/com.apple.TimeMachine.plist"]) }
  static func reach(_ paths: [String]) -> Bool {
    for p in paths {
      let f = open(p, O_RDONLY)
      if f >= 0 {
        close(f)
        return true
      }
      if errno == EPERM { return false }
    }
    return false
  }
  static func askDisk() { if !disk { pane("AllFiles") } }
  static func pane(_ p: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(p)")!) }
  static func newer() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Software-Update-Settings.extension")!) }
}

struct SettingsView: View {
  @ObservedObject var c = Config.shared
  @ObservedObject var k = Conductor.shared
  @ObservedObject var a = Account.shared
  @ObservedObject var cli = Cli.shared
  @ObservedObject var up = Update.shared
  @State private var page: Page
  @State private var step: Int  // 1, 2, 3 the first time, then 0
  @State private var mic = Perms.mic
  @State private var hands = Perms.hands
  @State private var eyes = Perms.eyes
  @State private var disk = Perms.disk
  @State private var asked = false  // the list of the disk is open in front of them
  @State private var deaf = Ears.deaf
  @State private var openai = ""
  @State private var anthropic = ""
  @State private var login = SMAppService.mainApp.status == .enabled
  @State private var sees = true  // Chrome's history can be read
  @State private var face = Character3D.snapshot(.listening, 320, gaze: CGPoint(x: 0, y: -0.35))
  @State private var other = false  // another way to Claude than the usual one
  private let own = Config.shared.bridged  // a relay of their own: shown only to someone who set one up
  private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
  init(page: Page = .home, step: Int? = nil) {
    _page = State(initialValue: page)
    _step = State(initialValue: step ?? (App.welcomed ? 0 : max(1, min(3, UserDefaults.standard.integer(forKey: "step")))))  // macOS closes the app after a permission, and it goes on from there
  }
  private var ready: Bool { (mic || deaf) && hands && eyes }
  /// Why this Mac doesn't listen. Only an older macOS has something to update
  private func reads(_ old: String, _ other: String) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Hint(Ears.old ? old : other)
      if Ears.old {
        Spacer()
        Button("עדכון המק") { Perms.newer() }
      }
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        Group { if page != .home { PageView(page: $page) } else if step > 0 { first } else { home } }.padding(24).padding(.top, 14)
      }
      .id("\(page) \(step)")
      if page == .home, step > 0 {
        Divider()
        bar
      }
    }
    .environment(\.layoutDirection, .rightToLeft).environment(\.locale, Locale(identifier: "he")).frame(minWidth: 520, minHeight: 560)
    .onReceive(tick) { _ in look() }.onReceive(Toolbox.now.go) { page = $0 }
  }
  private func look() {
    if !hands, Perms.hands { App.shared?.trusted() }
    mic = Perms.mic
    hands = Perms.hands
    eyes = Perms.eyes
    deaf = Ears.deaf
    if asked, !disk { disk = Perms.disk }
    if !sees, Know.readable {
      sees = true
      Task.detached(priority: .utility) { Know.learn() }
    }
  }

  // MARK: The first time
  private var first: some View {
    VStack(spacing: 20) {
      Image(nsImage: face).resizable().frame(width: 136, height: 136).accessibilityHidden(true)
      VStack(spacing: 7) {
        Text(verbatim: headline).font(.system(size: 27, weight: .bold)).accessibilityAddTraits(.isHeader)
        Text(verbatim: about).font(.title3).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }.multilineTextAlignment(.center)
      if step == 1 { claude } else if step == 2 { rights } else { AccountCard(page: $page) }
      if step == 1, c.brain == .cli, !other {
        Button("חיבור אחר: חשבון Claude חינמי, מודל במחשב, מפתח API או שרת") { other = true }.buttonStyle(.link).font(.callout)
      }
    }.frame(maxWidth: .infinity)
  }
  private var headline: String {
    step == 1 ? (c.brain == .local ? "מחברים מודל" : "מחברים את קלוד") : step == 2 ? "מרשים לקלודי לעבוד" : "אותו קלודי בכל מק"
  }
  private var about: String {
    switch step {
    case 1:
      c.brain == .local ? "קלודי הוא הקול והידיים. מי שחושב הוא מודל שרץ במחשב שלך." : "קלודי הוא הקול והידיים. מי שחושב הוא קלוד, עם החשבון שלך."
    case 2: "כל הרשאה ניתנת בהגדרות של המק, ואפשר לבטל אותה שם בכל רגע."
    default: "זה לא חובה, ואפשר לעשות את זה גם אחר כך."
    }
  }
  private var bar: some View {  // always in sight, whatever the length of the page
    ZStack {
      HStack(spacing: 6) {
        ForEach(1..<4) { i in
          Capsule().fill(i == step ? Color.coral : Color.primary.opacity(i < step ? 0.4 : 0.15)).frame(width: i == step ? 24 : 8, height: 8)
        }
      }
      .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: "שלב \(step) מתוך 3"))
      HStack {
        if step > 1 { Button("חזרה") { go(step - 1) } }
        Spacer()
        next
      }.controlSize(.large)
    }.padding(.horizontal, 24).padding(.vertical, 16)
  }
  private var done: Bool { step == 1 ? k.trouble == nil : step == 2 ? ready : Shared.shared.joined }
  @ViewBuilder private var next: some View {
    if done {
      Button(step == 3 ? "סיום" : "הבא") { go(step + 1) }.buttonStyle(.borderedProminent).tint(Color.coral).keyboardShortcut(.defaultAction)
    } else {
      Button(step == 3 ? "סיום בלי חשבון" : "אחר כך") { go(step + 1) }
    }
  }
  private func go(_ n: Int) {
    if n < 4 {
      step = n
      UserDefaults.standard.set(n, forKey: "step")
      return
    }
    App.welcomed = true
    UserDefaults.standard.removeObject(forKey: "step")
    step = 0
    App.shared?.window?.close()
    k.hello()
  }

  // MARK: The page
  private var home: some View {
    VStack(alignment: .leading, spacing: 18) {
      top
      UpdateView()
      if !ready { rights }
      MouseCard(hands: hands)
      files
      claude
      AccountCard(page: $page)
      ToolsCard(page: $page)
      KnownCard(page: $page)
      voice
      looks
      foot
    }
  }
  private var top: some View {
    HStack(spacing: 14) {
      Image(nsImage: face).resizable().frame(width: 92, height: 92).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text("קלודי").font(.system(size: 28, weight: .bold)).accessibilityAddTraits(.isHeader)
        Text(verbatim: k.hearing ?? k.trouble ?? "אומרים ״היי קלודי״ ומדברים.").foregroundStyle(.secondary)
      }
    }
  }
  private var rights: some View {
    Card(title: deaf ? "שתי הרשאות" : "שלוש הרשאות") {
      if deaf {
        reads(
          "זיהוי דיבור בעברית קיים במק מ-macOS 27. במק הזה כותבים לקלודי במקום לדבר.",
          "במק הזה אין זיהוי דיבור בעברית, ולכן כותבים לקלודי במקום לדבר.")
      } else {
        perm("מיקרופון", "לשמוע אותך. הזיהוי נעשה במחשב הזה.", mic) {
          AVCaptureDevice.requestAccess(for: .audio) { _ in
            DispatchQueue.main.async { if !Perms.mic { Perms.pane("Microphone") } else { Task { await k.ears.start() } } }
          }
        }
      }
      perm("עכבר ומקלדת", "להזיז את העכבר, ללחוץ ולהקליד. במק זה המסך ״נגישות״.", hands) { Pointer.allow() }
      perm(
        "הקלטת מסך",
        "לראות את המסך. ברשימה מדליקים את \(Place.name). ‏Claude היא אפליקציה אחרת. לא מופיע? מוסיפים בלחצן + מתוך \(Place.folder)"
          + (Place.inHome ? " שבתיקיית הבית." : "."), eyes
      ) { Perms.askEyes() }
    }
  }
  private var files: some View {
    Card(title: "גישה לקבצים") {
      perm("גישה מלאה לכונן", "לקרוא ולסדר קבצים בכל המחשב, בלי שהמק יעצור על תיקיות מוגנות. לא חובה.", disk) {
        asked = true
        Perms.askDisk()
      }
      if asked, !disk {
        Hint(
          "ברשימה שנפתחה מדליקים את \(Place.name). אם המק מציע להפעיל מחדש, מאשרים. לא מופיע? מוסיפים בלחצן + מתוך \(Place.folder)"
            + (Place.inHome ? " שבתיקיית הבית." : "."))
      }
    }
  }
  private func perm(_ t: String, _ why: String, _ ok: Bool, _ go: @escaping () -> Void) -> some View {
    HStack {
      Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? .green : .secondary).accessibilityLabel(ok ? "אושר" : "חסר")
      VStack(alignment: .leading) {
        Text(t)
        Hint(why)
      }
      Spacer()
      if !ok { Button("אישור", action: go).accessibilityLabel("אישור \(t)") }
    }
  }
  private var claude: some View {
    Card(title: "מי חושב") {
      if step == 0 || other || c.brain != .cli {
        Picker("חיבור", selection: $c.brain) { ForEach(BrainKind.allCases.filter { $0 != .bridge || own }) { Text($0.title).tag($0) } }.onChange(
          of: c.brain
        ) { _, b in if [.cli, .bridge, .local, .app].contains(b) { k.connect() } }
      }
      if c.brain == .cli { CliView(refused: k.trouble?.hasPrefix(Why.signedOut) == true) }
      if c.brain == .app { ClaudeAppView() }
      if c.brain == .local { LocalView() }
      if c.brain == .ssh {
        TextField("משתמש@שרת", text: $c.sshTarget).environment(\.layoutDirection, .leftToRight)
        Hint("קלוד קוד שמותקן ומחובר בשרת שלך. הכניסה לשרת היא במפתח שכבר מוגדר במק הזה.")
      }
      if c.brain == .api {
        SecureField(Config.secret("anthropic").isEmpty ? "מפתח API" : "המפתח שמור. אפשר להחליף", text: $anthropic).fromRight()
        HStack(spacing: 14) {
          Hint("המפתח נשמר בצרור המפתחות של המק הזה.")
          SwiftUI.Link("יצירת מפתח", destination: URL(string: "https://platform.claude.com/settings/keys")!).font(.callout)
        }
      }
      if c.brain == .ssh || c.brain == .api {
        HStack {
          Button("שמירה וחיבור") {
            if !anthropic.isEmpty {
              Config.setSecret("anthropic", anthropic)
              anthropic = ""
            }
            k.connect()
          }.buttonStyle(.borderedProminent).tint(Color.coral)
          Text(verbatim: k.trouble ?? "מחובר").foregroundStyle(.secondary)
        }
      } else if c.brain == .local {
        if k.trouble == Local.waits {
          HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("טוענים את המודל לזיכרון")
          }
        } else if let t = k.trouble, Local.shared.stand == .ready, !Conductor.waits.contains(t) {
          mend(t)
        }
      } else if let t = k.trouble, c.brain == .bridge || c.brain == .cli && cli.stand == .ready {
        mend(t)
      }
      if step == 0, c.brain != .app { deeper }
    }
  }
  /// The way out that fits the reason.
  private func mend(_ t: String) -> some View {
    HStack(alignment: .firstTextBaseline) {
      if c.brain == .cli, t.hasPrefix(Why.signedOut) {
        Button("כניסה לחשבון Claude") { cli.enter() }
      } else if c.brain == .cli, t.hasPrefix(Why.outdated) {
        Button("עדכון קלוד קוד") { cli.renew() }
      } else {
        Button("חיבור מחדש") { k.connect() }
      }
      Text(verbatim: t).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }
  private var deeper: some View {
    DisclosureGroup(c.brain == .local ? "עומק חשיבה" : "מודל ועומק חשיבה") {
      VStack(alignment: .leading, spacing: 11) {
        if c.brain != .local {
          Picker("מודל", selection: $c.model) {
            Text("Opus 5.6").tag("claude-opus-5-6")
            Text("Sonnet 5.6").tag("claude-sonnet-5-6")
            Text("Haiku 5.5").tag("claude-haiku-5-5")
          }
          Picker("מודל לעוזרים ברקע", selection: $c.helper) {
            Text("Opus 5.6").tag("claude-opus-5-6")
            Text("Sonnet 5.6").tag("claude-sonnet-5-6")
          }
        }
        Picker("עומק חשיבה", selection: $c.effort) {
          Text("מהיר").tag("low")
          Text("מאוזן").tag("medium")
          Text("יסודי").tag("high")
        }
      }.padding(.top, 8).onChange(of: [c.model, c.helper, c.effort]) { k.connect() }
    }
  }
  private var voice: some View {
    Card(title: "קול ושיחה") {
      Picker("קול", selection: $c.voice) {
        Text("בלי קול, רק כתב").tag("off")
        Text("מרין").tag("marin")
        Text("סידר").tag("cedar")
        Text("קורל").tag("coral")
        Text("אש").tag("ash")
        Text("קול המערכת, בלי אינטרנט").tag("system")
      }.onChange(of: c.voice) { a, b in
        k.mouth.hush()
        if a == "off", b != "off" { k.mouth.warm() }
      }
      if !c.quiet, c.voice != "system" {
        HStack {
          SecureField(Config.secret("openai").isEmpty ? "מפתח OpenAI לקול" : "מפתח OpenAI שמור. אפשר להחליף", text: $openai).fromRight()
          Button("שמירה") {
            Config.setSecret("openai", openai)
            openai = ""
            k.mouth.say("זה הקול החדש שלי.", trying: true)
          }.disabled(openai.isEmpty)
        }
        Hint(
          "הקול הזה נוצר בבינה מלאכותית של OpenAI, בתשלום לפי שימוש למפתח שלך."
            + (Config.secret("openai").isEmpty ? " בלי מפתח, קלודי מדבר בקול של המק." : ""))
        if let w = k.hoarse, !Config.secret("openai").isEmpty {
          Text(verbatim: w).foregroundStyle(Color.coral).fixedSize(horizontal: false, vertical: true)
        }
      }
      if !c.quiet { LabeledContent("קצב דיבור") { Slider(value: $c.speed, in: 0.8...2) } }
      if !deaf { LabeledContent("ממשיך להקשיב \(Int(c.linger)) שניות") { Slider(value: $c.linger, in: 3...20, step: 1) } }
      if !c.quiet { Button("השמעת דוגמה") { k.mouth.say("היי, אני קלודי. מה עושים?", trying: true) } }
      if deaf { reads("כדי לדבר עם קלודי בעברית צריך macOS 27.", "המק הזה לא מזהה דיבור בעברית, ולכן כותבים לקלודי.") }
    }
  }
  private var looks: some View {
    Card(title: "מראה והתנהגות") {
      TextField("איך לקרוא לך", text: $c.userName).fromRight()
      LabeledContent("גודל") { Slider(value: $c.size, in: 80...260) { _ in k.stage?.resize() } }
      Toggle("להציג תמלול", isOn: $c.captions)
      Toggle("לשאול לפני שליחה, מחיקה או תשלום שלא ביקשתי", isOn: $c.askBeforeRisky)
      Toggle("ללמוד איך אני עובד מתוך ההיסטוריה של כרום (נשאר במחשב)", isOn: $c.history).onChange(of: c.history, initial: true) { _, v in
        sees = !v || Know.readable
      }
      if !sees {
        HStack(alignment: .firstTextBaseline) {
          Hint("המק עדיין חוסם את ההיסטוריה. כדי לאפשר, נותנים ל-\(Place.name) גישה מלאה לכונן.")
          Button("פתיחת ההגדרה") {
            asked = true
            Perms.askDisk()
          }
        }
      }
      if own { Toggle("להפעיל אותי מרחוק, מהטלפון וממערכות אחרות", isOn: $c.remote) }
      Toggle("להפעיל עם הדלקת המחשב", isOn: $login).onChange(of: login) { _, v in
        try? v ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
      }
      VersionLine()
    }
  }
  private var foot: some View {
    VStack(alignment: .leading, spacing: 10) {
      Hint(
        deaf
          ? "כדי לכתוב: לחיצה על קלודי, או ⌃⌥רווח. כדי לעצור: Esc."
          : "כדי לעצור: Esc, או להגיד ״עצור״. ⌃⌥רווח מתחיל שיחה בלי לקרוא בשם. אפשר גם לכתוב, מהתפריט של קלודי.")
      HStack(spacing: 14) {
        SwiftUI.Link("נבנה בבוטומט", destination: URL(string: "https://botomat.co.il/?utm_source=claudi&utm_medium=mac")!)
        SwiftUI.Link("קוד פתוח בגיטהאב", destination: URL(string: "https://github.com/neriyabudraham/claudi")!)
        SwiftUI.Link("פרטיות", destination: URL(string: "https://claudi.botomat.co.il/privacy")!)
        SwiftUI.Link("נגישות", destination: URL(string: "https://claudi.botomat.co.il/accessibility")!)
      }.font(.callout)
      Hint("פרויקט עצמאי, לא קשור ל-Anthropic ולא מאושר על ידה.")
    }
  }
}
