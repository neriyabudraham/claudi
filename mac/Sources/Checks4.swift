import AVFoundation
// Checks, fourth part: work inside pages, helpers, and the way in from afar.
import Foundation
import JavaScriptCore

private final class Box: @unchecked Sendable { var r: Any?, done = false }
extension Checks {
  private static func live<T>(_ limit: Double = 6, _ work: @escaping () async -> T) -> T? {  // like wait, but the main thread goes on serving what the work needs from it
    let b = Box()
    let end = Date().addingTimeInterval(limit)
    Task.detached {
      b.r = await work()
      b.done = true
    }
    while !b.done, Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
    return b.r as? T
  }
  static func afar(_ ok: (Bool, String) -> Void) {
    // the sound system tells of a change and waits for us: the main thread (held here) must not be what it waits for
    let sound = AVAudioEngine()
    let told = DispatchSemaphore(value: 0)
    var heard: ObjectIdentifier?
    let watch = Ears.changed(sound) { heard = $0 }
    DispatchQueue.global().async {
      NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: sound)
      told.signal()
    }
    ok(told.wait(timeout: .now() + 3) == .success && heard == nil, "ears: the sound system never waits for the main thread")
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    ok(heard == ObjectIdentifier(sound), "ears: the news still arrives")
    NotificationCenter.default.removeObserver(watch)
    var pulse = Fall.Pulse()
    let first = pulse.beat(0).ask
    var quiet = true
    for t in stride(from: 2.0, through: 30, by: 2) {
      let r = pulse.beat(t)
      if r.ask || r.stuck { quiet = false }
    }
    let stuck = pulse.beat(32).stuck
    pulse.asked = nil
    let again = pulse.beat(34).ask
    let late = pulse.beat(400).stuck
    ok(first && quiet, "pulse: asks, and waits for the answer")
    ok(stuck, "pulse: 32 s without a sign is stuck")
    ok(again && !late, "pulse: one late beat is not stuck")
    // tools by lane
    let main = Tools.list().compactMap { $0["name"] as? String }
    let help = Tools.list("w1").compactMap { $0["name"] as? String }
    ok(main.contains("act") && main.contains("delegate") && main.contains("page"), "main tools: \(main.joined(separator: ","))")
    ok(
      !help.contains("act") && !help.contains("look") && !help.contains("delegate") && !help.contains("release") && help.contains("shell"),
      "helper tools: \(help.joined(separator: ","))")
    let refused = wait { await Tools.call("act", ["steps": [["do": "click", "text": "x"]]], lane: "w1").text } ?? ""
    ok(!refused.isEmpty && !refused.contains("--- "), "a helper has no mouse: \(refused.prefix(60))")
    // the name of the tab is known before the steps
    var a = Scan()
    _ = a.feed(#"{"tab":"מחירים","steps":[{"do":"open","#)
    ok(a.tab == "מחירים", "tab before steps: \(a.tab ?? "-")")
    var b = Scan()
    _ = b.feed(#"{"steps":[{"do":"open","url":"https://a.co"}"#)
    ok(b.tab == nil, "no tab named yet")
    // questions a site asks
    for (s, w) in [
      ("Delete this item?", "delete"), ("האם למחוק את הלקוח לצמיתות?", "delete"), ("לחייב את הכרטיס ב-100 ש״ח?", "pay"),
      ("לשלוח את ההודעה עכשיו?", "send"), ("לבטל את המנוי?", "delete"),
    ] { ok(Gate.risk(words: s)?.word == w, "the site asks \"\(s)\" → \(Gate.risk(words: s)?.word ?? "-")") }
    for s in ["להמשיך?", "Welcome back", "הנתונים נשמרו"] { ok(Gate.risk(words: s) == nil, "harmless: \(s)") }
    // code Claude writes may only read
    for s in [
      "fetch('/x')", "document.cookie", "el.click()", "location.href='x'", "window['fet'+'ch']('/x')", "form.submit()", "localStorage.getItem('a')",
      "x.innerHTML = ''", "new Function('x')()", "a.constructor('x')()",
    ] { ok(Paging.unsafe(s) != nil, "refused: \(s)") }
    for s in [
      "document.title", "[...document.querySelectorAll('tr')].map(r => r.innerText)", "document.querySelectorAll('input[type=hidden]').length",
      "getComputedStyle(document.body).color",
    ] { ok(Paging.unsafe(s) == nil, "may read: \(s) \(Paging.unsafe(s) ?? "")") }
    let js = JSContext()!
    js.evaluateScript(
      "var got, innerWidth = 1, innerHeight = 1, scrollX = 0, scrollY = 0, getComputedStyle = () => ({}); const C = { show: v => JSON.stringify(v), api: async (q, f) => ({ out: f({ rows: [{ name: 'a', n: 1 }] }) }) }"
    )  // the wrapping of what Claude writes for reading, really run
    func run(_ s: String) -> String {
      js.exception = nil
      js.evaluateScript("got = undefined; (\(s)).then(v => { got = v }, e => { got = 'E ' + e })")
      return js.exception.map { "X \($0)" } ?? js.evaluateScript("String(got)")?.toString() ?? ""
    }
    for p in ["d.rows.map(r=>r.name+r.n)", "d => d.rows.map(r => r.name + r.n)", "d['rows'].map(r => r.name + r.n)"] {
      let r = run("(async () => C.show((await C.api({}\(Paging.picking(p)))).out))()")
      ok(r == "[\"a1\"]", "pick \(p): \(r)")
    }
    ok(
      run(Paging.reading("return (1 + 1)")) == "2" && run(Paging.reading("const a = [3]; return a[0]")) == "3"
        && run(Paging.reading("return (typeof fetch + typeof localStorage)")).contains("undefinedundefined"),
      "reading code: \(run(Paging.reading("return (1 + 1)")))")
    ok(Paging.address("botomat.co.il")?.absoluteString == "https://botomat.co.il" && Paging.address("http://a.co/x")?.scheme == "http", "addresses")
    // a helper has nobody to say yes to it
    let held = MainActor.assumeIsolated {
      [Gate.allowed(Gate.kinds[3], confirmed: true, lane: "w9"), Gate.allowed(Gate.kinds[1], confirmed: true, lane: "w9")]
    }
    ok(!Config.shared.askBeforeRisky || held == [false, false], "a helper cannot get a yes: \(held)")
    // the diary
    let d = Diary()
    let n = d.last
    d.add("you", "שלום")
    d.add("text", "אני")
    d.add("text", "אני בודק", grow: true)
    d.add("step", "page")
    d.add("text", "מצאתי", grow: true)
    d.add("done", "מצאתי")
    let l = d.after(n)
    ok(
      l.map { $0.kind } == ["you", "text", "step", "text", "done"] && l[1].text == "אני בודק" && l.map { $0.id } == l.map { $0.id }.sorted(),
      "diary: \(l.map { $0.kind + ":" + $0.text }.joined(separator: " "))")
    for i in 0..<600 { d.add("step", "\(i)") }
    ok(d.after(0).count <= 240 && d.after(0).last?.text == "599", "the diary stays short: \(d.after(0).count)")
    // the way into Chrome
    let g = "/devtools/browser/0a1b"
    let plain = "ws://127.0.0.1:9222/devtools/browser"
    ok(
      Chrome.address(9222, "9222\n\(g)") == "ws://127.0.0.1:9222\(g)" && Chrome.address(9222, "9222\n\(g)\n") == "ws://127.0.0.1:9222\(g)"
        && [nil, "", "9222", "9333\n\(g)", "9222\nhttp://x"].allSatisfy { Chrome.address(9222, $0) == plain },
      "Chrome's address, with its file and without")
    let before = Chrome.port(getpid())
    let so = socket(AF_INET, SOCK_STREAM, 0)
    var ad = sockaddr_in()
    var len = socklen_t(MemoryLayout<sockaddr_in>.size)
    ad.sin_family = sa_family_t(AF_INET)
    ad.sin_addr.s_addr = inet_addr("127.0.0.1")
    _ = withUnsafeMutablePointer(to: &ad) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(so, $0, len) } }
    listen(so, 1)
    _ = withUnsafeMutablePointer(to: &ad) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(so, $0, &len) } }
    let found = Chrome.port(getpid())
    close(so)
    ok(
      before == nil && found == Int(UInt16(bigEndian: ad.sin_port)) && found! > 0,
      "the port a process listens on: \(String(describing: before)) → \(String(describing: found))")
    // a sound device that goes away must not end the app; and when something else does, the guard opens it again
    ok(
      caught {} == nil && caught { NSException(name: .genericException, reason: "בום").raise() }?.localizedDescription == "בום",
      "an exception of Apple's becomes an error")
    let au = AVAudioEngine()
    let mx = AVAudioMixerNode()
    au.attach(mx)
    let taps = (0..<2).map { _ in caught { mx.installTap(onBus: 0, bufferSize: 1024, format: nil) { _, _ in } } }
    ok(
      taps[0] == nil && taps[1] != nil && caught { AVAudioPlayerNode().play() } != nil,
      "the sound engine complains and Claudi goes on: \(taps[1]?.localizedDescription ?? "-")")
    let ps = [("fell\n", 0), ("fell\n", 3), ("bye\n", 0), ("", 0)].map { w, n -> Pipe in
      let p = Process()
      let i = Pipe()
      let o = Pipe()
      p.executableURL = URL(fileURLWithPath: "/bin/sh")
      p.arguments = ["-c", Fall.script, "/x y/Claudi.app", "\(n)"]
      p.environment = ["CLAUDI_OPEN": "/bin/echo"]
      p.standardInput = i
      p.standardOutput = o
      try? p.run()
      i.fileHandleForWriting.write(Data(w.utf8))
      try? i.fileHandleForWriting.close()
      return o
    }
    let said = ps.map {
      String(decoding: $0.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    ok(said == ["--env CLAUDI_FALL=1 /x y/Claudi.app", "", "", ""], "after a fall: back once, never in circles, and closed stays closed \(said)")
    // which browser profile: names from the windows, the order of trying, and what a login page looks like
    let tabs = [
      ("1", "דואר נכנס", "a", "https://mail.x.co/1"), ("2", "דוח", "a", "https://x.co/2"), ("3", "לקוחות", "b", "https://sys.x.co/3"),
      ("4", "חדש", "c", "https://x.co/4"), ("5", "חדש", "d", "https://x.co/5"),
    ].map { t in Chrome.Tab(id: t.0, url: t.3, title: t.1, type: "page", ctx: t.2) }
    let m = Chrome.match(["דואר נכנס - Google Chrome - יואב עסק", "לקוחות – Google Chrome – מיכל עסק", "חדש - Google Chrome - אחר", "לקוחות"], tabs)
    ok(m == ["a": "יואב עסק", "b": "מיכל עסק"], "profiles by their windows: \(m)")
    func way(_ near: String? = nil, _ known: String? = nil) -> String { Chrome.order("sys.x.co", tabs, now: "a", near: near, known: known).joined() }
    ok(way() == "abdc" || way() == "abcd", "profiles to try: here, then where the site is open: \(way())")
    ok(
      way("c").hasPrefix("cab") && way("c", "d").hasPrefix("dca") && way(nil, "gone").hasPrefix("ab"),
      "where it worked before comes first: \(way("c")) \(way("c", "d")) \(way(nil, "gone"))")
    let open =
      tabs + [
        Chrome.Tab(id: "6", url: "https://www.google.com/search?q=x&sca=Am3zcrm", title: "משהו - חיפוש", type: "page", ctx: "a"),
        Chrome.Tab(id: "7", url: "https://crm.x.co/#/orders", title: "לידים", type: "page", ctx: "b"),
        Chrome.Tab(id: "8", url: "https://crm.x.co/", title: "לקוחות חדשים", type: "page", ctx: "a"),
      ]
    for (q, now, w) in [
      ("m3", "a", "-"), ("crm", "b", "7"), ("crm", "a", "8"), ("לקוחות", "a", "8"), ("לקוחות", "b", "3"), ("orders", "a", "7"),
      ("sys.x.co/3", "a", "3"), ("דוח", "b", "2"), ("אין כזה", "a", "-"), ("q=x", "a", "-"), ("search?q=x", "a", "6"),
    ] {
      let p = Chrome.pick(q, open, now: now)?.id ?? "-"
      ok(p == w, "the open page meant by \(q): \(p)")
    }
    for (n, len, pw, words, at, to, w) in [
      (5, 300, true, true, "https://x.co/app", "https://x.co/app", true),
      (60, 4000, true, true, "https://x.co/settings", "https://x.co/settings", false),
      (30, 5000, false, true, "https://x.co/author/a", "https://x.co/author/a", false),
      (6, 400, false, true, "https://x.co/app", "https://x.co/app", true),
      (20, 2000, false, true, "https://accounts.google.com/v3/signin/identifier", "https://docs.google.com/d", true),
      (5, 300, true, true, "https://x.co/login", "https://x.co/login", false),
      (999, 9001, false, false, "https://x.co/blog-in-hebrew", "https://x.co/b", false),
      (8, 200, false, false, "https://x.co/app", "https://x.co/app", false),
    ] {
      ok(Paging.asks(["n": n, "len": len, "pw": pw, "asks": words, "at": at], for: to) == w, "\(w ? "a login" : "not a login"): \(at) for \(to)")
    }
    // pages of its own that nobody works in: asleep after a little while, put away after ten minutes
    let now = Date()
    let ages = Chrome.Ages()
    func own(_ k: String, _ old: Double, hidden: Bool = true, lit: Bool = true, busy: Bool = false, refused: Double? = nil) -> Chrome.Own {
      Chrome.Own(
        key: k, id: String(k.split(separator: " ").last!), hidden: hidden, lit: lit, busy: busy, used: now.addingTimeInterval(-old),
        refused: refused.map { now.addingTimeInterval(-$0) })
    }
    func rule(_ a: [Chrome.Own]) -> String {
      let r = Chrome.idle(a, now, ages)
      return r.dim.sorted().joined(separator: ",") + " | " + r.shut.joined(separator: ",")
    }
    for (what, all, w) in [
      ("many names", (1...8).map { own("main p\($0)", 5000 - Double($0) * 100) }, "p1,p2,p3,p4,p5,p6,p7,p8 | p1,p2,p3,p4,p5,p6,p7"),
      ("the last one stays", [own("main a", 9999, lit: false)], " | "),
      ("in use, or just now", [own("main a", 900, busy: true), own("main b", 20), own("main c", 0)], " | "),
      ("asleep, not yet old", [own("main a", 40), own("main b", 1)], "a | "), ("a helper's page", [own("w1 a", 5000), own("main b", 1)], "a | "),
      ("a tab they can see", [own("main a", 5000, hidden: false), own("main opened-c", 4000), own("main b", 1)], "a,opened-c | "),
      (
        "one that had to stay", [own("main a", 5000, lit: false, refused: 60), own("main c", 5000, lit: false, refused: 700), own("main b", 1)],
        " | c"
      ),
    ] {
      let r = rule(all)
      ok(r == w, "pages of its own, \(what): \(r)")
    }
    let page = Tools.list("w1").first { $0["name"] as? String == "page" }
    ok(page == nil || "\(page!["inputSchema"] ?? "")".contains("profile"), "a page in the browser profile he names")
    ok(live { await Gate.ask("rm", "") }?.hasPrefix("CONFIRM needed for rm") == true, "what waits for his yes")
    let t = Date()
    let rm = "rm -rf /tmp/x"
    for (what, flag, said, after, w) in [
      (rm, false, "כן, תריץ", 5.0, true), (rm, true, "כן", 5, true), ("rm -rf '/tmp/x'", true, "כן", 5, true),
      ("rm -rf /tmp/y", false, "כן", 5, false), (rm, false, "כן", -5, false), (rm, true, "כן", -5, false), (rm, false, "מה השעה", 5, false),
      (rm, true, "לא", 5, false), (rm, true, "כן אבל רגע", 5, false), (rm, true, "כן", 1200, false), (rm, true, "", 5, false),
      ("", false, "כן", 5, false),
    ] {
      ok(
        Gate.answered(what, confirmed: flag, said: said, at: t.addingTimeInterval(after), held: (rm, t)) == w,
        "\(w ? "his yes" : "not a yes") for \(what): \"\(said)\" \(Int(after)) s after the question\(flag ? ", marked" : "")")
    }
    ok(!Gate.answered(rm, confirmed: true, said: "כן", at: t, held: nil), "a yes when nothing waits")
    ok(Gate.text(["do": "click", "at": "שלח"]) == "at=שלח do=click", "a step in words")
    // from afar
    let sw = live { await Remote.answer("/api/status", false, [:]).0 } ?? "-"
    ok(sw.hasPrefix(Config.shared.remote ? "200" : "403"), "the switch: \(Config.shared.remote) → \(sw)")
    let s = live { await Remote.serve("/api/status", false, [:]) }
    ok(
      s?.0.hasPrefix("200") == true && s?.1["helpers"] is [[String: Any]] && s?.1["last"] is Int,
      "status: \(s?.0 ?? "-") \((s?.1.keys.sorted() ?? []).joined(separator: ","))")
    for (p, post, w) in [
      ("/api/unknown", true, "404"), ("/api/say", true, "400"), ("/api/say", false, "404"), ("/api/stop", false, "404"), ("/api/events", true, "404"),
    ] {
      let c = live { await Remote.serve(p, post, ["text": " "]).0 } ?? "-"
      ok(c.hasPrefix(w), "\(post ? "POST" : "GET") \(p) → \(c)")
    }
    ok(
      Gate.yes(Conductor.voice("כן, תמשיך", true)) && !Gate.yes(Conductor.voice("כן, תמשיך", false)) && !Gate.yes("כן, רגע") && !Gate.yes("לא"),
      "from afar: his own yes counts, the yes of a key does not")
    for (d, w) in [(Data(count: 90), "400"), (Data((0..<9000).map { UInt8(truncatingIfNeeded: $0 &* 31) }), "422")] {
      let c = live { await Remote.serve("/api/hear", true, ["wav": d.base64EncodedString()]).0 } ?? "-"
      ok(c.hasPrefix(w), "speech from afar, \(d.count) bytes that are not speech → \(c)")
    }
    let from = Diary.shared.last
    Diary.shared.add("text", "בדיקה")
    let e = live { await Remote.serve("/api/events?after=\(from)&wait=3", false, [:]) }
    ok((e?.1["events"] as? [[String: Any]])?.first?["text"] as? String == "בדיקה", "what happened since")
    let t0 = Date()
    let none = live { await Remote.serve("/api/events?after=\(Diary.shared.last)&wait=0.5", false, [:]) }
    let took = Date().timeIntervalSince(t0)
    ok((none?.1["events"] as? [Any])?.isEmpty == true && took > 0.4 && took < 2, "waits for news and lets go: \(String(format: "%.2f", took)) s")
  }
}
