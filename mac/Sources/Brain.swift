// Brain: Claude. One warm conversation, reached through Claude Code (local, SSH, or a server that dials in) or the Anthropic API.
import Foundation

protocol Brain: AnyObject {
  func open()
  func close()
  func say(_ text: String)  // also while Claude is working: it joins the running turn
  func interrupt()
  func again() -> Bool  // nothing arrives any more: ask anew from the same point
  func pack()  // they are away: sum up a long conversation now, so that it does not stop their work later
  var packing: Bool { get }
  func near()  // they have just called him: a sentence is about to come
  var bare: Bool { get }  // wants only their own sentence, without what the Mac adds around it
}
extension Brain {
  func again() -> Bool { false }
  func pack() {}
  var packing: Bool { false }
  func near() {}
  var bare: Bool { false }
}
struct BrainEvents { var text: (String) -> Void, tool: (String) -> Void, done: () -> Void, alive: () -> Void = {}, state: (String?) -> Void }  // alive = anything at all arrived

// Claude Code in stream-json mode. `Pipe` = how the lines travel.
protocol LinePipe: AnyObject {
  var onLine: ((String) -> Void)? { get set }
  var onClose: ((String) -> Void)? { get set }
  func open()
  func send(_ s: String)
  func close()
}

final class CodeBrain: Brain {
  private let ev: BrainEvents, seat: Seat
  private let make: () -> LinePipe
  private var pipe: LinePipe?, busy = 0, up = false, closed = false, tries = 0, warming = false, lost = 0, load = 0, tidy = false, broke = false,
    waiting: [String] = []
  private(set) var packing = false
  private var kind = "", until: Date?, sad = false
  private(set) var hands = ""  // what came with a failed answer, when a used-up quota is back, and whether the last answer failed
  init(_ ev: BrainEvents, _ seat: Seat = .main, _ make: @escaping () -> LinePipe) {
    self.ev = ev
    self.seat = seat
    self.make = make
  }
  static func hands(port: Int, token: String, seat: Seat) -> String {
    "{\"mcpServers\":{\"mac\":{\"type\":\"http\",\"url\":\"http://127.0.0.1:\(port)/mcp?lane=\(seat.lane)\",\"headers\":{\"Authorization\":\"Bearer \(token)\"}}}}"
  }
  static func args(hands: String, seat: Seat) -> [String] {  // hands = a private file. Never the key itself: `ps` shows arguments to everyone on the machine
    [
      "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--model", seat.model,
      "--fallback-model", seat.model.contains("sonnet") ? "claude-haiku-5-5" : "claude-sonnet-5-6", "--effort", seat.effort, "--tools", "WebSearch",
      "--strict-mcp-config", "--mcp-config", hands, "--allowedTools", "mcp__mac,WebSearch", "--setting-sources", "", "--no-session-persistence",
      "--system-prompt", seat.system,
    ]
  }
  func open() {
    closed = false
    up = false
    warming = false
    lost = 0
    packing = false
    tidy = false
    load = 0
    kind = ""
    sad = false
    if !seat.helper {
      Hands.shared.screen.whole = false
      Hands.shared.screen.forget(all: true)
    }
    let p = make()
    pipe = p
    p.onLine = { [weak self] l in DispatchQueue.main.async { self?.line(l) } }
    p.onClose = { [weak self, weak p] why in
      DispatchQueue.main.async {
        guard let self, let p, self.pipe === p, !self.closed else { return }
        if self.seat.helper {
          self.closed = true
          self.pipe = nil
          self.ev.state(why)
          if self.busy > 0 {
            self.busy = 0
            self.ev.done()
          }
          return
        }  // a helper does not dial again: Crew decides
        log("brain closed: \(why)")
        self.pipe = nil
        self.up = false
        self.warming = false
        self.ev.state(why)
        if self.busy > 0 {
          self.busy = 0
          self.waiting = []
          self.ev.done()
        }
        self.tries += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + min(20, 0.6 * pow(1.7, Double(self.tries)))) {
          if !self.closed, self.pipe == nil { self.open() }
        }
      }
    }
    p.open()
  }
  func close() {
    closed = true
    pipe?.close()
    pipe = nil
  }
  func say(_ t: String) {
    busy += 1
    if sad {
      sad = false
      ev.state(nil)
    }  // a new question gets a new chance
    guard let pipe, up, !warming else {
      waiting.append(t)
      return
    }
    _ = pipe
    if tidy, !broke {
      broke = true
      cancel()
    }
    put(t)  // they are back early: the summing up waits for the next break
  }
  private func cancel() { pipe?.send(json(["type": "control_request", "request_id": UUID().uuidString, "request": ["subtype": "interrupt"]])) }
  func interrupt() {
    Act.drop(all: true, lane: seat.lane)
    guard busy > 0 else { return }
    if !seat.helper { Hands.shared.screen.forget() }
    cancel()
  }
  func pack() {
    guard up, !warming, !tidy, busy == 0, load > Config.shared.pack else { return }
    tidy = true
    broke = false
    log("he is away: summing up, context \(load / 1000)k")
    put(
      "/compact Keep it short: what he asked for, what was done and where it stands, names, values and pages still needed, and anything he said about how he wants things. No lists of screen elements and no element ids."
    )
  }
  func again() -> Bool {  // a frozen connection to the API can hold a turn for a minute; a new request answers in two seconds
    guard busy > 0, up, !warming, !packing else { return false }
    lost += 1
    interrupt()
    put(
      "[The line to you got stuck and your last answer was lost on the way; he did not stop you. Part of it may already be done, so look if needed, and go on from where you were.]"
    )
    return true
  }
  private func put(_ t: String) { pipe?.send(json(["type": "user", "message": ["role": "user", "content": t]])) }
  private var writing: [Int: String] = [:]  // the `act` and `page` calls Claude is writing right now
  func ready() {
    up = true
    ev.state(nil)
    if !waiting.isEmpty {
      drain()
    } else if !seat.helper {
      warming = true
      put("(warm-up before the user speaks: answer only with the word ok, no tools)")
    }
  }  // the first real answer then starts in under a second
  private func drain() {
    let w = waiting
    waiting = []
    if !w.isEmpty { put(w.joined(separator: "\n")) }
  }
  private func line(_ l: String) {
    guard let j = try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String: Any], let t = j["type"] as? String else {
      if !l.isEmpty { log("brain raw: \(l.prefix(200))") }
      return
    }
    if t != "claudi", !warming { ev.alive() }
    switch t {
    case "system":
      let k = j["subtype"] as? String ?? ""
      if k == "status" {
        packing = j["status"] as? String == "compacting"
        if packing, !tidy, !seat.helper { Conductor.note("רגע, מסדר לעצמי את כל מה שעשינו…") }
      }
      if k == "compact_boundary" {
        if !seat.helper { Hands.shared.screen.forget() }
        load = (j["compact_metadata"] as? [String: Any])?["post_tokens"] as? Int ?? 0
      }
      if !["init", "status", "thinking_tokens"].contains(k) {
        log("brain \(k) \(j["attempt"] ?? "") \(j["error_status"] ?? "") \(String(describing: j["error"] ?? "").prefix(80))")
      }  // retries, limits
      if k == "init" {
        hands = (j["mcp_servers"] as? [[String: Any]] ?? []).compactMap { $0["status"] as? String }.joined(separator: " ")
        if hands != "connected" { log("brain hands: \(hands.isEmpty ? "none" : hands)") }
      }
      if k == "api_retry", !warming, !seat.helper, (j["attempt"] as? Int ?? 0) > 1 {
        Conductor.note(Why.again(j["error"] as? String ?? "", j["error_status"] as? Int ?? 0))
      }
    case "claudi": if j["ready"] != nil { ready() }
    case "assistant": if let k = j["error"] as? String { kind = k }
    case "rate_limit_event":
      let i = j["rate_limit_info"] as? [String: Any] ?? [:]
      if i["status"] as? String == "rejected", let n = (i["resetsAt"] as? NSNumber)?.doubleValue {
        until = Date(timeIntervalSince1970: n > 1e11 ? n / 1000 : n)
      }
    case "stream_event":
      if warming { return }
      let e = j["event"] as? [String: Any] ?? [:]
      if let u = (e["message"] as? [String: Any])?["usage"] as? [String: Any] {
        load = ["input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"].reduce(0) { $0 + (u[$1] as? Int ?? 0) }
      }
      if let d = e["delta"] as? [String: Any], d["type"] as? String == "text_delta", let x = d["text"] as? String {
        ev.text(x)
      } else if let b = e["content_block"] as? [String: Any], b["type"] as? String == "tool_use" {
        let n = (b["name"] as? String ?? "").replacingOccurrences(of: "mcp__mac__", with: "")
        let id = b["id"] as? String ?? ""
        ev.text("\n")
        ev.tool(n)
        if n == "act" || n == "page" {
          writing[e["index"] as? Int ?? 0] = id
          Act.begin(id, n, lane: seat.lane)
        }
      } else if let d = e["delta"] as? [String: Any], let p = d["partial_json"] as? String {
        if let id = writing[e["index"] as? Int ?? 0] { Act.feed(id, p) }
      } else if e["type"] as? String == "message_start" {
        writing = [:]
        Act.drop(lane: seat.lane)
      } else if e["type"] as? String == "message_stop" {
        ev.text("\n")
      }
    case "result":
      if tidy {
        tidy = false
        log(broke ? "summing up put off: he is back" : "summed up, context \(load / 1000)k")
        return
      }
      let cut = lost > 0 && j["subtype"] as? String == "error_during_execution"
      lost = cut ? lost - 1 : 0
      if cut { return }  // the end of the stuck answer, not of the turn
      let warm = warming
      warming = false
      if !warm { busy = 0 }
      if j["is_error"] as? Bool != true { tries = 0 }
      if j["is_error"] as? Bool == true {
        let r = (j["result"] as? String) ?? ""
        let code = j["api_error_status"] as? Int ?? 0
        if !r.isEmpty || !kind.isEmpty {
          log("brain error: \(kind) \(code) \(r.prefix(300))")
          sad = true
          ev.state(Why.of(r, kind: kind, status: code, until: until))
        }  // his own stop has neither
      } else {
        if sad {
          sad = false
          ev.state(nil)
        }
        if warm { log("brain warm") }
      }
      kind = ""
      if warm {
        drain()
      } else {
        if !seat.helper { log("context \(load / 1000)k") }
        ev.done()
      }
    default: break
    }
  }
}
func json(_ o: Any) -> String {
  (try? JSONSerialization.data(withJSONObject: o, options: [.withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
}

final class LineBuffer {
  private var d = Data()
  func add(_ x: Data, _ f: (String) -> Void) {
    d.append(x)
    while let i = d.firstIndex(of: 10) {
      let l = d[d.startIndex..<i]
      f(String(decoding: l, as: UTF8.self))
      d = Data(d[d.index(after: i)...])
    }
  }
}

final class ProcessPipe: LinePipe {
  var onLine: ((String) -> Void)?, onClose: ((String) -> Void)?
  private let p = Process(), i = Pipe(), o = Pipe(), e = Pipe(), buf = LineBuffer(), ssh: String?, seat: Seat
  private var file: URL?
  private let wq = DispatchQueue(label: "brain.write")
  init(_ seat: Seat = .main, ssh: String? = nil) {
    self.seat = seat
    self.ssh = ssh
  }
  func open() {
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
    env["ENABLE_TOOL_SEARCH"] = "false"
    let port = Int(Config.shared.port)
    let hands = CodeBrain.hands(port: port, token: Config.secret("bridge"), seat: seat)
    if let ssh {  // Claude runs there; its hands come back here through -R
      guard ssh.range(of: "^[A-Za-z0-9._@-]+(:[0-9]+)?$", options: .regularExpression) != nil, !ssh.hasPrefix("-") else {
        onClose?("כתובת השרת לא תקינה")
        return
      }
      let hp = ssh.split(separator: ":")
      let there = Self.there(CodeBrain.args(hands: "$f", seat: seat))
      p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
      p.arguments =
        ["-T", "-o", "BatchMode=yes", "-o", "ServerAliveInterval=15"]
        + (seat.helper ? [] : ["-o", "ExitOnForwardFailure=yes", "-R", "127.0.0.1:\(port):127.0.0.1:\(port)"])
        + (hp.count > 1 ? ["-p", String(hp[1])] : []) + [String(hp[0]), there]
    } else {
      guard let bin = Cli.path else {
        DispatchQueue.main.async {
          Cli.shared.missed()
          self.onClose?(Cli.absent)
        }
        return
      }
      let f = Config.dir.appendingPathComponent("hands-\(seat.lane)-\(UUID().uuidString.prefix(8)).json")
      guard FileManager.default.createFile(atPath: f.path, contents: Data(hands.utf8), attributes: [.posixPermissions: 0o600]) else {
        onClose?("אין מקום לשמור הגדרות")
        return
      }
      file = f
      p.executableURL = URL(fileURLWithPath: bin)
      p.arguments = CodeBrain.args(hands: f.path, seat: seat)
    }
    p.environment = env
    p.currentDirectoryURL = Config.dir
    p.standardInput = i
    p.standardOutput = o
    p.standardError = e
    o.fileHandleForReading.readabilityHandler = { [weak self] h in
      let d = h.availableData
      if d.isEmpty { h.readabilityHandler = nil } else { self?.buf.add(d) { self?.onLine?($0) } }
    }
    var err = ""
    e.fileHandleForReading.readabilityHandler = { h in
      let d = h.availableData
      if d.isEmpty { h.readabilityHandler = nil } else { err = String((err + String(decoding: d, as: UTF8.self)).suffix(300)) }
    }
    p.terminationHandler = { [weak self] _ in
      self?.tidy()
      self?.onClose?(err.contains("Permission denied") ? "השרת דחה את ההתחברות" : "החיבור לקלוד נסגר")
      if !err.isEmpty { log("brain stderr: \(err)") }
    }
    do {
      try p.run()
      if ssh != nil { try i.fileHandleForWriting.write(contentsOf: Data((hands + "\n").utf8)) }
      onLine?("{\"type\":\"claudi\",\"ready\":1}")
    } catch { onClose?(error.localizedDescription) }
  }
  func send(_ s: String) { wq.async { [self] in try? i.fileHandleForWriting.write(contentsOf: Data((s + "\n").utf8)) } }
  func close() {
    p.terminationHandler = nil
    if p.isRunning { p.terminate() }
    tidy()
  }
  private func tidy() { if let file { try? FileManager.default.removeItem(at: file) } }
  static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
  static func there(_ args: [String]) -> String {  // the first line sent is the key; there it waits in a private file that goes away with the conversation
    "exec sh -c "
      + quote(
        "umask 077; f=$(mktemp) || exit 1; trap 'rm -f \"$f\"' EXIT HUP INT TERM; IFS= read -r k; printf %s \"$k\" > \"$f\"; k=; PATH=$HOME/.local/bin:/usr/local/bin:$PATH ENABLE_TOOL_SEARCH=false claude "
          + args.map { $0 == "$f" ? "\"$f\"" : quote($0) }.joined(separator: " "))
  }
}

// Direct API: the same tools, our own loop.
final class ApiBrain: Brain {
  private let ev: BrainEvents, seat: Seat
  private var msgs: [[String: Any]] = [], extra: [String] = [], run: Task<Void, Never>?
  init(_ ev: BrainEvents, _ seat: Seat = .main) {
    self.ev = ev
    self.seat = seat
  }
  func open() {
    if !seat.helper {
      Hands.shared.screen.whole = true
      Hands.shared.screen.forget(all: true)
    }
    ev.state(Config.secret("anthropic").isEmpty ? "חסר מפתח API" : nil)
  }
  func close() { run?.cancel() }
  func interrupt() {
    Act.drop(all: true, lane: seat.lane)
    run?.cancel()
  }
  func say(_ t: String) {
    if run != nil {
      extra.append(t)
      return
    }
    msgs.append(["role": "user", "content": t])
    go()
  }
  private func go() {
    run = Task { @MainActor in
      do { try await loop() } catch {
        if !Task.isCancelled, !(error is CancellationError) {
          log("api: \(error)")
          ev.state(Why.of(error))
        }
      }
      repair()
      run = nil
      ev.done()
      if !extra.isEmpty {
        msgs.append(["role": "user", "content": extra.joined(separator: "\n")])
        extra = []
        go()
      }
    }
  }
  private func repair() {  // an interrupted turn must still be a valid conversation
    if let l = msgs.last, l["role"] as? String == "assistant", let c = l["content"] as? [[String: Any]] {
      let u = c.filter { $0["type"] as? String == "tool_use" }
      if !u.isEmpty {
        msgs.append([
          "role": "user", "content": u.map { ["type": "tool_result", "tool_use_id": $0["id"]!, "content": "stopped by the user", "is_error": true] },
        ])
      }
    }
    if msgs.last?["role"] as? String == "user" { msgs.append(["role": "assistant", "content": "(נעצר)"]) }
  }
  private func trim() {  // keep only the two newest pictures and a bounded history
    var pics = 0
    for i in msgs.indices.reversed() {
      guard var c = msgs[i]["content"] as? [[String: Any]] else { continue }
      for k in c.indices {
        if var r = c[k]["content"] as? [[String: Any]], r.contains(where: { $0["type"] as? String == "image" }) {
          pics += 1
          if pics > 2 {
            r.removeAll { $0["type"] as? String == "image" }
            c[k]["content"] = r
          }
        }
      }
      msgs[i]["content"] = c
    }
    while msgs.count > 60, let n = msgs.dropFirst().firstIndex(where: { $0["role"] as? String == "user" && $0["content"] is String }) {
      msgs.removeFirst(n)
    }
  }
  @MainActor private func loop() async throws {
    let tools = Tools.list(seat.lane).map { ["name": $0["name"]!, "description": $0["description"]!, "input_schema": $0["inputSchema"]!] }
    let system = seat.system
    let lane = seat.lane
    for _ in 0..<40 {
      Act.drop(lane: lane)
      trim()
      var r = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
      r.httpMethod = "POST"
      r.timeoutInterval = 60
      r.setValue(Config.secret("anthropic"), forHTTPHeaderField: "x-api-key")
      r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
      r.setValue("application/json", forHTTPHeaderField: "content-type")
      r.httpBody = try JSONSerialization.data(withJSONObject: [
        "model": seat.model, "max_tokens": 6000, "stream": true, "output_config": ["effort": seat.effort], "cache_control": ["type": "ephemeral"],
        "system": system, "tools": tools, "messages": msgs,
      ])
      let (bytes, resp) = try await URLSession.shared.bytes(for: r)
      let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
      if code != 200 {
        var b = ""
        for try await l in bytes.lines { b += l }
        throw NSError(domain: "api", code: code, userInfo: [NSLocalizedDescriptionKey: String(b.prefix(2000))])
      }
      var blocks: [[String: Any]] = []
      var raw = ""
      var early: String?
      for try await l in bytes.lines {
        guard l.hasPrefix("data: "), let e = try? JSONSerialization.jsonObject(with: Data(l.dropFirst(6).utf8)) as? [String: Any] else { continue }
        switch e["type"] as? String {
        case "content_block_start":
          var b = e["content_block"] as! [String: Any]
          raw = ""
          early = nil
          if b["type"] as? String == "tool_use" {
            let n = b["name"] as? String ?? ""
            ev.text("\n")
            ev.tool(n)
            b["input"] = [String: Any]()
            if n == "act" || n == "page", let id = b["id"] as? String {
              early = id
              Act.begin(id, n, lane: lane)
            }
          }
          blocks.append(b)
        case "content_block_delta":
          let d = e["delta"] as! [String: Any]
          let i = blocks.count - 1
          if let x = d["text"] as? String {
            blocks[i]["text"] = (blocks[i]["text"] as? String ?? "") + x
            ev.text(x)
          } else if let x = d["partial_json"] as? String {
            raw += x
            if let early { Act.feed(early, x) }
          } else if let x = d["thinking"] as? String {
            blocks[i]["thinking"] = (blocks[i]["thinking"] as? String ?? "") + x
          } else if let x = d["signature"] as? String {
            blocks[i]["signature"] = x
          }
        case "content_block_stop":
          if blocks.last?["type"] as? String == "tool_use" {
            blocks[blocks.count - 1]["input"] = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) ?? [String: Any]()
          }
        case "error": throw NSError(domain: "api", code: 1, userInfo: [NSLocalizedDescriptionKey: json(e)])
        default: break
        }
      }
      blocks.removeAll { $0["type"] as? String == "text" && ($0["text"] as? String ?? "").isEmpty }
      if blocks.isEmpty { return }
      msgs.append(["role": "assistant", "content": blocks])
      ev.state(nil)
      ev.text("\n")
      let uses = blocks.filter { $0["type"] as? String == "tool_use" }
      if uses.isEmpty { return }
      var out: [[String: Any]] = []
      let hand = uses.indices.filter { ["act", "look"].contains(uses[$0]["name"] as? String ?? "") }
      let jobs = uses.indices.filter { !hand.contains($0) }.map { [$0] } + (hand.isEmpty ? [] : [hand])  // all at once, only the mouse one after the other
      let got = await withTaskGroup(of: [Int: ToolOut].self) { g in
        for j in jobs {
          g.addTask {
            var r: [Int: ToolOut] = [:]
            for i in j {
              r[i] = await Tools.call(
                uses[i]["name"] as? String ?? "", uses[i]["input"] as? [String: Any] ?? [:], id: uses[i]["id"] as? String, lane: lane)
            }
            return r
          }
        }
        var all: [Int: ToolOut] = [:]
        for await r in g { all.merge(r) { $1 } }
        return all
      }
      try Task.checkCancellation()
      for (i, u) in uses.enumerated() {
        let t = got[i] ?? ToolOut(text: "no result", isError: true)
        var c: [[String: Any]] = [["type": "text", "text": t.text.isEmpty ? "ok" : t.text]]
        if let j = t.jpeg { c.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": j.base64EncodedString()]]) }
        out.append(["type": "tool_result", "tool_use_id": u["id"]!, "content": c, "is_error": t.isError])
      }
      if !extra.isEmpty {
        out.append(["type": "text", "text": extra.joined(separator: "\n")])
        extra = []
      }
      msgs.append(["role": "user", "content": out])
      if !seat.helper, Conductor.shared.released { return }
    }
  }
}
