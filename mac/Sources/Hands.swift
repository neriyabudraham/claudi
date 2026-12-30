// Hands: eyes and hands on the Mac. Accessibility tree + screenshots to see, real (animated) mouse and keyboard to act.
import AppKit
import ApplicationServices
import ScreenCaptureKit

struct ToolOut {
  var text: String
  var jpeg: Data? = nil
  var isError = false
}
struct Stopped: Error {}
struct Said: Error {}  // they said something new while Claudi was only waiting

@_silgen_name("_AXUIElementGetWindow") func _AXUIElementGetWindow(_ e: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

final class Hands {
  static let shared = Hands()
  static let tag: Int64 = 0xC1A0D1  // marks our own events, so their mouse/keyboard is never confused with ours
  let src: CGEventSource? = {
    let s = CGEventSource(stateID: .hidSystemState)
    s?.localEventsSuppressionInterval = 0
    return s
  }()
  var refs: [String: AXUIElement] = [:], names: [String: String] = [:], lastTree = "", head = "", rows: [Screen.Row] = [], notes: [String] = [],
    hurried = false, pageLines: Range<Int>?, mine: [Web.Mine] = []  // mine = the browser tabs Claudi works in
  var stale = false  // the screen has moved since the last reading: a wording is looked up on the new one
  var aimed: (CGPoint, AXUIElement?, String)?  // found a moment ago for the safety check: the next step uses it as is
  private var clip: Clip?  // their clipboard, on its way back
  var shotRect = CGRect.zero, shotSize = CGSize(width: 1, height: 1)
  var tuned = Set<pid_t>()
  let lock = NSLock()
  private var stopFlag = false, stopAt = Date.distantPast, turns = 0, toldAt = Date.distantPast
  var onCursor: ((Bool) -> Void)?  // true while the hand is moving

  func stop() {
    lock.withLock {
      stopFlag = true
      stopAt = Date()
    }
  }
  var sinceStop: Double { Date().timeIntervalSince(lock.withLock { stopAt }) }
  func arm() { lock.withLock { stopFlag = false } }
  func told() {
    lock.withLock {
      turns += 1
      toldAt = Date()
    }
  }  // their new sentence has reached Claude Code, which hands it over when the running tool ends
  var turn: Int { lock.withLock { turns } }  // goes up with every sentence they say
  var sinceTold: Double { Date().timeIntervalSince(lock.withLock { toldAt }) }
  var stopped: Bool { lock.withLock { stopFlag } }
  var glided = 0.0
  var busy: Bool { CACurrentMediaTime() - glided < 0.4 }  // our cursor is moving: let clicks pass through Claudi's own body
  func check() throws { if lock.withLock({ stopFlag }) { throw Stopped() } }
  func pause(_ s: Double, turn now: Int? = nil) throws {
    let end = Date().addingTimeInterval(s)
    while Date() < end {
      try check()
      if let now, turn != now { throw Said() }
      usleep(8000)
    }
  }

  // MARK: accessibility helpers
  func attr(_ e: AXUIElement, _ a: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
  }
  func els(_ e: AXUIElement, _ a: String) -> [AXUIElement] { (attr(e, a) as? [AXUIElement]) ?? [] }
  func el(_ v: AnyObject?) -> AXUIElement? {
    guard let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
  }
  struct Node {
    var role = "", sub = "", title = "", value = "", frame = CGRect.null, enabled = true, focused = false, selected = false
    var kids: [AXUIElement] = []
  }
  static let keys =
    [
      kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXPositionAttribute, kAXSizeAttribute,
      kAXEnabledAttribute, kAXFocusedAttribute, kAXChildrenAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute, kAXSelectedAttribute,
    ] as [String]
  func read(_ e: AXUIElement) -> Node {  // every attribute in one round trip
    var out: CFArray?
    var n = Node()
    guard AXUIElementCopyMultipleAttributeValues(e, Self.keys as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &out) == .success,
      let v = out as? [AnyObject], v.count == Self.keys.count
    else { return n }
    func s(_ i: Int) -> String { (v[i] as? String) ?? "" }
    n.role = s(0)
    n.sub = s(1)
    n.title = [s(2), s(3), s(10), s(11)].first { !$0.isEmpty } ?? ""
    if let t = v[4] as? String { n.value = t } else if let t = v[4] as? NSNumber { n.value = t.stringValue }
    var p = CGPoint.zero
    var z = CGSize.zero
    if CFGetTypeID(v[5]) == AXValueGetTypeID(), CFGetTypeID(v[6]) == AXValueGetTypeID(), AXValueGetValue(v[5] as! AXValue, .cgPoint, &p),
      AXValueGetValue(v[6] as! AXValue, .cgSize, &z)
    {
      n.frame = CGRect(origin: p, size: z)
    }
    n.enabled = (v[7] as? Bool) ?? true
    n.focused = (v[8] as? Bool) ?? false
    n.kids = (v[9] as? [AXUIElement]) ?? []
    n.selected = (v[12] as? Bool) ?? false
    return n
  }
  func clean(_ s: String, _ n: Int = 90) -> String {
    let t = String(
      String.UnicodeScalarView(s.unicodeScalars.filter { ![0x200E, 0x200F, 0x2068, 0x2069, 0x202A, 0x202B, 0x202C].contains($0.value) })
    ).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
    return t.count > n ? String(t.prefix(n)) + "…" : t
  }
  func app(_ pid: pid_t) -> AXUIElement {
    let a = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(a, 1.2)
    if lock.withLock({ tuned.insert(pid).inserted }) {  // Chrome and Electron expose their page only when asked
      AXUIElementSetAttributeValue(a, "AXManualAccessibility" as CFString, kCFBooleanTrue)
      let b = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
      if b.contains("Chrome") || b.contains("edgemac") || b.contains("Brave") {
        AXUIElementSetAttributeValue(a, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        usleep(250_000)
      }
    }
    return a
  }
  func front() -> NSRunningApplication? {
    let sys = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(sys, 0.4)
    if let f = el(attr(sys, kAXFocusedApplicationAttribute)) {
      var p: pid_t = 0
      AXUIElementGetPid(f, &p)
      if p != getpid(), let a = NSRunningApplication(processIdentifier: p) { return a }
    }
    // Accessibility does not always say, and what the workspace remembers can be late. The app of the topmost window, when it is the active one, is the one in front.
    let known = NSWorkspace.shared.frontmostApplication
    if let top = Self.topmost(), top != known?.processIdentifier, let a = NSRunningApplication(processIdentifier: top), a.isActive { return a }
    return known
  }
  /// Whose ordinary window is above all the others.
  static func topmost() -> pid_t? {
    let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    for w in all {
      guard (w[kCGWindowLayer as String] as? Int) == 0, let p = w[kCGWindowOwnerPID as String] as? Int, pid_t(p) != getpid() else { continue }
      return pid_t(p)
    }
    return nil
  }
  func window(_ a: AXUIElement) -> AXUIElement? {
    el(attr(a, kAXFocusedWindowAttribute)) ?? el(attr(a, kAXMainWindowAttribute)) ?? els(a, kAXWindowsAttribute).first
  }

  func context() -> String {  // one cheap line sent with every sentence
    guard let f = front() else { return "" }
    let w = window(AXUIElementCreateApplication(f.processIdentifier))
    let t = w.flatMap { attr($0, kAXTitleAttribute) as? String } ?? ""
    var s = "front app: \(f.localizedName ?? "?"), window: \(caption(t, 70))"
    guard isBrowser(f), let w else { return s }
    if let p = page(w), !Web.blank(p) { s += ", page: " + clean(String(Web.flat(p).prefix { $0 != "?" }), 120) }  // no query: it may hold tokens
    let more = windows(false).filter { !CFEqual($0.win, w) }.prefix(5).map { caption($0.title, 26) }
    if !more.isEmpty { s += ", other windows: " + more.joined(separator: " | ") }
    let l = tabs(w)
    if l.count < 2 { return s }
    var names: [String] = []
    for t in l.prefix(16) { names.append(clean(t.title, 26) + (t.on ? " (in front)" : my(t.e) != nil ? " (yours)" : "")) }
    s += ", tabs: " + names.joined(separator: " | ")
    return s
  }

  // MARK: look
  static let acts: Set<String> = [
    "AXButton", "AXLink", "AXTextField", "AXTextArea", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuItem", "AXMenuButton", "AXComboBox",
    "AXSlider", "AXTab", "AXDisclosureTriangle", "AXIncrementor", "AXCell", "AXSwitch", "AXMenuBarItem", "AXSearchField", "AXColorWell", "AXRow",
  ]
  let screen = Screen()
  var words: String { ([head] + rows.map(\.text)).joined(separator: "\n") }  // the screen without the numbers, to tell whether anything changed
  func tree(max: Int = 170) -> String {
    stale = false
    refs = [:]
    names = [:]
    rows = []
    notes = []
    head = ""
    hurried = false
    pageLines = nil
    lastTree = ""
    screen.begin()
    var pageAt: Int?
    guard AXIsProcessTrusted() else {
      return "Accessibility permission is missing; ask the user to allow Claudi in System Settings > Privacy & Security > Accessibility."
    }
    guard let f = front() else { return "no front app" }
    let a = app(f.processIdentifier)
    let deadline = Date().addingTimeInterval(1.6)
    var lines: [String] = []
    var n = 0
    var seen = Set<String>()
    let wins = els(a, kAXWindowsAttribute).prefix(6).map { caption((attr($0, kAXTitleAttribute) as? String) ?? "", 44) }.filter { !$0.isEmpty }
    head = "APP \(f.localizedName ?? "?")" + (wins.isEmpty ? "" : " | windows: " + wins.joined(separator: " ; "))
    lines.append(head)
    func add(_ e: AXUIElement, _ name: String, _ s: String) {
      let i = screen.id(e)
      if refs["\(i)"] != nil { return }
      n += 1
      refs["\(i)"] = e
      names["\(i)"] = name
      rows.append((i, s))
      lines.append("[\(i)] \(s)")
    }
    func note(_ s: String) {
      notes.append(s)
      lines.append(s)
    }
    func label(_ e: Node, _ depth: Int) -> String {  // a nameless button takes the text inside it
      if !e.title.isEmpty { return e.title }
      if depth > 2 { return "" }
      var parts: [String] = []
      for k in e.kids.prefix(6) {
        let c = read(k)
        let t = c.role == "AXStaticText" && !c.value.isEmpty ? c.value : label(c, depth + 1)
        if !t.isEmpty { parts.append(t) }
      }
      return parts.joined(separator: " ")
    }
    func walk(_ e: AXUIElement, _ clip: CGRect, _ depth: Int) {
      if n >= max || depth > 60 || Date() > deadline { return }
      let d = read(e)
      if d.role.isEmpty { return }
      let r = d.frame.isNull ? clip : d.frame
      let vis = r.intersection(clip)
      if !d.frame.isNull, r.width > 0, vis.isNull || vis.width < 2 || vis.height < 2 { return }
      var descend = true
      let web = d.role == "AXWebArea" && pageAt == nil
      if web { pageAt = lines.count }
      defer { if web { pageLines = pageAt!..<lines.count } }
      if Self.acts.contains(d.role), r.width > 1 {
        let name = clean(label(d, 0))
        let val = clean(d.value, 60)
        if !(name.isEmpty && val.isEmpty && ["AXCell", "AXRow"].contains(d.role)) {
          var s = "\(d.role.dropFirst(2)) \"\(name)\""
          if !val.isEmpty, val != name { s += " = \(val)" }
          if d.focused { s += " *focused*" }
          if d.selected { s += " (selected)" }
          if !d.enabled { s += " (disabled)" }
          add(e, name, s)
        }
        descend = ["AXCell", "AXRow", "AXTab", "AXComboBox", "AXLink"].contains(d.role) && d.kids.count > 1
      } else if ["AXStaticText", "AXHeading"].contains(d.role) {
        let t = clean(d.value.isEmpty ? d.title : d.value, 160)
        if t.count > 1, seen.insert(t).inserted { add(e, t, t) }
        descend = false
      }
      if descend { for k in d.kids { walk(k, vis.isNull ? clip : vis, depth + 1) } }
    }
    if let menu = els(a, kAXChildrenAttribute).first(where: { (attr($0, kAXRoleAttribute) as? String) == "AXMenu" }) { walk(menu, .infinite, 0) }
    if let w = window(a) { walk(w, read(w).frame.isNull ? .infinite : read(w).frame, 0) } else { note("(no window)") }
    hurried = Date() > deadline
    if n >= max || hurried { note("(list cut; scroll, or use an image, for the rest)") }
    if n < 6 { note("(few elements exposed; call look with image=true)") }
    lastTree = lines.joined(separator: "\n")
    return lastTree
  }

  func shot(peek: Bool = false) async -> (Data, String)? {  // peek: for eyes elsewhere; the coordinates Claude clicks by stay those of their own last picture
    guard let c = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else { return nil }
    var focus = CGEvent(source: nil)?.location ?? .zero
    if let f = front(), let w = window(AXUIElementCreateApplication(f.processIdentifier)) {
      let r = read(w).frame
      if !r.isNull { focus = CGPoint(x: r.midX, y: r.midY) }
    }
    guard let d = c.displays.first(where: { $0.frame.contains(focus) }) ?? c.displays.first else { return nil }
    let me = c.applications.filter { $0.processID == getpid() }
    let cfg = SCStreamConfiguration()
    let k = min(1, 1440 / CGFloat(d.width))
    cfg.width = Int(CGFloat(d.width) * k)
    cfg.height = Int(CGFloat(d.height) * k)
    cfg.showsCursor = true
    guard
      let img = try? await SCScreenshotManager.captureImage(
        contentFilter: SCContentFilter(display: d, excludingApplications: me, exceptingWindows: []), configuration: cfg)
    else { return nil }
    if !peek {
      shotRect = d.frame
      shotSize = CGSize(width: img.width, height: img.height)
    }
    guard let j = NSBitmapImageRep(cgImage: img).representation(using: .jpeg, properties: [.compressionFactor: 0.6]) else { return nil }
    return (j, "image \(img.width)x\(img.height); click with x,y in image pixels")
  }

  /// The same picture, the same size in pixels, in fewer bytes: another app has a limit on what a tool may answer. nil: it cannot be made to fit.
  static func small(_ d: Data, _ most: Int) -> Data? {
    if d.count <= most { return d }
    guard let b = NSBitmapImageRep(data: d) else { return nil }
    for q in [0.4, 0.25, 0.12] { if let s = b.representation(using: .jpeg, properties: [.compressionFactor: q]), s.count <= most { return s } }
    return nil
  }
  private func arrived() -> String {  // what they know about the site in front, the first time they get there
    guard let f = front(), isBrowser(f), let w = window(AXUIElementCreateApplication(f.processIdentifier)), let p = page(w), !Web.blank(p) else {
      return ""
    }
    return Know.arrive(p)
  }
  func look(image: Bool, whole: Bool = true) async -> ToolOut {
    async let s = image ? limited(4) { await self.shot() } : nil
    let raw = tree()
    let t = arrived() + (head.isEmpty ? raw : screen.tell(head, rows, notes, full: whole || hurried))
    let pic = await s  // a list cut by the clock says nothing about what is gone
    if image, pic == nil, let w = asking() {
      Conductor.note("המק מבקש אישור לצילום המסך. לחיצה על ״אישור״ בחלון ואני ממשיך.")
      return ToolOut(
        text: t
          + "\n(no image: macOS shows him a permission window, “\(w)”. Work from the list; if the image is a must, say in one sentence that the window waits for him)"
      )
    }
    if image, pic == nil {
      return ToolOut(
        text: t
          + (Perms.eyes
            ? "\n(the screenshot did not come back; work from the list)"
            : "\n(no image: Screen Recording permission is missing; the user can switch on Claudi in its settings window)"))
    }
    return ToolOut(text: t + (pic.map { "\n" + $0.1 } ?? ""), jpeg: pic?.0)
  }

  // MARK: mouse
  static var dry = false  // the self-checks: nothing is ever pressed or typed on their screen
  func post(_ e: CGEvent?) {
    if Self.dry { return }
    e?.setIntegerValueField(.eventSourceUserData, value: Self.tag)
    e?.post(tap: .cghidEventTap)
  }
  func mouse(_ t: CGEventType, _ p: CGPoint, _ b: CGMouseButton = .left, clicks: Int64 = 1) {
    let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: b)
    if t != .mouseMoved { e?.setIntegerValueField(.mouseEventClickState, value: clicks) }
    post(e)
  }
  func glide(_ to: CGPoint, drag: Bool = false) throws {  // short, smooth, slightly curved: visible but never slow
    if Pointer.now == .never { throw Pointer.needed("this step") }
    let from = CGEvent(source: nil)?.location ?? to
    let dist = hypot(to.x - from.x, to.y - from.y)
    if dist < 2 { return }
    onCursor?(true)
    defer { onCursor?(false) }
    let dur = min(0.15, 0.045 + 0.00011 * dist)
    let bend = min(38, dist * 0.07) * (to.x > from.x ? -1 : 1)
    let nx = -(to.y - from.y) / dist
    let ny = (to.x - from.x) / dist
    let t0 = CACurrentMediaTime()
    while true {
      try check()
      glided = CACurrentMediaTime()
      let u = min(1, (CACurrentMediaTime() - t0) / dur)
      let s = u * u * u * (u * (u * 6 - 15) + 10)
      let k = sin(.pi * s) * bend
      mouse(drag ? .leftMouseDragged : .mouseMoved, CGPoint(x: from.x + (to.x - from.x) * s + nx * k, y: from.y + (to.y - from.y) * s + ny * k))
      if u >= 1 { break }
      usleep(8000)
    }
  }
  /// A small circle and back to where it was, so they see that the mouse obeys. False: the Mac did not let it move.
  func wave() -> Bool {
    guard Perms.hands, !Self.dry, let at = CGEvent(source: nil)?.location else { return false }
    onCursor?(true)
    defer { onCursor?(false) }
    let r = 52.0
    let side: Double = at.x > 160 ? -1 : 1
    let t0 = CACurrentMediaTime()
    var far = 0.0
    while true {
      let u = min(1, (CACurrentMediaTime() - t0) / 0.9)
      let a = u * u * (3 - 2 * u) * 2 * Double.pi
      glided = CACurrentMediaTime()
      mouse(.mouseMoved, CGPoint(x: at.x + side * r * (1 - cos(a)), y: at.y + r * sin(a)))
      usleep(8000)
      if let now = CGEvent(source: nil)?.location { far = max(far, hypot(now.x - at.x, now.y - at.y)) }
      if u >= 1 { return far > r }
    }
  }
  /// The same press without the mouse: the control itself is told, and the pointer stays in its place.
  private func still(_ op: String, _ p: CGPoint, _ e: AXUIElement?, _ name: String) throws -> String {
    if Self.dry { return "\(op) \(name), without the mouse" }
    var at = e
    if at == nil { AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &at) }
    guard let first = at else { throw Pointer.needed(op) }
    let wanted = op == "right_click" ? ["AXShowMenu"] : op == "double_click" ? ["AXOpen"] : ["AXPress", "AXPick"]
    var x: AXUIElement? = first
    for _ in 0..<5 {
      guard let y = x, !["AXWindow", "AXWebArea", "AXApplication", "AXSheet"].contains(attr(y, kAXRoleAttribute) as? String ?? "") else { break }
      var list: CFArray?
      AXUIElementCopyActionNames(y, &list)
      let has = list as? [String] ?? []
      if let a = wanted.first(where: { has.contains($0) }) {
        let r = AXUIElementPerformAction(y, a as CFString)
        if r == .success || r == .cannotComplete { return "\(op) \(name), without the mouse" }
      }  // a menu that opened answers late
      x = el(attr(y, kAXParentAttribute))
    }
    if op == "click", put(first, kAXFocusedAttribute) || put(first, kAXSelectedAttribute) { return "chose \(name), without the mouse" }
    throw Pointer.needed(op == "click" ? "pressing \(name.isEmpty ? "that place" : "\"\(name)\"")" : op)
  }
  private func put(_ e: AXUIElement, _ a: String) -> Bool { AXUIElementSetAttributeValue(e, a as CFString, kCFBooleanTrue) == .success }
  func click(_ p: CGPoint, button: CGMouseButton = .left, count: Int = 1) throws {
    try glide(p)
    usleep(6000)
    let (d, u): (CGEventType, CGEventType) = button == .right ? (.rightMouseDown, .rightMouseUp) : (.leftMouseDown, .leftMouseUp)
    for i in 1...count {
      mouse(d, p, button, clicks: Int64(i))
      usleep(9000)
      mouse(u, p, button, clicks: Int64(i))
      usleep(i < count ? 28000 : 6000)
    }
  }

  static let codes: [String: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
    "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33,
    "i": 34, "p": 35, "return": 36, "enter": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47,
    "tab": 48, "space": 49, "`": 50, "delete": 51, "backspace": 51, "escape": 53, "esc": 53, "forwarddelete": 117, "home": 115, "end": 119,
    "pageup": 116, "pagedown": 121, "left": 123, "right": 124, "down": 125, "up": 126, "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96,
    "f11": 103, "f12": 111,
  ]
  func key(_ combo: String, ours: Bool = false) throws {
    try check()
    var fl = CGEventFlags()
    var k: CGKeyCode?
    for p in combo.lowercased().split(whereSeparator: { "+ ".contains($0) }).map(String.init) {
      switch p {
      case "cmd", "command", "meta": fl.insert(.maskCommand)
      case "shift": fl.insert(.maskShift)
      case "alt", "option", "opt": fl.insert(.maskAlternate)
      case "ctrl", "control": fl.insert(.maskControl)
      case "fn": fl.insert(.maskSecondaryFn)
      default: k = Self.codes[p]
      }
    }
    if !ours, fl.contains(.maskCommand), ["c", "x", "v"].contains(where: { combo.lowercased().hasSuffix($0) }) {
      clip?.back(wait: true)
      clip = nil
    }
    guard let k else { throw NSError(domain: "claudi", code: 1, userInfo: [NSLocalizedDescriptionKey: "unknown key \(combo)"]) }
    for down in [true, false] {
      let e = CGEvent(keyboardEventSource: src, virtualKey: k, keyDown: down)
      e?.flags = fl
      post(e)
      usleep(6000)
    }
  }
  func type(_ s: String) throws {
    if s.count > 60 || s.contains("\n") {  // long text: paste, then give them their clipboard back
      clip?.back(wait: true)
      let c = Clip(s)
      usleep(25000)
      try key("cmd+v", ours: true)
      clip = c
      DispatchQueue.global().asyncAfter(deadline: .now() + 0.7) { c.back() }
      return
    }
    for ch in s {
      try check()
      let u = Array(String(ch).utf16)
      for down in [true, false] {
        let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down)
        e?.flags = []
        e?.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u)
        post(e)
      }
      usleep(2600)
    }
  }

  final class Clip {  // what they had copied comes back a moment after the paste, unless they have copied something else by then
    private let l = NSLock(), due = Date().addingTimeInterval(0.45), mark: Int
    private var old: [NSPasteboardItem]?
    init(_ s: String) {
      let pb = NSPasteboard.general
      old = (pb.pasteboardItems ?? []).map { i in
        let n = NSPasteboardItem()
        for t in i.types { if let d = i.data(forType: t) { n.setData(d, forType: t) } }
        return n
      }
      pb.clearContents()
      pb.setString(s, forType: .string)
      mark = pb.changeCount
    }
    func back(wait: Bool = false) {
      l.withLock {
        guard let o = old else { return }
        old = nil
        let left = due.timeIntervalSinceNow
        if wait, left > 0 { usleep(UInt32(left * 1_000_000)) }
        let pb = NSPasteboard.general
        if pb.changeCount == mark {
          pb.clearContents()
          if !o.isEmpty { pb.writeObjects(o) }
        }
      }
    }
  }

  // MARK: act
  func find(_ q: String) -> (AXUIElement, String, Int)? {  // by visible text: exact first, then contains; buttons before plain text
    let t = q.lowercased()
    var best: (Int, String)?
    for r in rows {
      let id = "\(r.id)"
      let l = (names[id] ?? "").lowercased()
      if l.isEmpty { continue }  // in screen order: the first of two equals
      var s = l == t ? 100 : l.hasPrefix(t) ? 70 : (" " + l).contains(" " + t) ? 50 : l.contains(t) && t.count > 3 ? 40 : 0
      if s == 0 { continue }  // "שלח" is not in "נשלח"
      if let e = refs[id], Self.acts.contains((attr(e, kAXRoleAttribute) as? String) ?? "") { s += 25 }
      s -= min(20, l.count / 12)
      if best == nil || s > best!.0 { best = (s, id) }
    }
    return best.flatMap { b in refs[b.1].map { ($0, names[b.1] ?? "", b.0) } }
  }
  func target(_ st: [String: Any]) throws -> (CGPoint, AXUIElement?, String) {  // waits by itself for something that is still on its way
    if let a = aimed {
      aimed = nil
      return a
    }
    if Self.dry { return (.zero, nil, (st["text"] as? String) ?? "") }
    func fail(_ m: String) -> Error { NSError(domain: "claudi", code: 2, userInfo: [NSLocalizedDescriptionKey: m]) }
    func place(_ e: AXUIElement) -> CGPoint? {
      AXUIElementPerformAction(e, "AXScrollToVisible" as CFString)
      let f = read(e).frame
      return f.isNull || f.width <= 0 ? nil : CGPoint(x: f.midX, y: f.midY)
    }
    if let x = (st["x"] as? NSNumber)?.doubleValue, let y = (st["y"] as? NSNumber)?.doubleValue {
      guard shotRect.width > 0 else { throw fail("x,y needs a fresh look with image=true") }
      return (CGPoint(x: shotRect.minX + x * shotRect.width / shotSize.width, y: shotRect.minY + y * shotRect.height / shotSize.height), nil, "")
    }
    if let id = st["id"].map({ "\($0)" }) {
      guard let e = refs[id], let p = place(e) else { throw fail("element [\(id)] is gone; look again") }
      return (p, e, names[id] ?? "")
    }
    guard let q = st["text"] as? String, !q.isEmpty else { throw fail("say which element: id, text or x,y") }
    if !stale, let (e, n, _) = find(q), let p = place(e) { return (p, e, n) }
    let t0 = Date()
    let now = turn
    var last = ""
    var since = t0
    while true {
      try check()
      let seen = tree(max: 400)
      let t = Date()
      let busy = pulse().loading
      if seen != last {
        last = seen
        since = t
      }
      if let (e, n, sure) = find(q), sure >= 60 || !busy && t.timeIntervalSince(since) > 0.3, let p = place(e) { return (p, e, n) }  // a passing mention of the words is taken only when nothing better comes
      if t.timeIntervalSince(t0) > 7 || t.timeIntervalSince(since) > (busy ? 2.5 : 0.9) { throw fail("\"\(q)\" is not on the screen") }
      try pause(0.05, turn: now)
    }
  }
  func label(of st: [String: Any]) -> String {  // for the safety gate, before anything is pressed
    if let id = st["id"].map({ "\($0)" }) { return names[id] ?? "" }
    if let t = st["text"] as? String, st["do"] as? String != "type" { return t }
    if st["x"] != nil, let t = try? target(st) {
      var h: AXUIElement?
      AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(t.0.x), Float(t.0.y), &h)
      if let h {
        let n = read(h)
        return n.title.isEmpty ? n.value : n.title
      }
    }
    return ""
  }

  func step(_ st: [String: Any]) async throws -> String {
    try check()
    let op = (st["do"] as? String) ?? ""
    let s = (st["text"] as? String) ?? (st["value"] as? String) ?? ""
    switch op {
    case "open":
      let q = (st["app"] as? String) ?? (st["url"] as? String) ?? s
      if q.contains("://") || (q.contains(".") && !q.contains(" ") && !q.hasSuffix(".app")) {
        guard let u = URL(string: q.contains("://") ? q : "https://" + q), ["http", "https", "x-apple.systempreferences"].contains(u.scheme ?? "")
        else { return "bad url" }
        if u.scheme!.hasPrefix("http") {
          let r = try await visit(u, newTab: (st["new_tab"] as? Bool) == true)
          settle(2)
          return r
        }
        await MainActor.run { _ = NSWorkspace.shared.open(u) }
      } else {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-a", q]
        p.standardError = Pipe()
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw NSError(domain: "claudi", code: 3, userInfo: [NSLocalizedDescriptionKey: "no app named \(q)"]) }
      }
      func same(_ a: NSRunningApplication) -> Bool {
        [a.localizedName, a.bundleURL?.deletingPathExtension().lastPathComponent].contains { $0?.localizedCaseInsensitiveContains(q) == true }
      }
      var behind: NSRunningApplication?
      for i in 0..<80 {
        try pause(0.05)
        if let f = front(), window(AXUIElementCreateApplication(f.processIdentifier)) != nil, q.contains(".") || same(f) { break }
        if q.contains(".") {
          if i > 38 { break }
          continue
        }
        if i > 40, behind == nil { break }
        if i % 20 == 19, let a = NSWorkspace.shared.runningApplications.first(where: { $0.activationPolicy == .regular && same($0) }) {  // macOS may open an app behind the others, or without a window
          behind = a
          let e = AXUIElementCreateApplication(a.processIdentifier)
          if let w = window(e) {
            raise((a, e, w))
          } else {
            a.activate()
            if i == 39, let u = a.bundleURL {
              _ = try? await NSWorkspace.shared.openApplication(at: u, configuration: NSWorkspace.OpenConfiguration())
            }
          }
        }
      }
      if behind != nil, let f = front(), !same(f) { return "opened \(q), but \(f.localizedName ?? "another app") is still in front" }
      return "opened \(q)"
    case "search": return try await search(st)
    case "window": return try bring(s)
    case "click", "double_click", "right_click":
      let (p, e, name) = try target(st)
      if Pointer.now == .never { return try still(op, p, e, name) }
      if op == "click", let e {  // the hand goes there for real; the press itself uses accessibility when it can
        try glide(p)
        var hit: AXUIElement?
        AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &hit)
        var a: pid_t = 0
        var b: pid_t = 0
        AXUIElementGetPid(e, &a)
        if let hit { AXUIElementGetPid(hit, &b) }
        if a != b {
          return AXUIElementPerformAction(e, kAXPressAction as CFString) == .success
            ? "pressed \(name)" : "covered by another window; bring the app to the front first"
        }
      }
      try click(p, button: op == "right_click" ? .right : .left, count: op == "double_click" ? 2 : 1)
      return "\(op) \(name)"
    case "move":
      let (p, _, n) = try target(st)
      try glide(p)
      return "moved \(n)"
    case "drag":
      let (p, _, _) = try target(st)
      guard let to = st["to"] as? [String: Any] else { return "drag needs to" }
      let (q, _, _) = try target(to)
      try glide(p)
      mouse(.leftMouseDown, p)
      defer { mouse(.leftMouseUp, CGEvent(source: nil)?.location ?? q) }
      usleep(90000)
      try glide(q, drag: true)
      usleep(90000)
      return "dragged"
    case "type":
      if st["id"] != nil {
        var c = st
        c["text"] = nil
        let (p, e, n) = try target(c)
        if Pointer.now == .never {
          if !Self.dry, e == nil || !put(e!, kAXFocusedAttribute) { throw Pointer.needed("typing in \"\(n)\"") }
        } else {
          try click(p)
        }
        usleep(25000)
      }
      if (st["clear"] as? Bool) == true {
        try key("cmd+a")
        try key("delete")
      }
      try type(s)
      if (st["enter"] as? Bool) == true {
        usleep(s.count > 60 || s.contains("\n") ? 160_000 : 22000)
        try key("return")
      }
      return "typed"
    case "key":
      try key((st["keys"] as? String) ?? s)
      return "key \((st["keys"] as? String) ?? s)"
    case "scroll":
      let aimed = st["id"] != nil || st["x"] != nil
      let place: CGPoint? = try aimed ? target(st).0 : nil
      var over: CGPoint?
      if Pointer.now != .never {
        if let place { try glide(place) }
      } else if let place {
        over = place
      } else if !Self.dry, let f = front(), let w = window(AXUIElementCreateApplication(f.processIdentifier)) {
        let r = read(w).frame
        if !r.isNull { over = CGPoint(x: r.midX, y: r.midY) }
      }
      let n = (st["amount"] as? NSNumber)?.intValue ?? 6
      let dir = (st["direction"] as? String) ?? "down"
      for _ in 0..<max(1, min(40, abs(n))) {
        try check()
        let v: Int32 = dir == "up" ? 60 : dir == "down" ? -60 : 0
        let h: Int32 = dir == "left" ? 60 : dir == "right" ? -60 : 0
        let e = CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 2, wheel1: v, wheel2: h, wheel3: 0)
        if let over { e?.location = over }
        post(e)
        usleep(9000)
      }
      return "scrolled \(dir)"
    case "wait":
      let n = min(15, (st["seconds"] as? NSNumber)?.doubleValue ?? 6)
      let t0 = Date()
      let now = turn
      var last = ""
      var since = t0
      if s.isEmpty {
        if n > 4 {
          try pause(n, turn: now)
        } else {
          settle(n)
          try check()
        }
        return "waited"
      }
      while Date().timeIntervalSince(t0) < n {
        let seen = tree(max: 400)
        let t = Date()
        if seen.localizedCaseInsensitiveContains(s) { return "found \(s)" }
        if seen != last {
          last = seen
          since = t
        } else if t.timeIntervalSince(since) > (pulse().loading ? 3 : max(1.2, n / 5)) {
          break
        }
        try pause(0.08, turn: now)
      }
      throw NSError(
        domain: "claudi", code: 4,
        userInfo: [NSLocalizedDescriptionKey: "\"\(s)\" did not appear in \(Int(Date().timeIntervalSince(t0).rounded())) s"])
    default: throw NSError(domain: "claudi", code: 5, userInfo: [NSLocalizedDescriptionKey: "unknown step \(op)"])
    }
  }

  // One glance at everything that moves when something happened: the app in front, its window, the focus, the size of the page.
  func pulse() -> (mark: String, loading: Bool, thin: Bool) {
    guard let f = front() else { return ("", false, false) }
    let a = AXUIElementCreateApplication(f.processIdentifier)
    AXUIElementSetMessagingTimeout(a, 0.3)
    let w = window(a)
    var loading = false
    var size = 0
    if isBrowser(f), let w, let p = area(w) {
      size = self.size(p)
      loading = (attr(p, "AXLoaded") as? Bool) == false
    }
    return (
      "\(f.processIdentifier)|\(w.flatMap { attr($0, kAXTitleAttribute) as? String } ?? "")|\(els(a, kAXWindowsAttribute).count)|\(el(attr(a, kAXFocusedUIElementAttribute)).map { CFHash($0) } ?? 0)|\(size)",
      loading, isBrowser(f) && (0..<8).contains(size)
    )
  }
  // Returns as soon as the screen has answered and is still. `since` = the glance from before the step; nothing at all within `patience` = there is nothing to wait for.
  @discardableResult func settle(_ limit: Double = 1.2, still: Int = 2, since: String? = nil, patience: Double = 0.24) -> Bool {
    var last = since ?? ""
    var calm = 0
    var moved = since == nil
    let t0 = Date()
    while !stopped {
      usleep(34000)
      let t = Date().timeIntervalSince(t0)
      let p = pulse()
      let loading = p.loading || p.thin && t < 0.9
      if p.mark == last {
        calm += 1
      } else {
        calm = 0
        last = p.mark
        moved = true
        stale = true
      }
      if !loading, moved ? calm >= still : t >= patience { break }
      if t > (loading ? limit + 1.5 : limit) { break }
    }
    return moved
  }
}
