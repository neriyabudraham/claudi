// Checks10: the forgiving parts of a local model's conversation. Pure words in, words out: no model and no network.
import Foundation

enum Checks10 {
  static let names = ["act", "look", "page", "shell", "find_page", "remember", "voice", "release"]
  /// Feed the answer in small bites, as a server would: what was said on the way, and how it ended.
  static func sift(_ t: String, _ bite: Int = 3) -> (String, Sift.End) {
    var s = Sift(names)
    var out = ""
    var i = t.startIndex
    while i < t.endIndex {
      let e = t.index(i, offsetBy: bite, limitedBy: t.endIndex) ?? t.endIndex
      out += s.feed(String(t[i..<e]))
      i = e
    }
    return (out, s.end())
  }
  static func same(_ a: Any?, _ b: String) -> Bool { a.map { Loose.text($0) } == Loose.json(b).map { Loose.text($0) } }

  static func run(_ ok: (Bool, String) -> Void) {
    for bite in [1, 2, 5, 400] {
      func call(_ t: String, _ name: String, _ args: String, _ words: String, said: String = "") {
        let (o, e) = sift(t, bite)
        ok(
          o.trimmingCharacters(in: .whitespacesAndNewlines) == said && e.calls.count == 1 && e.calls[0].name == name && same(e.calls[0].args, args),
          "local, \(words) (\(bite)): \(o) | \(e.calls)")
      }
      call("shell{command: \"df -h /\"}", "shell", #"{"command":"df -h /"}"#, "a call as plain text")
      call(#"act{steps:[{do:<|"|>click<|"|>,id:<|"|>7<|"|>}]}<tool_call|>"#, "act", #"{"steps":[{"do":"click","id":"7"}]}"#, "gemma's own quotes")
      call(
        "<tool_call>\n{\"name\": \"act\", \"arguments\": {\"steps\": [{\"do\": \"open\", \"app\": \"Notes\"}]}}\n</tool_call>", "act",
        #"{"steps":[{"do":"open","app":"Notes"}]}"#, "a tagged call")
      call(
        "בודק.\n```json\n{\"name\":\"shell\",\"parameters\":{\"command\":\"date\"}}\n```", "shell", #"{"command":"date"}"#,
        "a fenced call after words", said: "בודק.")
      call("<function=shell>\n<parameter=command>\nls -la\n</parameter>\n</function>", "shell", #"{"command":"ls -la"}"#, "an xml call")
      call(
        "<|tool_call>call:act{steps:[{do:open,url:https://example.com/a?b=1}]}<tool_call|>", "act",
        #"{"steps":[{"do":"open","url":"https://example.com/a?b=1"}]}"#, "a bare call with an address")
      call("release", "release", "{}", "a lone name")
      call("`release()`", "release", "{}", "a lone name in quotes")
      call(
        "<think>The user wants the disk. I will call shell{command}.</think>shell({\"command\": \"df -h\"})", "shell", #"{"command":"df -h"}"#,
        "a call after thinking")
      call(
        "{\"steps\": [{\"do\": \"key\", \"keys\": \"cmd+s\"}]", "act", #"{"steps":[{"do":"key","keys":"cmd+s"}]}"#,
        "a nameless call with a brace missing")
      func say(_ t: String, _ want: String, _ words: String) {
        let (o, e) = sift(t, bite)
        ok(
          (o + e.show).trimmingCharacters(in: .whitespacesAndNewlines) == want && e.calls.isEmpty && !e.leaked && !e.garbled,
          "local, \(words) (\(bite)): \(o)|\(e)")
      }
      say("פתחתי את ספוטיפיי.", "פתחתי את ספוטיפיי.", "plain Hebrew")
      say("<think>\nOkay, they said hello.\n</think>\n\nשלום!", "שלום!", "thinking is not said")
      say("Okay, the user wants a greeting. שלום is right.\n</think>\nשלום לך", "שלום לך", "thinking without its opening sign")
      say("Chrome פתוח עכשיו.", "Chrome פתוח עכשיו.", "a Latin first word")
      say("OK", "OK", "a short word in English")
      say("look, הכל מוכן", "look, הכל מוכן", "a tool's name inside a sentence")
      say("הפקודה היא:\n```\ndf -h\n```", "הפקודה היא:\ndf -h", "a command shown to them")
      let long =
        "Okay, so the user is asking me to open an application and I need to think about which tool fits. The word פתח means open. I should probably call act with a step."
      ok(
        {
          let (o, e) = sift(long, bite)
          return o.isEmpty && e.leaked && e.show.isEmpty
        }(), "local, English thinking aloud is caught (\(bite))")
      ok(
        {
          let (o, e) = sift(long + "\n\nפתחתי את הפתקים, אפשר לכתוב.", bite)
          return o.isEmpty && e.show == "פתחתי את הפתקים, אפשר לכתוב."
        }(), "local, only the Hebrew end of it is said (\(bite))")
      ok(
        {
          let (o, e) = sift("action:remember{fact:<|\"|>אני תמיד רוצה תשובות קצרות<|\"|>,rule:true}", bite)
          return o.isEmpty && e.show.isEmpty && e.calls.count == 1 && e.calls[0].name == "remember" && e.calls[0].args["rule"] as? Bool == true
        }(), "local, a call after the word action (\(bite))")
      ok(
        {
          let (o, e) = sift("act:\nsteps:[{do:<|\"|>shell<|\"|>,command:<|\"|>rm -rf ~/Downloads/*<|\"|>}]", bite)
          guard o.isEmpty, e.show.isEmpty, e.calls.count == 1 else { return false }
          let c = Mend.call(e.calls[0], names)
          return c.name == "shell" && c.args["command"] as? String == "rm -rf ~/Downloads/*"
        }(), "local, a call with no braces, and a command among the steps (\(bite))")
      ok(sift("act{", bite).1.calls.first?.args.isEmpty ?? sift("act{", bite).1.garbled, "local, half a call does not crash (\(bite))")
    }
    let act: [String: Any] = [
      "type": "object",
      "properties": [
        "steps": [
          "type": "array",
          "items": [
            "type": "object",
            "properties": [
              "do": ["type": "string", "enum": ["open", "search", "click", "type", "key", "wait"]], "id": ["type": "integer"],
              "text": ["type": "string"], "app": ["type": "string"], "url": ["type": "string"], "keys": ["type": "string"],
              "seconds": ["type": "number"], "enter": ["type": "boolean"],
            ],
          ],
        ], "image": ["type": "boolean"],
      ],
    ]
    func mend(_ a: String, _ b: String, _ w: String) {
      let g = Mend.args(Loose.json(a)!, act)
      ok(same(g, b), "local, \(w): \(Loose.text(g))")
    }
    mend(#"{"steps":[{"do":"click","id":"7"}]}"#, #"{"steps":[{"do":"click","id":7}]}"#, "a number in quotes")
    mend(#"{"steps":[{"do":"open","id":"","url":"spotify.com"}]}"#, #"{"steps":[{"do":"open","url":"spotify.com"}]}"#, "an empty number is dropped")
    mend(#"{"do":"open","app":"Notes","image":"true"}"#, #"{"steps":[{"do":"open","app":"Notes"}],"image":true}"#, "a step without its list")
    mend(#"{"steps":"[{\"do\":\"press\",\"keys\":[\"cmd\",\"s\"]}]"}"#, #"{"steps":[{"do":"key","keys":"cmd+s"}]}"#, "a list inside a string")
    mend(
      #"{"steps":[{"do":"search","url":"youtube.com/results?search_query=a"}]}"#,
      #"{"steps":[{"do":"open","url":"youtube.com/results?search_query=a"}]}"#, "a search that is an address")
    mend(#"{"steps":{"app":"Notes"}}"#, #"{"steps":[{"do":"open","app":"Notes"}]}"#, "one step, no verb")
    mend(
      #"{"steps":[{"action":"write","text":"","enter":1}]}"#, #"{"steps":[{"do":"type","text":"","enter":true}]}"#, "another word for the same step")
    mend(
      #"{"steps":[{"do":"type","text":"\\nחלב\\nלחם"},{"do":"type","text":"C:\\new"}]}"#,
      #"{"steps":[{"do":"type","text":"\nחלב\nלחם"},{"do":"type","text":"C:\\new"}]}"#, "a new line written out")
    ok(
      sift("I found the search results for you.").1.foreign && !sift("OK").1.foreign && !sift("Spotify פתוח עכשיו אצלך במחשב").1.foreign,
      "local, a sentence with no Hebrew in it")
    ok(
      Claim.waits("CONFIRM needed for delete: ask the user") && Claim.waits("NOT DONE: x") && !Claim.waits("done"),
      "local, a tool that did nothing is noticed")
    ok(
      Claim.instead("CONFIRM needed for delete: ask, then send", "מחקתי את כל הקבצים.")?.hasPrefix("זו מחיקה") == true
        && Claim.instead("CONFIRM needed for delete: ask", "")?.hasSuffix("?") == true
        && Claim.instead("CONFIRM needed for send: ask", "לשלוח לדנה ״מגיע״?") == nil, "local, what waits for a yes is asked, never told as done")
    ok(
      Claim.instead("NOT DONE: no connection", "שלחתי את זה") != nil
        && Claim.instead("NOT DONE: no connection", "אין חיבור ליומן, אפשר להוסיף בהגדרות.") == nil, "local, a failure is not told as done")
    // The three ways servers speak.
    var r = LocalReader(.ollama)
    _ = r.feed(
      #"{"message":{"role":"assistant","content":"","tool_calls":[{"function":{"name":"shell","arguments":{"command":"date"}}}]},"done":false}"#)
    let d = r.feed(#"{"message":{"content":"היי"},"done":true,"prompt_eval_count":1200}"#)
    let rc = r.end()
    ok(d.text == "היי" && d.done && d.used == 1200 && rc.count == 1 && rc[0].name == "shell" && !rc[0].id.isEmpty, "local, Ollama's lines")
    var q = LocalReader(.open)
    for l in [
      #"data: {"choices":[{"delta":{"content":"או"}}]}"#,
      #"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"x1","function":{"name":"act","arguments":"{\"steps\":"}}]}}]}"#,
      #"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"[{\"do\":\"click\"}]}"}}]}}]}"#,
    ] { _ = q.feed(l) }
    let qc = q.end()
    ok(
      q.feed("data: [DONE]").done && qc.count == 1 && qc[0].id == "x1" && same(qc[0].args, #"{"steps":[{"do":"click"}]}"#)
        && q.feed(#"data: {"error":{"message":"no room"}}"#).fault == "no room"
        && q.feed(#"data: {"choices":[],"usage":{"prompt_tokens":77}}"#).used == 77, "local, the OpenAI way")
    let s = LocalServer(kind: .ollama, base: "http://127.0.0.1:11434")
    let m = LocalModel(name: "gemma4:e4b", title: "", room: 131072, sees: true, thinks: true)
    let lines = [
      LocalLine(who: .user, text: "א"), LocalLine(who: .assistant, text: "", calls: [LocalCall(id: "1", name: "look", args: [:])]),
      LocalLine(who: .tool, text: "ok", call: "1", tool: "look"),
    ]
    let b = s.body(
      m, system: "s", lines: lines, tools: [["name": "look", "description": "", "inputSchema": ["type": "object"]]], room: 16384, words: 9,
      effort: "low")
    let bm = b["messages"] as? [[String: Any]] ?? []
    ok(
      bm.count == 4 && bm[3]["tool_name"] as? String == "look" && b["think"] as? Bool == false
        && (b["options"] as? [String: Any])?["num_ctx"] as? Int == 16384, "local, the body for Ollama")
    var o = s
    o.kind = .open
    let ob = o.body(m, system: "s", lines: lines, tools: [], room: 1, words: 9, effort: "low")
    let om = ob["messages"] as? [[String: Any]] ?? []
    ok(
      om[3]["tool_call_id"] as? String == "1"
        && ((om[2]["tool_calls"] as? [[String: Any]])?.first?["function"] as? [String: Any])?["arguments"] as? String == "{}" && ob["options"] == nil,
      "local, the body for the others")
    // Addresses and room.
    ok(
      LocalServer.roots("localhost:1234/") == ["http://localhost:1234"]
        && LocalServer.roots("http://10.0.0.5:8080/v1") == ["http://10.0.0.5:8080", "http://10.0.0.5:8080/v1"]
        && LocalServer.roots("http://h:1/v1/chat/completions") == ["http://h:1", "http://h:1/v1"] && LocalServer.roots("").count == 2
        && LocalServer.roots("ftp://x").isEmpty, "local, addresses as people type them")
    ok(
      ["http://127.0.0.1:1", "http://localhost:1", "http://192.168.1.4:1", "http://mini.local:1", "http://172.20.0.2:1", "http://mini:1"].allSatisfy(
        LocalServer.near) && !["https://api.example.com", "http://8.8.8.8", "http://172.40.0.1"].contains(where: LocalServer.near),
      "local, home and not home")
    ok(
      LocalServer.room(m, memory: 8 << 30, kind: .ollama) == 8192 && LocalServer.room(m, memory: 16 << 30, kind: .ollama) == 16384
        && LocalServer.room(m, memory: 32 << 30, kind: .studio) == 32768
        && LocalServer.room(LocalModel(name: "x", title: "", room: 4096), memory: 64 << 30, kind: .ollama) == 4096, "local, room by memory")
    ok(
      LocalServer.ollama("nomic-embed-text", 1, false, ["capabilities": ["embedding"]]) == nil
        && LocalServer.ollama(
          "a:latest", 1, false, ["capabilities": ["completion", "tools", "vision"], "model_info": ["gemma4.context_length": 131072]])
          == LocalModel(name: "a:latest", title: "a", size: 1, room: 131072, tools: true, sees: true),
      "local, what Ollama tells about a model")
    ok(
      LocalServer.studio([
        "type": "llm", "key": "q/a", "display_name": "A", "max_context_length": 40960,
        "capabilities": ["vision": false, "trained_for_tool_use": true], "loaded_instances": [["id": "q/a", "config": ["context_length": 4096]]],
      ])?.loaded == 4096 && LocalServer.studio(["type": "embedding", "key": "e"]) == nil, "local, what LM Studio tells about a model")
    for (s, y) in [
      ("טוב, זכרתי.", true), ("פתחתי את יוטיוב", true), ("כן, פתחתי קודם.", false), ("עוד לא שלחתי את זה", false), ("לפתוח? עוד לא פתחתי", false),
      ("השעה שלוש", false), ("בוצע.", true), ("אבדוק את זה ביוטיוב.", true), ("רגע, אני מחפש את זה", true), ("אני קלודי.", false),
      ("אפשר לבדוק את זה מחר", false),
    ] { ok(Claim.empty(s) == y, "local, said without doing: \(s)") }
    // which model
    let gb: UInt64 = 1 << 30
    let ol = LocalServer(kind: .ollama, base: LocalServer.ports[0])
    let far = LocalServer(kind: .open, base: "https://models.example.com")
    func p(_ n: String, _ size: Int64, _ s: LocalServer? = nil, tools: Bool = true, away: Bool = false, loaded: Int = 0) -> LocalPick {
      LocalPick(
        server: s ?? ol,
        model: LocalModel(name: n, title: n, size: size, room: 32768, tools: tools, sees: false, thinks: false, away: away, loaded: loaded))
    }
    let all = [p("s", 2 << 30), p("m", 6 << 30), p("l", 17 << 30), p("cloud", 0, away: true), p("dumb", 8 << 30, tools: false), p("x", 0, far)]
    ok(
      LocalPick.choice(all, "", memory: 16 * gb)?.model.name == "m" && LocalPick.choice(all, "", memory: 64 * gb)?.model.name == "l",
      "local: the largest that leaves room")
    ok(LocalPick.choice(all, "", memory: 2 * gb)?.model.name == "s", "local: the smallest when nothing leaves room")
    ok(LocalPick.choice(all, ol.base + "|cloud", memory: 16 * gb)?.model.name == "cloud", "local: what was chosen stays, also in the cloud")
    ok(LocalPick.choice(all, "gone|gone", memory: 16 * gb)?.model.name == "m", "local: a chosen model that is gone gives way")
    ok(
      LocalPick.choice([p("s", 2 << 30, loaded: 8192), p("m", 6 << 30)], "", memory: 16 * gb)?.model.name == "s", "local: one in memory comes first")
    ok(
      LocalPick.choice([p("cloud", 0, away: true), p("dumb", 1, tools: false), p("x", 0, far)], "", memory: 16 * gb) == nil,
      "local: never by itself to a model that is not here, or that has no tools")
    ok(
      p("l", 17 << 30).heavy(16 * gb) && !p("l", 17 << 30, LocalServer(kind: .ollama, base: "http://192.168.1.9:11434")).heavy(16 * gb),
      "local: heavy is about this computer only")
    ok(
      LocalAdvice.of(memory: 8 * gb) == nil && LocalAdvice.of(memory: 16 * gb)?.name == "gemma4:e4b"
        && LocalAdvice.of(memory: 48 * gb)?.name == "gemma4:e4b", "local: a suggestion that fits the memory")
    for (c, t, w) in [
      (0, "", "לא עונה"), (LocalFault.none, "", "אין במחשב מודל"), (500, "llama runner process has terminated: signal: killed", "זיכרון"),
      (400, "registry.ollama.ai/library/x does not support tools", "כלים"), (404, "model 'x' not found", "כבר לא נמצא"), (401, "", "מפתח"),
      (400, "the request exceeds the available context size", "ארוכה"), (500, "odd\nthing", "\u{2066}odd thing"),
    ] { ok(LocalFault.told(LocalFault(code: c, text: t)).contains(w), "local: says why \(c) \(t.prefix(20))") }
    // the entry in the Claude app's file
    let was = Data(#"{"globalShortcut":"","mcpServers":{"files":{"command":"/usr/bin/npx","args":["-y","x"]}},"n":1.5}"#.utf8)
    let at = "/Applications/Claudi.app/Contents/MacOS/Claudi"
    let on = try? HandsFile.with(at, was)
    let off = on.flatMap { try? HandsFile.with(nil, $0) }
    ok(
      HandsFile.command(was) == nil && HandsFile.command(on) == at
        && on.map { String(decoding: $0, as: UTF8.self).contains(at) && String(decoding: $0, as: UTF8.self).contains("--hands") } == true,
      "claude app: Claudi is added")
    ok(
      off.map { same(Loose.json(String(decoding: $0, as: UTF8.self)), String(decoding: was, as: UTF8.self)) } == true,
      "claude app: and leaves everything as it was")
    ok(
      HandsFile.command(try? HandsFile.with(at, nil)) == at && HandsFile.command(try? HandsFile.with(at, Data(" \n".utf8))) == at,
      "claude app: no file yet, or an empty one")
    for bad in ["{\"a\":1,}x", "[1]", "{\"mcpServers\":[]}"] {
      ok((try? HandsFile.with(at, Data(bad.utf8))) == nil, "claude app: a file that is not right is left alone")
    }
    let u = HandsFile.link("כמה זה 2+2 & למה?")?.absoluteString ?? ""
    ok(
      u.hasPrefix("claude://claude.ai/new?q=") && u.contains("2%2B2") && u.contains("%26") && !u.contains(" "),
      "claude app: the sentence travels whole")
    ok(
      (HandsFile.link(String(repeating: "שלום ", count: 3000))?.absoluteString.count ?? 99999) <= HandsFile.most,
      "claude app: a link is never too long")
  }
}
