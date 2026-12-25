// How a connection begins. Signing in through the browser (OAuth with a proof key: there is no secret of ours to steal), reading the description of an API,
// understanding whatever was pasted, and finding what this computer is connected to already.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

/// <summary>What a sign-in leaves among the keys.</summary>
public sealed class LinkPass {
  public string Access = "", Refresh = "", Client = "", Secret = "", Way = "", Token = "", Resource = "", Scope = "", Issuer = ""; public double Until, At;
  public LinkPass() { }
  public LinkPass(string s) {
    if (!Json.TryParse(s, out var o)) return; Access = o["access"].Text; Refresh = o["refresh"].Text; Client = o["client"].Text; Secret = o["secret"].Text; Way = o["way"].Text; Token = o["token"].Text; Resource = o["resource"].Text; Scope = o["scope"].Text; Issuer = o["issuer"].Text;
    Until = o["until"].Number; At = o["at"].Number;
  }
  public string Text => Json.Write(new Dictionary<string, object?> { ["access"] = Access, ["refresh"] = Refresh, ["client"] = Client, ["secret"] = Secret, ["way"] = Way, ["token"] = Token, ["resource"] = Resource, ["scope"] = Scope, ["issuer"] = Issuer, ["until"] = Until, ["at"] = At });
  /// <summary>A server that sends no new refresh key means: keep the one you have.</summary>
  public void Take(J o, double now) {
    At = Math.Floor(now); Access = o["access_token"].Text; if (o["refresh_token"].Text is { Length: > 0 } r) Refresh = r;
    var n = o["expires_in"].TextOrNull is { } s ? double.TryParse(s, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out var d) ? d : 0 : o["expires_in"].Number; Until = n > 0 ? At + n : 0;
  }
}

public sealed record LinkDraft(Link Link, string Secret = "");
public sealed record LinkBook(string Name, string Base, LinkAuth Auth, string Field, List<LinkTool> Tools);
public enum LinkNeed { Nothing, SignIn, Key }
public sealed record LinkFound(Link Link, string Secret, LinkKnown Known, LinkNeed Need);
/// <summary>Where to sign in. Named: the answer has to say who it is from.</summary>
public sealed record LinkWay(string Issuer, string Authorize, string Token, string Register, string Resource, string Scope, bool Named);

public sealed partial class Links {
  /// <summary>Opens a page in the browser of the user.</summary>
  public Action<Uri> Visit = _ => { };
  readonly Dictionary<string, Task<string>> renewing = []; readonly Dictionary<string, TaskCompletionSource<Dictionary<string, string>>> signing = [];
  const RegexOptions Any = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant, Exact = RegexOptions.CultureInvariant;

  // Signing in
  async Task<string> Pass(Link k, bool fresh) {
    var p = new LinkPass(keys.Get(Slot(k.Id))); if (p.Access.Length == 0) throw new LinkTrouble(Snag.Key);
    if (fresh ? Now - p.At < 8 : p.Until == 0 || p.Until - 40 > Now) return p.Access;
    if (p.Refresh.Length == 0 || p.Token.Length == 0) return fresh ? p.Access : throw new LinkTrouble(Snag.Key);
    Task<string>? t; lock (l) if (!renewing.TryGetValue(k.Id, out t)) renewing[k.Id] = t = Task.Run(() => Renew(k));      // once for everyone who waits: a refresh key works a single time
    return await t.ConfigureAwait(false);
  }
  async Task<string> Renew(Link k) {
    try {
      var p = new LinkPass(keys.Get(Slot(k.Id))); if (Now - p.At < 8) return p.Access;
      p.Take(await Trade(p, [("grant_type", "refresh_token"), ("refresh_token", p.Refresh)]).ConfigureAwait(false), Now); keys.Set(Slot(k.Id), p.Text); return p.Access;
    } finally { lock (l) renewing.Remove(k.Id); }
  }
  static string Chance() { var b = new byte[32]; using var r = RandomNumberGenerator.Create(); r.GetBytes(b); return Url64(b); }
  static string Url64(byte[] d) => Convert.ToBase64String(d).Replace('+', '-').Replace('/', '_').TrimEnd('=');
  public async Task SignIn(Link k) {
    var at = Address(k.Url) ?? throw new LinkTrouble(Snag.Unsafe); var say = ""; try { say = (await Net.Send(Knock(at), 15).ConfigureAwait(false)).Header("www-authenticate"); } catch (LinkTrouble) { }
    var w = await Entrance(k.Url, say).ConfigureAwait(false) ?? throw new LinkTrouble(Snag.Missing, "no sign-in page");
    using var door = new LinkDoor(Arrived); var back = "http://127.0.0.1:" + door.Port + "/linked"; var me = await Introduce(w, back).ConfigureAwait(false);
    var p = new LinkPass { Client = me["client_id"].Text, Secret = me["client_secret"].Text, Way = me["token_endpoint_auth_method"].Text, Token = w.Token, Resource = w.Resource, Scope = w.Scope, Issuer = w.Issuer };
    var proof = Chance() + Chance(); var state = Chance(); string sum; using (var h = SHA256.Create()) sum = Url64(h.ComputeHash(Encoding.ASCII.GetBytes(proof)));
    var q = new List<(string, string)> { ("response_type", "code"), ("client_id", p.Client), ("redirect_uri", back), ("code_challenge", sum), ("code_challenge_method", "S256"), ("state", state), ("resource", w.Resource) }; if (w.Scope.Length > 0) q.Add(("scope", w.Scope));
    var go = Address(w.Authorize, "", q) ?? throw new LinkTrouble(Snag.Unsafe); var wait = new TaskCompletionSource<Dictionary<string, string>>(TaskCreationOptions.RunContinuationsAsynchronously); lock (l) signing[state] = wait;
    Dictionary<string, string> got;
    try { Visit(go); if (await Task.WhenAny(wait.Task, Task.Delay(TimeSpan.FromMinutes(10))).ConfigureAwait(false) != wait.Task) throw new LinkTrouble(Snag.Quiet); got = await wait.Task.ConfigureAwait(false); } finally { lock (l) signing.Remove(state); }
    string Said(string n) => got.TryGetValue(n, out var v) ? v : "";
    if ((got.ContainsKey("iss") || w.Named) && Said("iss").TrimEnd('/') != w.Issuer.TrimEnd('/')) throw new LinkTrouble(Snag.Unsafe, "the answer came from somebody else");
    if (Said("code").Length == 0) throw new LinkTrouble(Snag.Refused, Cut(Said("error"), 80));
    p.Take(await Trade(p, [("grant_type", "authorization_code"), ("code", Said("code")), ("redirect_uri", back), ("code_verifier", proof)]).ConfigureAwait(false), Now); if (!keys.Set(Slot(k.Id), p.Text)) throw new LinkTrouble(Snag.Locked);
  }
  /// <summary>The browser comes back to this app. Only a sign-in that began here is taken: the state is its own random number, and good for one time.</summary>
  public bool Arrived(Dictionary<string, string> q) {
    TaskCompletionSource<Dictionary<string, string>>? c; lock (l) { if (!q.TryGetValue("state", out var s) || !signing.TryGetValue(s, out c)) return false; signing.Remove(s); } return c.TrySetResult(q);
  }
  public void GiveUp() { List<TaskCompletionSource<Dictionary<string, string>>> w; lock (l) { w = [.. signing.Values]; signing.Clear(); } foreach (var c in w) c.TrySetException(new LinkTrouble(Snag.Ended)); }

  static string Form(IEnumerable<(string, string)> f) => string.Join("&", f.Select(x => Coded(x.Item1, "-._~") + "=" + Coded(x.Item2, "-._~")));
  /// <summary>The first question to a tool server, without a key.</summary>
  static Net.Ask Knock(Uri u) { var r = new Net.Ask("POST", u).Json(new Dictionary<string, object?> { ["jsonrpc"] = "2.0", ["id"] = 1, ["method"] = "initialize", ["params"] = Talk.Hello }); r.Head["Accept"] = "application/json, text/event-stream"; return r; }
  static async Task<J> Trade(LinkPass p, List<(string, string)> f) {
    var r = new Net.Ask("POST", Address(p.Token) ?? throw new LinkTrouble(Snag.Unsafe)) { Type = "application/x-www-form-urlencoded" }; if (p.Resource.Length > 0) f.Add(("resource", p.Resource));
    if (p.Way == "client_secret_basic" && p.Secret.Length > 0) r.Head["Authorization"] = "Basic " + Convert.ToBase64String(Encoding.UTF8.GetBytes(p.Client + ":" + p.Secret)); else { f.Add(("client_id", p.Client)); if (p.Secret.Length > 0) f.Add(("client_secret", p.Secret)); }
    r.Body = Encoding.UTF8.GetBytes(Form(f)); r.Head["Accept"] = "application/json"; var a = await Net.Send(r, 25).ConfigureAwait(false); var o = a.Read;
    if (o["error"].TextOrNull is { } e) throw new LinkTrouble(e is "invalid_grant" or "invalid_client" or "unauthorized_client" or "access_denied" ? Snag.Key : Snag.Odd, Cut(e, 80));
    WebWire.Check(a); return o["access_token"].Text.Length > 0 ? o : throw new LinkTrouble(Snag.Odd, "no key in the answer");
  }
  static async Task<J> Introduce(LinkWay w, string back) {
    if (w.Register.Length == 0 || Address(w.Register) is not { } u) throw new LinkTrouble(Snag.Key, "it does not accept new apps");
    var r = new Net.Ask("POST", u).Json(new Dictionary<string, object?> { ["client_name"] = "Claudi", ["client_uri"] = "https://claudi.botomat.co.il", ["redirect_uris"] = new List<object?> { back }, ["grant_types"] = new List<object?> { "authorization_code", "refresh_token" }, ["response_types"] = new List<object?> { "code" }, ["token_endpoint_auth_method"] = "none", ["application_type"] = "native" });
    r.Head["Accept"] = "application/json"; var a = await Net.Send(r, 25).ConfigureAwait(false); var o = a.Read;
    return a.Code < 300 && o["client_id"].Text.Length > 0 ? o : throw new LinkTrouble(a.Code >= 500 ? Snag.Broken : Snag.Refused, Cut(o["error_description"].TextOrNull ?? o["error"].TextOrNull ?? a.Code.ToString(), 200));
  }
  /// <summary>The value of one word in: Bearer resource_metadata="…", scope="…"</summary>
  public static string Said(string s, string k) { var m = Regex.Match(s, @"(?:^|[\s,])" + k + "=\"([^\"]*)\"", Any); return m.Success ? m.Groups[1].Value : ""; }
  /// <summary>Where to sign in: the server names its door, the door describes itself. A server on the internet cannot send us to an address inside the home.</summary>
  public static async Task<LinkWay?> Entrance(string to, string say) {
    if (!Uri.TryCreate(to, UriKind.Absolute, out var c)) return null; var home = c.Scheme == "http"; string Way(Uri u) => u.AbsolutePath == "/" ? "" : u.AbsolutePath; string Root(Uri u) => u.GetLeftPart(UriPartial.Authority); var r = Root(c);
    Uri? Fine(string s) => s.Length > 0 && Address(s) is { } u && (home || u.Scheme == "https") ? u : null;
    async Task<J> Get(string s) {
      if (Fine(s) is not { } u) return default; var q = new Net.Ask("GET", u); q.Head["Accept"] = "application/json"; q.Head["MCP-Protocol-Version"] = Talk.Version;
      try { var a = await Net.Send(q, 12).ConfigureAwait(false); return a.Code == 200 ? a.Read : default; } catch (LinkTrouble) { return default; }
    }
    var issuer = r; var resource = to; var scope = "";
    foreach (var s in new[] { Said(say, "resource_metadata"), r + "/.well-known/oauth-protected-resource" + Way(c), r + "/.well-known/oauth-protected-resource" }) {
      if (s.Length == 0) continue; var o = await Get(s).ConfigureAwait(false); if (o["authorization_servers"].Items.Select(x => x.Text).FirstOrDefault() is not { Length: > 0 } first) continue;
      issuer = first; if (Uri.TryCreate(o["resource"].Text, UriKind.Absolute, out var x) && x.Host == c.Host) resource = o["resource"].Text; scope = string.Join(" ", o["scopes_supported"].Items.Select(y => y.Text)); break;
    }
    if (Said(say, "scope") is { Length: > 0 } asked) scope = asked; if (!Uri.TryCreate(issuer, UriKind.Absolute, out var i)) return null; var ir = Root(i); var ip = Way(i).TrimEnd('/');
    foreach (var s in new[] { ir + "/.well-known/oauth-authorization-server" + ip, ir + "/.well-known/openid-configuration" + ip, ir + ip + "/.well-known/openid-configuration", ir + ip + "/.well-known/oauth-authorization-server" }) {
      var o = await Get(s).ConfigureAwait(false); string a = o["authorization_endpoint"].Text, t = o["token_endpoint"].Text; if (Fine(a) == null || Fine(t) == null) continue;
      if (scope.Length > 0 && !Has(scope, "offline_access") && o["scopes_supported"].Items.Any(x => x.Text == "offline_access")) scope += " offline_access";
      return new(o["issuer"].TextOrNull ?? issuer, a, t, Fine(o["registration_endpoint"].Text) == null ? "" : o["registration_endpoint"].Text, resource, scope, o["authorization_response_iss_parameter_supported"].Yes);
    }
    return null;
  }

  // The description of an API
  public static async Task<LinkBook> Described(string at) {
    var u = Address(at) ?? throw new LinkTrouble(Snag.Unsafe); var r = new Net.Ask("GET", u); r.Head["Accept"] = "application/json"; var a = await Net.Send(r, 40).ConfigureAwait(false); WebWire.Check(a);
    return Describe(a.Read, u) ?? throw new LinkTrouble(Snag.Odd, "not the description of an API in JSON");
  }
  static string Join(Uri from, string to) => Uri.TryCreate(from, to, out var u) ? u.AbsoluteUri.TrimEnd('/') : "";
  static Dictionary<string, object?> With(object? o, string where) { var r = new Dictionary<string, object?>(new J(o).Fields); r["x-in"] = where; return r; }
  public static LinkBook? Describe(J d, Uri from) {
    var paths = d["paths"]; if (!d.Has("openapi") && !d.Has("swagger") || !paths.IsObject) return null;
    Dictionary<string, object?> Look(object? o, int depth = 0) {
      if (o is not Dictionary<string, object?> given || depth >= 8) return []; var m = new Dictionary<string, object?>(given);
      if (m.TryGetValue("$ref", out var f) && f is string r) { if (!r.StartsWith("#/", StringComparison.Ordinal)) return []; var at = d; foreach (var p in r.Substring(2).Split('/')) at = at[p.Replace("~1", "/").Replace("~0", "~")]; return Look(at.Raw, depth + 1); }
      if (m.TryGetValue("allOf", out var z) && z is List<object?> all) {                             // several parts that make one
        var p = new Dictionary<string, object?>(new J(m)["properties"].Fields); var need = new J(m)["required"].Items.Select(x => x.Raw).ToList();
        foreach (var x in all) { var y = new J(Look(x, depth + 1)); foreach (var e in y["properties"].Fields) if (!p.ContainsKey(e.Key)) p[e.Key] = e.Value; need.AddRange(y["required"].Items.Select(q => q.Raw)); }
        m.Remove("allOf"); m["properties"] = p; if (need.Count > 0) m["required"] = need; if (!m.ContainsKey("type")) m["type"] = "object";
      }
      return m;
    }
    Dictionary<string, object?> Shape(object? o, int depth = 0) {
      var m = Look(o); var j = new J(m); var r = new Dictionary<string, object?>(); foreach (var k in new[] { "type", "enum", "format", "default" }) if (m.TryGetValue(k, out var v) && v != null) r[k] = v;
      if (j["description"].Text is { Length: > 0 } s) r["description"] = Short(s, 160); if (depth >= 4) return r;
      if (j["properties"].IsObject) { r["type"] = "object"; r["properties"] = j["properties"].Fields.ToDictionary(x => x.Key, x => (object?)Shape(x.Value, depth + 1)); if (j["required"].IsList) r["required"] = j["required"].Raw; }
      if (m.TryGetValue("items", out var i) && i != null) { r["type"] = "array"; r["items"] = Shape(i, depth + 1); }
      foreach (var k in new[] { "oneOf", "anyOf" }) if (j[k].IsList) r[k] = j[k].Items.Take(5).Select(x => (object?)Shape(x.Raw, depth + 1)).ToList(); return r;
    }
    // Where it lives. An address inside the description may be only a path
    string home; var first = d["servers"].Items.FirstOrDefault();
    if (first["url"].TextOrNull is { } to) { foreach (var v in first["variables"].Fields) to = to.Replace("{" + v.Key + "}", new J(v.Value)["default"].Text); home = Join(from, to); }
    else if (d["host"].TextOrNull is { } h) { var ways = d["schemes"].Items.Select(x => x.Text).ToList(); home = (ways.Count == 0 || ways.Contains("https") ? "https" : ways[0]) + "://" + h + d["basePath"].Text.TrimEnd('/'); }
    else home = Join(from, d["basePath"].TextOrNull ?? "/");
    var auth = LinkAuth.None; var field = ""; var locks = d["components"]["securitySchemes"].IsObject ? d["components"]["securitySchemes"] : d["securityDefinitions"];
    foreach (var e in locks.Fields.OrderBy(x => x.Key, StringComparer.Ordinal)) {
      if (auth != LinkAuth.None) break; var s = new J(Look(e.Value)); string t = s["type"].Text, n = s["name"].Text;
      if (t == "apiKey" && n.Length > 0) { if (s["in"].Text == "query") (auth, field) = (LinkAuth.Query, n); else if (s["in"].Text == "header") (auth, field) = string.Equals(n, "authorization", StringComparison.OrdinalIgnoreCase) ? (LinkAuth.Bearer, "") : (LinkAuth.Header, n); }
      else if (t is "oauth2" or "openIdConnect" || string.Equals(s["scheme"].Text, "bearer", StringComparison.OrdinalIgnoreCase)) auth = LinkAuth.Bearer;
    }
    var have = new HashSet<string>(); var tools = new List<LinkTool>();
    foreach (var path in paths.Fields.Keys.OrderBy(x => x, StringComparer.Ordinal)) {
      var item = new J(Look(paths[path].Raw)); if (!path.StartsWith("/", StringComparison.Ordinal)) continue;
      foreach (var m in new[] { "get", "post", "put", "patch", "delete" }) {
        var o = item[m]; if (!o.IsObject || tools.Count >= 600) continue; var p = new Dictionary<string, object?>(); var need = new List<string>(); var able = true;
        foreach (var x in item["parameters"].Items.Concat(o["parameters"].Items)) {
          var y = new J(Look(x.Raw)); string n = y["name"].Text, i = y["in"].Text; if (n.Length == 0 || i.Length == 0) continue;
          if (i == "body") { var b = new J(Shape(y["schema"].Raw)); if (b["properties"].IsObject) { foreach (var e in b["properties"].Fields) if (!p.ContainsKey(e.Key)) p[e.Key] = With(e.Value, "body"); need.AddRange(b["required"].Items.Select(q => q.Text)); } else p[n] = With(b.Raw, "whole"); continue; }
          if (i == "formData") { able = false; continue; } if (i is not ("path" or "query" or "header")) continue;
          var s = With(Shape(y["schema"].Raw ?? y.Raw), i); if (y["description"].Text is { Length: > 0 } t) s["description"] = Short(t, 160); p[n] = s; if (i == "path" || y["required"].Yes) need.Add(n);
        }
        if (o.Has("requestBody")) {
          var q = new J(Look(o["requestBody"].Raw)); var kind = q["content"].Fields.FirstOrDefault(x => x.Key.ToLowerInvariant().Contains("json"));
          if (kind.Key != null) {
            var s = new J(Shape(new J(kind.Value)["schema"].Raw)); var x = s["properties"].Fields;
            if (x.Count > 0 && x.Keys.All(n => !p.ContainsKey(n))) { foreach (var e in x) p[e.Key] = With(e.Value, "body"); if (!q.Has("required") || q["required"].Yes) need.AddRange(s["required"].Items.Select(y => y.Text)); }
            else { p["body"] = With(s.Raw, "whole"); if (q["required"].Yes) need.Add("body"); }
          } else if (q["required"].Yes) able = false;                                                // a form or a file: `request` cannot send those either
        }
        if (!able) continue;
        var name = Regex.Replace(o["operationId"].TextOrNull ?? m + "_" + path, "[^A-Za-z0-9_-]", "_", Exact); name = Cut(Regex.Replace(name, "__+", "_", Exact).Trim('_'), 64); if (name.Length == 0) name = m;
        if (!have.Add(name)) { var i = 2; while (!have.Add(name + "_" + i)) i++; name += "_" + i; }
        var shape = new Dictionary<string, object?> { ["type"] = "object", ["properties"] = p }; var once = need.Distinct().Where(p.ContainsKey).Select(x => (object?)x).ToList(); if (once.Count > 0) shape["required"] = once;
        tools.Add(new(name, Short(o["summary"].TextOrNull ?? o["description"].TextOrNull ?? m.ToUpperInvariant() + " " + path, 300), Json.Write(shape), m == "get", m == "delete", m.ToUpperInvariant() + " " + path));
      }
    }
    return new(d["info"]["title"].Text, home, auth, field, tools);
  }

  // What was pasted
  static readonly HashSet<string> starters = ["npx", "bunx", "pnpx", "uvx", "uv", "node", "bun", "deno", "python", "python3", "py", "docker", "pipx", "cmd", "cmd.exe"];
  static Dictionary<string, object?> Program(IEnumerable<string> w, Dictionary<string, object?> env) => new() { ["command"] = w.First(), ["args"] = w.Skip(1).Select(x => (object?)x).ToList(), ["env"] = env };
  /// <summary>An address, a line for a terminal, or the settings of another program, as their makers write them in the instructions.</summary>
  public static List<LinkDraft> Drafts(string text) {
    var t = text.Trim(); if (t.StartsWith("{", StringComparison.Ordinal) && Json.TryParse(t, out var o) && o.IsObject) return Servers(o); if (t.StartsWith("\"", StringComparison.Ordinal) && Json.TryParse("{" + t.Trim(',') + "}", out o) && o.IsObject) return Servers(o);
    var w = Split(Regex.Replace(t, @"[\\^`]\r?\n", " ", Exact)); var env = new Dictionary<string, object?>(); while (w.Count > 0 && Regex.Match(w[0], "^([A-Za-z_][A-Za-z0-9_]*)=", Exact) is { Success: true } r) { env[r.Groups[1].Value] = w[0].Substring(r.Length); w.RemoveAt(0); }
    if (w.Count == 0) return []; var first = w[0]; J Only(string n, object? v) => new(new Dictionary<string, object?> { [n] = v });
    if (w.Count > 3 && first == "claude" && w[1] == "mcp" && w[2] == "add-json") { var i = w.FindLastIndex(x => x.StartsWith("{", StringComparison.Ordinal)); if (i > 0 && Json.TryParse(w[i], out var v)) return Servers(Only(w[i - 1], v.Raw)); }
    if (w.Count > 3 && first == "claude" && w[1] == "mcp" && w[2] == "add") {
      var rest = new List<string>(); var head = new Dictionary<string, object?>();
      void Pair(Dictionary<string, object?> to, int n, char by) { if (n >= w.Count) return; var i = w[n].IndexOf(by); if (i > 0) to[w[n].Substring(0, i).Trim()] = w[n].Substring(i + 1).Trim(); }
      for (var i = 3; i < w.Count; i++) switch (w[i]) {
        case "--transport" or "-t" or "--scope" or "-s": i++; break;
        case "--env" or "-e": Pair(env, ++i, '='); break;
        case "--header" or "-H": Pair(head, ++i, ':'); break;
        case "--": rest.AddRange(w.Skip(i + 1)); i = w.Count; break;
        case var x: if (rest.Count is 0 or > 1 || !x.StartsWith("-", StringComparison.Ordinal)) rest.Add(x); break;
      }
      if (rest.Count < 2) return []; return Servers(Only(rest[0], Has(rest[1], "://") ? new Dictionary<string, object?> { ["url"] = rest[1], ["headers"] = head } : Program(rest.Skip(1), env)));
    }
    var place = Regex.IsMatch(first, @"^[A-Za-z]:[\\/]|^(~|\.{1,2})?[\\/]", Exact);
    if (w.Count == 1 && !place && (Has(first, "://") || Regex.IsMatch(first, @"^[\w-]+(\.[\w-]+)+(:\d+)?(/\S*)?$|^localhost(:\d+)?(/\S*)?$", Exact)) && !Regex.IsMatch(first, @"\.(exe|cmd|bat|js|py)$", Any)) return [new(new Link("", "", LinkKind.Mcp, first))];
    return starters.Contains(first.ToLowerInvariant()) || place ? Servers(Only(Named(w), Program(w, env))) : [];
  }
  /// <summary>npx -y @notionhq/notion-mcp-server@latest is notion-mcp-server.</summary>
  public static string Named(List<string> w) {
    if (w.Count > 2 && w[0].ToLowerInvariant() is "cmd" or "cmd.exe" && w.FindIndex(x => x.ToLowerInvariant() is "/c" or "/k") is > 0 and var c && c + 1 < w.Count) w = [.. w.Skip(c + 1)];
    var p = w.Skip(1).FirstOrDefault(x => !x.StartsWith("-", StringComparison.Ordinal) && x is not ("run" or "exec" or "dlx" or "tool" or "x")) ?? w.FirstOrDefault() ?? "";
    var n = p.Split('/', '\\').LastOrDefault(x => x.Length > 0) ?? p; var a = n.IndexOf('@'); if (a > 0) n = n.Substring(0, a); return Regex.Replace(n, @"\.(js|py|mjs|ts|exe|cmd|bat)$", "", Any);
  }
  /// <summary>As a terminal does. A backslash is a part of a path here, unless it stands before a quote or a space.</summary>
  public static List<string> Split(string s) {
    var o = new List<string>(); var w = new StringBuilder(); var on = false; char quote = '\0';
    for (var i = 0; i < s.Length; i++) {
      var c = s[i]; if (c == '\\' && quote != '\'' && i + 1 < s.Length && (s[i + 1] is '"' or '\'' || s[i + 1] == ' ' && quote == '\0')) { w.Append(s[++i]); on = true; continue; }
      if (quote != '\0') { if (c == quote) quote = '\0'; else w.Append(c); continue; } if (c is '\'' or '"') { quote = c; on = true; continue; }
      if (char.IsWhiteSpace(c)) { if (on) { o.Add(w.ToString()); w.Clear(); on = false; } } else { w.Append(c); on = true; }
    }
    if (on) o.Add(w.ToString()); return o;
  }
  static string? Address(J m) => new[] { "httpUrl", "url", "serverUrl" }.Select(x => m[x].TextOrNull).FirstOrDefault(x => x != null);
  /// <summary>`only`: a settings file of another program, where nothing but its list of servers counts.</summary>
  public static List<LinkDraft> Servers(J o, bool only = false) {
    static bool One(object? v) { var m = new J(v); return m.IsObject && (m.Has("command") || Address(m) != null); }
    var list = new[] { o["mcpServers"], o["servers"], o["context_servers"], o["mcp_servers"], o["mcp"]["servers"], o["mcp"]["mcpServers"] }.FirstOrDefault(x => x.IsObject).Fields; if (list.Count == 0 && !only) { if (One(o.Raw)) list = new() { [""] = o.Raw }; else if (o.Fields.Count > 0 && o.Fields.Values.All(One)) list = o.Fields; }
    var r = new List<LinkDraft>();
    foreach (var e in list.OrderBy(x => x.Key, StringComparer.Ordinal)) {
      var m = new J(e.Value); if (!m.IsObject || m["disabled"].Yes) continue;
      if (Address(m) is { } u) {
        var h = m["headers"].Fields.Where(x => x.Value is string).ToDictionary(x => x.Key, x => (string)x.Value!); var k = new Link("", e.Key, LinkKind.Mcp, u);
        if (h.Count == 1) { var f = h.First(); r.Add(f.Key.ToLowerInvariant() == "authorization" && f.Value.StartsWith("bearer ", StringComparison.OrdinalIgnoreCase) ? new(k with { Auth = LinkAuth.Bearer }, f.Value.Substring(7)) : new(k with { Auth = LinkAuth.Header, Field = f.Key }, f.Value)); }
        else r.Add(h.Count == 0 ? new(k) : new(k with { Auth = LinkAuth.Header }, Json.Write(h.ToDictionary(x => x.Key, x => (object?)x.Value)))); continue;
      }
      var all = (m["command"].TextOrNull is { } c ? [c] : m["command"].Items.Select(x => x.Text)).Concat(m["args"].Items.Select(x => Value(x.Raw))).ToList(); if (all.Count == 0 || all[0].Length == 0) continue;
      var env = m["env"].Fields.Where(x => x.Value is string or double).ToDictionary(x => x.Key, x => (object?)Value(x.Value)); r.Add(new(new Link("", e.Key.Length == 0 ? Named(all) : e.Key, LinkKind.Local, "", all), env.Count == 0 ? "" : Json.Write(env)));
    }
    return r;
  }
  /// <summary>"Name: value" is a header of that name, everything else is a key that goes after the word Bearer.</summary>
  public static (LinkAuth Auth, string Field, string Secret) Keyed(string s) {
    var t = string.Concat(s.Where(c => c >= 32 && c != 127)).Trim(); if (t.Length == 0) return (LinkAuth.None, "", ""); bool Bearer(string x) => x.StartsWith("bearer ", StringComparison.OrdinalIgnoreCase); if (Bearer(t)) return (LinkAuth.Bearer, "", t.Substring(7).Trim());
    var m = Regex.Match(t, @"^([A-Za-z][A-Za-z0-9-]{1,40}):\s+", Exact); if (!m.Success) return (LinkAuth.Bearer, "", t); string n = m.Groups[1].Value, v = t.Substring(m.Length);
    return n.ToLowerInvariant() != "authorization" ? (LinkAuth.Header, n, v) : Bearer(v) ? (LinkAuth.Bearer, "", v.Substring(7)) : (LinkAuth.Header, "Authorization", v);
  }

  // What is at an address
  public async Task<LinkFound> Probe(string text, string key = "", string name = "", string? field = null) {
    var s = text.Trim(); if (!Has(s, "://")) s = (Regex.IsMatch(s, @"^(localhost|127\.|10\.|192\.168\.|[\w-]+\.local\b)", Exact) ? "http://" : "https://") + s; s = s.Split('#')[0];
    if (!Uri.TryCreate(s, UriKind.Absolute, out var c) || !Safe(c)) throw new LinkTrouble(Snag.Unsafe); var root = c.GetLeftPart(UriPartial.Authority); var bare = c.AbsolutePath == "/" && c.Query.Length == 0; if (bare) s = root;
    var k = field == null ? Keyed(key) : (Auth: LinkAuth.Header, Field: field, Secret: key);
    var h = k.Auth switch { LinkAuth.None => [], LinkAuth.Bearer => new() { ["Authorization"] = "Bearer " + k.Secret }, _ when k.Field.Length == 0 => (Json.TryParse(k.Secret, out var j) ? j.Fields : []).Where(x => x.Value is string).ToDictionary(x => x.Key, x => (string)x.Value!), _ => new Dictionary<string, string> { [k.Field] = k.Secret } };
    string Title(J w) => name.Length > 0 ? name : Short((w["serverInfo"]["title"].TextOrNull ?? w["serverInfo"]["name"].TextOrNull ?? c.Host).Trim(), 40);
    LinkTrouble why = new(Snag.Missing); var reached = false;
    foreach (var u in bare ? new[] { s, root + "/mcp", root + "/sse" } : [s]) {
      if (Address(u) is not { } at) continue; var link = new Link(Id(name.Length == 0 ? u : name), "", LinkKind.Mcp, u, null, k.Auth, k.Field); var w = new WebWire(at, _ => Task.FromResult(h));
      try { var t = await Learn(link, w).ConfigureAwait(false); return new(link with { Name = Title(w.Hello) }, k.Secret, t, LinkNeed.Nothing); }
      catch (LinkTrouble e) {
        why = e; if (e.Code is Snag.Offline or Snag.Quiet) throw; reached = true; if (e.Code != Snag.Key) continue; if (k.Secret.Length > 0) throw new LinkTrouble(Snag.Refused, "this key"); link = link with { Name = Title(default) };
        if (await Entrance(u, e.More).ConfigureAwait(false) is { } way) return new(link with { Auth = way.Register.Length == 0 ? LinkAuth.Bearer : LinkAuth.OAuth }, "", new([]), way.Register.Length == 0 ? LinkNeed.Key : LinkNeed.SignIn);
        if (!bare || u != s) return new(link with { Auth = LinkAuth.Bearer }, "", new([]), LinkNeed.Key);
      } finally { w.Close(); }
    }
    if (!reached) throw why; s = s.TrimEnd('/'); var tried = new HashSet<string>();
    foreach (var u in (s.EndsWith(".json", StringComparison.Ordinal) ? new[] { s } : []).Concat([s + "/openapi.json", root + "/openapi.json", root + "/swagger.json", root + "/v1/openapi.json", root + "/api/openapi.json", root + "/swagger/v1/swagger.json"])) {
      if (!tried.Add(u)) continue; LinkBook d; try { d = await Described(u).ConfigureAwait(false); } catch (LinkTrouble) { continue; } if (d.Tools.Count == 0 || !Uri.TryCreate(d.Base, UriKind.Absolute, out var b) || !Safe(b) || b.Scheme != "https" && c.Scheme != "http") continue; var own = k.Auth == LinkAuth.Header;
      return new(new Link(Id(name.Length == 0 ? d.Base : name), name.Length > 0 ? name : Short(d.Name.Length == 0 ? c.Host : d.Name, 40), LinkKind.Api, d.Base, null, own ? LinkAuth.Header : k.Auth != LinkAuth.None && d.Auth == LinkAuth.None ? LinkAuth.Bearer : d.Auth, own ? k.Field : d.Field, u), k.Secret, new(d.Tools, "", Now), d.Auth != LinkAuth.None && k.Secret.Length == 0 ? LinkNeed.Key : LinkNeed.Nothing);
    }
    var a = await Net.Send(new Net.Ask("GET", Address(s) ?? throw new LinkTrouble(Snag.Unsafe)), 15).ConfigureAwait(false); if (k.Auth == LinkAuth.None && a.Code < 400 && Has(a.Header("content-type").ToLowerInvariant(), "html")) throw new LinkTrouble(Snag.Page);
    var shut = k.Auth == LinkAuth.None && a.Code == 401; return new(new Link(Id(name.Length == 0 ? s : name), name.Length == 0 ? c.Host : name, LinkKind.Api, s, null, shut ? LinkAuth.Bearer : k.Auth, k.Field), k.Secret, new([]), shut ? LinkNeed.Key : LinkNeed.Nothing);
  }

  // What is here already
  static string Place(string home, string f) => Path.Combine(home, f.Replace('/', Path.DirectorySeparatorChar));
  public static List<(string From, LinkDraft Draft)> Scan(string home) {
    var o = new List<(string From, LinkDraft Draft)>();
    foreach (var (n, f) in new[] { ("Claude Code", ".claude.json"), ("Claude", "AppData/Roaming/Claude/claude_desktop_config.json"), ("Cursor", ".cursor/mcp.json"), ("Windsurf", ".codeium/windsurf/mcp_config.json"), ("VS Code", "AppData/Roaming/Code/User/mcp.json"), ("Gemini", ".gemini/settings.json") }) {
      J d; try { var i = new FileInfo(Place(home, f)); if (!i.Exists || i.Length > 60 << 20 || !Json.TryParse(File.ReadAllText(i.FullName), out d)) continue; } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { continue; }
      var found = Servers(d, true); if (n == "Claude Code") foreach (var p in d["projects"].Fields.Values) found.AddRange(Servers(new J(p), true));
      foreach (var x in found) if (!o.Exists(y => y.Draft.Link.Url == x.Link.Url && y.Draft.Link.Run.SequenceEqual(x.Link.Run))) o.Add((n, x));
    }
    return o;
  }
  /// <summary>Programs for the terminal that hold a sign-in of the user's. Only the existence of the file is looked at, never what is in it.</summary>
  public static List<string> Hands(string home) => new[] {
    ("gh (GitHub)", "AppData/Roaming/GitHub CLI/hosts.yml"), ("gcloud (Google Cloud)", "AppData/Roaming/gcloud/credentials.db"), ("aws", ".aws/credentials"), ("aws", ".aws/config"), ("az (Azure)", ".azure/azureProfile.json"), ("vercel", "AppData/Roaming/xdg.data/com.vercel.cli/auth.json"), ("vercel", "AppData/Roaming/com.vercel.cli/Data/auth.json"),
    ("netlify", "AppData/Roaming/netlify/Config/config.json"), ("wrangler (Cloudflare)", "AppData/Roaming/xdg.config/.wrangler/config/default.toml"), ("wrangler (Cloudflare)", ".wrangler/config/default.toml"), ("kubectl", ".kube/config"), ("docker", ".docker/config.json"), ("stripe", ".config/stripe/config.toml"), ("fly", ".fly/config.yml"), ("railway", ".railway/config.json"),
    ("supabase", ".supabase/access-token"), ("firebase", ".config/configstore/firebase-tools.json"), ("doctl (DigitalOcean)", "AppData/Roaming/doctl/config.yaml"), ("npm", ".npmrc"), ("ssh", ".ssh/config") }.Where(x => File.Exists(Place(home, x.Item2))).Select(x => x.Item1).Distinct().ToList();
}

/// <summary>The door the browser comes back to. Open only while someone signs in, only inside this computer.</summary>
sealed class LinkDoor : IDisposable {
  readonly TcpListener door = new(IPAddress.Loopback, 0); readonly Func<Dictionary<string, string>, bool> came; volatile bool shut;
  public int Port { get; }
  public LinkDoor(Func<Dictionary<string, string>, bool> came) { this.came = came; door.Start(); Port = ((IPEndPoint)door.LocalEndpoint).Port; _ = Task.Run(Listen); }
  public void Dispose() { shut = true; _ = Task.Delay(1500).ContinueWith(_ => door.Stop(), TaskScheduler.Default); }                   // the page still has to reach the browser
  async Task Listen() {
    while (true) {
      TcpClient c; try { c = await door.AcceptTcpClientAsync().ConfigureAwait(false); } catch (Exception e) when (e is SocketException or ObjectDisposedException or InvalidOperationException) { return; }
      _ = Task.Run(async () => { using (c) try { await One(c.GetStream()).ConfigureAwait(false); } catch (Exception e) when (e is IOException or SocketException or ObjectDisposedException) { } });
    }
  }
  async Task One(NetworkStream s) {
    var b = new byte[16384]; var n = 0; var late = Task.Delay(10_000);                              // the head of one request, no more
    while (n < b.Length && Encoding.ASCII.GetString(b, 0, n).IndexOf("\r\n\r\n", StringComparison.Ordinal) < 0) { var r = s.ReadAsync(b, n, b.Length - n); if (await Task.WhenAny(r, late).ConfigureAwait(false) != r) return; var m = await r.ConfigureAwait(false); if (m == 0) return; n += m; }
    var head = Encoding.ASCII.GetString(b, 0, n).Split('\n').Select(x => x.TrimEnd('\r')).ToList(); var ask = head[0].Split(' '); var host = head.Skip(1).FirstOrDefault(x => x.StartsWith("host:", StringComparison.OrdinalIgnoreCase))?.Substring(5).Trim(); var code = "404 Not Found"; var say = "";
    if (!shut && ask.Length == 3 && ask[0] == "GET" && host == "127.0.0.1:" + Port && ask[1].Split('?') is { Length: 2 } p && p[0] == "/linked") {
      var q = new Dictionary<string, string>(); foreach (var x in p[1].Split('&')) { var i = x.IndexOf('='); if (i > 0) q[Plain(x.Substring(0, i))] = Plain(x.Substring(i + 1)); }
      var fine = came(q); code = fine ? "200 OK" : "400 Bad Request"; say = Page(fine && q.TryGetValue("code", out var got) && got.Length > 0);
    }
    var d = Encoding.UTF8.GetBytes(say); var h = Encoding.ASCII.GetBytes("HTTP/1.1 " + code + "\r\nContent-Type: text/html; charset=utf-8\r\nContent-Security-Policy: default-src 'none'; style-src 'unsafe-inline'\r\nReferrer-Policy: no-referrer\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\nContent-Length: " + d.Length + "\r\n\r\n");
    await s.WriteAsync(h, 0, h.Length).ConfigureAwait(false); await s.WriteAsync(d, 0, d.Length).ConfigureAwait(false); await s.FlushAsync().ConfigureAwait(false);
  }
  static string Plain(string s) { try { return Uri.UnescapeDataString(s.Replace('+', ' ')); } catch (UriFormatException) { return s; } }
  static string Page(bool good) => "<!doctype html><html lang=\"he\" dir=\"rtl\"><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width\"><title>קלודי</title><style>body{margin:0;min-height:100vh;display:grid;place-content:center;text-align:center;font:18px/1.6 'IBM Plex Sans Hebrew','Segoe UI',sans-serif;background:#faf9f5;color:#1f1e1d}h1{font-size:28px;margin:0}@media(prefers-color-scheme:dark){body{background:#1f1e1d;color:#faf9f5}}</style><main><h1>"
    + (good ? "הכניסה התקבלה" : "הכניסה לא הושלמה") + "</h1><p>" + (good ? "אפשר לסגור את הדף ולחזור לקלודי." : "אפשר לחזור לקלודי ולנסות שוב.") + "</p></main></html>";
}
