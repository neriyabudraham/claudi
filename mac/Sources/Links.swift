// Links: the user's own systems, reached directly instead of with the mouse. A connection is a tool server (MCP: an address, or a program on this computer), a plain web API,
// something the Mac itself offers, or the server that lends Claudi its Claude. Claude sees two tools: `use` runs one of theirs, `tools` looks one up.
// The keys stay in the keychain: they are added to a request on its way out and never reach Claude, the log or the sync.
import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
func sha256(_ s: String) -> Data { Data(SHA256.hash(data: Data(s.utf8))) }
#endif

struct Link: Codable, Equatable, Identifiable, Sendable {
  enum Kind: String, Codable, Sendable { case mcp, local, api, server, mac }
  enum Auth: String, Codable, Sendable { case none, bearer, header, query, oauth }
  var id: String, name: String, kind: Kind, url = "", command: [String] = [], auth = Auth.none, field = "", note = "", on = true
  init(
    id: String, name: String, kind: Kind, url: String = "", command: [String] = [], auth: Auth = .none, field: String = "", note: String = "",
    on: Bool = true
  ) {
    self.id = id
    self.name = name
    self.kind = kind
    self.url = url
    self.command = command
    self.auth = auth
    self.field = field
    self.note = note
    self.on = on
  }
  init(from d: Decoder) throws {  // a file of another version still opens
    let c = try d.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    kind = try c.decode(Kind.self, forKey: .kind)
    func s(_ k: CodingKeys) -> String { (try? c.decodeIfPresent(String.self, forKey: k)) ?? "" }
    name = s(.name).isEmpty ? id : s(.name)
    url = s(.url)
    field = s(.field)
    note = s(.note)
    auth = (try? c.decodeIfPresent(Auth.self, forKey: .auth)) ?? .none
    command = (try? c.decodeIfPresent([String].self, forKey: .command)) ?? []
    on = (try? c.decodeIfPresent(Bool.self, forKey: .on)) ?? true
  }
}
struct LinkTool: Codable, Equatable, Sendable {
  var name: String, about = "", schema = "{}", read = false, harsh = false, route = ""  // route: "GET /v1/things/{id}", for an operation of a described API
  var shape: [String: Any] { (try? JSONSerialization.jsonObject(with: Data(schema.utf8))) as? [String: Any] ?? [:] }
  // name(needed, optional?): what a call looks like, in one line
  var sign: String {
    let s = shape
    let p = s["properties"] as? [String: Any] ?? [:]
    let need = s["required"] as? [String] ?? []
    func one(_ k: String) -> String {
      let q = p[k] as? [String: Any] ?? [:]
      let e = (q["enum"] as? [Any])?.map { "\($0)" }.joined(separator: "|") ?? ""
      return k + (need.contains(k) ? "" : "?") + (e.isEmpty || e.count > 48 ? "" : ":" + e)
    }
    return "\(name)(\((need.filter { p[$0] != nil } + p.keys.filter { !need.contains($0) }.sorted()).map(one).joined(separator: ", ")))"
  }
}
struct LinkOut { var text: String, picture: Data? = nil, bad = false, ask: (word: String, what: String)? = nil }  // ask: the system itself wants the user's yes first

struct LinkTrouble: Error, Equatable {  // why a connection did not work: a code for the log, English for Claude, Hebrew for the user
  enum Code: String { case key, refused, quiet, offline, missing, busy, broken, odd, ended, unsafe, no, page, locked }
  let code: Code, more: String
  init(_ c: Code, _ m: String = "") {
    code = c
    more = m
  }
  var text: String {
    let t: String =
      switch code {
      case .key: "it wants the user to sign in again: tell them to open Claudi's settings, Tools, and connect it there"
      case .refused: "it refused: the key has no permission for this"
      case .quiet: "it did not answer in time"
      case .offline: "it cannot be reached right now"
      case .missing: "there is nothing at this address"
      case .busy: "it asks to slow down: too many requests"
      case .broken: "it failed on its own side"
      case .odd: "it answered something that cannot be read"
      case .ended: "its program stopped"
      case .unsafe: "blocked: the address is outside this connection"
      case .no: "it says no"
      case .page: "this is a web page, not a connection"
      case .locked: "the keychain of this Mac did not keep the key"
      }
    return more.isEmpty || code == .key ? t : t + " (\(more))"
  }
  var said: String {
    switch code {
    case .key: "צריך להתחבר מחדש"
    case .refused: "אין למפתח הזה הרשאה"
    case .quiet: "לא ענה בזמן"
    case .offline: "אי אפשר להגיע אליו כרגע"
    case .missing: "אין שום דבר בכתובת הזאת"
    case .busy: "מבקש להאט, יותר מדי בקשות"
    case .broken: "תקלה בצד שלהם"
    case .odd: "ענה משהו לא מובן"
    case .ended: "התוכנה שלו נסגרה"
    case .unsafe: "הכתובת לא מאובטחת. צריך כתובת שמתחילה ב-https"
    case .no: "סירב לבקשה"
    case .page: "זה דף אינטרנט, לא חיבור לכלים"
    case .locked: "צרור המפתחות של המק לא שמר את המפתח"
    }
  }
}

// One request to one address. No cookies, nothing kept, and no answer may send the key on to another address.
final class Net: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  typealias Answer = (code: Int, head: [String: String], body: Data)
  static let shared = Net()
  private struct Turn {
    let r: URLRequest, event: ((String, String) -> Bool)?, done: (Result<Answer, Error>) -> Void
    var code = 0, head: [String: String] = [:], body = Data(), lines: LineBuffer?, name = "", data = ""
  }
  private let l = NSLock()
  private var turns: [Int: Turn] = [:], net: URLSession!
  private override init() {
    super.init()
    let c = URLSessionConfiguration.ephemeral
    c.httpShouldSetCookies = false
    c.httpCookieStorage = nil
    c.urlCache = nil
    c.timeoutIntervalForRequest = 180
    c.httpAdditionalHeaders = ["User-Agent": "Claudi"]
    net = URLSession(configuration: c, delegate: self, delegateQueue: nil)
  }
  // event: gets a stream's events one by one; when it returns true nothing more is waited for
  func send(_ r: URLRequest, limit: Double = 30, event: ((String, String) -> Bool)? = nil) async throws -> Answer {
    var r = r
    var a = try await once(r, limit: limit, event: event)
    for _ in 0..<4 {  // moved to another door of the same host: the same request goes there with its key. To another host, never
      guard [301, 302, 303, 307, 308].contains(a.code), let from = r.url,
        let to = a.head["location"].flatMap({ URL(string: $0, relativeTo: from)?.absoluteURL }), to.scheme == from.scheme, to.host == from.host,
        to.port == from.port
      else { break }
      r.url = to
      if a.code < 307, r.httpMethod != "GET", r.httpMethod != "HEAD" {
        r.httpMethod = "GET"
        r.httpBody = nil
        r.setValue(nil, forHTTPHeaderField: "Content-Type")
      }
      a = try await once(r, limit: limit, event: event)
    }
    return a
  }
  private func once(_ r: URLRequest, limit: Double, event: ((String, String) -> Bool)?) async throws -> Answer {
    try await withCheckedThrowingContinuation { c in
      let t = net.dataTask(with: r)
      let id = t.taskIdentifier
      l.withLock { turns[id] = Turn(r: r, event: event, done: { c.resume(with: $0) }) }
      t.resume()
      DispatchQueue.global().asyncAfter(deadline: .now() + limit) {
        self.end(id, .failure(LinkTrouble(.quiet)))
        t.cancel()
      }
    }
  }
  private func end(_ id: Int, _ r: Result<Answer, Error>) { l.withLock { turns.removeValue(forKey: id) }?.done(r) }
  func urlSession(
    _ s: URLSession, task t: URLSessionTask, willPerformHTTPRedirection a: HTTPURLResponse, newRequest q: URLRequest,
    completionHandler go: @escaping (URLRequest?) -> Void
  ) { go(nil) }  // send() decides
  func urlSession(
    _ s: URLSession, dataTask t: URLSessionDataTask, didReceive a: URLResponse,
    completionHandler go: @escaping (URLSession.ResponseDisposition) -> Void
  ) {
    if let a = a as? HTTPURLResponse {
      l.withLock {
        turns[t.taskIdentifier]?.code = a.statusCode
        for (k, v) in a.allHeaderFields { turns[t.taskIdentifier]?.head["\(k)".lowercased()] = "\(v)" }
        if turns[t.taskIdentifier]?.event != nil, turns[t.taskIdentifier]?.head["content-type"]?.lowercased().hasPrefix("text/event-stream") == true {
          turns[t.taskIdentifier]?.lines = LineBuffer()
        }
      }
    }
    go(.allow)
  }
  func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive d: Data) {
    let id = t.taskIdentifier
    guard let lines = l.withLock({ turns[id]?.lines }) else {
      let n = l.withLock { () -> Int in
        turns[id]?.body.append(d)
        return turns[id]?.body.count ?? 0
      }
      if n > 24 << 20 {
        end(id, .failure(LinkTrouble(.odd, "more than 24 MB")))
        t.cancel()
      }
      return
    }
    lines.add(d) { x in
      let x = x.hasSuffix("\r") ? String(x.dropLast()) : x
      if x.isEmpty {
        guard
          let e = l.withLock({ () -> (Turn, String, String)? in
            guard var u = turns[id] else { return nil }
            let e = (u, u.name, u.data)
            u.name = ""
            u.data = ""
            turns[id] = u
            return e
          }), !e.2.isEmpty
        else { return }
        if e.0.event?(e.1, e.2) == true {
          end(id, .success((e.0.code, e.0.head, Data())))
          t.cancel()
        }
      } else if x.hasPrefix("data:") {
        let v = x.dropFirst(5)
        let more = String(v.first == " " ? v.dropFirst() : v)
        l.withLock { if let was = turns[id]?.data { turns[id]?.data = was.isEmpty ? more : was + "\n" + more } }
      } else if x.hasPrefix("event:") {
        l.withLock { turns[id]?.name = x.dropFirst(6).trimmingCharacters(in: .whitespaces) }
      }
    }
  }
  func urlSession(_ s: URLSession, task t: URLSessionTask, didCompleteWithError e: Error?) {
    let id = t.taskIdentifier
    guard let u = l.withLock({ turns[id] }) else { return }
    if let e = e as? URLError {
      end(id, .failure(LinkTrouble(e.code == .timedOut ? .quiet : .offline)))
    } else if e != nil {
      end(id, .failure(LinkTrouble(.offline)))
    } else {
      end(id, .success((u.code, u.head, u.body)))
    }
  }
}

// A conversation with one tool server: ask, and the result comes back. Many questions may be under way at once.
protocol LinkWire: AnyObject {
  var hello: [String: Any] { get }
  func call(_ method: String, _ p: [String: Any], limit: Double) async throws -> [String: Any]
  func close()
}
enum Mcp {
  static let version = "2025-06-18",
    hello: [String: Any] = ["protocolVersion": version, "capabilities": [String: Any](), "clientInfo": ["name": "Claudi", "version": "1.1"]]
  static func object(_ s: String) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] }
  static func result(_ m: [String: Any]) throws -> [String: Any] {
    if let e = m["error"] as? [String: Any] { throw LinkTrouble(.no, String(((e["message"] as? String) ?? "error").prefix(700))) }
    return m["result"] as? [String: Any] ?? [:]
  }
}
final class WebWire: LinkWire, @unchecked Sendable {  // by address (Streamable HTTP; the older pair of a stream and a mailbox works as well)
  let url: URL
  private let head: (Bool) async throws -> [String: String], l = NSLock()
  private var n = 0, session: String?, version: String?, opening: Task<Void, Error>?, box: Mailbox?
  private(set) var hello: [String: Any] = [:]
  init(_ u: URL, head h: @escaping (_ fresh: Bool) async throws -> [String: String]) {
    url = u
    head = h
  }
  func close() {
    l.withLock {
      box?.close()
      box = nil
      opening = nil
      session = nil
    }
  }
  func call(_ m: String, _ p: [String: Any], limit: Double) async throws -> [String: Any] {
    try await open()
    let (was, old) = l.withLock { (session, box) }
    do { return try await ask(m, p, limit) } catch let e as LinkTrouble where e.code == .missing && (was != nil || old != nil) {  // the server forgot the conversation: begin it again, once
      l.withLock {
        if session == was, box === old {
          session = nil
          box = nil
          opening = nil
        }
      }
      try await open()
      return try await ask(m, p, limit)
    }
  }
  func open() async throws {
    let t = l.withLock { () -> Task<Void, Error> in
      if let o = opening { return o }
      let o = Task { try await self.greet() }
      opening = o
      return o
    }
    do { try await t.value } catch {
      l.withLock { if opening == t { opening = nil } }
      throw error
    }
  }
  private func greet() async throws {
    let r: [String: Any]
    do { r = try await ask("initialize", Mcp.hello, 20) } catch let e as LinkTrouble where e.code == .missing || e.more == "400" {
      let b = Mailbox(url, head: head)
      guard await b.open() else { throw e }
      l.withLock { box = b }
      r = try await ask("initialize", Mcp.hello, 20)
    }
    guard let v = r["protocolVersion"] as? String else { throw LinkTrouble(.odd, "not a tool server") }
    l.withLock {
      version = v
      hello = r
    }
    _ = try? await post(["jsonrpc": "2.0", "method": "notifications/initialized"], nil, 10)
  }
  private func ask(_ m: String, _ p: [String: Any], _ limit: Double) async throws -> [String: Any] {
    let id = l.withLock { () -> Int in
      n += 1
      return n
    }
    return try Mcp.result(try await post(["jsonrpc": "2.0", "id": id, "method": m, "params": p], id, limit))
  }
  private func post(_ o: [String: Any], _ id: Int?, _ limit: Double, with new: [String: String]? = nil) async throws -> [String: Any] {
    let (sid, ver, box) = l.withLock { (session, version, self.box) }
    if let box { return try await box.post(o, id, limit) }
    var r = URLRequest(url: url)
    r.httpMethod = "POST"
    r.httpBody = Data(json(o).utf8)
    r.setValue("application/json", forHTTPHeaderField: "Content-Type")
    r.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
    let mine: [String: String]
    if let new { mine = new } else { mine = try await head(false) }
    for (k, v) in mine { r.setValue(v, forHTTPHeaderField: k) }
    if let sid { r.setValue(sid, forHTTPHeaderField: "Mcp-Session-Id") }
    if let ver { r.setValue(ver, forHTTPHeaderField: "MCP-Protocol-Version") }
    let got = Got()
    let a = try await Net.shared.send(r, limit: limit) { _, d in
      guard let m = Mcp.object(d), id != nil, (m["id"] as? Int) == id, m["result"] != nil || m["error"] != nil else { return false }
      got.m = m
      return true
    }
    if a.code == 401, new == nil, !mine.isEmpty {
      let h = try await head(true)
      if h != mine { return try await post(o, id, limit, with: h) }
    }  // the key grew old: a new one, once
    try Self.check(a)
    if let s = a.head["mcp-session-id"] { l.withLock { session = s } }
    guard let id else { return [:] }
    if let m = got.m { return m }
    let j = try? JSONSerialization.jsonObject(with: a.body)
    if let m = j as? [String: Any], m["jsonrpc"] != nil || m["result"] != nil || m["error"] != nil { return m }
    if let m = (j as? [[String: Any]])?.first(where: { ($0["id"] as? Int) == id }) { return m }
    throw LinkTrouble(.odd, "not a tool server")
  }
  private final class Got: @unchecked Sendable { var m: [String: Any]? }
  static func check(_ a: Net.Answer) throws {
    switch a.code {
    case 200..<300: return
    case 401: throw LinkTrouble(.key, a.head["www-authenticate"] ?? "")
    case 403: throw LinkTrouble(.refused)
    case 404, 405, 406, 410: throw LinkTrouble(.missing)
    case 429: throw LinkTrouble(.busy)
    case 500...: throw LinkTrouble(.broken, "\(a.code)")
    default:
      let e = (try? JSONSerialization.jsonObject(with: a.body)) as? [String: Any]
      let t = (e?["error"] as? [String: Any])?["message"] as? String ?? e?["message"] as? String ?? e?["error"] as? String
      throw LinkTrouble(.odd, t.map { String($0.prefix(400)) } ?? "\(a.code)")
    }
  }
}
private final class Mailbox: @unchecked Sendable {  // the older way: one long stream of answers, and an address to post the questions to
  private let url: URL, head: (Bool) async throws -> [String: String], l = NSLock()
  private var to: URL?, waiting: [Int: CheckedContinuation<[String: Any], Error>] = [:], life: Task<Void, Never>?, over = false
  init(_ u: URL, head h: @escaping (Bool) async throws -> [String: String]) {
    url = u
    head = h
  }
  func open() async -> Bool {
    var r = URLRequest(url: url)
    r.setValue("text/event-stream", forHTTPHeaderField: "Accept")
    for (k, v) in (try? await head(false)) ?? [:] { r.setValue(v, forHTTPHeaderField: k) }
    let q = r
    life = Task { [weak self] in
      _ = try? await Net.shared.send(q, limit: 3600) { [weak self] name, d in
        guard let self, !self.l.withLock({ self.over }) else { return true }
        if name == "endpoint" {
          if let u = URL(string: d, relativeTo: self.url)?.absoluteURL, u.host == self.url.host, u.scheme == self.url.scheme, u.port == self.url.port
          {
            self.l.withLock { self.to = u }
          }
        } else if let m = Mcp.object(d), let id = m["id"] as? Int {
          self.l.withLock { self.waiting.removeValue(forKey: id) }?.resume(returning: m)
        }
        return false
      }
      self?.close()
    }
    for _ in 0..<80 {
      if l.withLock({ to != nil || over }) { break }
      try? await Task.sleep(nanoseconds: 100_000_000)
    }
    return l.withLock { to != nil && !over }
  }
  func post(_ o: [String: Any], _ id: Int?, _ limit: Double) async throws -> [String: Any] {
    guard let to = l.withLock({ over ? nil : to }) else { throw LinkTrouble(.missing) }
    var r = URLRequest(url: to)
    r.httpMethod = "POST"
    r.httpBody = Data(json(o).utf8)
    r.setValue("application/json", forHTTPHeaderField: "Content-Type")
    for (k, v) in try await head(false) { r.setValue(v, forHTTPHeaderField: k) }
    let q = r
    guard let id else {
      _ = try await Net.shared.send(q, limit: limit)
      return [:]
    }
    return try await withCheckedThrowingContinuation { c in
      l.withLock { waiting[id] = c }
      let drop: (Error) -> Void = { e in self.l.withLock { self.waiting.removeValue(forKey: id) }?.resume(throwing: e) }
      Task { do { try WebWire.check(try await Net.shared.send(q, limit: limit)) } catch { drop(error) } }
      DispatchQueue.global().asyncAfter(deadline: .now() + limit) { drop(LinkTrouble(.quiet)) }
    }
  }
  func close() {
    life?.cancel()
    let w = l.withLock { () -> [CheckedContinuation<[String: Any], Error>] in
      over = true
      defer { waiting = [:] }
      return Array(waiting.values)
    }
    w.forEach { $0.resume(throwing: LinkTrouble(.offline)) }
  }
}
final class LineWire: LinkWire, @unchecked Sendable {  // one JSON object in a line: a program on this computer, or the line to the server
  private let out: (Data) -> Void, shut: () -> Void, l = NSLock(), buf = LineBuffer()
  private var n = 0, waiting: [Int: CheckedContinuation<[String: Any], Error>] = [:], opening: Task<Void, Error>?
  private(set) var over = false, hello: [String: Any] = [:]
  init(out: @escaping (Data) -> Void, shut: @escaping () -> Void) {
    self.out = out
    self.shut = shut
  }
  func hear(_ d: Data) {
    var ls: [String] = []
    l.withLock { buf.add(d) { ls.append($0) } }
    for s in ls {
      guard let m = Mcp.object(s) else { continue }  // whatever else the program prints is not for us
      if let method = m["method"] as? String {
        if let id = m["id"] {
          write(
            method == "ping"
              ? ["jsonrpc": "2.0", "id": id, "result": [String: Any]()]
              : ["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "not supported"] as [String: Any]])
        }
        continue
      }
      if let id = m["id"] as? Int { l.withLock { waiting.removeValue(forKey: id) }?.resume(returning: m) }
    }
  }
  private func write(_ o: [String: Any]) { out(Data((json(o) + "\n").utf8)) }
  func call(_ m: String, _ p: [String: Any], limit: Double) async throws -> [String: Any] {
    let t = l.withLock { () -> Task<Void, Error> in
      if let o = opening { return o }
      let o = Task {
        let r = try await self.ask("initialize", Mcp.hello, 60)
        self.l.withLock { self.hello = r }
        self.write(["jsonrpc": "2.0", "method": "notifications/initialized"])
      }
      opening = o
      return o
    }
    do { try await t.value } catch {
      l.withLock { if opening == t { opening = nil } }
      throw error
    }
    return try await ask(m, p, limit)
  }
  private func ask(_ m: String, _ p: [String: Any], _ limit: Double) async throws -> [String: Any] {
    try Mcp.result(
      try await withCheckedThrowingContinuation { c in
        let id = l.withLock { () -> Int? in
          if over { return nil }
          n += 1
          waiting[n] = c
          return n
        }
        guard let id else {
          c.resume(throwing: LinkTrouble(.ended))
          return
        }
        write(["jsonrpc": "2.0", "id": id, "method": m, "params": p])
        DispatchQueue.global().asyncAfter(deadline: .now() + limit) { [weak self] in
          guard let self, let c = self.l.withLock({ self.waiting.removeValue(forKey: id) }) else { return }
          self.write(["jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": id]])
          c.resume(throwing: LinkTrouble(.quiet))
        }
      })
  }
  func ended() {
    let w = l.withLock { () -> [CheckedContinuation<[String: Any], Error>] in
      over = true
      defer { waiting = [:] }
      return Array(waiting.values)
    }
    w.forEach { $0.resume(throwing: LinkTrouble(.ended)) }
  }
  func close() {
    ended()
    shut()
  }
}
final class Program: @unchecked Sendable {  // a tool server that is a program on this computer; it runs only while it is needed
  let wire: LineWire
  private let p = Process()
  static func path() -> String {  // where the user's own programs are. Their shell knows; it is asked once
    let q = Process()
    let o = Pipe()
    q.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh")
    q.arguments = ["-ilc", "printf '\\n%s\\n' \"PATH=$PATH\""]
    q.standardInput = FileHandle.nullDevice
    q.standardOutput = o
    q.standardError = FileHandle.nullDevice
    let had = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
    guard (try? q.run()) != nil else { return had }
    DispatchQueue.global().asyncAfter(deadline: .now() + 6) { if q.isRunning { q.terminate() } }
    let s = String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return (s.split(separator: "\n").last { $0.hasPrefix("PATH=") }.map { String($0.dropFirst(5)) } ?? had)
      + ":/opt/homebrew/bin:/usr/local/bin:\(home)/.local/bin:/usr/bin:/bin"
  }
  init(_ command: [String], env: [String: String], path: String) throws {
    let i = Pipe()
    let o = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    p.arguments = command
    p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 }.merging(["PATH": path]) { $1 }
    p.standardInput = i
    p.standardOutput = o
    p.standardError = FileHandle.nullDevice
    #if canImport(Darwin)
    _ = fcntl(i.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)  // writing to a program that ended must not end this one
    #endif
    let p = p
    let q = DispatchQueue(label: "claudi.program")
    wire = LineWire(
      out: { d in q.async { try? i.fileHandleForWriting.write(contentsOf: d) } },
      shut: {
        try? i.fileHandleForWriting.close()
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { if p.isRunning { p.terminate() } }
      })
    let w = wire
    let h = o.fileHandleForReading
    p.terminationHandler = { _ in DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { w.ended() } }
    try p.run()  // its last words are read first
    // A plain reader of its own: an event source on a pipe that closes at the same moment can take the whole app down.
    let t = Thread {
      while true {
        let d = h.availableData
        if d.isEmpty { break }
        w.hear(d)
      }
      w.ended()
    }
    t.name = "link"
    t.stackSize = 1 << 19
    t.start()
  }
}
