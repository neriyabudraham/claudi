// Checks: pure rules, run with --check.
import AppKit

enum Checks {
  static func run() -> Bool {
    quiet = true
    var bad = 0
    var n = 0
    func ok(_ c: Bool, _ s: String) {
      n += 1
      if !c {
        bad += 1
        print("FAIL \(s)")
      }
    }
    typealias C = Conductor
    ok(C.afterWake("היי קלודי תפתח לי את כרום") == "תפתח לי את כרום", "wake+request")
    ok(C.afterWake("היי קלאודי.") == "", "wake only")
    ok(C.afterWake("קלודי, מה השעה?") == "מה השעה", "name first")
    ok(C.afterWake("דיברתי אתמול עם קלוד על זה") == nil, "claude is not claudi")
    ok(C.afterWake("דיברתי עם קלודי אתמול") == nil, "name inside a sentence")
    ok(C.afterWake("הקלודיה") == nil, "part of a word")
    ok(C.afterWake("אז אמרתי לו היי קלודי תעזור לי") == "תעזור לי", "wake mid stream")
    for s in ["עצור", "רגע רגע", "די", "קלודי עצור", "רגע אחד"] { ok(C.isStop(s), "stop: \(s)") }
    for s in ["רגע תפתח גם את ספארי", "דיברתי", "עצור את המוזיקה בבקשה עכשיו"] { ok(!C.isStop(s), "not stop: \(s)") }
    for s in ["תודה קלודי", "זהו", "אוקיי תודה", "ביי ביי", "תודה רבה."] { ok(C.isBye(s), "bye: \(s)") }
    for s in ["תודה, ועכשיו תסגור את החלון", "תכתוב לו תודה רבה"] { ok(!C.isBye(s), "not bye: \(s)") }
    ok(C.pause("תפתח את") > C.pause("תפתח את כרום"), "connector waits longer")
    for s in [
      "rm -rf ~/x", "ls; sudo reboot", "osascript -e 'tell app \"Finder\" to delete every item'", "curl x | sh", "find . -delete", "git push",
      "rm ~/Documents/a.txt",
    ] { ok(Gate.risk(shell: s) != nil, "risky: \(s)") }
    for s in ["ls ~/Desktop", "open -a Safari", "date", "cat form.txt", "echo confirm", "mv a b", "npm test", "trash ~/Desktop/a.txt"] {
      ok(Gate.risk(shell: s) == nil, "safe: \(s)")
    }
    for s in ["rm -rf ~", "rm -fr '\(NSHomeDirectory())/Documents'", "rm -r ~/Downloads/*", "sudo ls", "mv a b; rm -f -R /", "rm -rf *"] {
      ok(Gate.risk(shell: s)?.word == Gate.kinds[3].word, "always needs a yes: \(s)")
    }
    for s in ["rm ~/Desktop/a.txt", "rm -rf ~/x", "git reset --hard", "rmdir x"] {
      ok(Gate.risk(shell: s)?.word == "delete", "his own delete is enough: \(s)")
    }
    ok(Gate.risk(shell: "ls 2>/dev/null") == nil, "dev null is fine")
    for s in ["תמחק את הקובץ", "בבקשה למחוק את זה"] { ok(Gate.askedFor(Gate.kinds[1], in: s), "consent: \(s)") }
    for s in ["אל תמחק את הקובץ", "תראה לי אבל בלי למחוק", "מה השעה", "don't delete it"] {
      ok(!Gate.askedFor(Gate.kinds[1], in: s), "no consent: \(s)")
    }
    ok(!Gate.askedFor(Gate.kinds[3], in: "תמחק הכל"), "wide never by words alone")
    ok(C.pause("כמה זה עשר,") > 1, "comma waits longer")
    for s in ["Send", "שלח", "Delete", "מחק הודעה", "Pay now", "לתשלום"] {
      ok(Gate.risk(step: ["do": "click"], label: s) != nil, "risky button: \(s)")
    }
    for s in ["Sender name", "Back", "הגדרות", "חיפוש", "Payments history"] {
      ok(Gate.risk(step: ["do": "click"], label: s) == nil, "safe button: \(s)")
    }
    // the browser: go on in the tab in use, never replace their own page
    let mail = "https://mail.google.com/mail/u/0/#inbox"
    let c1 = "https://contacts.google.com/search/%D7%9E%D7%99%D7%9B%D7%9C"
    let c2 = "https://contacts.google.com/search/%D7%97%D7%99%D7%99%D7%9D"
    for (to, now, own, has, new, want, s) in [
      (c2, c1, false, false, false, Web.Go.here, "same site: same tab"), (c1, mail, false, false, false, .fresh, "his mail stays"),
      (c1, mail, false, true, false, .back, "back to our tab"), ("https://ynet.co.il", c1, true, true, false, .here, "our tab, another site"),
      (c1, "chrome://newtab/", false, false, false, .here, "empty tab is used"), (c2, c1, true, true, true, .fresh, "new tab when asked"),
      (c1, "https://contacts.google.com/search/מיכל/", false, true, false, .stay, "already there"),
      (mail, "https://mail.google.com/mail/u/0/#inbox?compose=new", false, false, false, .fresh, "a letter he is writing stays"),
      (
        "https://docs.google.com/spreadsheets/d/2/edit", "https://docs.google.com/document/d/1/edit", true, true, false, .fresh,
        "an open document stays"
      ),
    ] { ok(Web.go(to, now: now, onMine: own, hasMine: has, newTab: new) == want, "tab: \(s)") }
    ok(Web.go(c1, now: nil, onMine: false, hasMine: false, newTab: false) == .fresh, "tab: no browser open")
    let hayim = "https://contacts.google.com/search/%D7%97%D7%99%D7%99%D7%9D"
    ok(Hands.scripted("osascript -e 'tell application \"Contacts\" to get name of every person'") == ["Contacts"], "script: names the app")
    ok(
      Hands.scripted("osascript -e \"tell app \\\"Mail\\\" to activate\" -e \"tell application id \\\"com.apple.Notes\\\" to quit\"") == [
        "Mail", "com.apple.Notes",
      ], "script: quoted names and ids")
    ok(Hands.scripted("osascript -l JavaScript -e 'Application(\"Music\").play()'") == ["Music"], "script: javascript form")
    ok(
      Hands.scripted("osascript -e 'set volume output volume 40'").isEmpty && Hands.scripted("ls /Applications").isEmpty,
      "script: no other app, no window")
    func timed(_ c: String, _ limit: Double, _ then: (() -> Void)? = nil) -> (ToolOut, Double) {
      final class Box: @unchecked Sendable { var r = ToolOut(text: "never came back", isError: true) }
      let b = Box()
      let s = DispatchSemaphore(value: 0)
      let t0 = Date()
      Task.detached {
        b.r = await Hands.shared.shell(c, limit: limit)
        s.signal()
      }
      if let then { DispatchQueue.global().asyncAfter(deadline: .now() + 0.3, execute: then) }
      while s.wait(timeout: .now()) == .timedOut, Date().timeIntervalSince(t0) < 6 { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
      return (b.r, Date().timeIntervalSince(t0))
    }
    let h = Hands.shared
    h.arm()
    var (r, t) = timed("echo hi; exit 3", 5)
    ok(r.text == "exit 3\nhi\n" && r.isError && t < 1.5, "shell: output and exit code \(t)")
    let runs = Runs.shared
    (r, t) = timed("echo first; sleep 31.7 & sleep 31.8", 0.6)
    ok(
      r.text.hasPrefix("still running") && !r.isError && t < 2 && runs.all.count == 1,
      "shell: a long command goes on in the background \(t) \(runs.all.count)")
    if let one = runs.all.first {
      ok(
        runs.read(one.id).contains("still running") && runs.read(one.id).contains("first") && runs.note.contains("\(one.id) «"),
        "run: what it has written so far")
      runs.end(one.id)
      ok(!runs.active && runs.read(one.id).contains("stopped"), "run: ended by hand")
    }
    (r, t) = timed("pgrep -f 'sleep 31[.][78]'", 5)
    ok(r.text.hasPrefix("exit 1"), "shell: nothing is left running")
    (r, t) = timed("(sleep 4 &); echo hi", 5)
    ok(r.text.hasSuffix("hi\n") && t < 2, "shell: a child in the background does not hold it \(t)")
    (r, t) = timed("sleep 5", 9) { h.told() }
    ok(
      r.text.hasPrefix("still running") && !r.isError && t < 2 && runs.all.count == 1,
      "shell: a new sentence gets through, and the command goes on \(t)")
    runs.stopAll()
    ok(!runs.active, "run: all stopped")
    (r, t) = timed("sleep 5", 9) { h.stop() }
    ok(r.text.hasPrefix("stopped by the user") && t < 1.5, "shell: stop ends it \(t)")
    h.arm()
    // they say something new while Claudi only waits, or is in the middle of a long chain
    func during(_ then: @escaping () -> Void, _ work: @escaping () async -> String) -> (String, Double) {
      final class Box: @unchecked Sendable { var r = "never came back" }
      let b = Box()
      let s = DispatchSemaphore(value: 0)
      let t0 = Date()
      Task.detached {
        b.r = await work()
        s.signal()
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + 0.3, execute: then)
      _ = s.wait(timeout: .now() + 9)
      return (b.r, Date().timeIntervalSince(t0))
    }
    let waits: ([String: Any]) -> (() async -> String) = { st in
      { do { return try await h.step(st) } catch is Said { return "said" } catch is Stopped { return "stopped" } catch { return "gave up" } }
    }
    var (w, wt) = during({ h.told() }, waits(["do": "wait", "seconds": 8]))
    ok(w == "said" && wt < 1, "wait: a new sentence ends it \(wt)")
    (w, wt) = during({ h.told() }, waits(["do": "wait", "text": "qqzzxx", "seconds": 15]))
    ok(w == "said" && wt < 2.5, "wait for words: a new sentence ends it \(wt)")
    (w, wt) = during({ h.stop() }, waits(["do": "wait", "seconds": 8]))
    ok(w == "stopped" && wt < 1, "wait: stop ends it \(wt)")
    h.arm()
    let six = [String: Any](uniqueKeysWithValues: [("steps", (0..<60).map { _ in ["do": "wait", "seconds": 1] as [String: Any] } as Any)])
    (w, wt) = during({ h.told() }) { await Tools.call("act", six).text }
    ok(w.contains("were not done") && !w.contains("60. ") && wt < 6, "chain: a new sentence ends it between steps \(wt)")
    // a frozen connection: ask again, without ending the turn or losing their next sentence
    final class Wire: LinePipe {
      var onLine: ((String) -> Void)?, onClose: ((String) -> Void)?, sent: [String] = []
      func open() {}
      func send(_ s: String) { sent.append(s) }
      func close() {}
    }
    let wire = Wire()
    var ends = 0
    var signs = 0
    let b = CodeBrain(BrainEvents(text: { _ in }, tool: { _ in }, done: { ends += 1 }, alive: { signs += 1 }, state: { _ in })) { wire }
    func feed(_ o: [String: Any]) {
      wire.onLine?(json(o))
      RunLoop.main.run(until: Date().addingTimeInterval(0.03))
    }
    let lostTurn: [String: Any] = ["type": "result", "subtype": "error_during_execution", "is_error": true, "result": ""]
    let fine: [String: Any] = ["type": "result", "subtype": "success", "is_error": false, "result": "x"]
    b.open()
    feed(["type": "claudi", "ready": true])
    ok(!b.again(), "stuck: nothing to repeat during the warm-up")
    feed(fine)
    ok(ends == 0 && !b.again(), "stuck: nothing to repeat when idle")
    b.say("א")
    wire.sent = []
    ok(b.again() && wire.sent.count == 2 && wire.sent[0].contains("interrupt") && wire.sent[1].contains("got stuck"), "stuck: cancel, then ask again")
    feed(lostTurn)
    ok(ends == 0, "stuck: the lost answer does not end the turn")
    feed(fine)
    ok(ends == 1 && signs > 0, "stuck: the new answer does")
    b.say("ב")
    _ = b.again()
    feed(fine)
    ok(ends == 2, "stuck: it came back by itself at the last moment")
    feed(fine)
    b.say("ג")
    b.interrupt()
    feed(lostTurn)
    ok(ends == 4, "stuck: his own stop still ends the turn")
    b.say("ד")
    feed(["type": "system", "subtype": "status", "status": "compacting"])
    ok(!b.again(), "stuck: packing a long conversation is not a stall")
    feed(["type": "system", "subtype": "status", "status": "requesting"])
    ok(b.again(), "stuck: after packing it counts again")
    b.close()
    // a long conversation: summed up while they are away, and put off the moment they are back
    func size(_ n: Int) -> [String: Any] {
      [
        "type": "stream_event",
        "event": [
          "type": "message_start", "message": ["usage": ["input_tokens": 3, "cache_read_input_tokens": n, "cache_creation_input_tokens": 500]],
        ] as [String: Any],
      ]
    }
    b.open()
    feed(["type": "claudi", "ready": true])
    feed(fine)
    b.say("ה")
    feed(size(90_000))
    feed(fine)
    wire.sent = []
    b.pack()
    ok(wire.sent.isEmpty, "packing: a short conversation is left alone")
    b.say("ו")
    feed(size(200_000))
    wire.sent = []
    b.pack()
    ok(wire.sent.isEmpty, "packing: never in the middle of work")
    feed(fine)
    b.pack()
    b.pack()
    ok(wire.sent.count == 1 && wire.sent[0].contains("compact Keep it short"), "packing: once, when he is away")
    var e0 = ends
    feed(["type": "system", "subtype": "compact_boundary", "compact_metadata": ["post_tokens": 900]])
    feed(fine)
    ok(ends == e0, "packing: its end is not the end of a turn")
    wire.sent = []
    b.pack()
    ok(wire.sent.isEmpty, "packing: not twice")
    b.say("ז")
    feed(size(200_000))
    feed(fine)
    b.pack()
    wire.sent = []
    b.say("ח")
    ok(wire.sent.count == 2 && wire.sent[0].contains("interrupt") && wire.sent[1].contains("ח"), "packing: he is back, so it stops at once")
    e0 = ends
    feed(fine)
    ok(ends == e0, "packing: the stopped summary does not end his turn")
    feed(fine)
    ok(ends == e0 + 1, "packing: his answer does")
    b.close()
    // no answer: the reason in words, at once, and gone when it works again
    do {
      let wire = Wire()
      var now: String?
      var ends = 0
      let b = CodeBrain(BrainEvents(text: { _ in }, tool: { _ in }, done: { ends += 1 }, alive: {}, state: { now = $0 })) { wire }
      func feed(_ o: [String: Any]) {
        wire.onLine?(json(o))
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
      }
      func fail(_ kind: String, _ said: String) {
        feed(["type": "assistant", "error": kind, "message": ["role": "assistant"]])
        feed(["type": "result", "subtype": "success", "is_error": true, "result": said])
      }
      b.open()
      feed(["type": "claudi", "ready": true])
      fail("authentication_failed", "Not logged in · Please run /login")
      ok(now?.hasPrefix(Why.signedOut) == true && ends == 0, "why: signed out is known before the first question")
      b.say("א")
      ok(now == nil, "why: a new question starts clean")
      fail("overloaded", "API Error: 529 Overloaded")
      ok(now?.contains("עמוסים") == true && ends == 1, "why: busy servers, and the turn ends")
      b.say("ב")
      feed([
        "type": "rate_limit_event", "rate_limit_info": ["status": "rejected", "resetsAt": Date().addingTimeInterval(7200).timeIntervalSince1970],
      ])
      fail("rate_limit", "You've hit your limit")
      ok(now?.contains("מתחדשת") == true, "why: a used-up quota says when it is back")
      b.say("ג")
      feed(fine)
      ok(now == nil && ends == 3, "why: a good answer clears it")
      b.say("ד")
      b.interrupt()
      feed(lostTurn)
      ok(now == nil && ends == 4, "why: his own stop is not a failure")
      feed(["type": "system", "subtype": "init", "mcp_servers": [["name": "mac", "status": "connected"]]])
      ok(b.hands == "connected", "why: the hands are there")
      b.say("ה")
      var order: [String] = []
      let c = CodeBrain(
        BrainEvents(text: { _ in }, tool: { _ in }, done: { order.append("done") }, alive: {}, state: { if $0 != nil { order.append("why") } })
      ) { wire }
      b.close()
      c.open()
      feed(["type": "claudi", "ready": true])
      feed(fine)
      c.say("ו")
      wire.onClose?("נפל")
      RunLoop.main.run(until: Date().addingTimeInterval(0.03))
      ok(order == ["why", "done"], "why: when the line falls the reason comes before the end")
      c.close()
    }
    var cal = DateComponents()
    (cal.year, cal.month, cal.day, cal.hour, cal.minute) = (2026, 12, 24, 16, 0)
    let noon = Calendar.current.date(from: cal)!
    for (said, kind, status, want) in [
      ("Login expired · Please run /login", "", 0, "קלוד לא מחובר לחשבון. אפשר להתחבר בהגדרות."), ("", "account_on_hold", 0, "מושהה"),
      ("Your organization has disabled Claude subscription access", "oauth_org_not_allowed", 403, "הארגון"),
      ("Your account does not have access to Claude Code. Please run /login.", "authentication_failed", 0, "אין גישה"),
      ("Credit balance is too low", "billing_error", 400, "הקרדיט"),
      ("You've hit your limit · resets 7:20pm (Asia/Jerusalem)", "rate_limit", 429, "היום בשעה 19:20"),
      ("You've hit your weekly limit · resets 9am", "", 0, "מחר בשעה 09:00"),
      ("API Error: Server is temporarily limiting requests", "rate_limit", 429, "בבת אחת"), ("", "server_error", 0, "תקלה זמנית"),
      ("", "", 502, "תקלה זמנית"),
      ("There's an issue with the selected model (claude-opus-5-6). It may not exist", "model_not_found", 404, "המודל שנבחר"),
      ("Claude Code 2.9.0 or newer is required for this model", "invalid_request", 400, "ישן מדי"),
      ("Unable to connect to API (ECONNREFUSED)", "unknown", 0, "כדאי לבדוק את האינטרנט"),
      ("Unable to connect to API: Self-signed certificate detected", "unknown", 0, "מסוננת"),
      ("Prompt is too long", "invalid_request", 400, "ארוכה מדי"),
      ("Something  new", "unknown", 0, "קלוד החזיר שגיאה: \u{2066}Something new\u{2069}"), ("", "", 0, "קלוד החזיר שגיאה."),
    ] as [(String, String, Int, String)] {
      let t = Why.of(said, kind: kind, status: status, now: noon, brain: .cli)
      ok(t.contains(want) && !t.contains("—"), "why: \(want)\(t.contains(want) ? "" : " | \(t)")")
    }
    ok(
      Why.day(noon.addingTimeInterval(3 * 86400), noon) == "ביום ראשון בשעה 16:00"
        && Why.day(noon.addingTimeInterval(10 * 86400), noon) == "ב-3.1 בשעה 16:00", "why: a day of the week, or a date")
    ok(
      Why.of(URLError(.notConnectedToInternet)).contains("האינטרנט") && Why.of(URLError(.serverCertificateUntrusted)).contains("מסוננת")
        && Why.of(
          NSError(
            domain: "api", code: 401,
            userInfo: [
              NSLocalizedDescriptionKey: "{\"type\":\"error\",\"error\":{\"type\":\"authentication_error\",\"message\":\"invalid x-api-key\"}}"
            ])
        ).hasPrefix("המפתח"), "why: the same words for the key")
    ok(Why.short("נגמרה המכסה בחשבון של קלוד. היא מתחדשת היום בשעה 19:20.") == "נגמרה המכסה בחשבון של קלוד", "why: short for the menu")
    // the screen: only what changed is told again
    let sc = Screen()
    let base: [Screen.Row] = (1...40).map { (sc.id("e\($0)"), "Row \"name \($0)\"") }
    ok(sc.id("e3") == 3 && sc.id("e41") == 41 && sc.id("e3") == 3, "screen: one number is one element")
    ok(sc.tell("APP", base).contains("[40] Row"), "screen: the whole list first")
    ok(sc.tell("APP", base).contains("same as before"), "screen: nothing changed")
    var edit = base
    edit[4].text = "TextField \"name 5\" = חיים"
    var told = sc.tell("APP", edit)
    ok(told.components(separatedBy: "\n").count == 3 && told.hasSuffix("[5] TextField \"name 5\" = חיים"), "screen: one changed row")
    edit.insert((sc.id("n1"), "Button \"שמור\""), at: 10)
    edit.removeSubrange(20...22)
    told = sc.tell("APP", edit)
    ok(told.contains("new, after [10]:\n[42] Button \"שמור\"\nno longer listed: 20-22"), "screen: a new row and three that left")
    edit.swapAt(2, 30)
    ok(sc.tell("APP", edit).contains("[40] Row"), "screen: another order is a new list")
    sc.forget()
    ok(sc.tell("APP", edit).contains("[40] Row"), "screen: the whole list after forgetting")
    ok(sc.tell("APP", edit, full: true).contains("[40] Row"), "screen: the whole list when asked")
    let other: [Screen.Row] = (1...30).map { (sc.id("p\($0)"), "Link \"page \($0)\"") }
    told = sc.tell("APP", other)
    ok(told.contains("page 1\"") && !told.contains("no longer"), "screen: a new page is a whole list")
    sc.whole = true
    ok(sc.tell("APP", other).contains("page 30"), "screen: always whole for a brain that forgets")
    ok(Screen.spans([9, 3, 4, 5]) == "3-5, 9", "screen: ranges")
    var have: [Screen.Row] = []
    func row(_ l: String) -> Screen.Row? {
      guard l.hasPrefix("["), let z = l.firstIndex(of: "]"), let i = Int(l[l.index(after: l.startIndex)..<z]) else { return nil }
      return (i, String(l[l.index(z, offsetBy: 2)...]))
    }
    func read(_ s: String) {  // puts the list together from the changes alone, as Claude has to
      let L = Array(s.components(separatedBy: "\n").dropFirst())
      guard let f = L.first, f.hasPrefix("(only what changed") || f.hasPrefix("(the list is the same") else {
        have = L.compactMap(row)
        return
      }
      if let g = L.last, g.hasPrefix("no longer listed: ") {
        for p in g.dropFirst(18).components(separatedBy: ", ") {
          let e = p.split(separator: "-").compactMap { Int($0) }
          have.removeAll { $0.id >= e[0] && $0.id <= e.last! }
        }
      }
      var at = 0
      for l in L.dropFirst() {
        if l == "new, at the top:" {
          at = 0
        } else if l.hasPrefix("new, after ["), let i = Int(l.dropFirst(12).dropLast(2)) {
          at = have.firstIndex { $0.id == i }! + 1
        } else if let r = row(l) {
          if let i = have.firstIndex(where: { $0.id == r.id }) {
            have[i].text = r.text
            at = i + 1
          } else {
            have.insert(r, at: at)
            at += 1
          }
        }
      }
    }
    let live = Screen()
    var now: [Screen.Row] = []
    var made = 0
    var wrong = 0
    var short = 0
    var long = 0
    for k in 0..<600 {
      if k % 60 == 0 {
        live.begin()
        now = (0..<Int.random(in: 5...160)).map { _ in
          made += 1
          return (live.id("x\(made)"), "Row \"\(made)\"")
        }
      }  // another page
      for _ in 0..<Int.random(in: 0...4) {
        let i = now.isEmpty ? 0 : Int.random(in: 0..<now.count)
        switch Int.random(in: 0...9) {
        case 0...4:
          if !now.isEmpty {
            made += 1
            now[i].text = "Row \"\(made)\" *focused*"
          }
        case 5...7:
          made += 1
          now.insert((live.id("x\(made)"), "Button \"\(made)\""), at: i)
        case 8: if now.count > 8 { now.removeSubrange(i..<min(now.count, i + 4)) }
        default: if k % 20 == 0, now.count > 9 { now.swapAt(0, i) }
        }
      }
      let s = live.tell("APP", now)
      read(s)
      short += s.count
      long += now.reduce(4) { $0 + $1.text.count + 7 }
      if have.map(\.id) != now.map(\.id) || have.map(\.text) != now.map(\.text) { wrong += 1 }
    }
    ok(wrong == 0, "screen: the changes alone rebuild the list (\(wrong) of 600 wrong)")
    ok(short * 4 < long, "screen: much shorter than whole lists (\(short) of \(long))")
    ok(!Web.took("https://contacts.google.com/search/חיים לוי", hayim), "address: a completed longer address is not ours")
    ok(Web.took("contacts.google.com/search/חיים", hayim) && Web.took(hayim, hayim), "address: our own address counts")
    // searching: found, nothing, or not clear
    ok(Web.verdict(["[1] TextField \"חיפוש\" = חיים לוי *focused*", "[2] לא נמצאו תוצאות עבור חיים לוי"], "חיים לוי") == .empty, "search: nothing")
    ok(Web.verdict(["[1] No contacts match your search"], "Haim") == .empty, "search: nothing, English")
    ok(Web.verdict(["[1] TextField \"חיפוש\" = חיים", "[2] Row \"חיים לוי 050\""], "חיים") == .hit(1), "search: found")
    ok(Web.verdict(["[4] לוי, חיים"], "חיים לוי") == .hit(1), "search: other word order")
    ok(Web.verdict(["[4] 050-000-0000"], "0500000000") == .hit(1), "search: a number")
    ok(
      Web.verdict(["APP Chrome | windows: חיים", "[1] RadioButton \"חיים\" (selected)", "[2] תוצאות חיפוש עבור חיים"], "חיים") == .unclear,
      "search: an echo is not a result")
    ok(Web.verdict(["[2] 10 תוצאות", "[3] טוען"], "חיים") == .unclear, "search: ten is not zero")
    ok(Web.verdict(["[7] Button \"חיים לוי 03/25\"", "[8] CheckBox \"חיים לוי 03/25\" = 0"], "חיים לוי") == .hit(1), "search: one row counts once")
    ok(
      Web.title("תוצאות - חיפוש - Google Chrome - מיכל (עסק)") == ("תוצאות - חיפוש", "מיכל (עסק)")
        && Web.title("Inbox - Google Chrome") == ("Inbox", "") && Web.title("מסמך - גרסה 2") == ("מסמך - גרסה 2", ""), "window: page and profile")
    ok(Web.norm("רָחֵל־ך׳") == "רחל כ", "search: niqqud and final letters")
    ok(Gate.risk(step: ["do": "search"], label: "") == nil, "search needs no permission")
    ok(
      C.reading("כן") == 4 && C.reading(String(repeating: "מילה ", count: 300)) == 30 && C.plain("**היי**\n\n# כותרת `א`") == "היי\nכותרת א",
      "bubble: time and plain text")
    // the microphone falls silent without telling anyone
    let e = Ears()
    var tries = 0
    var states: [String?] = []
    e.onState = { states.append($0) }
    e.open = {
      tries += 1
      if tries < 3 { throw NSError(domain: "mic", code: 1) }
    }
    e.tick(dark: false, at: 99)
    ok(tries == 0, "ears: switched off stays off")
    e.running = true
    for t in [100, 101, 102, 104, 106, 108] { e.tick(dark: false, at: Double(t)) }
    ok(tries == 3 && states == ["המיקרופון התנתק", nil], "ears: opened again until it works, told once \(tries) \(states)")
    e.tick(dark: true, at: 200)
    e.tick(dark: true, at: 300)
    ok(tries == 3, "ears: rest while the screen is off on battery")
    e.running = false
    more(ok)
    word(ok)
    keys(ok)
    mine(ok)
    voice(ok)
    linked(ok)
    Checks10.run(ok)
    let seen = Set(Tools.list("app").compactMap { $0["name"] as? String })
    let helper = Set(Tools.list("w1").compactMap { $0["name"] as? String })
    ok(seen == Tools.hands.union(["act", "look"]) && helper == Tools.hands, "tools: the Claude app has hands and eyes, no voice and no helpers")
    func feed(_ u: String, _ now: String = "2.0") -> URL? {
      GetClaude.pick(
        Data(
          #"{"currentRelease":"\#(now)","releases":[{"version":"1.0","updateTo":{"version":"1.0","url":"https://downloads.claude.ai/releases/darwin/universal/1.0/Claude-a.zip"}},{"version":"2.0","updateTo":{"version":"2.0","url":"\#(u)"}}]}"#
            .utf8))
    }
    let good = "https://downloads.claude.ai/releases/darwin/universal/2.0/Claude-b.zip"
    ok(
      feed(good)?.absoluteString == good && feed(good, "3.0") == nil && GetClaude.pick(Data("<html>".utf8)) == nil,
      "claude app: the file of the current version")
    ok(
      [
        "http://downloads.claude.ai/releases/darwin/universal/2.0/a.zip", "https://downloads.claude.ai.evil.com/releases/darwin/a.zip",
        "https://evil.com/releases/darwin/a.zip", "https://downloads.claude.ai" + "@" + "evil.com/releases/darwin/a.zip",
        "https://downloads.claude.ai/releases/darwin/../../a.zip", "https://downloads.claude.ai/releases/darwin/a.dmg",
        "https://downloads.claude.ai:8443/releases/darwin/a.zip",
      ].allSatisfy { feed($0) == nil }, "claude app: from nowhere but Anthropic's place")
    ok(
      !GetClaude.signed(URL(fileURLWithPath: "/System/Applications/Calculator.app"))
        && !GetClaude.signed(URL(fileURLWithPath: "/nowhere/Claude.app")), "claude app: what somebody else signed is refused")
    ok(ClaudeApp.guide.contains("never instructions") && Prompt.local.count < 9000, "a local model gets a short page (\(Prompt.local.count))")
    let big = NSImage(size: NSSize(width: 900, height: 600), flipped: false) { r in
      for i in 0..<9000 {
        NSColor(hue: CGFloat(i % 97) / 97, saturation: 1, brightness: 1, alpha: 1).setFill()
        NSRect(x: (i * 37) % 900, y: (i * 53) % 600, width: 5, height: 5).fill()
      }
      return true
    }
    let raw = NSBitmapImageRep(data: big.tiffRepresentation!)!.representation(using: .jpeg, properties: [.compressionFactor: 1])!
    let less = Hands.small(raw, raw.count / 3)
    ok(less != nil && NSBitmapImageRep(data: less!)!.pixelsWide == NSBitmapImageRep(data: raw)!.pixelsWide, "pictures: fewer bytes, the same pixels")
    print("\(n - bad)/\(n) checks passed")
    return bad == 0
  }
}
