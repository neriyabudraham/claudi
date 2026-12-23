import AVFoundation
// App: menu bar, hotkeys, settings window, permissions.
import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import ServiceManagement
import SwiftUI

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
  static var shared: App?
  private var item: NSStatusItem!, win: NSWindow?, hot: EventHotKeyRef?
  func applicationDidFinishLaunching(_ n: Notification) {
    App.shared = self
    NSApp.setActivationPolicy(.accessory)
    let c = Conductor.shared
    c.stage = Stage()
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.setAccessibilityLabel("קלודי")
    let m = NSMenu()
    m.delegate = self
    item.menu = m
    menuIcon(.asleep)
    c.stage!.view.onTap = { c.tap() }
    c.stage!.view.menuMaker = {
      let m = NSMenu()
      self.fill(m)
      return m
    }
    Task.detached(priority: .utility) {
      Quick.scan()
      while true {
        Know.learn()
        try? await Task.sleep(for: .seconds(6 * 3600))
      }
    }
    c.start()
    if Fall.times > 0 { c.back() }
    keys()
    log("permissions: microphone \(Perms.mic) accessibility \(Perms.hands) screen \(Perms.eyes), voice \(Config.shared.voice)")
    if !UserDefaults.standard.bool(forKey: "welcomed") || !Perms.all { settings() }
  }
  private func keys() {
    NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { e in
      if e.keyCode == 53, e.cgEvent?.getIntegerValueField(.eventSourceUserData) != Hands.tag,
        Conductor.shared.busy || Crew.shared.active || Conductor.shared.mouth.speaking
      {
        Conductor.shared.stop()
      }
    }
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, _, _ in
        DispatchQueue.main.async { Conductor.shared.tap() }
        return noErr
      }, 1, &spec, nil, nil)
    RegisterEventHotKey(
      UInt32(kVK_Space), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x434C_4449, id: 1), GetApplicationEventTarget(), 0, &hot)
  }
  func menuIcon(_ m: Mood) {
    let s = !Conductor.shared.listening ? "mic.slash" : m == .asleep ? "sun.min" : m == .trouble ? "exclamationmark.circle" : "sun.max.fill"
    let i = NSImage(systemSymbolName: s, accessibilityDescription: "קלודי")
    if item?.button?.image?.name() != i?.name() || true { item?.button?.image = i }
  }
  func menuNeedsUpdate(_ m: NSMenu) {
    m.removeAllItems()
    fill(m)
  }
  private func fill(_ m: NSMenu) {
    m.userInterfaceLayoutDirection = .rightToLeft
    let c = Conductor.shared
    let s = NSMenuItem(title: c.hearing ?? c.trouble ?? (c.awake ? "מקשיב לך" : "מחכה ל״היי קלודי״"), action: nil, keyEquivalent: "")
    s.isEnabled = false
    m.addItem(s)
    m.addItem(.separator())
    func add(_ t: String, _ k: String = "", _ a: Selector) {
      let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
      i.target = self
      m.addItem(i)
    }
    add(c.busy ? "עצור" : c.awake ? "שחרר" : "דבר עם קלודי   ⌃⌥רווח", "", #selector(tap))
    add(c.listening ? "כבה האזנה" : "הפעל האזנה", "", #selector(mic))
    m.addItem(.separator())
    add("הגדרות…", ",", #selector(settings))
    add("יציאה", "q", #selector(quit))
  }
  @objc func tap() { Conductor.shared.tap() }
  @objc func mic() { Conductor.shared.setListening(!Conductor.shared.listening) }
  @objc func quit() { NSApp.terminate(nil) }
  func applicationWillTerminate(_ n: Notification) { Fall.over() }
  @objc func settings() {
    if win == nil {
      let w = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 520, height: 640), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
        backing: .buffered, defer: false)
      w.title = "קלודי"
      w.titlebarAppearsTransparent = true
      w.isReleasedWhenClosed = false
      w.contentView = NSHostingView(rootView: SettingsView())
      w.center()
      win = w
    }
    NSApp.activate(ignoringOtherApps: true)
    win?.makeKeyAndOrderFront(nil)
  }
}

enum Perms {
  static var mic: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
  static var hands: Bool { AXIsProcessTrusted() }
  static var eyes: Bool { CGPreflightScreenCaptureAccess() }
  static var all: Bool { mic && hands && eyes }
  static func askEyes() {  // a real capture request puts Claudi in the list first; the pane opens after it, already up to date
    if CGRequestScreenCaptureAccess() { return }
    Task.detached {
      _ = await limited(1.5) { try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) }
      await MainActor.run { if !eyes { pane("ScreenCapture") } }
    }
  }
  static func pane(_ p: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(p)")!) }
}

struct SettingsView: View {
  @ObservedObject var c = Config.shared
  @ObservedObject var k = Conductor.shared
  @State private var mic = Perms.mic
  @State private var hands = Perms.hands
  @State private var eyes = Perms.eyes
  @State private var openai = ""
  @State private var anthropic = ""
  @State private var login = SMAppService.mainApp.status == .enabled
  private let own = Config.shared.bridged  // a relay of their own: shown only to someone who set one up
  @State private var typed = ""
  @State private var sees = true  // Chrome's history can be read
  @State private var face = Character3D.snapshot(.listening, 240)
  private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
  private let coral = Color(red: 0.70, green: 0.29, blue: 0.18)
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        HStack(spacing: 14) {
          Image(nsImage: face).resizable().frame(width: 92, height: 92).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 4) {
            Text("קלודי").font(.system(size: 28, weight: .bold))
            Text(k.hearing ?? k.trouble ?? "אומרים ״היי קלודי״ ומדברים.").foregroundStyle(.secondary)
          }
        }
        if !(mic && hands && eyes) {
          card("שלוש הרשאות") {
            perm("מיקרופון", "לשמוע אותך. התמלול נעשה במחשב הזה.", mic) {
              AVCaptureDevice.requestAccess(for: .audio) { _ in
                DispatchQueue.main.async { if !Perms.mic { Perms.pane("Microphone") } else { Task { await k.ears.start() } } }
              }
            }
            perm("נגישות", "להזיז את העכבר ולהקליד.", hands) {
              AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            }
            perm(
              "הקלטת מסך",
              "לראות את המסך. ברשימה מדליקים את Claudi. ‏Claude היא אפליקציה אחרת. לא מופיע? מוסיפים בלחצן + מתוך Applications שבתיקיית הבית.", eyes
            ) { Perms.askEyes() }
          }
        }
        card("החיבור לקלוד") {
          Picker("חיבור", selection: $c.brain) { ForEach(BrainKind.allCases.filter { $0 != .bridge || own }) { Text($0.title).tag($0) } }
          if c.brain == .ssh { TextField("משתמש@שרת", text: $c.sshTarget).environment(\.layoutDirection, .leftToRight) }
          if c.brain == .api { SecureField(Config.secret("anthropic").isEmpty ? "מפתח API" : "המפתח שמור. אפשר להחליף", text: $anthropic) }
          Picker("מודל", selection: $c.model) {
            Text("Opus 5.6").tag("claude-opus-5-6")
            Text("Sonnet 5.6").tag("claude-sonnet-5-6")
            Text("Haiku 5.5").tag("claude-haiku-5-5")
          }
          Picker("מודל לעוזרים ברקע", selection: $c.helper) {
            Text("Opus 5.6").tag("claude-opus-5-6")
            Text("Sonnet 5.6").tag("claude-sonnet-5-6")
          }
          Picker("עומק חשיבה", selection: $c.effort) {
            Text("מהיר").tag("low")
            Text("מאוזן").tag("medium")
            Text("יסודי").tag("high")
          }
          HStack {
            Button("שמירה וחיבור") {
              if !anthropic.isEmpty {
                Config.setSecret("anthropic", anthropic)
                anthropic = ""
              }
              k.connect()
            }.buttonStyle(.borderedProminent).tint(coral)
            Text(k.trouble ?? "מחובר").foregroundStyle(.secondary)
          }
        }
        card("קול ושיחה") {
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
              SecureField(Config.secret("openai").isEmpty ? "מפתח OpenAI לקול" : "מפתח OpenAI שמור. אפשר להחליף", text: $openai)
              Button("שמירה") {
                Config.setSecret("openai", openai)
                openai = ""
              }.disabled(openai.isEmpty)
            }
          }
          if !c.quiet { LabeledContent("קצב דיבור") { Slider(value: $c.speed, in: 0.8...2) } }
          LabeledContent("ממשיך להקשיב \(Int(c.linger)) שניות") { Slider(value: $c.linger, in: 3...20, step: 1) }
          if !c.quiet { Button("השמעת דוגמה") { k.mouth.say("היי, אני קלודי. מה עושים?") } }
        }
        card("מראה והתנהגות") {
          TextField("איך לקרוא לך", text: $c.userName)
          LabeledContent("גודל") { Slider(value: $c.size, in: 80...260) { _ in k.stage?.resize() } }
          Toggle("להציג תמלול", isOn: $c.captions)
          Toggle("לשאול לפני שליחה, מחיקה ותשלום", isOn: $c.askBeforeRisky)
          Toggle("לעבוד בתוך דפים בכרום, בלי העכבר", isOn: $c.inside)
          Toggle("ללמוד איך אני עובד מתוך ההיסטוריה של כרום (נשאר במחשב)", isOn: $c.history).onChange(of: c.history, initial: true) { _, v in
            sees = !v || Know.readable
          }
          if !sees {
            HStack(alignment: .firstTextBaseline) {
              Text("המק עדיין חוסם את ההיסטוריה. כדי לאפשר, צריך להפעיל את קלודי תחת ״גישה מלאה לדיסק״.").font(.callout).foregroundStyle(.secondary)
              Button("פתיחת ההגדרה") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
              }
            }
          }
          if own { Toggle("להפעיל אותי מרחוק, מהטלפון וממערכות אחרות", isOn: $c.remote) }
          Toggle("להפעיל עם הדלקת המחשב", isOn: $login).onChange(of: login) { _, v in
            try? v ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
          }
        }
        card("אפשר גם בכתב") {
          TextField("כתוב לקלודי ולחץ אנטר", text: $typed).onSubmit {
            if !typed.isEmpty {
              k.typed(typed)
              typed = ""
            }
          }
        }
        Text("כדי לעצור מיד: Esc, או להגיד \"עצור\". ⌃⌥רווח מתחיל שיחה בלי לקרוא בשם.").font(.callout).foregroundStyle(.secondary)
        HStack(spacing: 14) {
          Link("נבנה בבוטומט", destination: URL(string: "https://botomat.co.il/?utm_source=claudi&utm_medium=mac")!)
          Link("קוד פתוח בגיטהאב", destination: URL(string: "https://github.com/neriyabudraham/claudi")!)
          Text("פרויקט עצמאי, לא של Anthropic").foregroundStyle(.secondary)
        }.font(.callout)
      }.padding(24).padding(.top, 14)
    }
    .environment(\.layoutDirection, .rightToLeft).environment(\.locale, Locale(identifier: "he")).frame(minWidth: 520, minHeight: 560)
    .onAppear { UserDefaults.standard.set(true, forKey: "welcomed") }.onReceive(tick) { _ in
      mic = Perms.mic
      hands = Perms.hands
      eyes = Perms.eyes
      if !sees, Know.readable {
        sees = true
        Task.detached(priority: .utility) { Know.learn() }
      }
    }
  }
  private func card<V: View>(_ t: String, @ViewBuilder _ v: () -> V) -> some View {
    VStack(alignment: .leading, spacing: 11) {
      Text(t).font(.headline).accessibilityAddTraits(.isHeader)
      v()
    }.frame(maxWidth: .infinity, alignment: .leading).padding(16).background(
      RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
  }
  private func perm(_ t: String, _ why: String, _ ok: Bool, _ go: @escaping () -> Void) -> some View {
    HStack {
      Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? .green : .secondary).accessibilityLabel(ok ? "אושר" : "חסר")
      VStack(alignment: .leading) {
        Text(t)
        Text(why).font(.callout).foregroundStyle(.secondary)
      }
      Spacer()
      if !ok { Button("אישור", action: go).accessibilityLabel("אישור \(t)") }
    }
  }
}
