// A model that runs on the user's own computer: how to find it and how to speak with it. Ollama, LM Studio, or anything that speaks the OpenAI way.
// The same rules as LocalTalk.swift on the Mac.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

public enum LocalKind { Ollama, Studio, Open }

/// room = the longest context it knows; away = it really runs on somebody's cloud; loaded = the context it is loaded with now
public sealed class LocalModel(string name, string title = "", long size = 0, int room = 0, bool tools = true, bool sees = false, bool thinks = false, bool away = false, int loaded = 0) {
  public readonly string Name = name, Title = title.Length > 0 ? title : name; public readonly long Size = size; public readonly int Room = room, Loaded = loaded;
  public readonly bool Tools = tools, Sees = sees, Thinks = thinks, Away = away;
}
public sealed class LocalCall(string id, string name, Dictionary<string, object?> args) { public readonly string Id = id, Name = name; public Dictionary<string, object?> Args = args; }
public enum LocalWho { User, Assistant, Tool }
public sealed class LocalLine(LocalWho who, string text, List<LocalCall>? calls = null, List<byte[]>? pics = null, string call = "", string tool = "") {
  public readonly LocalWho Who = who; public string Text = text; public readonly List<LocalCall> Calls = calls ?? []; public List<byte[]> Pics = pics ?? []; public readonly string Call = call, Tool = tool;
}
public sealed class LocalOut(string text, byte[]? jpeg = null, bool bad = false) { public readonly string Text = text; public readonly byte[]? Jpeg = jpeg; public readonly bool Bad = bad; }
/// Code: HTTP status, 0 = the server cannot be reached, None = it is there and has no model that fits.
public sealed class LocalFault(int code, string text) : Exception(text) { public const int None = -1; public readonly int Code = code; }

public sealed class LocalServer(LocalKind kind, string at, string key = "", string version = "") {
  public readonly LocalKind Kind = kind; public readonly string Base = at, Key = key, Version = version;
  public static readonly string[] Ports = ["http://127.0.0.1:11434", "http://127.0.0.1:1234"];
  public string Title => Kind == LocalKind.Ollama ? "Ollama" : Kind == LocalKind.Studio ? "LM Studio" : "שרת מקומי";
  /// In this home, and on this very computer.
  public bool Here => Near(Base);
  public bool Own => new[] { "//127.0.0.1", "//localhost", "//[::1]" }.Any(Base.Contains);

  // The wire. An address in the home never goes through a proxy.
  static HttpClient Line(bool proxy) => new(new HttpClientHandler { AllowAutoRedirect = false, UseCookies = false, UseProxy = proxy, MaxConnectionsPerServer = 24 }) { Timeout = Timeout.InfiniteTimeSpan };
  static readonly HttpClient home = Line(false), far = Line(true);
  static HttpRequestMessage Ask(string url, string key, object? body) {
    if (!Uri.TryCreate(url, UriKind.Absolute, out var u) || u.Scheme is not ("http" or "https")) throw new LocalFault(0, "bad address");
    var r = new HttpRequestMessage(body == null ? HttpMethod.Get : HttpMethod.Post, u);
    if (key.Length > 0) r.Headers.TryAddWithoutValidation("Authorization", "Bearer " + key);
    if (body != null) { r.Content = new ByteArrayContent(Encoding.UTF8.GetBytes(Json.Write(body))); r.Content.Headers.ContentType = new MediaTypeHeaderValue("application/json"); }
    return r;
  }
  /// The server's own words about a failure.
  public static string Said(string s) {
    var cut = s.Length > 600 ? s.Substring(0, 600) : s; if (!Json.TryParse(s, out var j) || !j.IsObject) return cut;
    var e = j["error"]; return e.IsObject ? e["message"].TextOrNull ?? e.ToString() : e.TextOrNull ?? j["message"].TextOrNull ?? j["detail"].TextOrNull ?? cut;
  }
  public static async Task<string> Fetch(string url, string key, object? body = null, double wait = 4, CancellationToken stop = default) {
    using var r = Ask(url, key, body); using var t = CancellationTokenSource.CreateLinkedTokenSource(stop); t.CancelAfter(TimeSpan.FromSeconds(wait));
    try {
      using var a = await (Near(url) ? home : far).SendAsync(r, t.Token).ConfigureAwait(false); var s = await a.Content.ReadAsStringAsync().ConfigureAwait(false);
      return (int)a.StatusCode is >= 200 and < 300 ? s : throw new LocalFault((int)a.StatusCode, Said(s));
    } catch (Exception e) when (e is not LocalFault) { stop.ThrowIfCancellationRequested(); throw new LocalFault(0, e.GetBaseException().Message); }
  }
  static async Task<J> Object(string url, string key, object? body = null, double wait = 4) { try { return Json.TryParse(await Fetch(url, key, body, wait).ConfigureAwait(false), out var j) && j.IsObject ? j : default; } catch (LocalFault) { return default; } }
  /// One request, its answer line by line. A big model may take minutes to load and to read a long page.
  public Task Stream(object body, Action<string> line, CancellationToken stop, double quiet = 900) => Lines(Base + (Kind == LocalKind.Ollama ? "/api/chat" : Kind == LocalKind.Studio ? "/v1/chat/completions" : "/chat/completions"), body, line, stop, quiet);
  public async Task Lines(string url, object body, Action<string> line, CancellationToken stop, double quiet = 900) {
    using var r = Ask(url, Key, body); using var t = CancellationTokenSource.CreateLinkedTokenSource(stop); t.CancelAfter(TimeSpan.FromSeconds(quiet));
    try {
      using var a = await (Near(url) ? home : far).SendAsync(r, HttpCompletionOption.ResponseHeadersRead, t.Token).ConfigureAwait(false);
      if ((int)a.StatusCode >= 300) throw new LocalFault((int)a.StatusCode, Said(await a.Content.ReadAsStringAsync().ConfigureAwait(false)));
      using var s = await a.Content.ReadAsStreamAsync().ConfigureAwait(false); using var cut = t.Token.Register(s.Dispose); using var read = new StreamReader(s, new UTF8Encoding(false));
      while (await read.ReadLineAsync().ConfigureAwait(false) is { } l) { t.Token.ThrowIfCancellationRequested(); t.CancelAfter(TimeSpan.FromSeconds(quiet)); if (l.Length > 0) line(l); }
      stop.ThrowIfCancellationRequested();
    } catch (Exception e) when (e is HttpRequestException or IOException or ObjectDisposedException or OperationCanceledException) { stop.ThrowIfCancellationRequested(); throw new LocalFault(0, e.GetBaseException().Message); }
  }

  /// What the user typed, as roots worth trying: with or without http, /v1, /api, a trailing slash.
  public static string[] Roots(string typed) {
    var t = typed.Trim(); if (t.Length == 0) return Ports; if (!t.Contains("://")) t = "http://" + t; t = t.TrimEnd('/');
    foreach (var e in new[] { "/chat/completions", "/api/v1", "/api/v0", "/api/chat", "/api" }) if (t.EndsWith(e, StringComparison.Ordinal)) { t = t.Substring(0, t.Length - e.Length); break; }
    if (!Uri.TryCreate(t, UriKind.Absolute, out var u) || u.Scheme is not ("http" or "https") || u.Host.Length == 0) return [];
    return t.EndsWith("/v1", StringComparison.Ordinal) ? [t.Substring(0, t.Length - 3), t] : [t];
  }
  /// Is this address on this computer or in this home?
  public static bool Near(string at) {
    if (!Uri.TryCreate(at, UriKind.Absolute, out var u)) return false; var h = u.Host.ToLowerInvariant().Trim('[', ']'); if (h.Length == 0) return false;
    if (h is "localhost" or "::1" or "0.0.0.0" || new[] { "127.", "10.", "192.168.", "169.254." }.Any(p => h.StartsWith(p, StringComparison.Ordinal)) && Four(h) != null || h.EndsWith(".local", StringComparison.Ordinal) || h.EndsWith(".localhost", StringComparison.Ordinal)) return true;
    if (Four(h) is { } n) return n[0] == 172 && n[1] is >= 16 and <= 31 || n[0] == 100 && n[1] is >= 64 and <= 127;
    return !h.Contains('.') && !h.Contains(':');
  }
  static int[]? Four(string h) { var p = h.Split('.'); var n = new int[4]; if (p.Length != 4) return null; for (var i = 0; i < 4; i++) if (!int.TryParse(p[i], out n[i])) return null; return n; }
  /// Everything that answers: at the typed address, or at the two usual places.
  public static async Task<List<LocalServer>> Find(string typed, string key) {
    var all = (await Task.WhenAll(Roots(typed).Select(r => Meet(r, key))).ConfigureAwait(false)).OfType<LocalServer>().ToList(); return typed.Trim().Length > 0 ? all.Take(1).ToList() : all;
  }
  static async Task<LocalServer?> Meet(string r, string key) {
    var v1 = r.EndsWith("/v1", StringComparison.Ordinal);
    if (!v1) {
      J first; try { first = Json.TryParse(await Fetch(r + "/api/version", key, null, 4).ConfigureAwait(false), out var j) && j.IsObject ? j : default; } catch (LocalFault e) { if (e.Code == 0) return null; first = default; }          // nobody is there: Windows takes two seconds to say so, and once is enough
      if (first["version"].TextOrNull is { } v) return new(LocalKind.Ollama, r, key, v);
      if ((await Object(r + "/api/v1/models", key).ConfigureAwait(false))["models"].IsList) return new(LocalKind.Studio, r, key);
    }
    foreach (var b in v1 ? new[] { r } : [r + "/v1", r]) if ((await Object(b + "/models", key).ConfigureAwait(false))["data"].IsList) return new(LocalKind.Open, b, key);
    return null;
  }
  public async Task<List<LocalModel>> Models() {
    var j = Json.TryParse(await Fetch(Base + (Kind == LocalKind.Ollama ? "/api/tags" : Kind == LocalKind.Studio ? "/api/v1/models" : "/models"), Key, null, 10).ConfigureAwait(false), out var x) ? x : default;
    if (Kind == LocalKind.Studio) return j["models"].Items.Select(OfStudio).OfType<LocalModel>().ToList();
    if (Kind == LocalKind.Open) return j["data"].Items.Select(OfOpen).OfType<LocalModel>().ToList();
    var all = await Task.WhenAll(j["models"].Items.Where(m => m["name"].Text.Length > 0).Select(async m => OfOllama(m["name"].Text, (long)m["size"].Number, !m["remote_host"].Empty || !m["remote_model"].Empty,
      await Object(Base + "/api/show", Key, new Dictionary<string, object?> { ["model"] = m["name"].Text }, 10).ConfigureAwait(false)))).ConfigureAwait(false);
    return all.OfType<LocalModel>().ToList();
  }
  public static LocalModel? OfOllama(string name, long size, bool away, J s) {
    var can = s["capabilities"].IsList ? s["capabilities"].Items.Select(c => c.Text).ToList() : null; if (can != null && !can.Contains("completion")) return null;          // an embedding model
    var room = s["model_info"].Fields.Where(f => f.Key.EndsWith(".context_length", StringComparison.Ordinal)).Select(f => new J(f.Value).Int).FirstOrDefault();
    return new(name, name.EndsWith(":latest", StringComparison.Ordinal) ? name.Substring(0, name.Length - 7) : name, size, room, can?.Contains("tools") ?? true, can?.Contains("vision") ?? false, can?.Contains("thinking") ?? false,
      away || !s["remote_host"].Empty || name.EndsWith("-cloud", StringComparison.Ordinal) || name.EndsWith(":cloud", StringComparison.Ordinal));
  }
  public static LocalModel? OfStudio(J m) {
    if (m["type"].Text != "llm" || m["key"].TextOrNull is not { } k) return null; var c = m["capabilities"]; var up = m["loaded_instances"].Items.Select(i => i["config"]["context_length"].Int).ToList();
    return new(k, m["display_name"].Text, (long)m["size_bytes"].Number, m["max_context_length"].Int, c["trained_for_tool_use"].Empty || c["trained_for_tool_use"].Yes, c["vision"].Yes, c["reasoning"].IsObject, false, up.Count > 0 ? up.Max() : 0);
  }
  public static LocalModel? OfOpen(J m) {
    if (m["id"].TextOrNull is not { Length: > 0 } k || k.ToLowerInvariant().Contains("embed")) return null; var meta = m["meta"];
    var room = new[] { m["context_length"], m["max_model_len"], m["context_window"], m["max_context_length"], meta["n_ctx"], meta["n_ctx_train"] }.FirstOrDefault(x => x.Try(out _)).Int;
    return new(k, k.Split(['/'], StringSplitOptions.RemoveEmptyEntries).LastOrDefault() ?? k, 0, room);
  }
  /// LM Studio loads with a short context unless told otherwise.
  public async Task Load(LocalModel m, int room, CancellationToken stop) { if (Kind == LocalKind.Studio && m.Loaded < Math.Min(room, 8192)) await Fetch(Base + "/api/v1/models/load", Key, new Dictionary<string, object?> { ["model"] = m.Name, ["context_length"] = room }, 600, stop).ConfigureAwait(false); }

  /// How long a conversation this computer can hold comfortably.
  public static int RoomFor(LocalModel m, ulong memory, LocalKind kind) {
    var gb = (int)((memory + (512UL << 20)) >> 30); var most = gb >= 64 ? 65536 : gb >= 24 ? 32768 : gb >= 14 ? 16384 : 8192;
    if (kind == LocalKind.Open) return m.Room > 0 ? Math.Min(m.Room, 131072) : 16384; if (m.Away) return m.Room > 0 ? Math.Min(m.Room, 131072) : 65536;
    return m.Room > 0 ? Math.Min(m.Room, most) : most;
  }
  public Dictionary<string, object?> Body(LocalModel model, string system, IEnumerable<LocalLine> lines, IEnumerable<J> tools, int room, int words, string effort) {
    var ollama = Kind == LocalKind.Ollama; var m = new List<object?> { new Dictionary<string, object?> { ["role"] = "system", ["content"] = system } };
    foreach (var l in lines) {
      var o = new Dictionary<string, object?> { ["role"] = l.Who == LocalWho.User ? "user" : l.Who == LocalWho.Tool ? "tool" : "assistant" };
      if (l.Who == LocalWho.User && l.Pics.Count > 0 && !ollama) o["content"] = new List<object?> { new Dictionary<string, object?> { ["type"] = "text", ["text"] = l.Text } }
        .Concat(l.Pics.Select(p => (object?)new Dictionary<string, object?> { ["type"] = "image_url", ["image_url"] = new Dictionary<string, object?> { ["url"] = "data:image/jpeg;base64," + Convert.ToBase64String(p) } })).ToList();
      else o["content"] = l.Text;
      if (l.Who == LocalWho.User && l.Pics.Count > 0 && ollama) o["images"] = l.Pics.Select(p => (object?)Convert.ToBase64String(p)).ToList();
      if (l.Calls.Count > 0) o["tool_calls"] = l.Calls.Select(c => (object?)(ollama ? new Dictionary<string, object?> { ["function"] = new Dictionary<string, object?> { ["name"] = c.Name, ["arguments"] = c.Args } }
        : new Dictionary<string, object?> { ["id"] = c.Id, ["type"] = "function", ["function"] = new Dictionary<string, object?> { ["name"] = c.Name, ["arguments"] = Json.Write(c.Args) } })).ToList();
      if (l.Who == LocalWho.Tool) o[ollama ? "tool_name" : "tool_call_id"] = ollama ? l.Tool : l.Call;
      m.Add(o);
    }
    var t = tools.Select(x => (object?)new Dictionary<string, object?> { ["type"] = "function", ["function"] = new Dictionary<string, object?> { ["name"] = x["name"].Text, ["description"] = x["description"].Text, ["parameters"] = x["inputSchema"].Raw ?? new Dictionary<string, object?>() } }).ToList();
    var b = new Dictionary<string, object?> { ["model"] = model.Name, ["messages"] = m, ["stream"] = true }; if (t.Count > 0) b["tools"] = t;
    if (ollama) {
      b["keep_alive"] = "30m"; b["options"] = new Dictionary<string, object?> { ["num_ctx"] = room, ["num_predict"] = words };
      if (model.Thinks) b["think"] = model.Name.Contains("gpt-oss") ? (effort == "high" ? "medium" : "low") : effort == "high";          // thinking first makes the user wait: only when they asked for the deep way
    } else { b["max_tokens"] = words; b["stream_options"] = new Dictionary<string, object?> { ["include_usage"] = true }; }
    return b;
  }
}

/// The answer's lines, whichever way the server speaks.
public sealed class LocalReader(LocalKind kind) {
  public struct Bit { public string Text; public bool Thinks, Done, Cut; public string? Fault; public int Used; }
  sealed class Part { public string Id = "", Name = "", Raw = ""; }
  readonly List<LocalCall> calls = []; readonly SortedDictionary<int, Part> part = [];
  public Bit Feed(string line) {
    var b = new Bit { Text = "" }; var l = line;
    if (kind != LocalKind.Ollama) {
      if (!l.StartsWith("data:", StringComparison.Ordinal)) { if (Json.TryParse(l, out var x) && x.IsObject && x.Has("error")) b.Fault = LocalServer.Said(l); return b; }
      l = l.Substring(5).TrimStart(' '); if (l.StartsWith("[DONE]", StringComparison.Ordinal)) { b.Done = true; return b; }
    }
    if (!Json.TryParse(l, out var j) || !j.IsObject) return b; if (!j["error"].Empty) { b.Fault = LocalServer.Said(l); return b; }
    if (kind == LocalKind.Ollama) {
      var m = j["message"]; b.Text = m["content"].Text; b.Thinks = m["thinking"].Text.Length > 0; b.Done = j["done"].Yes; b.Used = j["prompt_eval_count"].Int; b.Cut = j["done_reason"].Text == "length";
      foreach (var c in m["tool_calls"].Items) Add(c["id"].Text, c["function"]["name"].Text, c["function"]["arguments"]); return b;
    }
    b.Used = j["usage"]["prompt_tokens"].Int; var ch = j["choices"][0]; if (ch.Empty) return b; var d = ch["delta"].IsObject ? ch["delta"] : ch["message"];
    b.Text = d["content"].Text; b.Thinks = (d["reasoning_content"].TextOrNull ?? d["reasoning"].Text).Length > 0; b.Cut = ch["finish_reason"].Text == "length";
    foreach (var t in d["tool_calls"].Items) {
      var i = t["index"].Try(out var n) ? (int)n : part.Count; if (!part.TryGetValue(i, out var p)) part[i] = p = new(); var f = t["function"];
      if (t["id"].Text.Length > 0) p.Id = t["id"].Text; if (f["name"].Text.Length > 0) p.Name = f["name"].Text; if (f["arguments"].IsObject) p.Raw = f["arguments"].ToString(); else p.Raw += f["arguments"].Text;
    }
    return b;
  }
  public List<LocalCall> End() { foreach (var p in part.Values) Add(p.Id, p.Name, new J(p.Raw)); part.Clear(); return calls; }
  void Add(string id, string name, J a) {
    if (name.Length == 0) return; var o = a.IsObject ? a.Fields : a.TextOrNull is { } s ? (Json.TryParse(s, out var j) && j.IsObject ? j.Fields : Loose.Value(s) as Dictionary<string, object?> ?? []) : [];
    calls.Add(new(id.Length > 0 ? id : "c" + Guid.NewGuid().ToString("N").Substring(0, 8), name.Split([':', '.'], StringSplitOptions.RemoveEmptyEntries).LastOrDefault() ?? name, o));
  }
}
