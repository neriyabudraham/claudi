// LinkSign: how a connection begins. Signing in through the browser (OAuth with a proof key: there is no secret of ours to steal), reading the description of an API,
// understanding whatever was pasted, and finding what this computer is connected to already.
import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct LinkPass: Equatable {  // what a sign-in leaves in the keychain
  var access = "", refresh = "", client = "", secret = "", way = "", token = "", resource = "", scope = "", issuer = "", until = 0.0, at = 0.0
  init() {}
  init(_ s: String) {
    let o = Mcp.object(s) ?? [:]
    func t(_ k: String) -> String { o[k] as? String ?? "" }
    access = t("access")
    refresh = t("refresh")
    client = t("client")
    secret = t("secret")
    way = t("way")
    token = t("token")
    resource = t("resource")
    scope = t("scope")
    issuer = t("issuer")
    until = (o["until"] as? NSNumber)?.doubleValue ?? 0
    at = (o["at"] as? NSNumber)?.doubleValue ?? 0
  }
  var text: String {
    let o: [String: Any] = [
      "access": access, "refresh": refresh, "client": client, "secret": secret, "way": way, "token": token, "resource": resource, "scope": scope,
      "issuer": issuer, "until": until, "at": at,
    ]
    return json(o)
  }
  mutating func take(_ o: [String: Any]) {  // a server that sends no new refresh key means: keep the one you have
    at = Date().timeIntervalSince1970.rounded(.down)
    access = o["access_token"] as? String ?? ""
    if let r = o["refresh_token"] as? String, !r.isEmpty { refresh = r }
    let n = (o["expires_in"] as? NSNumber)?.doubleValue ?? Double(o["expires_in"] as? String ?? "") ?? 0
    until = n > 0 ? at + n : 0
  }
}

extension Links {
  // MARK: signing in
  struct Way: Equatable { var issuer = "", authorize = "", token = "", register = "", resource = "", scope = "", named = false }  // named: the answer has to say who it is from

  func pass(_ k: Link, fresh: Bool) async throws -> String {
    let now = Date().timeIntervalSince1970
    let p = LinkPass(Config.secret("tool:" + k.id))
    guard !p.access.isEmpty else { throw LinkTrouble(.key) }
    if fresh ? now - p.at < 8 : p.until == 0 || p.until - 40 > now { return p.access }
    guard !p.refresh.isEmpty, !p.token.isEmpty else {
      if fresh { return p.access }
      throw LinkTrouble(.key)
    }
    let t = door.withLock { () -> Task<String, Error> in  // once for everyone who waits: a refresh key works a single time
      if let t = renewing[k.id] { return t }
      let t = Task { [weak self] () async throws -> String in
        defer { self?.door.withLock { self?.renewing[k.id] = nil } }
        var p = LinkPass(Config.secret("tool:" + k.id))
        if Date().timeIntervalSince1970 - p.at < 8 { return p.access }
        p.take(try await Self.trade(p, [("grant_type", "refresh_token"), ("refresh_token", p.refresh)]))
        _ = Config.setSecret("tool:" + k.id, p.text)
        return p.access
      }
      renewing[k.id] = t
      return t
    }
    return try await t.value
  }

  func signIn(_ k: Link) async throws {
    guard let at = Self.address(k.url) else { throw LinkTrouble(.unsafe) }
    let say = (try? await Net.shared.send(Self.knock(at), limit: 15))?.head["www-authenticate"] ?? ""
    guard let w = await Self.entrance(k.url, say) else { throw LinkTrouble(.missing, "no sign-in page") }
    let back = "http://127.0.0.1:\(port())/linked"
    let me = try await Self.introduce(w, back)
    var p = LinkPass()
    p.client = me["client_id"] as? String ?? ""
    p.secret = me["client_secret"] as? String ?? ""
    p.way = me["token_endpoint_auth_method"] as? String ?? ""
    p.token = w.token
    p.resource = w.resource
    p.scope = w.scope
    p.issuer = w.issuer
    let proof = Config.random() + Config.random()
    let state = Config.random()
    var q = [
      ("response_type", "code"), ("client_id", p.client), ("redirect_uri", back), ("code_challenge", Self.url64(sha256(proof))),
      ("code_challenge_method", "S256"), ("state", state), ("resource", w.resource),
    ]
    if !w.scope.isEmpty { q.append(("scope", w.scope)) }
    guard let go = Self.address(w.authorize, q) else { throw LinkTrouble(.unsafe) }
    let got: [String: String] = try await withCheckedThrowingContinuation { c in
      door.withLock { signing[state] = c }
      visit(go)
      DispatchQueue.global().asyncAfter(deadline: .now() + 600) { [weak self] in
        self?.door.withLock { self?.signing.removeValue(forKey: state) }?.resume(throwing: LinkTrouble(.quiet))
      }
    }
    func bare(_ s: String) -> String { s.hasSuffix("/") ? String(s.dropLast()) : s }
    if let i = got["iss"] ?? (w.named ? "" : nil), bare(i) != bare(w.issuer) { throw LinkTrouble(.unsafe, "the answer came from somebody else") }
    guard let code = got["code"], !code.isEmpty else { throw LinkTrouble(.refused, String((got["error"] ?? "").prefix(80))) }
    p.take(try await Self.trade(p, [("grant_type", "authorization_code"), ("code", code), ("redirect_uri", back), ("code_verifier", proof)]))
    guard Config.setSecret("tool:" + k.id, p.text) else { throw LinkTrouble(.locked) }
  }
  // The browser comes back to this app. Only a sign-in that began here is taken: the state is its own random number, and good for one time
  func arrived(_ q: [String: String]) -> Bool {
    guard let s = q["state"], let c = door.withLock({ signing.removeValue(forKey: s) }) else { return false }
    c.resume(returning: q)
    return true
  }
  func giveUp() {
    let w = door.withLock { () -> [CheckedContinuation<[String: String], Error>] in
      defer { signing = [:] }
      return Array(signing.values)
    }
    w.forEach { $0.resume(throwing: LinkTrouble(.ended)) }
  }

  static func url64(_ d: Data) -> String {
    d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }
  static func form(_ f: [(String, String)]) -> String {
    var o = CharacterSet.alphanumerics
    o.insert(charactersIn: "-._~")
    return f.map { ($0.0.addingPercentEncoding(withAllowedCharacters: o) ?? "") + "=" + ($0.1.addingPercentEncoding(withAllowedCharacters: o) ?? "") }
      .joined(separator: "&")
  }
  static func knock(_ u: URL) -> URLRequest {  // the first question to a tool server, without a key
    var r = URLRequest(url: u)
    r.httpMethod = "POST"
    r.httpBody = Data(json(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": Mcp.hello] as [String: Any]).utf8)
    r.setValue("application/json", forHTTPHeaderField: "Content-Type")
    r.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
    return r
  }
  private static func trade(_ p: LinkPass, _ f: [(String, String)]) async throws -> [String: Any] {
    guard let u = address(p.token) else { throw LinkTrouble(.unsafe) }
    var r = URLRequest(url: u)
    var f = f
    r.httpMethod = "POST"
    if !p.resource.isEmpty { f.append(("resource", p.resource)) }
    if p.way == "client_secret_basic", !p.secret.isEmpty {
      r.setValue("Basic " + Data("\(p.client):\(p.secret)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
    } else {
      f.append(("client_id", p.client))
      if !p.secret.isEmpty { f.append(("client_secret", p.secret)) }
    }
    r.httpBody = Data(form(f).utf8)
    r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    r.setValue("application/json", forHTTPHeaderField: "Accept")
    let a = try await Net.shared.send(r, limit: 25)
    let o = (try? JSONSerialization.jsonObject(with: a.body)) as? [String: Any] ?? [:]
    if let e = o["error"] as? String {
      throw LinkTrouble(["invalid_grant", "invalid_client", "unauthorized_client", "access_denied"].contains(e) ? .key : .odd, String(e.prefix(80)))
    }
    try WebWire.check(a)
    guard let t = o["access_token"] as? String, !t.isEmpty else { throw LinkTrouble(.odd, "no key in the answer") }
    return o
  }
  private static func introduce(_ w: Way, _ back: String) async throws -> [String: Any] {
    guard !w.register.isEmpty, let u = address(w.register) else { throw LinkTrouble(.key, "it does not accept new apps") }
    let me: [String: Any] = [
      "client_name": "Claudi", "client_uri": "https://claudi.botomat.co.il", "redirect_uris": [back],
      "grant_types": ["authorization_code", "refresh_token"], "response_types": ["code"], "token_endpoint_auth_method": "none",
      "application_type": "native",
    ]
    var r = URLRequest(url: u)
    r.httpMethod = "POST"
    r.httpBody = Data(json(me).utf8)
    r.setValue("application/json", forHTTPHeaderField: "Content-Type")
    r.setValue("application/json", forHTTPHeaderField: "Accept")
    let a = try await Net.shared.send(r, limit: 25)
    let o = (try? JSONSerialization.jsonObject(with: a.body)) as? [String: Any] ?? [:]
    guard a.code < 300, let c = o["client_id"] as? String, !c.isEmpty else {
      throw LinkTrouble(
        a.code >= 500 ? .broken : .refused, String((o["error_description"] as? String ?? o["error"] as? String ?? "\(a.code)").prefix(200)))
    }
    return o
  }
  // The value of one word in "Bearer resource_metadata="…", scope="…""
  static func said(_ s: String, _ k: String) -> String {
    guard let r = s.range(of: #"(^|[\s,])"# + k + #"="([^"]*)""#, options: [.regularExpression, .caseInsensitive]), let i = s[r].firstIndex(of: "\"")
    else { return "" }
    return String(s[r][s.index(after: i)...].dropLast())
  }
  // Where to sign in: the server names its door, the door describes itself. A server on the internet cannot send us to an address inside the home
  static func entrance(_ to: String, _ say: String) async -> Way? {
    func root(_ c: URLComponents) -> String { "\(c.scheme ?? "https")://\(c.host ?? "")\(c.port.map { ":\($0)" } ?? "")" }
    guard let c = URLComponents(string: to), let host = c.host else { return nil }
    let near = c.scheme == "http"
    let path = c.path == "/" ? "" : c.path
    let r = root(c)
    func fine(_ s: String) -> URL? {
      guard let u = address(s), near || u.scheme == "https" else { return nil }
      return u
    }
    func get(_ s: String) async -> [String: Any]? {
      guard let u = fine(s) else { return nil }
      var q = URLRequest(url: u)
      q.setValue("application/json", forHTTPHeaderField: "Accept")
      q.setValue(Mcp.version, forHTTPHeaderField: "MCP-Protocol-Version")
      guard let a = try? await Net.shared.send(q, limit: 12), a.code == 200 else { return nil }
      return (try? JSONSerialization.jsonObject(with: a.body)) as? [String: Any]
    }
    var w = Way()
    var issuer = r
    w.resource = to
    for s in [said(say, "resource_metadata"), r + "/.well-known/oauth-protected-resource" + path, r + "/.well-known/oauth-protected-resource"]
    where !s.isEmpty {
      guard let o = await get(s), let first = (o["authorization_servers"] as? [String])?.first else { continue }
      issuer = first
      if let x = o["resource"] as? String, URLComponents(string: x)?.host == host { w.resource = x }
      w.scope = (o["scopes_supported"] as? [String] ?? []).joined(separator: " ")
      break
    }
    let asked = said(say, "scope")
    if !asked.isEmpty { w.scope = asked }
    guard let i = URLComponents(string: issuer) else { return nil }
    let ir = root(i)
    let ip = i.path == "/" ? "" : i.path
    for s in [
      ir + "/.well-known/oauth-authorization-server" + ip, ir + "/.well-known/openid-configuration" + ip,
      ir + ip + "/.well-known/openid-configuration", ir + ip + "/.well-known/oauth-authorization-server",
    ] {
      guard let o = await get(s), let a = o["authorization_endpoint"] as? String, let t = o["token_endpoint"] as? String, fine(a) != nil,
        fine(t) != nil
      else { continue }
      w.issuer = o["issuer"] as? String ?? issuer
      w.authorize = a
      w.token = t
      w.register = (o["registration_endpoint"] as? String).flatMap { fine($0) == nil ? nil : $0 } ?? ""
      w.named = (o["authorization_response_iss_parameter_supported"] as? Bool) == true
      if !w.scope.isEmpty, !w.scope.contains("offline_access"), (o["scopes_supported"] as? [String] ?? []).contains("offline_access") {
        w.scope += " offline_access"
      }
      return w
    }
    return nil
  }

  // MARK: the description of an API
  struct Described { var name = "", base = "", auth = Link.Auth.none, field = "", tools: [LinkTool] = [] }
  static func described(_ at: String) async throws -> Described {
    guard let u = address(at) else { throw LinkTrouble(.unsafe) }
    var r = URLRequest(url: u)
    r.setValue("application/json", forHTTPHeaderField: "Accept")
    let a = try await Net.shared.send(r, limit: 40)
    try WebWire.check(a)
    guard let d = (try? JSONSerialization.jsonObject(with: a.body)) as? [String: Any], let x = describe(d, u) else {
      throw LinkTrouble(.odd, "not the description of an API in JSON")
    }
    return x
  }
  static func describe(_ d: [String: Any], _ from: URL) -> Described? {
    guard d["openapi"] != nil || d["swagger"] != nil, let paths = d["paths"] as? [String: Any] else { return nil }
    var out = Described()
    out.name = (d["info"] as? [String: Any])?["title"] as? String ?? ""
    func look(_ o: Any?, _ depth: Int = 0) -> [String: Any] {
      guard var m = o as? [String: Any], depth < 8 else { return [:] }
      if let r = m["$ref"] as? String {
        guard r.hasPrefix("#/") else { return [:] }
        var at: Any? = d
        for p in r.dropFirst(2).split(separator: "/") {
          at = (at as? [String: Any])?[p.replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~")]
        }
        return look(at, depth + 1)
      }
      if let all = m["allOf"] as? [Any] {  // several parts that make one
        var p = m["properties"] as? [String: Any] ?? [:]
        var need = m["required"] as? [String] ?? []
        for x in all {
          let y = look(x, depth + 1)
          p.merge(y["properties"] as? [String: Any] ?? [:]) { a, _ in a }
          need += y["required"] as? [String] ?? []
        }
        m["allOf"] = nil
        m["properties"] = p
        if !need.isEmpty { m["required"] = need }
        if m["type"] == nil { m["type"] = "object" }
      }
      return m
    }
    func shape(_ o: Any?, _ depth: Int = 0) -> [String: Any] {
      let m = look(o)
      var r: [String: Any] = [:]
      for k in ["type", "enum", "format", "default"] { r[k] = m[k] }
      if let s = m["description"] as? String, !s.isEmpty { r["description"] = short(s, 160) }
      guard depth < 4 else { return r }
      if let p = m["properties"] as? [String: Any] {
        r["type"] = "object"
        r["properties"] = p.mapValues { shape($0, depth + 1) }
        r["required"] = m["required"]
      }
      if let i = m["items"] {
        r["type"] = "array"
        r["items"] = shape(i, depth + 1)
      }
      for k in ["oneOf", "anyOf"] { if let a = m[k] as? [Any] { r[k] = a.prefix(5).map { shape($0, depth + 1) } } }
      return r
    }
    // Where it lives. An address inside the description may be only a path
    if let s = (d["servers"] as? [[String: Any]])?.first, var u = s["url"] as? String {
      for (n, v) in s["variables"] as? [String: Any] ?? [:] {
        u = u.replacingOccurrences(of: "{\(n)}", with: (v as? [String: Any])?["default"] as? String ?? "")
      }
      out.base = URL(string: u, relativeTo: from)?.absoluteString ?? ""
    } else if let h = d["host"] as? String {
      out.base =
        "\((d["schemes"] as? [String]).map { $0.contains("https") ? "https" : $0.first ?? "https" } ?? "https")://\(h)\(d["basePath"] as? String ?? "")"
    } else {
      out.base = URL(string: d["basePath"] as? String ?? "/", relativeTo: from)?.absoluteString ?? ""
    }
    let locks = (d["components"] as? [String: Any])?["securitySchemes"] as? [String: Any] ?? d["securityDefinitions"] as? [String: Any] ?? [:]
    for (_, v) in locks.sorted(by: { $0.key < $1.key }) where out.auth == .none {
      let s = look(v)
      let t = s["type"] as? String ?? ""
      if t == "apiKey", let n = s["name"] as? String {
        if s["in"] as? String == "query" {
          out.auth = .query
          out.field = n
        } else if s["in"] as? String == "header" {
          out.auth = n.lowercased() == "authorization" ? .bearer : .header
          out.field = out.auth == .header ? n : ""
        }
      } else if t == "oauth2" || t == "openIdConnect" || (s["scheme"] as? String)?.lowercased() == "bearer" {
        out.auth = .bearer
      }
    }
    var have = Set<String>()
    for path in paths.keys.sorted() {
      let item = look(paths[path])
      for m in ["get", "post", "put", "patch", "delete"] {
        guard let o = item[m] as? [String: Any], out.tools.count < 600, path.hasPrefix("/") else { continue }
        var p: [String: Any] = [:]
        var need: [String] = []
        var able = true
        for x in (item["parameters"] as? [Any] ?? []) + (o["parameters"] as? [Any] ?? []) {
          let y = look(x)
          guard let n = y["name"] as? String, let i = y["in"] as? String else { continue }
          if i == "body" {
            let b = shape(y["schema"])
            if let q = b["properties"] as? [String: Any] {
              for (n, v) in q where p[n] == nil { p[n] = (v as? [String: Any] ?? [:]).merging(["x-in": "body"]) { a, _ in a } }
              need += b["required"] as? [String] ?? []
            } else {
              p[n] = b.merging(["x-in": "whole"]) { a, _ in a }
            }
            continue
          }
          if i == "formData" {
            able = false
            continue
          }
          guard ["path", "query", "header"].contains(i) else { continue }
          var s = shape(y["schema"] ?? y)
          if let t = y["description"] as? String, !t.isEmpty { s["description"] = short(t, 160) }
          s["x-in"] = i
          p[n] = s
          if i == "path" || (y["required"] as? Bool) == true { need.append(n) }
        }
        if let b = o["requestBody"] {
          let q = look(b)
          let c = q["content"] as? [String: Any] ?? [:]
          let j = c.first { $0.key.lowercased().contains("json") }?.value as? [String: Any]
          if let j {
            let s = shape(j["schema"])
            if let x = s["properties"] as? [String: Any], !x.isEmpty, x.keys.allSatisfy({ p[$0] == nil }) {
              for (n, v) in x { p[n] = (v as? [String: Any] ?? [:]).merging(["x-in": "body"]) { a, _ in a } }
              if (q["required"] as? Bool) != false { need += s["required"] as? [String] ?? [] }
            } else {
              p["body"] = s.merging(["x-in": "whole"]) { a, _ in a }
              if (q["required"] as? Bool) == true { need.append("body") }
            }
          } else if (q["required"] as? Bool) == true {
            able = false
          }  // a form or a file: `request` cannot send those either
        }
        guard able else { continue }
        var n = String(
          (o["operationId"] as? String ?? (m + "_" + path)).map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") ? $0 : "_" })
        while n.contains("__") { n = n.replacingOccurrences(of: "__", with: "_") }
        n = String(n.trimmingCharacters(in: CharacterSet(charactersIn: "_")).prefix(64))
        if n.isEmpty { n = m }
        if have.contains(n) {
          let was = n
          var i = 2
          while have.contains(n) {
            n = "\(was)_\(i)"
            i += 1
          }
        }
        have.insert(n)
        var s: [String: Any] = ["type": "object", "properties": p]
        let once = need.reduce(into: [String]()) { if !$0.contains($1), p[$1] != nil { $0.append($1) } }
        if !once.isEmpty { s["required"] = once }
        out.tools.append(
          LinkTool(
            name: n, about: short(o["summary"] as? String ?? o["description"] as? String ?? "\(m.uppercased()) \(path)", 300), schema: json(s),
            read: m == "get", harsh: m == "delete", route: m.uppercased() + " " + path))
      }
    }
    return out
  }

  // MARK: what was pasted
  struct Draft: Equatable { var link: Link, secret = "" }
  // An address, a line for a terminal, or the settings of another program, as their makers write them in the instructions
  static func drafts(_ text: String) -> [Draft] {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.hasPrefix("{"), let o = Mcp.object(t) { return servers(o) }
    if t.hasPrefix("\""), let o = Mcp.object("{" + t.trimmingCharacters(in: CharacterSet(charactersIn: ",")) + "}") { return servers(o) }
    var w = split(t.replacingOccurrences(of: "\\\n", with: " "))
    var env: [String: String] = [:]
    while let f = w.first, let r = f.range(of: #"^[A-Za-z_][A-Za-z0-9_]*="#, options: .regularExpression) {
      env[String(f[r].dropLast())] = String(f[r.upperBound...])
      w.removeFirst()
    }
    guard let first = w.first else { return [] }
    if w.count > 3, w[0] == "claude", w[1] == "mcp", w[2] == "add-json", let i = w.lastIndex(where: { $0.hasPrefix("{") }), let o = Mcp.object(w[i]) {
      return servers([w[i - 1]: o])
    }
    if w.count > 3, w[0] == "claude", w[1] == "mcp", w[2] == "add" {
      var rest: [String] = []
      var head: [String: String] = [:]
      var i = 3
      while i < w.count {
        let x = w[i]
        let next = i + 1 < w.count ? w[i + 1] : ""
        switch x {
        case "--transport", "-t", "--scope", "-s": i += 1
        case "--env", "-e":
          let p = next.split(separator: "=", maxSplits: 1).map(String.init)
          if p.count == 2 { env[p[0]] = p[1] }
          i += 1
        case "--header", "-H":
          let p = next.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
          if p.count == 2 { head[p[0]] = p[1] }
          i += 1
        case "--":
          rest += w[(i + 1)...]
          i = w.count
        default: if rest.isEmpty || !x.hasPrefix("-") || rest.count > 1 { rest.append(x) }
        }
        i += 1
      }
      guard rest.count > 1 else { return [] }
      return rest[1].contains("://")
        ? servers([rest[0]: ["url": rest[1], "headers": head] as [String: Any]])
        : servers([rest[0]: ["command": rest[1], "args": Array(rest.dropFirst(2)), "env": env] as [String: Any]])
    }
    if w.count == 1,
      first.contains("://") || first.range(of: #"^[\w-]+(\.[\w-]+)+(:\d+)?(/\S*)?$|^localhost(:\d+)?(/\S*)?$"#, options: .regularExpression) != nil,
      !first.hasPrefix("/"), !first.hasPrefix("~")
    {
      return [Draft(link: Link(id: "", name: "", kind: .mcp, url: first))]
    }
    guard
      ["npx", "bunx", "pnpx", "uvx", "uv", "node", "bun", "deno", "python", "python3", "docker", "pipx"].contains(first) || first.hasPrefix("/")
        || first.hasPrefix("~/") || first.hasPrefix("./")
    else { return [] }
    return servers([named(w): ["command": first, "args": Array(w.dropFirst()), "env": env] as [String: Any]])
  }
  static func named(_ w: [String]) -> String {  // npx -y @notionhq/notion-mcp-server@latest is notion-mcp-server
    let skip: Set<String> = ["run", "exec", "dlx", "tool", "x", "-m"]
    let p = w.dropFirst().first { !$0.hasPrefix("-") && !skip.contains($0) } ?? w.first ?? ""
    var n = p.split(separator: "/").last.map(String.init) ?? p
    if let a = n.firstIndex(of: "@"), a != n.startIndex { n = String(n[..<a]) }
    for e in [".js", ".py", ".mjs", ".ts"] where n.hasSuffix(e) { n = String(n.dropLast(e.count)) }
    return n
  }
  static func split(_ s: String) -> [String] {  // as a terminal does: quotes and backslashes
    var out: [String] = []
    var w = ""
    var on = false
    var quote: Character?
    var slash = false
    for c in s {
      if slash {
        w.append(c)
        slash = false
        on = true
        continue
      }
      if c == "\\", quote != "'" {
        slash = true
        continue
      }
      if let q = quote {
        if c == q { quote = nil } else { w.append(c) }
        continue
      }
      if c == "'" || c == "\"" {
        quote = c
        on = true
        continue
      }
      if c.isWhitespace {
        if on {
          out.append(w)
          w = ""
          on = false
        }
      } else {
        w.append(c)
        on = true
      }
    }
    if on { out.append(w) }
    return out
  }
  // `only`: a settings file of another program, where nothing but its list of servers counts
  static func servers(_ o: [String: Any], only: Bool = false) -> [Draft] {
    func one(_ v: Any) -> Bool {
      guard let m = v as? [String: Any] else { return false }
      return m["command"] != nil || ["url", "serverUrl", "httpUrl"].contains { m[$0] is String }
    }
    var list =
      ["mcpServers", "servers", "context_servers", "mcp_servers"].lazy.compactMap { o[$0] as? [String: Any] }.first ?? (o["mcp"] as? [String: Any])
      .flatMap { $0["servers"] as? [String: Any] ?? $0["mcpServers"] as? [String: Any] } ?? [:]
    if list.isEmpty, !only { if one(o) { list = ["": o] } else if !o.isEmpty, o.values.allSatisfy(one) { list = o } }
    return list.sorted { $0.key < $1.key }.compactMap { name, v in
      guard let m = v as? [String: Any], (m["disabled"] as? Bool) != true else { return nil }
      if let u = ["httpUrl", "url", "serverUrl"].lazy.compactMap({ m[$0] as? String }).first {
        var h = (m["headers"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
        var d = Draft(link: Link(id: "", name: name, kind: .mcp, url: u))
        if let k = h.keys.first(where: { $0.lowercased() == "authorization" }), h.count == 1, let s = h[k], s.lowercased().hasPrefix("bearer ") {
          d.link.auth = .bearer
          d.secret = String(s.dropFirst(7))
          h = [:]
        }
        if h.count == 1, let f = h.first {
          d.link.auth = .header
          d.link.field = f.key
          d.secret = f.value
        } else if h.count > 1 {
          d.link.auth = .header
          d.secret = json(h)
        }
        return d
      }
      let c = (m["command"] as? String).map { [$0] } ?? m["command"] as? [String] ?? []
      let a = (m["args"] as? [Any] ?? []).map { "\($0)" }
      let e = (m["env"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String ?? ($0 as? NSNumber).map { "\($0)" } }
      guard let f = c.first, !f.isEmpty else { return nil }
      let all = c + a
      return Draft(link: Link(id: "", name: name.isEmpty ? named(all) : name, kind: .local, command: all), secret: e.isEmpty ? "" : json(e))
    }
  }
  // "Name: value" is a header of that name, everything else is a key that goes after the word Bearer
  static func keyed(_ s: String) -> (auth: Link.Auth, field: String, secret: String) {
    let t = String(s.unicodeScalars.filter { $0.value >= 32 && $0.value != 127 }.map(Character.init)).trimmingCharacters(in: .whitespaces)
    if t.isEmpty { return (.none, "", "") }
    if t.lowercased().hasPrefix("bearer ") { return (.bearer, "", String(t.dropFirst(7)).trimmingCharacters(in: .whitespaces)) }
    guard let r = t.range(of: #"^[A-Za-z][A-Za-z0-9-]{1,40}:\s+"#, options: .regularExpression) else { return (.bearer, "", t) }
    let n = String(t[r].split(separator: ":")[0])
    let v = String(t[r.upperBound...])
    if n.lowercased() == "authorization" {
      return v.lowercased().hasPrefix("bearer ") ? (.bearer, "", String(v.dropFirst(7))) : (.header, "Authorization", v)
    }
    return (.header, n, v)
  }

  // MARK: what is at an address
  struct Found {
    enum Need { case nothing, signIn, key }
    var link: Link, secret = "", known = Known(), need = Need.nothing
  }
  func probe(_ text: String, key: String = "", name: String = "", field: String? = nil) async throws -> Found {
    var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !s.contains("://") {
      s = (s.range(of: #"^(localhost|127\.|10\.|192\.168\.|[\w-]+\.local\b)"#, options: .regularExpression) != nil ? "http://" : "https://") + s
    }
    guard var c = URLComponents(string: s), Self.safe(c), let host = c.host else { throw LinkTrouble(.unsafe) }
    c.fragment = nil
    s = c.string ?? s
    let root = "\(c.scheme ?? "https")://\(host)\(c.port.map { ":\($0)" } ?? "")"
    let bare = c.path.isEmpty || c.path == "/"
    var k = Self.keyed(key)
    if let field { k = (.header, field, key) }
    let h: [String: String] =
      k.auth == .none
      ? [:]
      : k.auth == .bearer
        ? ["Authorization": "Bearer " + k.secret]
        : k.field.isEmpty ? (Mcp.object(k.secret) ?? [:]).compactMapValues { $0 as? String } : [k.field: k.secret]
    func title(_ w: [String: Any]) -> String {
      let i = w["serverInfo"] as? [String: Any]
      return name.isEmpty
        ? Self.short((i?["title"] as? String ?? i?["name"] as? String ?? host).trimmingCharacters(in: .whitespacesAndNewlines), 40) : name
    }
    var why = LinkTrouble(.missing)
    var reached = false
    for u in bare ? [s, root + "/mcp", root + "/sse"] : [s] {
      guard let at = Self.address(u) else { continue }
      var link = Link(id: id(name.isEmpty ? u : name), name: "", kind: .mcp, url: u, auth: k.auth, field: k.field)
      let w = WebWire(at) { _ in h }
      defer { w.close() }
      do {
        let t = try await learn(link, over: w)
        link.name = title(w.hello)
        return Found(link: link, secret: k.secret, known: t)
      } catch let e as LinkTrouble {
        why = e
        if e.code == .offline || e.code == .quiet { throw e }
        reached = true
        guard e.code == .key else { continue }
        if !k.secret.isEmpty { throw LinkTrouble(.refused, "this key") }
        link.name = title([:])
        if let way = await Self.entrance(u, e.more) {
          link.auth = way.register.isEmpty ? .bearer : .oauth
          return Found(link: link, need: way.register.isEmpty ? .key : .signIn)
        }
        if !bare || u != s {
          link.auth = .bearer
          return Found(link: link, need: .key)
        }
      }
    }
    guard reached else { throw why }
    while s.hasSuffix("/") { s.removeLast() }
    var tried = Set<String>()
    for u in (s.hasSuffix(".json") ? [s] : []) + [
      s + "/openapi.json", root + "/openapi.json", root + "/swagger.json", root + "/v1/openapi.json", root + "/api/openapi.json",
      root + "/swagger/v1/swagger.json",
    ] where tried.insert(u).inserted {
      guard let d = try? await Self.described(u), !d.tools.isEmpty, let b = URLComponents(string: d.base), Self.safe(b),
        b.scheme == "https" || c.scheme == "http"
      else { continue }
      let own = k.auth == .header
      return Found(
        link: Link(
          id: id(name.isEmpty ? d.base : name), name: name.isEmpty ? Self.short(d.name.isEmpty ? host : d.name, 40) : name, kind: .api, url: d.base,
          auth: own ? .header : k.auth == .none ? d.auth : d.auth == .none ? .bearer : d.auth, field: own ? k.field : d.field, note: u),
        secret: k.secret, known: Known(tools: d.tools, at: Date().timeIntervalSince1970), need: d.auth != .none && k.secret.isEmpty ? .key : .nothing)
    }
    guard let at = Self.address(s) else { throw LinkTrouble(.unsafe) }
    let a = try await Net.shared.send(URLRequest(url: at), limit: 15)
    if k.auth == .none, a.code < 400, a.head["content-type"]?.lowercased().contains("html") == true { throw LinkTrouble(.page) }
    return Found(
      link: Link(
        id: id(name.isEmpty ? s : name), name: name.isEmpty ? host : name, kind: .api, url: s,
        auth: k.auth == .none && a.code == 401 ? .bearer : k.auth, field: k.field), secret: k.secret,
      need: k.auth == .none && a.code == 401 ? .key : .nothing)
  }

  // MARK: what is here already
  static func scan(_ home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [(from: String, draft: Draft)] {
    let lists = [
      ("Claude Code", ".claude.json"), ("Claude", "Library/Application Support/Claude/claude_desktop_config.json"), ("Cursor", ".cursor/mcp.json"),
      ("Windsurf", ".codeium/windsurf/mcp_config.json"), ("VS Code", "Library/Application Support/Code/User/mcp.json"),
      ("Gemini", ".gemini/settings.json"),
    ]
    var out: [(from: String, draft: Draft)] = []
    for (n, f) in lists {
      guard let d = try? Data(contentsOf: home.appendingPathComponent(f)), d.count < 60 << 20,
        let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
      else { continue }
      var found = servers(o, only: true)
      if n == "Claude Code" { for p in (o["projects"] as? [String: Any] ?? [:]).values { found += servers(p as? [String: Any] ?? [:], only: true) } }
      for x in found where !out.contains(where: { $0.draft.link.url == x.link.url && $0.draft.link.command == x.link.command }) { out.append((n, x)) }
    }
    return out
  }
  // Programs for the terminal that hold a sign-in of the user's. Only the existence of the file is looked at, never what is in it
  static func hands(_ home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [String] {
    let marks = [
      ("gh (GitHub)", ".config/gh/hosts.yml"), ("gcloud (Google Cloud)", ".config/gcloud/credentials.db"), ("aws", ".aws/credentials"),
      ("aws", ".aws/config"), ("az (Azure)", ".azure/azureProfile.json"), ("vercel", "Library/Application Support/com.vercel.cli/auth.json"),
      ("netlify", "Library/Preferences/netlify/config.json"),
      ("wrangler (Cloudflare)", "Library/Preferences/.wrangler/config/default.toml"), ("kubectl", ".kube/config"), ("docker", ".docker/config.json"),
      ("stripe", ".config/stripe/config.toml"), ("fly", ".fly/config.yml"), ("railway", ".railway/config.json"),
      ("supabase", ".supabase/access-token"), ("firebase", ".config/configstore/firebase-tools.json"),
      ("doctl (DigitalOcean)", "Library/Application Support/doctl/config.yaml"), ("npm", ".npmrc"), ("ssh", ".ssh/config"),
    ]
    var out: [String] = []
    for (n, f) in marks where !out.contains(n) && FileManager.default.fileExists(atPath: home.appendingPathComponent(f).path) { out.append(n) }
    return out
  }
}
