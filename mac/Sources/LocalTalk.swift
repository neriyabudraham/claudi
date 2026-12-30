// LocalTalk: a conversation with a model that runs on the user's own computer. Ollama, LM Studio, or anything that speaks the OpenAI way.
// Small models make small mistakes: they write a tool call as plain text, think aloud in English, send "7" for 7, or answer with nothing.
// Everything that forgives them lives here. Foundation only, so it can be run and measured away from a Mac.
import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum LocalKind: String {
  case ollama, studio, open
  var title: String {
    switch self {
    case .ollama: "Ollama"
    case .studio: "LM Studio"
    case .open: "שרת מקומי"
    }
  }
}
struct LocalModel: Equatable, Identifiable {
  var name: String, title: String, size: Int64 = 0, room = 0, tools = true, sees = false, thinks = false, away = false, loaded = 0
  var id: String { name }
}  // room = the longest context it knows; away = it really runs on somebody's cloud; loaded = the context it is loaded with now
struct LocalCall { var id: String, name: String, args: [String: Any] }
struct LocalLine {
  enum Who: String { case user, assistant, tool }
  var who: Who, text: String, calls: [LocalCall] = [], pics: [Data] = [], call = "", tool = ""
}
struct LocalOut { var text: String, jpeg: Data? = nil, bad = false }
struct LocalFault: Error { var code: Int, text: String }  // code: HTTP status, 0 = the server cannot be reached

// MARK: the wire

/// One request, its answer line by line. Works the same on a Mac and on Linux.
final class LocalStream: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  private var buf = Data(), code = 200, out: AsyncThrowingStream<String, Error>.Continuation?
  static func lines(_ r: URLRequest) -> AsyncThrowingStream<String, Error> {
    AsyncThrowingStream { c in
      let d = LocalStream()
      d.out = c
      let f = URLSessionConfiguration.ephemeral
      f.timeoutIntervalForRequest = 900
      f.timeoutIntervalForResource = 7200  // a big model may take minutes to load and to read a long page
      let s = URLSession(configuration: f, delegate: d, delegateQueue: nil)
      let t = s.dataTask(with: r)
      c.onTermination = { _ in
        t.cancel()
        s.finishTasksAndInvalidate()
      }
      t.resume()
    }
  }
  func urlSession(
    _ s: URLSession, dataTask: URLSessionDataTask, didReceive r: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
  ) {
    code = (r as? HTTPURLResponse)?.statusCode ?? 200
    completionHandler(.allow)
  }
  func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive d: Data) {
    buf.append(d)
    guard code < 300 else { return }
    while let n = buf.firstIndex(of: 10) {
      let l = String(decoding: buf[buf.startIndex..<n], as: UTF8.self)
      buf = Data(buf[(n + 1)...])
      if !l.isEmpty { out?.yield(l) }
    }
  }
  func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) {
    if code >= 300 {
      out?.finish(throwing: LocalFault(code: code, text: LocalServer.said(buf)))
      return
    }
    if let e {
      out?.finish(throwing: (e as? URLError)?.code == .cancelled ? CancellationError() : LocalFault(code: 0, text: e.localizedDescription))
      return
    }
    if !buf.isEmpty { out?.yield(String(decoding: buf, as: UTF8.self)) }
    out?.finish()
  }
}

struct LocalServer: Equatable {
  var kind: LocalKind, base: String, key = "", version = ""
  static let ports = ["http://127.0.0.1:11434", "http://127.0.0.1:1234"]
  var here: Bool { LocalServer.near(base) }

  static func said(_ d: Data) -> String {  // the server's own words about a failure
    guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return String(decoding: d.prefix(600), as: UTF8.self) }
    if let e = j["error"] as? [String: Any] { return e["message"] as? String ?? "\(e)" }
    return j["error"] as? String ?? j["message"] as? String ?? j["detail"] as? String ?? String(decoding: d.prefix(600), as: UTF8.self)
  }
  static func fetch(_ u: String, key: String, body: [String: Any]? = nil, wait: Double = 4) async throws -> Data {
    guard let url = URL(string: u) else { throw LocalFault(code: 0, text: "bad address") }
    var r = URLRequest(url: url)
    r.timeoutInterval = wait
    if !key.isEmpty { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
    if let body {
      r.httpMethod = "POST"
      r.setValue("application/json", forHTTPHeaderField: "Content-Type")
      r.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }
    let d: Data
    let a: URLResponse
    do { (d, a) = try await URLSession.shared.data(for: r) } catch {
      if Task.isCancelled { throw CancellationError() }
      throw LocalFault(code: 0, text: error.localizedDescription)
    }
    let c = (a as? HTTPURLResponse)?.statusCode ?? 0
    guard (200..<300).contains(c) else { throw LocalFault(code: c, text: said(d)) }
    return d
  }
  static func object(_ u: String, key: String, body: [String: Any]? = nil, wait: Double = 4) async -> [String: Any]? {
    (try? await fetch(u, key: key, body: body, wait: wait)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
  }

  /// What the user typed, as roots worth trying: with or without http, /v1, /api, a trailing slash.
  static func roots(_ typed: String) -> [String] {
    var t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return ports }
    if !t.contains("://") { t = "http://" + t }
    while t.hasSuffix("/") { t.removeLast() }
    for e in ["/chat/completions", "/api/v1", "/api/v0", "/api/chat", "/api"] where t.hasSuffix(e) {
      t.removeLast(e.count)
      break
    }
    guard let u = URL(string: t), u.host != nil, ["http", "https"].contains(u.scheme ?? "") else { return [] }
    if t.hasSuffix("/v1") { return [String(t.dropLast(3)), t] }
    return [t]
  }
  /// Is this address on this computer or in this home?
  static func near(_ u: String) -> Bool {
    guard let h = URL(string: u)?.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]")) else { return false }
    if ["localhost", "::1", "0.0.0.0"].contains(h) || h.hasPrefix("127.") || h.hasSuffix(".local") || h.hasSuffix(".localhost") || h.hasPrefix("10.")
      || h.hasPrefix("192.168.") || h.hasPrefix("169.254.")
    {
      return true
    }
    let p = h.split(separator: ".").compactMap { Int($0) }
    if p.count == 4 { return (p[0] == 172 && (16...31).contains(p[1])) || (p[0] == 100 && (64...127).contains(p[1])) }
    return !h.contains(".") && !h.contains(":")
  }
  /// Everything that answers: at the typed address, or at the two usual places.
  static func find(_ typed: String, key: String) async -> [LocalServer] {
    var all: [LocalServer] = []
    for r in roots(typed) {
      if let s = await meet(r, key: key) {
        all.append(s)
        if !typed.isEmpty { break }
      }
    }
    return all
  }
  private static func meet(_ r: String, key: String) async -> LocalServer? {
    if !r.hasSuffix("/v1") {
      let first: Data?
      do { first = try await fetch(r + "/api/version", key: key) } catch {
        if (error as? LocalFault)?.code ?? 0 == 0 { return nil }
        first = nil
      }  // nobody is there: asking once is enough
      if let j = first.flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }), let v = j["version"] as? String {
        return LocalServer(kind: .ollama, base: r, key: key, version: v)
      }
      if let j = await object(r + "/api/v1/models", key: key), j["models"] is [Any] { return LocalServer(kind: .studio, base: r, key: key) }
    }
    for b in r.hasSuffix("/v1") ? [r] : [r + "/v1", r] {
      if let j = await object(b + "/models", key: key), j["data"] is [Any] { return LocalServer(kind: .open, base: b, key: key) }
    }
    return nil
  }
  func models() async throws -> [LocalModel] {
    switch kind {
    case .ollama:
      let j = try JSONSerialization.jsonObject(with: await LocalServer.fetch(base + "/api/tags", key: key, wait: 10)) as? [String: Any]
      let all = j?["models"] as? [[String: Any]] ?? []
      let me = self
      return await withTaskGroup(of: (Int, LocalModel?).self) { g in
        for (i, m) in all.enumerated() {
          let name = m["name"] as? String ?? ""
          let size = (m["size"] as? NSNumber)?.int64Value ?? 0
          let away = m["remote_host"] != nil || m["remote_model"] != nil
          g.addTask {
            (
              i,
              name.isEmpty
                ? nil
                : LocalServer.ollama(name, size, away, await LocalServer.object(me.base + "/api/show", key: me.key, body: ["model": name], wait: 10))
            )
          }
        }
        var got: [Int: LocalModel] = [:]
        for await (i, m) in g { if let m { got[i] = m } }
        return got.keys.sorted().compactMap { got[$0] }
      }
    case .studio:
      let j = try JSONSerialization.jsonObject(with: await LocalServer.fetch(base + "/api/v1/models", key: key, wait: 10)) as? [String: Any]
      return (j?["models"] as? [[String: Any]] ?? []).compactMap(LocalServer.studio)
    case .open:
      let j = try JSONSerialization.jsonObject(with: await LocalServer.fetch(base + "/models", key: key, wait: 10)) as? [String: Any]
      return (j?["data"] as? [[String: Any]] ?? []).compactMap(LocalServer.open)
    }
  }
  static func ollama(_ name: String, _ size: Int64, _ away: Bool, _ s: [String: Any]?) -> LocalModel? {
    let can = s?["capabilities"] as? [String]
    let i = s?["model_info"] as? [String: Any] ?? [:]
    if let can, !can.contains("completion") { return nil }  // an embedding model
    let room = i.first { $0.key.hasSuffix(".context_length") }.flatMap { ($0.value as? NSNumber)?.intValue } ?? 0
    return LocalModel(
      name: name, title: name.hasSuffix(":latest") ? String(name.dropLast(7)) : name, size: size, room: room, tools: can?.contains("tools") ?? true,
      sees: can?.contains("vision") ?? false, thinks: can?.contains("thinking") ?? false,
      away: away || s?["remote_host"] != nil || name.hasSuffix("-cloud") || name.hasSuffix(":cloud"))
  }
  static func studio(_ m: [String: Any]) -> LocalModel? {
    guard m["type"] as? String == "llm", let k = m["key"] as? String else { return nil }
    let c = m["capabilities"] as? [String: Any] ?? [:]
    let up = m["loaded_instances"] as? [[String: Any]] ?? []
    return LocalModel(
      name: k, title: m["display_name"] as? String ?? k, size: (m["size_bytes"] as? NSNumber)?.int64Value ?? 0,
      room: (m["max_context_length"] as? NSNumber)?.intValue ?? 0, tools: c["trained_for_tool_use"] as? Bool ?? true,
      sees: c["vision"] as? Bool ?? false, thinks: c["reasoning"] is [String: Any],
      loaded: up.compactMap { (($0["config"] as? [String: Any])?["context_length"] as? NSNumber)?.intValue }.max() ?? 0)
  }
  static func open(_ m: [String: Any]) -> LocalModel? {
    guard let k = m["id"] as? String, !k.lowercased().contains("embed") else { return nil }
    let meta = m["meta"] as? [String: Any] ?? [:]
    let room =
      ["context_length", "max_model_len", "context_window", "max_context_length"].compactMap { (m[$0] as? NSNumber)?.intValue }.first
      ?? (meta["n_ctx"] as? NSNumber ?? meta["n_ctx_train"] as? NSNumber)?.intValue ?? 0
    return LocalModel(name: k, title: k.split(separator: "/").last.map(String.init) ?? k, room: room)
  }
  /// LM Studio loads with a short context unless told otherwise.
  func load(_ m: LocalModel, room: Int) async throws {
    guard kind == .studio, m.loaded < min(room, 8192) else { return }
    _ = try await LocalServer.fetch(base + "/api/v1/models/load", key: key, body: ["model": m.name, "context_length": room], wait: 600)
  }

  /// How long a conversation this computer can hold comfortably.
  static func room(_ m: LocalModel, memory: UInt64, kind: LocalKind) -> Int {
    let gb = Int((memory + 512 << 20) >> 30)
    let most = gb >= 64 ? 65536 : gb >= 24 ? 32768 : gb >= 14 ? 16384 : 8192
    if kind == .open { return m.room > 0 ? min(m.room, 131072) : 16384 }
    if m.away { return m.room > 0 ? min(m.room, 131072) : 65536 }
    return m.room > 0 ? min(m.room, most) : most
  }
  func request(_ body: [String: Any]) throws -> URLRequest {
    guard let u = URL(string: base + (kind == .ollama ? "/api/chat" : kind == .studio ? "/v1/chat/completions" : "/chat/completions")) else {
      throw LocalFault(code: 0, text: "bad address")
    }
    var r = URLRequest(url: u)
    r.httpMethod = "POST"
    r.timeoutInterval = 900
    r.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if !key.isEmpty { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
    r.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    return r  // sorted: the same words every time, so the server's cache of the prompt holds
  }
  func body(_ model: LocalModel, system: String, lines: [LocalLine], tools: [[String: Any]], room: Int, words: Int, effort: String) -> [String: Any] {
    var m: [[String: Any]] = [["role": "system", "content": system]]
    for l in lines {
      switch l.who {
      case .user:
        if l.pics.isEmpty {
          m.append(["role": "user", "content": l.text])
        } else if kind == .ollama {
          m.append(["role": "user", "content": l.text, "images": l.pics.map { $0.base64EncodedString() }])
        } else {
          m.append([
            "role": "user",
            "content": [["type": "text", "text": l.text]]
              + l.pics.map { ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + $0.base64EncodedString()]] },
          ])
        }
      case .assistant:
        var a: [String: Any] = ["role": "assistant", "content": l.text]
        if !l.calls.isEmpty {
          a["tool_calls"] = l.calls.map { c -> [String: Any] in
            kind == .ollama
              ? ["function": ["name": c.name, "arguments": c.args]]
              : ["id": c.id, "type": "function", "function": ["name": c.name, "arguments": Loose.text(c.args)]]
          }
        }
        m.append(a)
      case .tool:
        m.append(
          kind == .ollama ? ["role": "tool", "content": l.text, "tool_name": l.tool] : ["role": "tool", "tool_call_id": l.call, "content": l.text])
      }
    }
    let t = tools.map {
      ["type": "function", "function": ["name": $0["name"] ?? "", "description": $0["description"] ?? "", "parameters": $0["inputSchema"] ?? [:]]]
        as [String: Any]
    }
    var b: [String: Any] = ["model": model.name, "messages": m, "stream": true]
    if !t.isEmpty { b["tools"] = t }
    if kind == .ollama {
      b["keep_alive"] = "30m"
      b["options"] = ["num_ctx": room, "num_predict": words]
      if model.thinks { b["think"] = model.name.contains("gpt-oss") ? (effort == "high" ? "medium" : "low") as Any : (effort == "high") as Any }
    }  // thinking first makes the user wait: only when they asked for the deep way
    else {
      b["max_tokens"] = words
      b["stream_options"] = ["include_usage": true]
    }
    return b
  }
}

/// The answer's lines, whichever way the server speaks.
struct LocalReader {
  struct Bit { var text = "", thinks = false, done = false, fault: String?, used = 0, cut = false }
  let kind: LocalKind
  private(set) var calls: [LocalCall] = []
  private var part: [Int: (id: String, name: String, raw: String)] = [:]
  init(_ k: LocalKind) { kind = k }
  mutating func feed(_ line: String) -> Bit {
    var b = Bit()
    var l = Substring(line)
    if kind != .ollama {
      guard l.hasPrefix("data:") else {
        if l.hasPrefix("{"), let j = Loose.json(line), j["error"] != nil { b.fault = LocalServer.said(Data(line.utf8)) }
        return b
      }
      l = l.dropFirst(5)
      while l.first == " " { l = l.dropFirst() }
      if l.hasPrefix("[DONE]") {
        b.done = true
        return b
      }
    }
    guard let j = Loose.json(String(l)) else { return b }
    if j["error"] != nil {
      b.fault = LocalServer.said(Data(l.utf8))
      return b
    }
    if kind == .ollama {
      let m = j["message"] as? [String: Any] ?? [:]
      b.text = m["content"] as? String ?? ""
      b.thinks = !(m["thinking"] as? String ?? "").isEmpty
      b.done = j["done"] as? Bool ?? false
      b.used = (j["prompt_eval_count"] as? NSNumber)?.intValue ?? 0
      b.cut = j["done_reason"] as? String == "length"
      for c in m["tool_calls"] as? [[String: Any]] ?? [] {
        let f = c["function"] as? [String: Any] ?? [:]
        add(c["id"] as? String, f["name"] as? String ?? "", f["arguments"])
      }
      return b
    }
    b.used = ((j["usage"] as? [String: Any])?["prompt_tokens"] as? NSNumber)?.intValue ?? 0
    guard let c = (j["choices"] as? [[String: Any]])?.first else { return b }
    let d = c["delta"] as? [String: Any] ?? c["message"] as? [String: Any] ?? [:]
    b.text = d["content"] as? String ?? ""
    b.thinks = !((d["reasoning_content"] ?? d["reasoning"]) as? String ?? "").isEmpty
    b.cut = c["finish_reason"] as? String == "length"
    for t in d["tool_calls"] as? [[String: Any]] ?? [] {
      let i = (t["index"] as? NSNumber)?.intValue ?? part.count
      let f = t["function"] as? [String: Any] ?? [:]
      var p = part[i] ?? ("", "", "")
      if let x = t["id"] as? String, !x.isEmpty { p.id = x }
      if let x = f["name"] as? String, !x.isEmpty { p.name = x }
      if let x = f["arguments"] as? String { p.raw += x } else if let x = f["arguments"] as? [String: Any] { p.raw = Loose.text(x) }
      part[i] = p
    }
    return b
  }
  mutating func end() -> [LocalCall] {
    for i in part.keys.sorted() {
      let p = part[i]!
      add(p.id, p.name, p.raw)
    }
    part = [:]
    return calls
  }
  private mutating func add(_ id: String?, _ name: String, _ a: Any?) {
    guard !name.isEmpty else { return }
    var o = a as? [String: Any] ?? [:]
    if let s = a as? String { o = Loose.json(s) ?? Loose.value(s) as? [String: Any] ?? [:] }
    calls.append(
      LocalCall(
        id: id.flatMap { $0.isEmpty ? nil : $0 } ?? "c" + UUID().uuidString.prefix(8),
        name: name.split(whereSeparator: { ":.".contains($0) }).last.map(String.init) ?? name, args: o))
  }
}

// MARK: forgiving

/// JSON as small models write it: no quotes around names, single quotes, a comma too many, a brace too few.
struct Loose {
  private let s: [Character]
  private var i = 0
  private static let mark: Character = "\u{E000}"  // gemma's own quote sign, <|"|>
  private init(_ t: String) { s = Array(t.replacingOccurrences(of: "<|\"|>", with: String(Loose.mark))) }
  static func json(_ t: String) -> [String: Any]? { try? JSONSerialization.jsonObject(with: Data(t.utf8)) as? [String: Any] }
  static func text(_ o: Any) -> String {
    (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) }
      ?? "{}"
  }
  static func value(_ t: String) -> Any? {
    var p = Loose(t)
    return p.value(")")
  }

  private mutating func blank() { while i < s.count, s[i].isWhitespace { i += 1 } }
  private mutating func value(_ end: Character) -> Any? {
    blank()
    guard i < s.count else { return nil }
    switch s[i] {
    case "{":
      i += 1
      return object("}")
    case "[":
      i += 1
      return array()
    case "\"", "'", Loose.mark: return quoted()
    default:
      let a = i
      while i < s.count, !",}]\n".contains(s[i]), s[i] != end { i += 1 }
      let w = String(s[a..<i]).trimmingCharacters(in: .whitespaces)
      switch w {
      case "true", "True": return true
      case "false", "False": return false
      case "null", "None", "": return NSNull()
      default: return Int(w) ?? Double(w) ?? w
      }
    }
  }
  private mutating func quoted() -> String {
    let q = s[i]
    i += 1
    var o = ""
    while i < s.count, s[i] != q {
      if s[i] == "\\", q != Loose.mark, i + 1 < s.count {
        i += 1
        switch s[i] {
        case "n": o += "\n"
        case "t": o += "\t"
        case "r": break
        case "u":
          if i + 4 < s.count, let n = UInt32(String(s[(i + 1)...(i + 4)]), radix: 16), let u = Unicode.Scalar(n) {
            o.unicodeScalars.append(u)
            i += 4
          }
        default: o.append(s[i])
        }
      } else {
        o.append(s[i])
      }
      i += 1
    }
    i += 1
    return o
  }
  private mutating func object(_ end: Character) -> [String: Any] {
    var o: [String: Any] = [:]
    while true {
      while i < s.count, s[i].isWhitespace || s[i] == "," { i += 1 }
      guard i < s.count else { return o }
      if s[i] == end {
        i += 1
        return o
      }
      if "]})".contains(s[i]) { return o }
      var k = ""
      if "\"'".contains(s[i]) || s[i] == Loose.mark {
        k = quoted()
        blank()
      } else {
        while i < s.count, !":=,}])\n".contains(s[i]) {
          k.append(s[i])
          i += 1
        }
      }
      guard i < s.count, s[i] == ":" || s[i] == "=" else {
        if k.isEmpty { i += 1 }
        continue
      }
      i += 1
      k = k.trimmingCharacters(in: .whitespaces)
      if let v = value(end) { o[k] = v }
    }
  }
  private mutating func array() -> [Any] {
    var a: [Any] = []
    while true {
      while i < s.count, s[i].isWhitespace || s[i] == "," { i += 1 }
      guard i < s.count else { return a }
      if s[i] == "]" {
        i += 1
        return a
      }
      if "})".contains(s[i]) { return a }
      let was = i
      if let v = value("]") { a.append(v) }
      if i == was { i += 1 }
    }
  }

  /// Tool calls written as text, in any of the ways models do it.
  static func calls(_ text: String, _ names: [String]) -> [LocalCall] {
    var got: [LocalCall] = []
    func add(_ n: String, _ a: [String: Any]) { got.append(LocalCall(id: "c" + UUID().uuidString.prefix(8), name: n, args: a)) }
    if text.contains("<function=") {
      for f in text.components(separatedBy: "<function=").dropFirst() {
        guard let e = f.firstIndex(of: ">") else { continue }
        var a: [String: Any] = [:]
        let inside = f[f.index(after: e)...].components(separatedBy: "</function>")[0]
        for p in inside.components(separatedBy: "<parameter=").dropFirst() {
          guard let e = p.firstIndex(of: ">") else { continue }
          let v = p[p.index(after: e)...].components(separatedBy: "</parameter>")[0].trimmingCharacters(in: .whitespacesAndNewlines)
          a[String(p[..<e])] = v.hasPrefix("[") || v.hasPrefix("{") ? value(v) ?? v : v
        }
        add(String(f[..<e]), a)
      }
      return got
    }
    var p = Loose(text)
    var word = ""
    func take(_ v: Any?) {
      if let l = v as? [Any] {
        l.forEach(take)
        return
      }
      guard var o = v as? [String: Any] else { return }
      if let f = o["function"] as? [String: Any] { o = f }
      let n = (o["name"] ?? o["tool"] ?? o["function"] ?? o["tool_name"]) as? String
      let inner = o["arguments"] ?? o["parameters"] ?? o["args"] ?? o["input"]
      if let n {
        let a = inner as? [String: Any] ?? (inner as? String).flatMap { value($0) as? [String: Any] }
        add(n, a ?? (inner == nil ? o.filter { !["name", "tool", "function", "tool_name"].contains($0.key) } : [:]))
      } else if o["steps"] != nil || o["do"] != nil {
        add("act", o)
      } else if o["command"] is String {
        add("shell", o)
      }
    }
    while p.i < p.s.count {
      let c = p.s[p.i]
      if c.isLetter || c.isNumber || c == "_" {
        word.append(c)
        p.i += 1
        continue
      }
      let n = names.contains(word) ? word : ""
      if !n.isEmpty, c.isWhitespace || c == ":" {
        var k = p.i
        var dots = 0
        while k < p.s.count, p.s[k].isWhitespace || p.s[k] == ":" {
          if p.s[k] == ":" { dots += 1 }
          k += 1
        }
        if k < p.s.count, "{([".contains(p.s[k]) {
          p.i = k
          continue
        }
        var e = k
        while e < p.s.count, p.s[e].isLetter || p.s[e] == "_" { e += 1 }  // `act:` and under it `steps:[…]`, with no braces at all
        if dots == 1, e > k, e < p.s.count, ":=".contains(p.s[e]) {
          p.i = k
          word = ""
          add(n, p.object("}"))
          continue
        }
      }
      word = ""
      if c == "{" {
        p.i += 1
        let o = p.object("}")
        if n.isEmpty { take(o) } else { add(n, o) }
      } else if c == "[" {
        p.i += 1
        if n.isEmpty, p.i < p.s.count, p.s[p.i].isLetter { continue }
        let a = p.array()
        if n.isEmpty { take(a) } else { add(n, ["steps": a]) }
      } else if c == "(", !n.isEmpty {
        p.i += 1
        p.blank()
        if p.i < p.s.count, p.s[p.i] == "{" {
          p.i += 1
          add(n, p.object("}"))
        } else {
          add(n, p.object(")"))
        }
      } else {
        p.i += 1
      }
    }
    if got.isEmpty, let n = lone(text, names) { add(n, [:]) }
    return got
  }
  /// `release` and nothing else: the tools that need no details.
  static func lone(_ t: String, _ names: [String]) -> String? {
    let w = t.trimmingCharacters(in: CharacterSet.letters.inverted.subtracting(CharacterSet(charactersIn: "_")))
    return ["release", "look"].contains(w) && names.contains(w) ? w : nil
  }
}

/// Arguments that are almost right, made right by the tool's own schema.
enum Mend {
  private static let alike = [
    "goto": "open", "navigate": "open", "launch": "open", "select": "click", "tap": "click", "press": "key", "hotkey": "key", "write": "type",
    "input": "type", "enter_text": "type", "find": "search", "sleep": "wait",
  ]
  static func args(_ a: [String: Any], _ schema: [String: Any]) -> [String: Any] {
    let props = schema["properties"] as? [String: Any] ?? [:]
    var a = a
    if let s = props["steps"] as? [String: Any], a["steps"] == nil, let one = (s["items"] as? [String: Any])?["properties"] as? [String: Any] {
      let mine = a.filter { one[$0.key] != nil && props[$0.key] == nil || $0.key == "action" }
      if !mine.isEmpty {
        a = a.filter { mine[$0.key] == nil }
        a["steps"] = [mine]
      }
    }
    return fields(a, props)
  }
  /// A command put among the steps of `act` is a call to `shell`.
  static func call(_ c: LocalCall, _ names: [String]) -> LocalCall {
    guard c.name == "act", names.contains("shell"), let l = c.args["steps"] as? [[String: Any]], !l.isEmpty, l.allSatisfy({ $0["command"] is String })
    else { return c }
    var c = c
    c.name = "shell"
    c.args = ["command": l.compactMap { $0["command"] as? String }.joined(separator: " && ")]
    return c
  }
  private static func fields(_ a: [String: Any], _ props: [String: Any]) -> [String: Any] {
    var o: [String: Any] = [:]
    for (k, v) in a {
      if v is NSNull { continue }
      guard let p = props[k] as? [String: Any] else {
        o[k] = v
        continue
      }
      if let x = fit(v, p, k) { o[k] = x }
    }
    guard let all = (props["do"] as? [String: Any])?["enum"] as? [String] else { return o }
    if o["do"] == nil, let x = a["action"] as? String {
      o["do"] = x
      o["action"] = nil
    }
    if let d = o["do"] as? String {
      let w = d.lowercased().replacingOccurrences(of: "-", with: "_").replacingOccurrences(of: " ", with: "_")
      if all.contains(w) { o["do"] = w } else if let x = alike[w], all.contains(x) { o["do"] = x }
      if o["do"] as? String == "search", o["text"] == nil, o["url"] != nil, all.contains("open") { o["do"] = "open" }
    } else if o["app"] != nil || o["url"] != nil {
      o["do"] = all.contains("open") ? "open" : "goto"
    } else if o["id"] != nil, o["text"] == nil {
      o["do"] = "click"
    } else if o["keys"] != nil {
      o["do"] = "key"
    }
    return o
  }
  /// "\\n" written out where a new line was meant. A path like C:\\new stays as it is.
  static func lines(_ t: String) -> String {
    t.contains("\\n") && t.range(of: "[A-Za-z]:\\\\", options: .regularExpression) == nil ? t.replacingOccurrences(of: "\\n", with: "\n") : t
  }
  private static func fit(_ v: Any, _ p: [String: Any], _ k: String) -> Any? {
    let t = p["type"] as? String ?? (p["type"] as? [String])?.first ?? ""
    let s = (v as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    let n = v as? NSNumber
    switch t {
    case "integer":
      if let s { return Int(s.trimmingCharacters(in: CharacterSet(charactersIn: "#[]()"))) ?? Double(s).flatMap { Int(exactly: $0.rounded()) } }
      if let l = v as? [Any], l.count == 1 { return fit(l[0], p, k) }
      return n.map { $0.intValue } ?? v
    case "number":
      if let s { return Double(s) }
      return v
    case "boolean":
      if let s { return ["true", "yes", "1"].contains(s.lowercased()) ? true : ["false", "no", "0", ""].contains(s.lowercased()) ? false : nil }
      return n.map { $0.boolValue } ?? v
    case "string":
      if let s { return s.isEmpty && !["text", "value"].contains(k) ? nil : ["text", "value"].contains(k) ? Mend.lines(v as? String ?? s) : v }
      if let l = v as? [Any] { return l.map { "\($0)" }.joined(separator: k == "keys" ? "+" : " ") }
      if v is [String: Any] { return Loose.text(v) }
      return n.map { $0.stringValue } ?? v
    case "array":
      let i = p["items"] as? [String: Any] ?? [:]
      var l: [Any]
      if let x = v as? [Any] {
        l = x
      } else if let s {
        l =
          s.hasPrefix("[") || s.hasPrefix("{")
          ? {
            let x = Loose.value(s)
            return x as? [Any] ?? x.map { [$0] } ?? []
          }() : s.isEmpty ? [] : [s]
      } else {
        l = [v]
      }
      return l.compactMap { fit($0, i, "") }
    case "object":
      var o = v as? [String: Any]
      if let s, o == nil { o = Loose.value(s) as? [String: Any] }
      guard let o else { return nil }
      return (p["properties"] as? [String: Any]).map { fields(o, $0) } ?? o
    default: return v
    }
  }
}

/// What of the answer the user should hear. Reasoning, and tool calls written as text, are held back.
struct Sift {
  struct End { var show = "", calls: [LocalCall] = [], leaked = false, garbled = false, foreign = false }  // foreign = a whole sentence, and not one Hebrew letter
  private let names: [String]
  private var pend = "", held = "", lead = "", said = "", thinking = false, holding = false, open = false, leak = false, fresh = true
  init(_ names: [String]) { self.names = names }
  static func hebrew(_ c: Character) -> Bool { c.unicodeScalars.first.map { (0x5D0...0x5EA).contains($0.value) } ?? false }
  static func latin(_ c: Character) -> Bool { c.isASCII && c.isLetter }
  static func share(_ t: some StringProtocol) -> (Int, Int) { (t.filter(hebrew).count, t.filter(latin).count) }
  private static let aloud = ["okay, ", "ok, ", "the user", "let me", "we need", "i need", "i should", "first, ", "so, ", "hmm", "alright"]
  private static let before = ["call:", "action:", "tool:", "function:", "tool_call:", "action: ", "tool: "]
  private static let marks = ["<|\"|>", "<think>", "</think>", "<tool_call", "<|tool", "<function=", "```", "[TOOL_CALLS]"]

  mutating func feed(_ t: String) -> String {
    pend += t
    var out = ""
    while true {
      if thinking {
        if let r = pend.range(of: "</think>") {
          pend = String(pend[r.upperBound...])
          thinking = false
          continue
        }
        pend = String(pend.suffix(7))
        return out
      }
      if holding {
        held += pend
        pend = ""
        return out
      }
      let mid = Sift.marks.compactMap { m in pend.range(of: m).map { ($0, m) } }.min { $0.0.lowerBound < $1.0.lowerBound }
      let (line, sure) = start()
      if let line, sure, mid.map({ line <= $0.0.lowerBound }) ?? true {
        out += gate(String(pend[..<line]))
        held = String(pend[line...])
        pend = ""
        holding = true
        return out
      }
      if let (r, m) = mid {
        let before = String(pend[..<r.lowerBound])
        if m == "</think>" {
          lead = ""
          said = ""
          leak = false
          pend = String(pend[r.upperBound...])
          continue
        }  // the opening sign was in the server's own template: all of it was thinking
        out += gate(before)
        if m == "<think>" {
          pend = String(pend[r.upperBound...])
          thinking = true
          continue
        }
        held = String(pend[r.lowerBound...])
        pend = ""
        holding = true
        return out
      }
      var keep = line ?? pend.endIndex
      for m in Sift.marks {
        for n in (1..<m.count).reversed() where pend.hasSuffix(m.prefix(n)) {
          keep = min(keep, pend.index(pend.endIndex, offsetBy: -n))
          break
        }
      }
      out += gate(String(pend[..<keep]))
      pend = String(pend[keep...])
      return out
    }
  }
  /// The first line that begins like a tool call; `sure` = it is one, otherwise it may still become one.
  private func start() -> (String.Index?, Bool) {
    var i = pend.startIndex
    var at = fresh
    while true {
      if at {
        let e = pend[i...].firstIndex(of: "\n") ?? pend.endIndex
        let last = e == pend.endIndex
        let w = pend[i..<e].drop { $0 == " " }
        if w.hasPrefix("{") || w.hasPrefix("[{") { return (i, true) }
        if last, w == "[" { return (i, false) }
        for n in names {
          for x in [n] + Sift.before.map({ $0 + n }) {
            if w.hasPrefix(x) {
              let r = w.dropFirst(x.count).drop { $0 == " " }
              if let f = r.first { if "{([:".contains(f) { return (i, true) } } else if last { return (i, false) }
            } else if last, !w.isEmpty, x.hasPrefix(w) {
              return (i, false)
            }
          }
        }
      }
      guard let n = pend[i...].firstIndex(of: "\n") else { return (nil, false) }
      i = pend.index(after: n)
      at = true
    }
  }
  private mutating func gate(_ t: String) -> String {  // nothing is said before the first Hebrew letter: until then it may be thinking aloud
    guard !t.isEmpty else { return "" }
    fresh = t.last == "\n"
    said += t
    if open { return t }
    if leak { return "" }
    lead += t
    guard let i = lead.firstIndex(where: Sift.hebrew) else { return "" }
    let n = Sift.share(lead[..<i]).1
    if n > 60 || n > 12 && Sift.aloud.contains(where: lead.drop(while: { $0.isWhitespace }).lowercased().hasPrefix) {
      leak = true
      return ""
    }
    open = true
    let o = lead
    lead = ""
    return String(o.drop { $0.isWhitespace })
  }
  mutating func end() -> End {
    var e = End()
    if thinking { pend = "" }
    if holding {
      held += pend
      e.calls = Loose.calls(held, names)
      if e.calls.isEmpty {
        let body = held.replacingOccurrences(of: "```", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if held.hasPrefix("```"), !body.contains("{"), open || Sift.share(body).0 > 0 { e.show = body } else { e.garbled = true }
      }
    } else if !pend.isEmpty {
      if let n = Loose.lone(pend, names), !open { e.calls = Loose.calls(n, names) } else { e.show = gate(pend) }
    }
    pend = ""
    guard !open, e.calls.isEmpty, e.show.isEmpty, !e.garbled else { return e }
    let t = said.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.isEmpty { return e }
    if let n = Loose.lone(t, names) {
      e.calls = Loose.calls(n, names)
      return e
    }
    if !leak, t.count <= 80 {
      e.show = t
      let (h, l) = Sift.share(t)
      e.foreign = h == 0 && l > 20
      return e
    }
    if let p = t.components(separatedBy: "\n").last(where: {
      let (h, l) = Sift.share($0)
      return h > 3 && h > l * 2
    }) {
      e.show = p.trimmingCharacters(in: .whitespaces)
    } else {
      e.leaked = true
    }
    return e
  }
}

// MARK: the conversation

/// Small models like to say that something was done, or is about to be, without doing it.
enum Claim {
  static let done: Set = [
    "זכרתי", "רשמתי", "שמרתי", "פתחתי", "סגרתי", "מחקתי", "שלחתי", "הפעלתי", "כיביתי", "כתבתי", "הוספתי", "שיניתי", "העברתי", "יצרתי", "הדלקתי",
    "עצרתי", "ניגנתי", "בוצע", "הושלם", "נשמר", "נפתח", "נמחק", "נשלח",
  ]
  private static let
    soon: Set = [
      "אבדוק", "אחפש", "אפתח", "אעשה", "אכתוב", "אשמור", "אזכור", "ארשום", "אמחק", "אסגור", "אפעיל", "אנגן", "אשלח", "אריץ", "אנסה", "פותח", "מחפש",
      "בודק", "מפעיל", "מוחק", "שומר", "כותב", "מנגן", "רושם",
    ],
    before: Set = ["רגע", "שנייה", "עכשיו", "אז", "אני", "טוב", "בסדר", "בטח", "סבבה", "הבנתי", "מיד", "כבר", "אוקיי"]
  static func empty(_ t: String) -> Bool {
    let w = t.split(whereSeparator: { !$0.isLetter && $0 != "\"" && $0 != "'" }).map(String.init)
    guard let f = w.first, f != "כן", f != "לא", !t.contains("?") else { return false }
    if let x = w.first(where: { !before.contains($0) }), soon.contains(x) { return true }
    for (i, x) in w.enumerated() where done.contains(x) { if i == 0 || !["לא", "עוד", "כבר", "אם", "טרם"].contains(w[i - 1]) { return true } }
    return false
  }
  /// The tool did nothing: the user has to agree first, or it cannot be done.
  static func waits(_ t: String) -> Bool { t.hasPrefix("CONFIRM needed for ") || t.hasPrefix("NOT DONE") }
  /// What to say in our own words, when the model says it was done, or asks nothing. nil = the model's words are right.
  static func instead(_ held: String, _ words: String) -> String? {
    if !held.hasPrefix("CONFIRM") { return words.isEmpty || empty(words) ? "זה לא הסתדר, ולא נעשה כלום. לנסות בדרך אחרת?" : nil }
    if words.contains("?") { return nil }
    let w = held.prefix { $0 != ":" }.lowercased()
    return
      (w.contains("delete")
      ? "זו מחיקה"
      : w.contains("pay") ? "זה תשלום" : w.contains("send") ? "זו שליחה" : w.contains("restart") ? "זו הפעלה מחדש או כיבוי" : "זה דורש אישור שלך")
      + ", ולכן עוד לא עשיתי את זה. לאשר?"
  }
}

@MainActor final class LocalTalk {
  struct Ways {
    var text: (String) -> Void, tool: (String) -> Void, alive: () -> Void, run: (LocalCall) async -> LocalOut, extra: () -> String?, over: () -> Bool
  }
  let server: LocalServer, model: LocalModel, room: Int, system: String, tools: [[String: Any]], effort: String
  var lines: [LocalLine] = []
  private let names: [String]
  private var ratio = 2.6, sent = 0
  private(set) var used = 0  // characters to a token, learned from what the server counts
  init(_ s: LocalServer, _ m: LocalModel, room: Int, system: String, tools: [[String: Any]], effort: String) {
    server = s
    model = m
    self.room = room
    self.system = system
    self.tools = tools
    self.effort = effort
    names = tools.compactMap { $0["name"] as? String }
  }

  private func size(_ l: LocalLine) -> Int {
    l.text.count + l.calls.reduce(0) { $0 + $1.name.count + Loose.text($1.args).count } + 12 + Int(Double(l.pics.count * 900) * ratio)
  }
  private lazy var fixed = system.count + tools.reduce(0) { $0 + Loose.text($1).count }
  func trim() {
    if let p = lines.lastIndex(where: { !$0.pics.isEmpty }) { for i in lines.indices where i != p { lines[i].pics = [] } }  // an old picture of the screen only misleads
    let most = Int(Double(room - 2048) * ratio) - fixed
    func all() -> Int { lines.reduce(0) { $0 + size($1) } }
    guard all() > most * 8 / 10 else { return }
    let now = lines.lastIndex { $0.who == .user && !$0.text.hasPrefix("[") } ?? 0
    for i in lines.indices.dropLast(2) where lines[i].who == .tool && lines[i].text.count > 300 {
      lines[i].text = String(lines[i].text.prefix(200)) + "\n(shortened)"
      if all() < most * 6 / 10 { return }
    }
    var k = now
    while all() > most / 2, k > 0 {
      let n = lines[1...].firstIndex { $0.who == .user && !$0.text.hasPrefix("[") } ?? k
      guard n > 0, n <= k else { break }
      lines.removeFirst(n)
      k -= n
    }
  }
  /// After a stop the conversation must still make sense to the server.
  func repair() {
    if let l = lines.last(where: { $0.who == .assistant }), !l.calls.isEmpty {
      let done = Set(lines.filter { $0.who == .tool }.map(\.call))
      for c in l.calls where !done.contains(c.id) { lines.append(LocalLine(who: .tool, text: "stopped by the user", call: c.id, tool: c.name)) }
    }
    if lines.last?.who == .user || lines.last?.who == .tool { lines.append(LocalLine(who: .assistant, text: "(נעצר)")) }
  }
  /// The model in memory and the long prompt read, before they speak: the first answer then starts at once.
  func warm() async throws {
    try await server.load(model, room: room)
    var b = server.body(model, system: system, lines: [LocalLine(who: .user, text: "שלום")], tools: tools, room: room, words: 1, effort: "low")
    if server.kind == .ollama, model.thinks, !model.name.contains("gpt-oss") { b["think"] = false }
    var r = LocalReader(server.kind)
    for try await l in LocalStream.lines(try server.request(b)) { if let f = r.feed(l).fault { throw LocalFault(code: 500, text: f) } }
  }
  func turn(_ w: Ways) async throws {
    var nudges = 0
    var last = ""
    var same = 0
    var acted = false
    var bad = false
    var checked = false
    var told = false
    var held: String?
    for _ in 0..<25 {
      try Task.checkCancellation()
      trim()
      sent = fixed + lines.reduce(0) { $0 + size($1) }
      var sift = Sift(names)
      var r = LocalReader(server.kind)
      var spoke = ""
      func put(_ t: String) {
        guard !t.isEmpty else { return }
        if held != nil {
          spoke += t
          return
        }
        let mute = checked && !acted && !spoke.contains(where: \.isLetter)
        spoke += t
        if !mute { w.text(t) } else if spoke.contains(where: \.isLetter) { w.text(spoke) }
      }
      for try await l in LocalStream.lines(
        try server.request(
          server.body(model, system: system, lines: lines, tools: tools, room: room, words: effort == "high" ? 6000 : 3000, effort: effort)))
      {
        w.alive()
        let b = r.feed(l)
        if let f = b.fault { throw LocalFault(code: 500, text: f) }
        put(sift.feed(b.text))
        if b.used > 0 {
          used = b.used
          if sent > 4000 { ratio = min(6, max(1.2, Double(sent) / Double(b.used))) }
        }
      }
      try Task.checkCancellation()
      let end = sift.end()
      var calls = r.end()
      if calls.isEmpty {
        calls = end.calls
        if end.foreign, calls.isEmpty, !told {
          told = true
          lines.append(LocalLine(who: .assistant, text: end.show))
          lines.append(
            LocalLine(who: .user, text: "[Say that in Hebrew, in one short sentence. If they asked for words in another language, say those words.]"))
          continue
        }
        put(end.show)
      }
      for i in calls.indices {
        calls[i] = Mend.call(calls[i], names)
        if let s = tools.first(where: { $0["name"] as? String == calls[i].name })?["inputSchema"] as? [String: Any] {
          calls[i].args = Mend.args(calls[i].args, s)
        }
      }
      let words = spoke.trimmingCharacters(in: .whitespacesAndNewlines)
      if let h = held {
        held = nil
        if calls.isEmpty, let t = Claim.instead(h, words) {
          lines.append(LocalLine(who: .assistant, text: t))
          w.text(t + "\n")
          return
        }
        if !words.isEmpty { w.text(words) }
      }  // nothing is said to be done while it waits for their yes
      if calls.isEmpty {
        if checked, !acted, !words.isEmpty, !words.contains(where: \.isLetter) {
          lines.removeLast()
          return
        }  // it had nothing to do after all
        if !acted, !checked, Claim.empty(words) {
          checked = true
          lines.append(LocalLine(who: .assistant, text: words))
          w.text("\n")
          lines.append(
            LocalLine(
              who: .user,
              text:
                "[You called no tool, so nothing happened yet. If they asked for an action, call the tool now. If they did not, answer with a single dot.]"
            ))
          continue
        }
        if !words.isEmpty {
          lines.append(LocalLine(who: .assistant, text: words))
          w.text("\n")
          guard let x = w.extra() else { return }
          lines.append(LocalLine(who: .user, text: x))
          continue
        }
        nudges += 1
        if nudges > 2 {
          let t = acted && !bad ? "בוצע." : "לא הצלחתי הפעם. אפשר לנסות לבקש במילים אחרות?"
          lines.append(LocalLine(who: .assistant, text: t))
          w.text(t + "\n")
          return
        }
        lines.append(LocalLine(who: .assistant, text: "…"))
        lines.append(
          LocalLine(
            who: .user,
            text: end.garbled
              ? "[That tool call could not be read. Make the call again, as a real tool call.]"
              : end.leaked
                ? "[Do not think aloud. Call a tool now, or answer in Hebrew in one short sentence.]"
                : acted
                  ? "[Tell them in one short Hebrew sentence what was done or found.]"
                  : "[Your answer was empty. Call a tool now, or answer in Hebrew in one short sentence.]"))
        continue
      }
      lines.append(LocalLine(who: .assistant, text: words, calls: calls))
      if !words.isEmpty { w.text("\n") }
      var pic: Data?
      for c in calls {
        try Task.checkCancellation()
        w.tool(c.name)
        let sign = c.name + Loose.text(c.args)
        same = sign == last ? same + 1 : 0
        last = sign
        var o: LocalOut
        if same >= 4 {
          lines.append(LocalLine(who: .tool, text: "stopped: the same call again and again", call: c.id, tool: c.name))
          let t = "ניסיתי כמה פעמים וזה לא הסתדר. אפשר לנסות לבקש אחרת."
          repair()
          lines[lines.count - 1].text = t
          w.text(t + "\n")
          return
        }
        if !names.contains(c.name) {
          o = LocalOut(text: "there is no tool named \(c.name). The tools are: \(names.joined(separator: ", "))", bad: true)
        } else {
          o = await w.run(c)
          acted = true
        }
        try Task.checkCancellation()
        bad = o.bad
        if Claim.waits(o.text) { held = o.text }
        if same >= 2 { o.text += "\n(You made this exact call \(same + 1) times. Try something else, or tell them what is in the way.)" }
        let most = max(1500, Int(Double(room) * ratio * 0.3))
        if o.text.count > most { o.text = String(o.text.prefix(most)) + "\n(cut: there was more)" }
        lines.append(LocalLine(who: .tool, text: o.text.isEmpty ? "ok" : o.text, call: c.id, tool: c.name))
        if let j = o.jpeg, model.sees { pic = j }
      }
      if let pic { lines.append(LocalLine(who: .user, text: "[The picture from the last tool.]", pics: [pic])) }
      if w.over() { return }
      if let x = w.extra() { lines.append(LocalLine(who: .user, text: x)) }
    }
    let t = "זה נהיה ארוך מדי, אז עצרתי כאן. להמשיך?"
    lines.append(LocalLine(who: .assistant, text: t))
    w.text(t + "\n")
  }
}
