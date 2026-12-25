// Links: the user's own systems, reached directly instead of with the mouse. A connection is a tool server (MCP: an address, or a program on this computer) or a plain web API.
// Claude sees two tools: `use` runs one of theirs, `tools` looks one up.
// The keys stay on this computer, closed by Windows for this user: they are added to a request on its way out and never reach Claude, the log or the sync.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

public enum LinkKind { Mcp, Local, Api }
public enum LinkAuth { None, Bearer, Header, Query, OAuth }

public sealed record Link(string Id, string Name, LinkKind Kind, string Url = "", IReadOnlyList<string>? Command = null, LinkAuth Auth = LinkAuth.None, string Field = "", string Note = "", bool On = true) {
  public IReadOnlyList<string> Run => Command ?? [];
  public bool Equals(Link? o) => o is not null && Json.Write(Plain()) == Json.Write(o.Plain());
  public override int GetHashCode() => Id.GetHashCode();
  public Dictionary<string, object?> Plain() => new() {
    ["id"] = Id, ["name"] = Name, ["kind"] = Kind.ToString().ToLowerInvariant(), ["url"] = Url, ["command"] = Run.Cast<object?>().ToList(), ["auth"] = Auth.ToString().ToLowerInvariant(), ["field"] = Field, ["note"] = Note, ["on"] = On,
  };
  /// <summary>A file of another version still opens; a kind this version does not know is left out.</summary>
  public static Link? From(J j) {
    if (j["id"].Text.Length == 0 || !Enum.TryParse<LinkKind>(j["kind"].Text, true, out var kind)) return null;
    Enum.TryParse<LinkAuth>(j["auth"].Text, true, out var auth); var name = j["name"].Text;
    return new(j["id"].Text, name.Length == 0 ? j["id"].Text : name, kind, j["url"].Text, j["command"].Items.Select(x => x.Text).ToList(), auth, j["field"].Text, j["note"].Text, j["on"].Raw is not false);
  }
}

/// <param name="Route">"GET /v1/things/{id}", for an operation of a described API.</param>
public sealed record LinkTool(string Name, string About = "", string Schema = "{}", bool Read = false, bool Harsh = false, string Route = "") {
  public J Shape => Json.TryParse(Schema, out var j) ? j : default;
  /// <summary>name(needed, optional?): what a call looks like, in one line.</summary>
  public string Sign { get {
    var s = Shape; var p = s["properties"]; var need = s["required"].Items.Select(x => x.Text).ToList();
    string One(string k) {
      var e = string.Join("|", p[k]["enum"].Items.Select(x => x.TextOrNull ?? Json.Write(x.Raw)));
      return k + (need.Contains(k) ? "" : "?") + (e.Length is 0 or > 48 ? "" : ":" + e);
    }
    return Name + "(" + string.Join(", ", need.Where(p.Has).Concat(p.Fields.Keys.Where(k => !need.Contains(k)).OrderBy(k => k, StringComparer.Ordinal)).Select(One)) + ")";
  } }
}

/// <summary>What came back. Ask: the system itself wants the user's yes first.</summary>
public sealed record LinkOut(string Text, byte[]? Picture = null, bool Bad = false, (string Word, string What)? Ask = null);

public enum Snag { Key, Refused, Quiet, Offline, Missing, Busy, Broken, Odd, Ended, Unsafe, No, Page, Locked }

/// <summary>Why a connection did not work: a code for the log, English for Claude, Hebrew for the user.</summary>
public sealed class LinkTrouble(Snag code, string more = "") : Exception(code + (more.Length > 0 ? " " + more : "")) {
  public Snag Code => code;
  public string More => more;
  public string Text { get {
    var t = code switch {
      Snag.Key => "it wants the user to sign in again: tell them to open Claudi's settings, Tools, and connect it there",
      Snag.Refused => "it refused: the key has no permission for this",
      Snag.Quiet => "it did not answer in time",
      Snag.Offline => "it cannot be reached right now",
      Snag.Missing => "there is nothing at this address",
      Snag.Busy => "it asks to slow down: too many requests",
      Snag.Broken => "it failed on its own side",
      Snag.Odd => "it answered something that cannot be read",
      Snag.Ended => "its program stopped",
      Snag.Unsafe => "blocked: the address is outside this connection",
      Snag.No => "it says no",
      Snag.Page => "this is a web page, not a connection",
      _ => "Windows did not keep the key",
    };
    return more.Length == 0 || code == Snag.Key ? t : t + " (" + more + ")";
  } }
  public string Said => code switch {
    Snag.Key => "צריך להתחבר מחדש",
    Snag.Refused => "אין למפתח הזה הרשאה",
    Snag.Quiet => "לא ענה בזמן",
    Snag.Offline => "אי אפשר להגיע אליו כרגע",
    Snag.Missing => "אין שום דבר בכתובת הזאת",
    Snag.Busy => "מבקש להאט, יותר מדי בקשות",
    Snag.Broken => "תקלה בצד שלהם",
    Snag.Odd => "ענה משהו לא מובן",
    Snag.Ended => "התוכנה שלו נסגרה",
    Snag.Unsafe => "הכתובת לא מאובטחת. צריך כתובת שמתחילה ב-https",
    Snag.No => "סירב לבקשה",
    Snag.Page => "זה דף אינטרנט, לא חיבור לכלים",
    _ => "Windows לא שמר את המפתח",
  };
}

/// <summary>One request to one address. No cookies, nothing kept, and no answer may send the key on to another address.</summary>
public static class Net {
  public sealed class Ask(string method, Uri url) {
    public string Method = method; public Uri Url = url; public Dictionary<string, string> Head = new(StringComparer.OrdinalIgnoreCase); public byte[]? Body; public string Type = "application/json";
    public Ask Json(object? o) { Body = Encoding.UTF8.GetBytes(Claudi.Json.Write(o)); return this; }
  }
  public sealed record Answer(int Code, Dictionary<string, string> Head, byte[] Body) {
    public string Text => Encoding.UTF8.GetString(Body);
    public J Read => Claudi.Json.TryParse(Text, out var j) ? j : default;
    public string Header(string k) => Head.TryGetValue(k, out var v) ? v : "";
  }
  const int Most = 24 << 20;
  static readonly HttpClient http = new(new HttpClientHandler { AllowAutoRedirect = false, UseCookies = false, MaxConnectionsPerServer = 24 }) { Timeout = Timeout.InfiniteTimeSpan };

  public static bool Same(Uri a, Uri b) => a.Scheme == b.Scheme && string.Equals(a.Host, b.Host, StringComparison.OrdinalIgnoreCase) && a.Port == b.Port;

  /// <param name="on">Gets a stream's events one by one (name, data); when it returns true nothing more is waited for.</param>
  public static async Task<Answer> Send(Ask q, double limit = 30, Func<string, string, bool>? on = null, CancellationToken stop = default) {
    var a = await Once(q, limit, on, stop).ConfigureAwait(false);
    for (var i = 0; i < 4; i++) {                                // moved to another door of the same host: the same request goes there with its key. To another host, never
      if (a.Code is not (301 or 302 or 303 or 307 or 308) || a.Header("location") is not { Length: > 0 } l || !Uri.TryCreate(q.Url, l, out var to) || !Same(to, q.Url)) break;
      var get = a.Code < 307 && q.Method is not ("GET" or "HEAD");
      q = new Ask(get ? "GET" : q.Method, to) { Head = q.Head, Body = get ? null : q.Body, Type = q.Type };
      a = await Once(q, limit, on, stop).ConfigureAwait(false);
    }
    return a;
  }

  static async Task<Answer> Once(Ask q, double limit, Func<string, string, bool>? on, CancellationToken stop) {
    using var cut = CancellationTokenSource.CreateLinkedTokenSource(stop); cut.CancelAfter(TimeSpan.FromSeconds(limit));
    var over = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously); using var tell = cut.Token.Register(() => over.TrySetResult(true));
    // Whatever is waited for, the end of the time ends it: on this .NET a read in the middle does not listen to a token.
    async Task<T> Wait<T>(Task<T> t) {
      if (await Task.WhenAny(t, over.Task).ConfigureAwait(false) == t) return await t.ConfigureAwait(false);
      _ = t.ContinueWith(x => { _ = x.Exception; if (x.Status == TaskStatus.RanToCompletion) (x.Result as IDisposable)?.Dispose(); }, TaskScheduler.Default); throw new OperationCanceledException();
    }
    HttpResponseMessage? a = null;
    try {
      using var m = new HttpRequestMessage(new HttpMethod(q.Method), q.Url); m.Headers.TryAddWithoutValidation("User-Agent", "Claudi");
      if (q.Body != null) { m.Content = new ByteArrayContent(q.Body); m.Content.Headers.TryAddWithoutValidation("Content-Type", q.Type); }
      foreach (var h in q.Head) m.Headers.TryAddWithoutValidation(h.Key, h.Value);
      a = await Wait(http.SendAsync(m, HttpCompletionOption.ResponseHeadersRead, cut.Token)).ConfigureAwait(false);
      var head = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
      foreach (var h in a.Headers.Concat(a.Content.Headers)) head[h.Key] = string.Join(", ", h.Value);
      var body = await Wait(a.Content.ReadAsStreamAsync()).ConfigureAwait(false); var b = new byte[16384];
      if (on != null && head.TryGetValue("Content-Type", out var type) && type.StartsWith("text/event-stream", StringComparison.OrdinalIgnoreCase)) {
        var events = new Events(on); int n;
        while ((n = await Wait(body.ReadAsync(b, 0, b.Length)).ConfigureAwait(false)) > 0) if (events.Take(b, n)) break;
        return new((int)a.StatusCode, head, []);
      }
      var all = new MemoryStream(); int k;
      while ((k = await Wait(body.ReadAsync(b, 0, b.Length)).ConfigureAwait(false)) > 0) { all.Write(b, 0, k); if (all.Length > Most) throw new LinkTrouble(Snag.Odd, "more than 24 MB"); }
      return new((int)a.StatusCode, head, all.ToArray());
    } catch (Exception e) when (e is not LinkTrouble) {
      if (stop.IsCancellationRequested) throw new OperationCanceledException(stop);
      if (cut.IsCancellationRequested) throw new LinkTrouble(Snag.Quiet);
      if (e is HttpRequestException or IOException or ObjectDisposedException or InvalidOperationException or System.Net.WebException or OperationCanceledException) throw new LinkTrouble(Snag.Offline);
      throw;
    } finally { if (a is { } done) _ = Task.Run(done.Dispose); }   // closing a stream that goes on may wait for its end
  }

  sealed class Events(Func<string, string, bool> on) {
    readonly Decoder read = new UTF8Encoding(false).GetDecoder(); readonly StringBuilder line = new(); string name = "", data = "";
    public bool Take(byte[] b, int n) {
      var c = new char[n + 4]; var m = read.GetChars(b, 0, n, c, 0);
      for (var i = 0; i < m; i++) { if (c[i] != '\n') { if (line.Length < Most) line.Append(c[i]); continue; } var x = line.ToString().TrimEnd('\r'); line.Clear(); if (Line(x)) return true; }
      return false;
    }
    bool Line(string x) {
      if (x.Length == 0) { var (k, d) = (name, data); name = data = ""; return d.Length > 0 && on(k, d); }
      if (x.StartsWith("data:", StringComparison.Ordinal)) { var v = x.Substring(5); if (v.StartsWith(" ", StringComparison.Ordinal)) v = v.Substring(1); data = data.Length == 0 ? v : data + "\n" + v; }
      else if (x.StartsWith("event:", StringComparison.Ordinal)) name = x.Substring(6).Trim();
      return false;
    }
  }
}

/// <summary>A conversation with one tool server: ask, and the result comes back. Many questions may be under way at once.</summary>
public interface ILinkWire { J Hello { get; } Task<J> Call(string method, object? p, double limit, CancellationToken stop = default); void Close(); }

/// <summary>What is common to the ways of talking with a tool server.</summary>
public static class Talk {
  public const string Version = "2025-06-18";
  public static Dictionary<string, object?> Hello => new() { ["protocolVersion"] = Version, ["capabilities"] = new Dictionary<string, object?>(), ["clientInfo"] = new Dictionary<string, object?> { ["name"] = "Claudi", ["version"] = About.Version } };
  public static Dictionary<string, object?> Question(int? id, string method, object? p) {
    var o = new Dictionary<string, object?> { ["jsonrpc"] = "2.0" }; if (id is { } n) o["id"] = n; o["method"] = method; if (p != null) o["params"] = p; return o;
  }
  public static J Result(J m) {
    if (m["error"].IsObject) { var t = m["error"]["message"].TextOrNull ?? "error"; throw new LinkTrouble(Snag.No, t.Length > 700 ? t.Substring(0, 700) : t); }
    return m["result"].IsObject ? m["result"] : new J(new Dictionary<string, object?>());
  }
  public static bool IsFor(J m, int id) => m["id"].Try(out var n) && n == id && (m.Has("result") || m.Has("error"));
}

/// <summary>By address (Streamable HTTP; the older pair of a stream and a mailbox works as well).</summary>
public sealed class WebWire(Uri url, Func<bool, Task<Dictionary<string, string>>> head) : ILinkWire {
  readonly object l = new(); int n; string? session, version; Task? opening; Mailbox? box;
  public J Hello { get; private set; }
  public void Close() { lock (l) { box?.Close(); box = null; opening = null; session = null; } }

  public async Task<J> Call(string m, object? p, double limit, CancellationToken stop = default) {
    await Open().ConfigureAwait(false); string? was; Mailbox? old; lock (l) (was, old) = (session, box);
    try { return await Ask(m, p, limit, stop).ConfigureAwait(false); }
    catch (LinkTrouble e) when (e.Code == Snag.Missing && (was != null || old != null)) {       // the server forgot the conversation: begin it again, once
      lock (l) if (session == was && box == old) { session = null; box = null; opening = null; }
      await Open().ConfigureAwait(false); return await Ask(m, p, limit, stop).ConfigureAwait(false);
    }
  }
  public async Task Open() {
    Task t; lock (l) t = opening ??= Task.Run(Greet);
    try { await t.ConfigureAwait(false); } catch { lock (l) if (opening == t) opening = null; throw; }
  }
  async Task Greet() {
    J r;
    try { r = await Ask("initialize", Talk.Hello, 20, default).ConfigureAwait(false); }
    catch (LinkTrouble e) when (e.Code == Snag.Missing || e.More == "400") {
      var b = new Mailbox(url, head); if (!await b.Open().ConfigureAwait(false)) { b.Close(); throw; }
      lock (l) box = b; r = await Ask("initialize", Talk.Hello, 20, default).ConfigureAwait(false);
    }
    if (r["protocolVersion"].TextOrNull is not { } v) throw new LinkTrouble(Snag.Odd, "not a tool server");
    lock (l) version = v; Hello = r; try { await Post(Talk.Question(null, "notifications/initialized", null), null, 10, default).ConfigureAwait(false); } catch (LinkTrouble) { }
  }
  async Task<J> Ask(string m, object? p, double limit, CancellationToken stop) { int id; lock (l) id = ++n; return Talk.Result(await Post(Talk.Question(id, m, p), id, limit, stop).ConfigureAwait(false)); }

  async Task<J> Post(Dictionary<string, object?> o, int? id, double limit, CancellationToken stop, Dictionary<string, string>? fresh = null) {
    string? sid, ver; Mailbox? b; lock (l) (sid, ver, b) = (session, version, box); if (b != null) return await b.Post(o, id, limit, stop).ConfigureAwait(false);
    var q = new Net.Ask("POST", url).Json(o); q.Head["Accept"] = "application/json, text/event-stream"; var mine = fresh ?? await head(false).ConfigureAwait(false);
    foreach (var h in mine) q.Head[h.Key] = h.Value; if (sid != null) q.Head["Mcp-Session-Id"] = sid; if (ver != null) q.Head["MCP-Protocol-Version"] = ver;
    J got = default; var a = await Net.Send(q, limit, (_, d) => { if (id is not { } i || !Json.TryParse(d, out var m) || !Talk.IsFor(m, i)) return false; got = m; return true; }, stop).ConfigureAwait(false);
    if (a.Code == 401 && fresh == null && mine.Count > 0) {                                      // the key grew old: a new one, once
      var h = await head(true).ConfigureAwait(false); if (h.Count != mine.Count || h.Any(x => !mine.TryGetValue(x.Key, out var v) || v != x.Value)) return await Post(o, id, limit, stop, h).ConfigureAwait(false);
    }
    Check(a); if (a.Header("mcp-session-id") is { Length: > 0 } s) lock (l) session = s;
    if (id is not { } want) return default; if (!got.Empty) return got;
    var j = a.Read; if (j.IsObject && (j.Has("jsonrpc") || j.Has("result") || j.Has("error"))) return j;
    foreach (var x in j.Items) if (Talk.IsFor(x, want)) return x;
    throw new LinkTrouble(Snag.Odd, "not a tool server");
  }

  public static void Check(Net.Answer a) {
    switch (a.Code) {
      case >= 200 and < 300: return;
      case 401: throw new LinkTrouble(Snag.Key, a.Header("www-authenticate"));
      case 403: throw new LinkTrouble(Snag.Refused);
      case 404 or 405 or 406 or 410: throw new LinkTrouble(Snag.Missing);
      case 429: throw new LinkTrouble(Snag.Busy);
      case >= 500: throw new LinkTrouble(Snag.Broken, a.Code.ToString());
      default: var e = a.Read; var t = e["error"]["message"].TextOrNull ?? e["message"].TextOrNull ?? e["error"].TextOrNull; throw new LinkTrouble(Snag.Odd, t == null ? a.Code.ToString() : t.Length > 400 ? t.Substring(0, 400) : t);
    }
  }
}

/// <summary>The questions that wait for their answer, by number.</summary>
sealed class Waiting {
  readonly Dictionary<int, TaskCompletionSource<J>> all = []; Snag? over;
  public bool Over { get { lock (all) return over != null; } }
  public Task<J> Add(int id) { var t = new TaskCompletionSource<J>(TaskCreationOptions.RunContinuationsAsynchronously); lock (all) { if (over is { } s) throw new LinkTrouble(s); all[id] = t; } return t.Task; }
  TaskCompletionSource<J>? Out(int id) { lock (all) { if (!all.TryGetValue(id, out var t)) return null; all.Remove(id); return t; } }
  public void Answer(J m) { if (m["id"].Try(out var n)) Out((int)n)?.TrySetResult(m); }
  public bool Drop(int id, Exception e) => Out(id)?.TrySetException(e) ?? false;
  public void End(Snag why) { List<TaskCompletionSource<J>> w; lock (all) { over ??= why; w = [.. all.Values]; all.Clear(); } foreach (var t in w) t.TrySetException(new LinkTrouble(why)); }
}

/// <summary>The older way: one long stream of answers, and an address to post the questions to.</summary>
sealed class Mailbox(Uri url, Func<bool, Task<Dictionary<string, string>>> head) {
  readonly Waiting waiting = new(); readonly CancellationTokenSource life = new(); readonly TaskCompletionSource<bool> ready = new(TaskCreationOptions.RunContinuationsAsynchronously); volatile Uri? to;
  public async Task<bool> Open() {
    var q = new Net.Ask("GET", url); try { foreach (var h in await head(false).ConfigureAwait(false)) q.Head[h.Key] = h.Value; } catch (LinkTrouble) { }
    q.Head["Accept"] = "text/event-stream"; _ = Task.Run(() => Live(q));
    return await Task.WhenAny(ready.Task, Task.Delay(8000)).ConfigureAwait(false) == ready.Task && ready.Task.Result && !waiting.Over;
  }
  async Task Live(Net.Ask q) {
    try {
      await Net.Send(q, 3600, (name, d) => {
        if (name == "endpoint") { if (Uri.TryCreate(url, d, out var u) && Net.Same(u, url)) { to = u; ready.TrySetResult(true); } } else if (Json.TryParse(d, out var m)) waiting.Answer(m);
        return waiting.Over;
      }, life.Token).ConfigureAwait(false);
    } catch (Exception e) when (e is LinkTrouble or OperationCanceledException) { }
    Close();
  }
  public async Task<J> Post(Dictionary<string, object?> o, int? id, double limit, CancellationToken stop) {
    if (waiting.Over || to is not { } at) throw new LinkTrouble(Snag.Missing);
    var q = new Net.Ask("POST", at).Json(o); foreach (var h in await head(false).ConfigureAwait(false)) q.Head[h.Key] = h.Value;
    if (id is not { } i) { await Net.Send(q, limit, null, stop).ConfigureAwait(false); return default; }
    var t = waiting.Add(i);
    _ = Task.Run(async () => { try { WebWire.Check(await Net.Send(q, limit, null, stop).ConfigureAwait(false)); } catch (Exception e) when (e is LinkTrouble or OperationCanceledException) { waiting.Drop(i, e); } });
    using var cut = new Timer(_ => waiting.Drop(i, new LinkTrouble(Snag.Quiet)), null, TimeSpan.FromSeconds(limit), Timeout.InfiniteTimeSpan); using var halt = stop.Register(() => waiting.Drop(i, new OperationCanceledException(stop)));
    return await t.ConfigureAwait(false);
  }
  public void Close() { waiting.End(Snag.Offline); ready.TrySetResult(false); life.Cancel(); }
}

/// <summary>One JSON object in a line: a program on this computer.</summary>
public sealed class LineWire(Func<string, bool> send, Action shut) : ILinkWire {
  readonly object l = new(); readonly Waiting waiting = new(); int n; Task? opening;
  public J Hello { get; private set; }
  public bool Over => waiting.Over;
  public void Hear(string line) {
    if (!Json.TryParse(line, out var m) || !m.IsObject) return;                                 // whatever else the program prints is not for us
    if (m["method"].TextOrNull is not { } method) { waiting.Answer(m); return; }
    if (!m.Has("id")) return; var o = new Dictionary<string, object?> { ["jsonrpc"] = "2.0", ["id"] = m["id"].Raw };
    if (method == "ping") o["result"] = new Dictionary<string, object?>(); else o["error"] = new Dictionary<string, object?> { ["code"] = -32601, ["message"] = "not supported" };
    send(Json.Write(o));
  }
  public async Task<J> Call(string m, object? p, double limit, CancellationToken stop = default) {
    Task t; lock (l) t = opening ??= Task.Run(async () => { Hello = await Ask("initialize", Talk.Hello, 60, default).ConfigureAwait(false); send(Json.Write(Talk.Question(null, "notifications/initialized", null))); });
    try { await t.ConfigureAwait(false); } catch { lock (l) if (opening == t) opening = null; throw; }
    return await Ask(m, p, limit, stop).ConfigureAwait(false);
  }
  async Task<J> Ask(string m, object? p, double limit, CancellationToken stop) {
    int id; lock (l) id = ++n; var t = waiting.Add(id);
    void Leave(Exception e) { if (waiting.Drop(id, e)) send(Json.Write(Talk.Question(null, "notifications/cancelled", new Dictionary<string, object?> { ["requestId"] = id }))); }
    using var cut = new Timer(_ => Leave(new LinkTrouble(Snag.Quiet)), null, TimeSpan.FromSeconds(limit), Timeout.InfiniteTimeSpan); using var halt = stop.Register(() => Leave(new OperationCanceledException(stop)));
    if (!send(Json.Write(Talk.Question(id, m, p)))) waiting.Drop(id, new LinkTrouble(Snag.Ended));
    return Talk.Result(await t.ConfigureAwait(false));
  }
  public void Ended() => waiting.End(Snag.Ended);
  public void Close() { Ended(); shut(); }
}

/// <summary>A tool server that is a program on this computer; it runs only while it is needed, and everything it opened ends with it.</summary>
public sealed class Local {
  public readonly LineWire Wire; readonly Child p;
  public Local(IReadOnlyList<string> command, IDictionary<string, string> env, string folder) {
    var path = env.TryGetValue("PATH", out var own) ? own : Path(); if (command.Count == 0 || Find(command[0], path) is not { } file) throw new LinkTrouble(Snag.Ended, "there is no program named " + command.FirstOrDefault());
    var all = new Dictionary<string, string>(); foreach (var e in env) all[e.Key] = e.Value; all["PATH"] = path;
    p = new Child(file, command.Skip(1), folder, false, all); Wire = new LineWire(p.Send, () => { p.CloseInput(); _ = Task.Delay(2000).ContinueWith(_ => { p.Kill(); p.Dispose(); }, TaskScheduler.Default); });
    p.Out += Wire.Hear; p.Ended += _ => Wire.Ended();
    try { p.Start(true); } catch (Exception e) when (e is System.ComponentModel.Win32Exception or IOException or InvalidOperationException) { p.Dispose(); throw new LinkTrouble(Snag.Ended, e.Message); }
  }
  /// <summary>Where the user's own programs are, as Windows has it now: something installed after Claudi started is found as well.</summary>
  public static string Path() {
    var had = Environment.GetEnvironmentVariable("PATH") ?? ""; if (!Child.Windows) return had;
    var now = new[] { EnvironmentVariableTarget.Machine, EnvironmentVariableTarget.User }.Select(t => Environment.GetEnvironmentVariable("PATH", t) ?? "");
    var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
    return string.Join(";", now.Append(had).Append(System.IO.Path.Combine(home, @".local\bin")).SelectMany(x => x.Split(';')).Select(x => x.Trim()).Where(x => x.Length > 0).Distinct(StringComparer.OrdinalIgnoreCase));
  }
  /// <summary>The file behind a name such as npx. Only what Windows can start: a program or a command file.</summary>
  public static string? Find(string name, string path) {
    var ends = !Child.Windows || System.IO.Path.GetExtension(name).ToLowerInvariant() is ".exe" or ".cmd" or ".bat" or ".com" ? new[] { "" } : [".exe", ".com", ".cmd", ".bat"];
    var spots = name.IndexOfAny(['/', '\\']) >= 0 ? new[] { "" } : path.Split(System.IO.Path.PathSeparator);
    foreach (var s in spots) foreach (var e in ends) try { var f = s.Length == 0 ? name + e : System.IO.Path.Combine(s.Trim('"'), name + e); if (System.IO.Path.IsPathRooted(f) && File.Exists(f)) return f; } catch (ArgumentException) { }
    return null;
  }
}
