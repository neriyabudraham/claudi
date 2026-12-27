import AppKit
import Foundation

// A real try of the pages Claudi opens for itself, in a Chrome with a folder of its own, for a Mac nobody sits at: do they go to sleep, are they put away, and does everything unfinished stay.
extension Checks {
  private static let site = """
    import http.server, sys
    HTML = '''<!doctype html><meta charset=utf-8><title>%s</title><style>@keyframes s{to{transform:rotate(1turn)}} i{display:inline-block;width:20px;height:20px;background:red;animation:s 1s linear infinite}</style><h1>%s</h1>%s
    <form id=f><label>Note <textarea name=note></textarea></label><label>File <input type=file name=file></label></form><label><input type=checkbox> Agree</label><button onclick="fetch('/api/save',{method:'POST',body:JSON.stringify({t:document.querySelector('textarea').value})}).then(()=>{document.querySelector('p').textContent='done'})">Store it</button>
    <button onclick="confirm('Sure?')">Question</button><button onclick="document.querySelector('dialog').showModal()">Window</button><button onclick="window.addEventListener('beforeunload',e=>e.preventDefault())">Guard</button><button>Save</button><p>-</p><dialog><h2>Open window</h2><button>OK</button></dialog>
    <script>let n=0;(function g(){document.documentElement.dataset.n=++n;requestAnimationFrame(g)})()</script>'''
    class H(http.server.BaseHTTPRequestHandler):
      def out(self, b, t):
        self.send_response(200); self.send_header('content-type', t); self.send_header('content-length', str(len(b))); self.end_headers(); self.wfile.write(b)
      def do_GET(self):
        n = self.path.strip('/') or 'home'; self.out((HTML % (n, n, '<i></i>' * 20)).encode(), 'text/html')
      def do_POST(self):
        self.rfile.read(int(self.headers.get('content-length') or 0)); self.out(b'{}', 'application/json')
      def log_message(self, *a): pass
    s = http.server.ThreadingHTTPServer(('127.0.0.1', 0), H); print(s.server_address[1], flush=True); s.serve_forever()
    """
  static func pages() async -> Bool {
    var good = 0
    var bad = 0
    func ok(_ b: Bool, _ s: String) {
      if b { good += 1 } else { bad += 1 }
      print("\(b ? "ok " : "BAD") \(s)")
    }
    let app = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
    guard FileManager.default.isExecutableFile(atPath: app) else {
      print("PAGES not tried: no Chrome here")
      return true
    }
    guard NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").isEmpty else {
      print("PAGES not tried: somebody's Chrome is open")
      return true
    }
    let c = Chrome.shared
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("claudi-pages-\(getpid())")
    let web = Process()
    let out = Pipe()
    let chrome = Process()
    let chosen = Pointer.now
    web.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    web.arguments = ["-c", site]
    web.standardOutput = out
    try? web.run()
    let base =
      "http://127.0.0.1:" + String(decoding: out.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
      + "/"
    chrome.executableURL = URL(fileURLWithPath: app)
    chrome.arguments = [
      "--remote-debugging-port=0", "--user-data-dir=\(dir.path)", "--no-first-run", "--no-default-browser-check", "--use-mock-keychain",
      "about:blank",
    ]
    chrome.standardError = FileHandle.nullDevice
    chrome.standardOutput = FileHandle.nullDevice
    try? chrome.run()
    Config.shared.pointer = .never
    Chrome.folder = dir
    c.ages = Chrome.Ages(dim: 1, shut: 4, again: 2, step: 0.4)
    defer {
      Config.shared.pointer = chosen
      chrome.terminate()
      web.terminate()
      try? FileManager.default.removeItem(at: dir)
    }
    for _ in 0..<150 where !FileManager.default.fileExists(atPath: dir.appendingPathComponent("DevToolsActivePort").path) {
      try? await Task.sleep(for: .milliseconds(200))
    }
    try? await Task.sleep(for: .seconds(2))
    do { try await c.open() } catch {
      print("BAD into Chrome: \(error.localizedDescription)")
      return false
    }

    func go(_ n: String) -> Obj { ["do": "goto", "url": base + n] }
    func work(_ name: String, _ steps: [Obj], lane: String = "main") async -> String {
      let p = Paging(lane)
      defer { p.leave() }
      var o: [String] = []
      do {
        try await p.enter(name, going: steps.first?["do"] as? String == "goto" ? steps[0] : nil, steps: !steps.isEmpty)
        for s in steps {
          o.append(try await p.step(s) { _ in })
          try await p.settle()
        }
      } catch { o.append("FAILED \(error.localizedDescription)") }
      if p.g != nil { o += await p.show([:], failed: false).text }
      return o.joined(separator: "\n")
    }
    func open() async -> [String] {
      (((try? await c.send("Target.getTargets"))?["targetInfos"] as? [Obj]) ?? []).compactMap { t in
        (t["url"] as? String).flatMap { $0.hasPrefix(base) ? String($0.dropFirst(base.count)) : nil }
      }.sorted()
    }
    func until(_ limit: Double, _ b: () async -> Bool) async -> Bool {
      let end = Date().addingTimeInterval(limit)
      while Date() < end {
        if await b() { return true }
        try? await Task.sleep(for: .milliseconds(200))
      }
      return false
    }
    func peek(_ name: String, _ code: String) async -> String {
      guard let g = c.l.withLock({ c.pages.values.first { $0.tab == c.mine["main \(name)"] } }) else { return "no page" }
      return (try? await c.js(g, "String(\(code))", timeout: 3)) as? String ?? "no answer"
    }
    func frames(_ name: String) async -> Int {
      let a = Int(await peek(name, "document.documentElement.dataset.n")) ?? -1
      try? await Task.sleep(for: .seconds(1))
      return (Int(await peek(name, "document.documentElement.dataset.n")) ?? -1) - a
    }

    // many pages under different names
    for i in 1...8 {
      let r = await work("name \(i)", [go("p\(i)")])
      if !r.contains("p\(i)") { ok(false, "page \(i) opened: \(r.prefix(300))") }
    }
    let first = await open()
    ok(first.contains("p8"), "eight opened, open right after: \(first.joined(separator: " "))")
    let few = await until(25) { await open() == ["p8"] }
    ok(few, "and only the last one worked in is left: \(await open().joined(separator: " "))")
    // the one left sleeps, and goes on from where it was
    _ = await work("name 8", [["do": "fill", "text": "Note", "value": "first line"]])
    let awake = await peek("name 8", "document.visibilityState")
    let busy = await frames("name 8")
    let slept = await until(8) { await peek("name 8", "document.visibilityState") == "hidden" }
    let still = await frames("name 8")
    ok(awake == "visible" && slept, "worked in: \(awake); left alone: \(await peek("name 8", "document.visibilityState"))")
    ok(still <= max(2, busy / 10), "frames drawn in a second: \(busy) awake, \(still) asleep")
    let back = await work("name 8", [["do": "press", "key": "end"]])
    ok(back.contains("first line") && !back.contains("opened again"), "work goes on in the same page")
    ok(await peek("name 8", "document.visibilityState") == "visible", "and it is awake for it")
    // one that was put away comes back at its address, under its name
    let again = await work("name 3", [])
    ok(again.contains("p3") && again.contains("opened again"), "a page that was put away is opened again: \(again.suffix(200))")

    // what is unfinished stays
    let file = dir.appendingPathComponent("a.txt")
    try? Data("x".utf8).write(to: file)
    let steps: [(String, [Obj], String)] = [
      ("typed", [["do": "fill", "text": "Note", "value": "not sent yet"]], "text typed"),
      ("chosen", [["do": "upload", "selector": "input[type=file]", "files": [file.path]]], "file"),
      ("asked", [["do": "click", "text": "Question"]], "question"), ("window", [["do": "click", "text": "Window"]], "window"),
      ("ticked", [["do": "check", "text": "Agree"]], "not saved"), ("guarded", [["do": "click", "text": "Guard"]], "not saved"),
    ]
    var said = ""  // each is told once, in whichever answer comes first after it was left
    for (n, s, _) in steps {
      let r = await work(n, [go(n)] + s)
      said += r
      if r.contains("FAILED") { ok(false, "\(n): \(r.prefix(300))") }
    }
    let sent = await work("sent", [go("sent"), ["do": "fill", "text": "Note", "value": "this one was sent"], ["do": "click", "text": "Store it"]])
    said += sent
    ok(sent.contains("done"), "sent from the page")
    async let long = work("long", [go("long"), ["do": "wait", "seconds": 14]])
    try? await Task.sleep(for: .seconds(1))
    said += await work("last", [go("last")])
    let gone = await until(12) { await !open().contains("sent") }
    ok(gone, "what was sent goes")
    ok(await open().contains("long"), "a page in the middle of work stays")
    let l = await long
    ok(l.contains("waited") && !l.contains("FAILED"), "and its work ends well")
    _ = await until(12) { await !open().contains("last") }
    try? await Task.sleep(for: .seconds(4))
    let left = await open()
    for (n, _, _) in steps { ok(left.contains(n), "stays: \(n)") }
    ok(left.contains("p8"), "stays: the first line in name 8")
    ok(left.contains("long") && !left.contains("last"), "the last one worked in is left, not the last one opened: \(left.joined(separator: " "))")
    let why = c.l.withLock { c.stays.mapValues(\.why) }
    let names = c.l.withLock { c.mine }
    for (n, _, w) in steps {
      let s = names["main \(n)"].flatMap { why[$0] } ?? "-"
      ok(s.contains(w), "why \(n) stays: \(s)")
    }
    said += l
    said += await work("last", [])
    ok(said.contains("something unfinished") && said.contains("\"typed\""), "Claude is told of them")
    let kept = await work("typed", [])
    ok(kept.contains("not sent yet"), "the text is still there")
    let guarded = await work("guarded", [])
    ok(guarded.contains("guarded") && !guarded.contains("opened again"), "the page that warns is as it was")
    let answered = await work("asked", [["do": "dialog", "accept": true]])
    ok(!answered.contains("FAILED"), "the question can still be answered")
    // finished now: it goes too
    _ = await work("typed", [["do": "click", "text": "Store it"]])
    _ = await work("last", [])
    ok(await until(20) { await !open().contains("typed") }, "once it is sent, it goes")
    ok(await until(20) { await !open().contains("asked") }, "and the one that was answered")
    // a helper's page goes with the helper
    _ = await work("mine", [go("helper")], lane: "w1")
    try? await Task.sleep(for: .seconds(6))
    ok(await open().contains("helper"), "a helper's page is there as long as the helper")
    c.drop("w1")
    ok(await until(5) { await !open().contains("helper") }, "and goes with it")
    if bad > 0 { print("open: \(await open().joined(separator: " "))") }
    print("PAGES good \(good) bad \(bad)")
    return bad == 0
  }
}
