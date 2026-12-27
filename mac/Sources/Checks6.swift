import AVFoundation
// Checks, sixth part: what a stranger's Mac meets. The account, the way to Claude, the updates, the pen. Then pictures of every page, and a try of the real thing on a Mac that can be thrown away.
import AppKit
import CryptoKit
import SwiftUI

extension Checks {
  static func mine(_ ok: (Bool, String) -> Void) {
    let word = String(repeating: "a", count: 43)
    let sum = Account.plain(Data(SHA256.hash(data: Data(word.utf8))))
    let way = Account.way(word, "state-123", "Dana's Mac + 1")
    let q = URLComponents(url: way, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func at(_ n: String) -> String { q.first { $0.name == n }?.value ?? "" }
    ok(way.absoluteString.hasPrefix(Account.base + "/connect?") && !way.absoluteString.contains("+"), "account: the address \(way)")
    ok(
      sum.count == 43 && at("challenge") == sum && at("state") == "state-123" && at("kind") == "mac" && at("name") == "Dana's Mac + 1",
      "account: what the address says")
    func door(_ s: String) -> Account.Door { Account.door(URL(string: s)!, "state-123") }
    ok(door("claudi://linked?code=abc&state=state-123") == .code("abc"), "account: a code comes back")
    ok(door("claudi://linked?error=cancelled&state=state-123") == .left, "account: they changed their mind")
    let odd = [
      "claudi://linked?code=abc&state=other", "claudi://linked?code=abc", "claudi://other?code=abc&state=state-123",
      "https://linked?code=abc&state=state-123", "claudi://linked?state=state-123",
    ]
    ok(
      odd.allSatisfy { door($0) == .strange } && Account.door(URL(string: "claudi://linked?code=a&state=")!, "") == .strange,
      "account: an answer nobody asked for")

    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("claudi-kept-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let s = Shared(dir)
    let first = s.add(.rules, "  לענות   קצר ")
    let twice = s.add(.rules, "לענות קצר")
    let none = s.add(.notes, "  ")
    ok(first == .saved && twice == .known && none == .empty && s.rules.map(\.text) == ["לענות קצר"], "kept: one instruction, once")
    ok(
      Shared.lasting("מהיום תענה לי קצר") && Shared.lasting("תמיד לפתוח בכרום") && !Shared.lasting("תפתח לי את היומן"),
      "kept: from now on, or only now")

    let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
    func turn(_ back: Int, _ t: String) -> Turn {
      var x = Turn(asked: t)
      x.at = Calendar.current.date(byAdding: .day, value: -back, to: noon)!.timeIntervalSince1970 * 1000
      return x
    }
    let days = TurnsPage.days([turn(0, "א"), turn(0, "ב"), turn(1, "ג"), turn(9, "ד"), turn(800, "ה")], "", now: noon)
    ok(
      days.count == 5 - 1 && days[0].id == "היום" && days[0].turns.count == 2 && days[1].id == "אתמול" && days[3].id.contains("20"),
      "history: by day \(days.map(\.id))")
    ok(TurnsPage.days([turn(0, "לפתוח את היומן"), turn(1, "לחפש קבלה")], " קבלה ", now: noon).map(\.turns.count) == [1], "history: search")
    let ms = noon.timeIntervalSince1970 * 1000
    let seen = MachinesPage.seen(ms - 7_200_000, now: noon)
    ok(
      MachinesPage.seen(0) == "עוד לא התחבר" && MachinesPage.seen(ms - 5000, now: noon) == "מחובר עכשיו" && seen.hasPrefix("חיבור אחרון לפני"),
      "devices: when they were last here \(seen)")

    ok(
      Cli.signed("{\"loggedIn\": true, \"authMethod\": \"claude.ai\"}") == true && Cli.signed("a warning\n{\"loggedIn\": false}\n") == false,
      "claude: signed in or not")
    ok(Cli.signed("unknown command") == nil && Cli.signed("{\"loggedIn\": \"yes\"}") == nil, "claude: an answer that says neither")
    ok(Cli.address("Opening the browser\nhttps://claude.ai/oauth/authorize?code=true&x=1\n")?.host == "claude.ai", "claude: their sign-in page")
    ok(
      ["https://claude.ai.example.com/oauth/authorize", "http://claude.ai/oauth/authorize", "https://claude.ai/login", "https://example.com/oauth"]
        .allSatisfy { Cli.address($0) == nil }, "claude: no other page")
    ok(Cli.plain("\u{1b}[1;32mok\u{1b}[0m \u{1b}[2K") == "ok ", "claude: text without colours")
    ok(
      Place.passing("/private/var/folders/x/AppTranslocation/1/d/Claudi.app") && Place.passing("/Volumes/Claudi/Claudi.app")
        && !Place.passing("/Applications/Claudi.app") && !Place.passing(NSHomeDirectory() + "/Applications/Claudi.app"),
      "place: straight from the download, or settled")

    func news(_ b: Any, _ u: String, _ s: String) -> Update.Next? {
      Update.read((try? JSONSerialization.data(withJSONObject: ["version": "1.2", "build": b, "url": u, "sha256": s])) ?? Data(), now: 7)
    }
    let good = String(repeating: "0f", count: 32)
    let here = "https://claudi.botomat.co.il/mac/Claudi.zip"
    ok(
      news(8, here, good)?.build == 8
        && news(8, "https://github.com/neriyabudraham/claudi/releases/download/v1.2/Claudi.zip", good.uppercased()) != nil, "update: a newer one")
    ok(news(7, here, good) == nil && news(6, here, good) == nil && news("8", here, good) == nil, "update: not the same one, not an older one")
    let foreign = [
      "http://claudi.botomat.co.il/a.zip", "https://example.com/a.zip", "https://github.com/someone/claudi/a.zip",
      "https://github.com/neriyabudraham/claudi/../../someone/a.zip", "https://claudi.botomat.co.il.example.com/a.zip",
    ]
    ok(
      foreign.allSatisfy { news(8, $0, good) == nil } && news(8, here, "abc") == nil
        && Update.words(nil, .current, able: true, version: "1.1").contains("1.1")
        && Update.words(nil, .failed, able: true, version: "1.1") != Update.words(nil, .current, able: true, version: "1.1")
        && Update.read(Data("<html>".utf8), now: 7) == nil, "update: from nowhere else, and never without a sum")

    let screen = NSRect(x: 0, y: 25, width: 1440, height: 850)
    for f in [
      NSRect(x: 1290, y: 40, width: 150, height: 150), NSRect(x: 0, y: 25, width: 150, height: 150), NSRect(x: 600, y: 780, width: 150, height: 150),
    ] {
      let r = NSRect(origin: Pen.spot(f, screen), size: Pen.size)
      ok(screen.contains(r) && r.intersection(f).width < 7, "pen: beside the character, whole on the screen \(r)")
    }
    ok(
      App.edit().items.flatMap { $0.submenu?.items ?? [] }.contains { $0.keyEquivalent == "v" && $0.action != nil },
      "menu: pasting works in the fields")
    ok(
      Cli.half("That doesn't look like the full code. Copy all of it, including the # in the middle.") && !Cli.half("Login successful."),
      "claude: half a code is noticed")
    let en = Locale(identifier: "en_US")
    let ar = Locale(identifier: "ar_SA")
    ok(
      Ears.knows([en, Locale(identifier: "he_IL")]) && Ears.knows([Locale(identifier: "iw")]) && Ears.knows([]) && !Ears.knows([en, ar]),
      "ears: a macOS that knows Hebrew, and one that does not")
    ok(
      Place.apps(["he-IL", "en-US"]) == "יישומים" && Place.apps(["en-US", "he-IL"]) == "Applications" && Place.apps([]) == "Applications",
      "place: the folder of the apps is called as Finder calls it")
  }

  /// The screen drawn twice as fine, when it can be, and only while this program lives. The pictures come out sharp.
  private static func fine() {
    let id = CGMainDisplayID()
    let all = CGDisplayCopyAllDisplayModes(id, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode] ?? []
    print("this screen can do: " + Set(all.map { "\($0.width)x\($0.height)@\($0.pixelWidth / max(1, $0.width))" }).sorted().joined(separator: ", "))
    guard let now = CGDisplayCopyDisplayMode(id), now.pixelWidth == now.width else { return }
    let best = all.filter { $0.pixelWidth == 2 * $0.width && $0.width >= 800 && $0.isUsableForDesktopGUI() }.max { $0.width < $1.width }
    if let best {
      print("it draws \(best.width)x\(best.height)@2 now: \(CGDisplaySetDisplayMode(id, best, nil) == .success)")
      RunLoop.main.run(until: Date().addingTimeInterval(2))
    }
  }

  /// Every page as a picture, by day and by night, for a person who does not exist.
  static func pictures(_ folder: String, fine sharp: Bool = false) {
    let d = URL(fileURLWithPath: folder).standardizedFileURL.path
    setvbuf(stdout, nil, _IOLBF, 0)  // the tool that takes the picture starts in another folder
    let s = Shared.shared
    let cli = Cli.shared
    let up = Update.shared
    _ = Account.shared
    cli.still = true
    if sharp { fine() }
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    app.finishLaunching()
    app.activate(ignoringOtherApps: true)
    /// The window of the app itself, on the screen, as macOS draws it. Where taking pictures is not allowed: what the view draws alone.
    func shot<V: View>(_ n: String, _ v: V, _ w: CGFloat = 520, _ h: CGFloat = 700, dark: Bool = false) {
      let win = App.room(v, w, h)
      let to = "\(d)/\(n)\(dark ? "-dark" : "").png"
      win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      if h > 720 { win.styleMask.remove(.resizable) }  // macOS cuts a window that is taller than the screen, unless its size is fixed
      win.makeKeyAndOrderFront(nil)
      win.setFrame(NSRect(x: 40, y: 40, width: w, height: h), display: true)
      RunLoop.main.run(until: Date().addingTimeInterval(0.7))
      let r = Cli.errand("/usr/sbin/screencapture", ["-x", "-o", "-l\(win.windowNumber)", to], 20)
      if r.code != 0 || !FileManager.default.fileExists(atPath: to), let box = win.contentView,
        let b = box.bitmapImageRepForCachingDisplay(in: box.bounds)
      {
        print("\(n): not from the screen (\(r.code))")
        box.cacheDisplay(in: box.bounds, to: b)
        try? b.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: to))
      }
      win.orderOut(nil)
    }
    cli.page = URL(string: "https://claude.ai/oauth/authorize")
    for (n, x) in [
      ("missing", Cli.Stand.missing), ("out", .out), ("entering", .entering), ("ready", .ready),
      ("failed", .failed("אין חיבור לאתר של Anthropic. ההתקנה תתחיל לבד כשהחיבור יחזור.")),
    ] {
      cli.stand = x
      shot("step1-\(n)", SettingsView(step: 1))
    }
    cli.stand = .installing
    cli.halts = true
    shot("step1-installing", SettingsView(step: 1))
    cli.halts = false
    shot("step1-updating", SettingsView(step: 1))
    cli.stand = .entering
    cli.word = "הקוד לא שלם. מעתיקים את כולו, כולל הסימן # שבאמצע."
    shot("step1-half", SettingsView(step: 1))
    cli.word = nil
    cli.page = nil
    cli.stand = .out
    shot("step1-out", SettingsView(step: 1), dark: true)
    let lo = Local.shared
    let ca = ClaudeApp.shared
    let cf = Config.shared
    let mind = cf.brain
    lo.still = true
    ca.still = true
    let os = LocalServer(kind: .ollama, base: LocalServer.ports[0])
    let q = LocalModel(
      name: "gemma4:e4b", title: "gemma4:e4b", size: 6_600_000_000, room: 262144, tools: true, sees: true, thinks: true, away: false, loaded: 0)
    cf.brain = .local
    for (n, x, y) in [
      ("looking", Local.Stand.looking, nil), ("none", .none, nil), ("empty", .empty, nil),
      ("pull", .empty, Local.Pull(name: "gemma4:e4b", part: 0.42)),
      ("failed", .empty, Local.Pull(name: "gemma4:e4b", word: "ההורדה נעצרה באמצע. ניסיון נוסף ממשיך מאותו מקום.")), ("ready", .ready, nil),
    ] as [(String, Local.Stand, Local.Pull?)] {
      lo.stand = x
      lo.pull = y
      lo.servers = x == .none ? [] : [os]
      lo.picks = x == .ready ? [LocalPick(server: os, model: q)] : []
      shot("local-\(n)", SettingsView(step: 1), dark: n == "pull")
    }
    var q2 = q
    q2.name = "qwen3.5:9b"
    q2.title = "qwen3.5:9b"
    lo.picks.append(LocalPick(server: os, model: q2))
    shot("local-two", SettingsView(step: 1))
    cf.brain = .app
    for (n, x) in [
      ("missing", ClaudeApp.Stand.missing), ("getting", .getting(0.42)), ("checking", .getting(nil)),
      ("failed", .failed(GetClaude.why(URLError(.timedOut)))), ("off", .off), ("restart", .restart), ("ready", .ready), ("spoilt", .spoilt),
    ] {
      ca.stand = x
      shot("app-\(n)", SettingsView(step: 1), dark: n == "ready")
    }
    cf.brain = mind
    cli.stand = .ready
    shot("step1-ready", SettingsView(step: 1), dark: true)
    shot("step2", SettingsView(step: 2))
    shot("step2", SettingsView(step: 2), dark: true)
    shot("step3", SettingsView(step: 3))
    let old = Ears.old
    Ears.deaf = true
    Ears.old = true
    shot("step2-26", SettingsView(step: 2))
    shot("home-26", SettingsView(step: 0), 520, 1900)
    Ears.old = false
    shot("step2-deaf", SettingsView(step: 2))
    Ears.old = old
    Ears.deaf = false

    let now = (Date().timeIntervalSince1970 * 1000).rounded()
    let hour = 3_600_000.0
    func lines(_ p: String, _ a: [String]) -> [[String: Any]] {
      a.enumerated().map { ["id": "\(p)\($0.offset + 1)", "text": $0.element, "at": now] }
    }
    let me: [String: Any] = [
      "rev": 3, "owner": true, "this": "d1", "account": "dana@example.com", "natural": false, "prefs": ["pace": "normal"],
      "rules": lines("r", ["לענות קצר.", "קישורים לפתוח בכרום, באותו חלון.", "לפני שליחת מייל להקריא לי את הנוסח."]),
      "notes": lines("n", ["הפגישות השבועיות הן בימי שני בעשר.", "קבלות נשמרות בתיקייה ״הנהלת חשבונות״ במסמכים."]),
      "devices": [
        ["id": "d1", "name": "המק של דנה", "kind": "mac", "at": now, "seen": now, "mac": false],
        ["id": "d2", "name": "המק במשרד", "kind": "mac", "at": now, "seen": now - 3 * hour, "mac": false],
      ],
    ]
    func turn(_ i: Int, _ back: Double, _ a: String, _ b: String, _ by: String) -> [String: Any] {
      ["id": "00000000-0000-4000-8000-00000000000\(i)", "at": now - back * hour, "asked": a, "answer": b, "by": by, "from": by]
    }
    let past: [String: Any] = [
      "seq": 4, "gone": [String](),
      "turns": [
        turn(1, 0.2, "תפתח את היומן ותגיד מה יש לי מחר", "מחר יש שתי פגישות: בתשע עם רואה החשבון, ובשתיים שיחת צוות.", "d1"),
        turn(2, 2, "תמצא את הקבלה מחודש שעבר", "מצאתי. היא בתיקייה ״הנהלת חשבונות״, ופתחתי אותה.", "d2"),
        turn(3, 26, "תכתוב מייל לספק שהמשלוח הגיע", "הנוסח מוכן בחלון המייל. לשלוח?", "d1"),
      ],
    ]
    s.wire = { _, p, _ in (200, p.hasPrefix("turns") ? past : me) }
    s.join()
    let end = Date().addingTimeInterval(5)
    while s.turns.count < 3, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    if s.turns.count < 3 { print("the made-up account did not arrive: \(s.turns.count) \(s.trouble ?? "")") }
    up.next = Update.Next(version: "1.2", build: 9, url: URL(string: "https://claudi.botomat.co.il/mac/Claudi.zip")!, sum: "")
    shot("step3-joined", SettingsView(step: 3))
    func many(_ n: Int) -> Links.Known { Links.Known(tools: (0..<n).map { LinkTool(name: "t\($0)") }) }
    Links.shared.pose([
      (Link(id: "notion", name: "Notion", kind: .mcp, url: "https://mcp.notion.com/mcp"), many(14), .ready),
      (Link(id: "monday", name: "monday", kind: .mcp, url: "https://mcp.monday.com/mcp", auth: .oauth), many(9), .trouble(LinkTrouble(.key))),
      (Link(id: "shop", name: "החנות", kind: .api, url: "https://api.example.com", on: false), many(3), .idle),
      (MacLinks.link("calendar"), many(0), .ready),
    ])
    for dark in [false, true] {
      shot("tools", SettingsView(page: .tools, step: 0), 520, 2300, dark: dark)
      shot("home", SettingsView(step: 0), 520, 2000, dark: dark)
      shot("rules", SettingsView(page: .rules, step: 0), dark: dark)
      shot("notes", SettingsView(page: .notes, step: 0), dark: dark)
      shot("turns", SettingsView(page: .turns, step: 0), 520, 760, dark: dark)
      shot("machines", SettingsView(page: .machines, step: 0), dark: dark)
    }
    up.next = nil
    shot("place", PlaceView(), 440, 400)
    shot("place", PlaceView(), 440, 400, dark: true)
    let pen = Pen()
    shot("pen-empty", PenView(pen: pen), Pen.size.width, Pen.size.height)
    pen.text = "תפתח לי את היומן"
    shot("pen", PenView(pen: pen), Pen.size.width, Pen.size.height)
  }

  /// How long a sentence takes in the voice of the Mac. Written to memory, not said aloud.
  private final class Sum: @unchecked Sendable {
    private let l = NSLock()
    private var n = 0.0, end = false
    func add(_ s: Double?) { l.withLock { if let s { n += s } else { end = true } } }
    var now: (Double, Bool) { l.withLock { (n, end) } }
  }
  private static func took(_ t: String, _ v: AVSpeechSynthesisVoice?, _ rate: Float) -> Double {
    let s = AVSpeechSynthesizer()
    let u = AVSpeechUtterance(string: t)
    let sum = Sum()
    let most = Date().addingTimeInterval(20)
    u.voice = v
    u.rate = rate
    s.write(u) { b in
      if let p = b as? AVAudioPCMBuffer, p.frameLength > 0 { sum.add(Double(p.frameLength) / p.format.sampleRate) } else { sum.add(nil) }
    }
    while !sum.now.1, Date() < most { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    return sum.now.0
  }

  /// A sentence in the voice of the Mac, as a file.
  private final class Tape: @unchecked Sendable {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("claudi-said-\(UUID().uuidString).caf")
    private let l = NSLock()
    private var file: AVAudioFile?, end = false
    var over: Bool { l.withLock { end } }
    func add(_ p: AVAudioPCMBuffer?) {
      l.withLock {
        guard let p else {
          file = nil
          end = true
          return
        }
        if file == nil {
          file = try? AVAudioFile(
            forWriting: url, settings: p.format.settings, commonFormat: p.format.commonFormat, interleaved: p.format.isInterleaved)
        }
        try? file?.write(from: p)
      }
    }
  }
  private static func taped(_ t: String, _ v: AVSpeechSynthesisVoice?) -> URL {
    let s = AVSpeechSynthesizer()
    let u = AVSpeechUtterance(string: t)
    let tape = Tape()
    let most = Date().addingTimeInterval(20)
    u.voice = v
    s.write(u) { b in if let p = b as? AVAudioPCMBuffer, p.frameLength > 0 { tape.add(p) } else { tape.add(nil) } }
    while !tape.over, Date() < most { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    return tape.url
  }

  /// The real thing: Anthropic's installer, who is signed in, the way to the sign-in page, and what our service says to a stranger. It installs Claude Code, so it is meant for a Mac that can be thrown away.
  static func outside() -> Bool {
    var bad = 0
    func ok(_ c: Bool, _ s: String) {
      print(c ? "ok    \(s)" : "FAIL  \(s)")
      if !c { bad += 1 }
    }
    func wait(_ most: Double, _ done: () -> Bool) -> Bool {
      let end = Date().addingTimeInterval(most)
      while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
      return done()
    }
    let c = Cli.shared
    print("      this Mac calls the app \(Place.name) and its folder \(Place.folder)")
    if Cli.path == nil {
      let kind = Config.shared.brain
      c.look()
      ok(c.stand == .missing, "no Claude Code yet: \(c.stand)")
      c.alone = true
      Config.shared.brain = .local
      c.look()
      ok(c.stand == .missing, "another mind is chosen: it is left out")
      Config.shared.brain = .cli
      c.look()
      ok(c.stand == .installing && c.halts, "missing, so it comes by itself: \(c.stand)")
      _ = wait(3) { false }
      c.halt()
      ok(c.stand == .missing && !wait(4) { Cli.path != nil }, "stopped in the middle: \(c.stand)")
      c.look()
      ok(c.stand == .missing, "it does not start again behind their back")
      c.leave()
      c.look()
      ok(c.stand == .installing, "chosen again, it comes again")
      Config.shared.brain = kind
      let from = Date()
      defer { print("      brought in \(Int(Date().timeIntervalSince(from))) s") }
      ok(wait(600) { c.stand != .installing && c.stand != .looking } && Cli.path != nil, "installed: \(Cli.path ?? "nowhere") \(c.stand)")
    }
    // Anthropic's own app, for somebody without a subscription: chosen, and it comes, opens and knows Claudi
    let a = ClaudeApp.shared
    if ClaudeApp.app == nil {
      let kind = Config.shared.brain
      let from = Date()
      a.look()
      ok(a.stand == .missing, "no Claude app yet: \(a.stand)")
      a.alone = true
      Config.shared.brain = .app
      a.look()
      var most = 0.0
      ok(
        wait(90) {
          if case .getting(let x?) = a.stand { return x > 0.02 }
          return false
        }, "it comes by itself: \(a.stand)")
      a.halt()
      ok(wait(20) { a.stand == .missing } && ClaudeApp.app == nil, "stopped in the middle: \(a.stand)")
      a.look()
      ok(a.stand == .missing, "it does not start again behind their back")
      a.bring()
      ok(
        wait(900) {
          if case .getting(let x) = a.stand {
            most = max(most, x ?? 1)
            return false
          }
          return true
        } && ClaudeApp.app != nil && most == 1,
        "the Claude app is here after \(Int(Date().timeIntervalSince(from))) s: \(ClaudeApp.app?.path ?? "nowhere") \(a.stand)")
      if let at = ClaudeApp.app {
        ok(GetClaude.signed(at), "Anthropic made it")
        ok(wait(60) { ClaudeApp.running != nil }, "it is open")
        ok(HandsFile.command(try? Data(contentsOf: ClaudeApp.file)) == Bundle.main.executablePath, "Claudi is in its list of tools")
        print("      then: \(a.stand)")
        ClaudeApp.running?.forceTerminate()
      }
      a.alone = false
      Config.shared.brain = kind
    }
    c.look(again: true)
    ok(wait(40) { c.stand == .out }, "nobody is signed in: \(c.stand)")
    c.enter()
    ok(wait(60) { c.page != nil }, "the sign-in page: \(c.page?.host ?? "none") \(c.stand)")
    c.code("wrong")
    ok(wait(30) { c.word != nil } && c.stand == .entering, "half a code: \(c.stand), \(c.word ?? "not a word")")
    c.code("wrong#wrong")
    ok(wait(60) { c.stand == .out } && c.word != nil, "a wrong code: \(c.stand), \(c.word ?? "not a word")")
    c.giveUp()
    // one whole turn with the real Claude Code and nobody signed in: it takes every option we give it, it finds its hands, and the person is told why there is no answer
    if Config.secret("bridge").isEmpty { Config.setSecret("bridge", Config.random()) }
    Server.shared.start()  // its hands: a small server on this Mac, with a key of its own
    var told = ""
    var over1 = false
    let b = CodeBrain(BrainEvents(text: { _ in }, tool: { _ in }, done: { over1 = true }, alive: {}, state: { told = $0 ?? told })) { ProcessPipe() }
    b.say("שלום")
    b.open()
    ok(wait(60) { over1 } && told.hasPrefix(Why.signedOut), "a turn with nobody signed in: \(told.isEmpty ? "silence" : told)")
    ok(b.hands == "connected", "it finds its hands: \(b.hands.isEmpty ? "none" : b.hands)")
    b.close()
    // a whole conversation: a stand-in for the mind (mac/release/mind.mjs), everything else as people have it. It is asked for something, Claude Code calls the hand, the hand does it, and the answer comes back
    if let m = ProcessInfo.processInfo.environment["CLAUDI_MIND"] {
      setenv("ANTHROPIC_BASE_URL", m, 1)
      setenv("ANTHROPIC_API_KEY", "nobody", 1)
      defer {
        unsetenv("ANTHROPIC_BASE_URL")
        unsetenv("ANTHROPIC_API_KEY")
      }
      var text = ""
      var used: [String] = []
      var why = ""
      var over2 = false
      let from = Date()
      let d = CodeBrain(BrainEvents(text: { text += $0 }, tool: { used.append($0) }, done: { over2 = true }, alive: {}, state: { why = $0 ?? why })) {
        ProcessPipe()
      }
      d.say("תפתח את עורך הטקסט")
      d.open()
      ok(
        wait(90) { over2 } && text.contains("פתוח"),
        "a whole conversation, \(String(format: "%.1f", Date().timeIntervalSince(from))) s: \(text.trimmingCharacters(in: .whitespacesAndNewlines)) \(why)"
      )
      d.close()
      ok(
        used == ["act"] && NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.apple.TextEdit" },
        "its hand opened what was asked for: \(used)")
    }
    c.renew()
    ok(wait(120) { c.stand == .out }, "its own update: \(c.stand)")
    let asked = Date()
    var refused = ""
    Task.detached {
      var w = "it spoke"
      do { for try await _ in await Voice.shared.say("בדיקה", voice: "marin", key: "not-a-key") {} } catch {
        w = (error as? Voice.Sad)?.code ?? "\(error)"
      }
      let said = w
      await MainActor.run { refused = said }
    }
    ok(
      wait(20) { !refused.isEmpty } && refused == "invalid_api_key",
      "OpenAI refuses a key that is not a key: \(refused) after \(String(format: "%.1f", Date().timeIntervalSince(asked))) s")
    let he = AVSpeechSynthesisVoice(language: "he-IL")
    let line = "מצאתי שלוש הודעות חדשות. הראשונה מהבנק, והשנייה מרואה החשבון."
    ok(he != nil, "a Mac nobody touched has a voice in Hebrew: \(he?.name ?? "none")")
    print(
      "      seconds by rate: "
        + stride(from: Float(0.1), through: 0.6, by: 0.05).map { String(format: "%.2f=%.2f", $0, took(line, he, $0)) }.joined(separator: " "))
    let lasts = [0.8, 1, 1.12, 1.5].map { (at: $0, s: took(line, he, Mouth.rate($0))) }
    for l in lasts { print("      at speed \(l.at) the voice of the Mac needs \(String(format: "%.1f", l.s)) s") }
    ok(lasts[0].s > lasts[1].s * 1.1 && lasts[1].s > lasts[2].s && lasts[2].s > lasts[3].s * 1.1, "the slider is felt in both directions")
    // the ears: a sentence in the Mac's own voice goes in where the microphone would. A Mac without Hebrew (macOS 26, a virtual Mac) is fine too, as long as Claudi knows it and says so
    var can: Bool?
    Task { @MainActor in can = await Ears.check() }
    _ = wait(20) { can != nil }
    if can == true {
      let e = Ears()
      let from = Date()
      var heard = ""
      var ready: String?
      e.onText = { heard = $0 }
      e.onState = { print("      ears: \($0 ?? "fine")") }
      Task.detached {
        var w = ""
        do { try await e.openForTest() } catch { w = "\(error)" }
        let end = w
        await MainActor.run { ready = end }
      }
      ok(
        wait(400) { ready != nil } && ready == "",
        "the Hebrew of this Mac is ready after \(Int(Date().timeIntervalSince(from))) s\(ready == "" ? "" : ": " + (ready ?? "still waiting"))")
      let u = taped("היי קלודי, תפתח בבקשה את היומן ותגיד לי מה יש לי מחר.", he)
      DispatchQueue.global().async { try? e.inject(u) }
      ok(wait(40) { heard.contains("מחר") } && heard.contains("קלודי"), "it hears a sentence: \(heard.isEmpty ? "nothing" : heard)")
      try? FileManager.default.removeItem(at: u)
    } else {
      ok(can == false && Ears.deaf, "no Hebrew speech on this Mac, and Claudi knows it: \(Ears.why)")
    }
    var said: [(Int, Int)] = []
    var over = false
    Task.detached {
      for (m, p, b, k) in [
        ("POST", "/api/v1/pair/finish", ["code": "wrong", "verifier": String(repeating: "a", count: 43)], nil),
        ("GET", "/api/v1/me", nil, "clk_wrong"),
      ] as [(String, String, [String: Any]?, String?)] {
        let r = try? await Account.call(m, p, b, k)
        await MainActor.run { said.append((r?.code ?? 0, r?.body.count ?? 0)) }
      }
      await MainActor.run { over = true }
    }
    ok(wait(60) { over } && said.count == 2 && (400..<500).contains(said[0].0) && said[1].0 == 401, "our service refuses a stranger: \(said)")
    return bad == 0
  }
}
