// App: the menu bar, the hotkey, the window.
import AppKit
import Carbon.HIToolbox
import SwiftUI

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
  static var shared: App?
  static var welcomed: Bool {
    get { UserDefaults.standard.bool(forKey: "welcomed") }
    set { UserDefaults.standard.set(newValue, forKey: "welcomed") }
  }  // the first steps are behind them
  private var item: NSStatusItem?, hot: EventHotKeyRef?, esc: Any?
  private(set) var window: NSWindow?

  func applicationDidFinishLaunching(_ n: Notification) {
    App.shared = self
    NSApp.mainMenu = Self.edit()
    if Place.wrong {
      NSApp.setActivationPolicy(.regular)
      settings()
      return
    }
    NSApp.setActivationPolicy(.accessory)
    if Config.shared.bridged { App.welcomed = true }  // set up by hand long ago: no first steps
    let c = Conductor.shared
    let stage = Stage()
    c.stage = stage
    ClaudeApp.shared.follow()
    let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let m = NSMenu()
    m.delegate = self
    i.menu = m
    i.button?.setAccessibilityLabel("קלודי")
    item = i
    menuIcon(.asleep)
    stage.view.onTap = { c.tap() }
    stage.view.menuMaker = {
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
    c.start(mic: App.welcomed || Perms.mic)
    if Fall.times > 0 { c.back() }
    keys()
    log("permissions: microphone \(Perms.mic) accessibility \(Perms.hands) screen \(Perms.eyes), voice \(Config.shared.voice)")
    Shared.shared.sync()
    Update.shared.start()
    MacLinks.start()
    let new = !App.welcomed
    if new { settings() }
    Task { @MainActor in
      await Ears.check()
      if !new, !Perms.all { self.settings() }
    }
  }
  private func keys() {
    trusted()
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
  func trusted() {  // Esc stops everything. macOS passes keys on only to a listener that was added after the permission
    if let esc { NSEvent.removeMonitor(esc) }
    esc = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { e in
      if e.keyCode == 53, e.cgEvent?.getIntegerValueField(.eventSourceUserData) != Hands.tag,
        Conductor.shared.busy || Crew.shared.active || Conductor.shared.mouth.speaking
      {
        Conductor.shared.stop()
      }
    }
  }
  static func edit() -> NSMenu {  // never seen, but without it ⌘C and ⌘V do nothing in the fields
    let bar = NSMenu()
    for (name, rows) in [
      ("קלודי", [("יציאה", "q", #selector(NSApplication.terminate(_:)))]),
      (
        "עריכה",
        [
          ("ביטול הפעולה", "z", Selector(("undo:"))), ("ביצוע מחדש", "Z", Selector(("redo:"))), ("גזירה", "x", #selector(NSText.cut(_:))),
          ("העתקה", "c", #selector(NSText.copy(_:))), ("הדבקה", "v", #selector(NSText.paste(_:))),
          ("בחירת הכול", "a", #selector(NSText.selectAll(_:))), ("סגירת החלון", "w", #selector(NSWindow.performClose(_:))),
        ]
      ),
    ] as [(String, [(String, String, Selector)])] {
      let top = NSMenuItem(title: name, action: nil, keyEquivalent: "")
      let m = NSMenu(title: name)
      top.submenu = m
      bar.addItem(top)
      for (t, k, a) in rows { m.addItem(withTitle: t, action: a, keyEquivalent: k) }
    }
    return bar
  }
  func menuIcon(_ m: Mood) {
    let s = !Conductor.shared.listening ? "mic.slash" : m == .asleep ? "sun.min" : m == .trouble ? "exclamationmark.circle" : "sun.max.fill"
    item?.button?.image = NSImage(systemSymbolName: s, accessibilityDescription: "קלודי")
  }
  func menuNeedsUpdate(_ m: NSMenu) {
    m.removeAllItems()
    fill(m)
  }
  private func fill(_ m: NSMenu) {
    m.userInterfaceLayoutDirection = .rightToLeft
    let c = Conductor.shared
    let s = NSMenuItem(title: c.hearing ?? c.trouble.map(Why.short) ?? (c.awake ? "מקשיב לך" : "מחכה ל״היי קלודי״"), action: nil, keyEquivalent: "")
    s.isEnabled = false
    m.addItem(s)
    m.addItem(.separator())
    func add(_ t: String, _ k: String = "", _ a: Selector) {
      let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
      i.target = self
      m.addItem(i)
    }
    if c.busy || c.hears { add(c.busy ? "עצירה" : c.awake ? "סיום השיחה" : "לדבר עם קלודי   ⌃⌥רווח", "", #selector(tap)) }
    add(c.hears ? "לכתוב לקלודי…" : "לכתוב לקלודי   ⌃⌥רווח", "", #selector(write))
    if !Ears.deaf { add(c.listening ? "כיבוי ההאזנה" : "הפעלת ההאזנה", "", #selector(mic)) }
    m.addItem(.separator())
    if Update.shared.busy {
      add("מתעדכן…", "", #selector(settings))
    } else if let n = Update.shared.next {
      add("עדכון לגרסה \u{2066}\(n.version)\u{2069}", "", #selector(update))
    } else {
      add("בדיקת עדכון", "", #selector(update))
    }
    add("הגדרות…", ",", #selector(settings))
    add("יציאה", "q", #selector(quit))
  }
  @objc func tap() { Conductor.shared.tap() }
  @objc func write() { Pen.shared.show() }
  @objc func mic() { Conductor.shared.setListening(!Conductor.shared.listening) }
  @objc func update() {
    let known = Update.shared.next != nil
    Task { @MainActor in Conductor.shared.notice(await Update.shared.asked(go: known)) }
  }
  @objc func quit() { NSApp.terminate(nil) }
  func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { Place.wrong }
  func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows v: Bool) -> Bool {
    settings()
    return false
  }  // opened again from Applications: they look for a window
  func applicationWillTerminate(_ n: Notification) {
    if !Place.wrong { Shared.shared.flush() }
    Runs.shared.stopAll()
    Links.shared.rest()
    Fall.over()
  }
  static func room<V: View>(_ v: V, _ w: CGFloat, _ h: CGFloat) -> NSWindow {
    let r = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    r.title = "קלודי"
    r.titleVisibility = .hidden
    r.titlebarAppearsTransparent = true
    r.isReleasedWhenClosed = false
    r.contentView = NSHostingView(rootView: v)
    return r
  }
  func open(page p: Page) {
    if window == nil, !Place.wrong {
      let w = Self.room(SettingsView(page: p), 520, 700)
      w.center()
      window = w
    } else {
      Toolbox.now.go.send(p)
    }
    settings()
  }
  @objc func settings() {
    if window == nil {
      let w = Place.wrong ? Self.room(PlaceView(), 440, 400) : Self.room(SettingsView(), 520, 700)
      w.center()
      window = w
    }
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
    if !Place.wrong { Shared.shared.sync() }
  }
}
