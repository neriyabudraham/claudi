// Chrome from the inside: one line to the browser the user already has open, over its own debugging protocol.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.WebSockets;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

/// <summary>What a page answered, or why it could not. The text goes to Claude as it is.</summary>
public sealed class PageError(string m) : Exception(m);

/// <summary>What only the computer knows about the browser: where its line is, which window is in front, and how to bring one there.</summary>
public interface IBrowser {
  /// <summary>The address of the browser's line, or null and why there is none.</summary>
  (string? Url, string Why) Where();
  /// <summary>The browser window in front: the address and the title it shows. Both empty when what is in front is not a browser.</summary>
  (string Url, string Title) Front();
  bool Raise(string title);
  void Visit(string url, CancellationToken stop);
  bool Locked { get; }
  byte[]? Smaller(byte[] picture);
}

public sealed class Tab { public string Id = "", Url = "", Title = "", Type = "", Opener = ""; }

/// <summary>One page we are attached to: what it is loading, what it asked for, and what went wrong in it.</summary>
public sealed class Sheet(string id, string tab, bool own) {
  public readonly string Id = id, Tab = tab; public readonly bool Own = own; public readonly object Key = new();
  public string Frame = ""; public int? World; public bool Loading; public double Moved, Used = Chrome.Now; public (string Kind, string Text)? Asks;
  public (double Zoom, string At) Scale = (1, "?");
  public sealed class Call { public string Id = "", Method = "", Url = "", Mime = ""; public int Status; public double Size, At; }
  public readonly List<Call> Calls = []; public readonly List<string> Errors = []; readonly Dictionary<string, (double At, bool Write)> flying = [];
  /// <summary>What the page adds to its own requests, by site. It stays here: used in an `api` step to the same site, and never told to Claude.</summary>
  readonly Dictionary<string, Dictionary<string, object?>> heads = [];
  static readonly HashSet<string> plain = new(StringComparer.OrdinalIgnoreCase) { "accept", "accept-language", "accept-encoding", "content-type", "content-length", "user-agent", "referer", "origin", "cookie", "host", "connection", "priority", "pragma", "cache-control", "if-none-match", "if-modified-since", "range", "x-requested-with" };

  public static string Origin(string url) => Uri.TryCreate(url, UriKind.Absolute, out var u) && u.Host.Length > 0 ? u.Scheme + "://" + u.Host.ToLowerInvariant() + (u.IsDefaultPort ? "" : ":" + u.Port) : "";
  public Dictionary<string, object?> Heads(string origin) { lock (Key) return heads.TryGetValue(origin, out var h) ? new(h) : []; }
  public bool Knows(string origin) { lock (Key) return heads.ContainsKey(origin); }
  public Call[] Seen() { lock (Key) return Calls.ToArray(); }
  public string[] Wrong() { lock (Key) return Errors.ToArray(); }
  // How it is worked in. Lit: made to behave as if it were in front. Held: somebody works in it right now.
  public bool Lit; public double Woke = -1; int held; public bool Held { get { lock (Key) return held > 0; } }
  public void Hold() { lock (Key) held++; }
  public void Free() { lock (Key) { held = Math.Max(0, held - 1); Used = Chrome.Now; } }
  public bool Question { get { lock (Key) return Asks != null; } }
  sealed class Write { public string Id = "", Url = "", Body = ""; public double At; public int Status; }
  readonly List<Write> writes = [];
  /// <summary>What the page has sent, and was answered well: page.js compares it with what was typed. It goes nowhere but into the page it came from.</summary>
  public List<Dictionary<string, object?>> Sent() { lock (Key) return writes.Where(w => w.Status is >= 200 and < 400).Select(w => new Dictionary<string, object?> { ["at"] = w.At, ["u"] = w.Url, ["b"] = w.Body }).ToList(); }
  /// <summary>Something it is sending has not been answered or has not ended yet: an upload, an answer that is still coming in.</summary>
  public bool Sending { get { lock (Key) return flying.Values.Any(f => f.Write && Chrome.Now - f.At < 1800); } }
  public (int Reads, int Writes) Busy(double since) { lock (Key) { int r = 0, w = 0; foreach (var f in flying.Values) if (f.At >= since && Chrome.Now - f.At < 6) { if (f.Write) w++; else r++; } return (r, w); } }
  void Wrong(string s) { Errors.Add(s.Length > 260 ? s.Substring(0, 260) : s); if (Errors.Count > 20) Errors.RemoveAt(0); }

  public void Take(string method, J p) {
    lock (Key) switch (method) {
      case "Page.frameNavigated": {
        var f = p["frame"]; if (f["parentId"].Text.Length > 0) break; var now = Chrome.Now; Frame = f["id"].Text; World = null; Loading = true; Moved = now; Asks = null; Calls.RemoveAll(c => now - c.At > 3); Errors.Clear(); break;
      }
      case "Page.domContentEventFired": case "Page.loadEventFired": Loading = false; break;
      case "Page.frameStoppedLoading": if (p["frameId"].Text == Frame) Loading = false; break;
      case "Page.javascriptDialogOpening": Asks = (p["type"].Text, p["message"].Text); break;
      case "Page.javascriptDialogClosed": Asks = null; break;
      case "Network.requestWillBeSent": {
        var kind = p["type"].Text; if (kind is not ("XHR" or "Fetch" or "Document")) break; var r = p["request"]; var m = r["method"].Text; var id = p["requestId"].Text;
        var write = m is not ("GET" or "HEAD"); flying[id] = (Chrome.Now, write);
        if (!p["redirectResponse"].Empty && writes.FindLast(x => x.Id == id && x.Status == 0) is { } went) went.Status = p["redirectResponse"]["status"].Int;
        if (write) { writes.Add(new() { Id = id, Url = r["url"].Text, Body = r["postData"].Text, At = p["wallTime"].Try(out var wall) ? wall * 1000 : DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() }); if (writes.Count > 12) writes.RemoveAt(0); }
        if (kind == "Document") break;
        Calls.Add(new Call { Id = id, Method = m, Url = r["url"].Text, At = Chrome.Now }); if (Calls.Count > 200) Calls.RemoveAt(0);
        var from = Origin(r["url"].Text); if (from.Length == 0) break; var keep = new Dictionary<string, object?>();
        foreach (var h in r["headers"].Fields) if (h.Value is string s && !plain.Contains(h.Key) && !h.Key.StartsWith("sec-", StringComparison.OrdinalIgnoreCase) && !h.Key.StartsWith(":", StringComparison.Ordinal)) keep[h.Key] = s;
        if (keep.Count > 0 || !heads.ContainsKey(from)) heads[from] = keep; break;
      }
      case "Network.responseReceived": { if (writes.FindLast(x => x.Id == p["requestId"].Text && x.Status == 0) is { } sent) sent.Status = p["response"]["status"].Int; var c = Calls.LastOrDefault(x => x.Id == p["requestId"].Text); if (c != null) { c.Status = p["response"]["status"].Int; c.Mime = p["response"]["mimeType"].Text; } break; }
      case "Network.loadingFinished": { flying.Remove(p["requestId"].Text); var c = Calls.LastOrDefault(x => x.Id == p["requestId"].Text); if (c != null) c.Size = p["encodedDataLength"].Number; break; }
      case "Network.loadingFailed": { flying.Remove(p["requestId"].Text); var c = Calls.LastOrDefault(x => x.Id == p["requestId"].Text); if (c != null && !p["canceled"].Yes) Wrong(c.Method + " " + (c.Url.Length > 120 ? c.Url.Substring(0, 120) : c.Url) + ": " + p["errorText"].Text); break; }
      case "Log.entryAdded": { var e = p["entry"]; if (e["level"].Text == "error") Wrong((e["text"].Text + " " + e["url"].Text).Trim()); break; }
    }
  }
}

public sealed partial class Chrome(IBrowser host) : IDisposable {
  static readonly Stopwatch clock = Stopwatch.StartNew(); public static double Now => clock.Elapsed.TotalSeconds;
  sealed class Wait { public readonly TaskCompletionSource<J> Done = new(TaskCreationOptions.RunContinuationsAsynchronously); public string Session = ""; }
  readonly object gate = new(); readonly SemaphoreSlim door = new(1, 1); readonly Dictionary<int, Wait> waits = []; readonly Dictionary<string, Tab> list = []; readonly Dictionary<string, Sheet> sheets = []; readonly Dictionary<string, string> mine = [];
  ClientWebSocket? line; Task sending = Task.CompletedTask; int last; double until; string said = "";
  public IBrowser Host => host;
  public bool On { get { lock (gate) return line?.State == WebSocketState.Open; } }

  // ---- the line
  static ClientWebSocket Fresh() { var w = new ClientWebSocket(); w.Options.Proxy = null; w.Options.KeepAliveInterval = Timeout.InfiniteTimeSpan; return w; }
  /// <summary>Opens the line when it is not open. Chrome asks the user itself, in a window of its own, and only the user answers it.</summary>
  public async Task Connect(CancellationToken stop) {
    if (On) return; await door.WaitAsync(stop);
    try {
      if (On) return; if (host.Locked) throw new PageError("the screen is locked");
      var (at, why) = host.Where(); if (at == null) throw new PageError(why); if (Now < until) throw new PageError(said);
      var w = Fresh(); using var limit = CancellationTokenSource.CreateLinkedTokenSource(stop); limit.CancelAfter(TimeSpan.FromSeconds(30));
      try { await w.ConnectAsync(new Uri(at), limit.Token); }
      catch (Exception e) {
        w.Dispose(); if (stop.IsCancellationRequested) throw new OperationCanceledException(stop);
        if (limit.IsCancellationRequested) { said = "Chrome is asking the user whether to let Claudi in, and nobody has answered: tell the user to press \"Allow\" in the question Chrome shows, then try again"; until = Now + 3; throw new PageError(said); }
        if (Refused(e)) { said = "Chrome did not let Claudi in a moment ago"; until = Now + 300; throw new PageError(said); }
        throw new PageError("Chrome is not running, or closed its line: the user has to open it again");
      }
      lock (gate) { line = w; Clean(); sending = Task.CompletedTask; } _ = Task.Run(() => Listen(w));
      await Send("Target.setDiscoverTargets", new Dictionary<string, object?> { ["discover"] = true }, null, 10, stop);
    } finally { door.Release(); }
  }
  static bool Refused(Exception? e) { for (; e != null; e = e.InnerException) if (e.Message.Contains("403") || e is WebException { Response: HttpWebResponse { StatusCode: HttpStatusCode.Forbidden } }) return true; return false; }
  async Task Listen(ClientWebSocket w) {
    var part = new byte[1 << 16]; var whole = new MemoryStream();
    try {
      while (true) {
        var r = await w.ReceiveAsync(new ArraySegment<byte>(part), CancellationToken.None).ConfigureAwait(false); if (r.MessageType == WebSocketMessageType.Close) break;
        whole.Write(part, 0, r.Count); if (whole.Length > 64 << 20) break; if (!r.EndOfMessage) continue;
        var text = Encoding.UTF8.GetString(whole.GetBuffer(), 0, (int)whole.Length); if (whole.Capacity > 4 << 20) whole = new(); else whole.SetLength(0);
        if (Json.TryParse(text, out var m)) try { Take(m); } catch (Exception e) { Log.Write("chrome: " + e.GetType().Name); }
      }
    } catch (Exception e) { Log.Write("chrome line: " + e.GetType().Name); }
    Shut(w);
  }
  void Shut(ClientWebSocket w) {
    List<Wait> left = []; lock (gate) { if (line != w) return; line = null; left.AddRange(waits.Values); waits.Clear(); Clean(); }
    foreach (var x in left) x.Done.TrySetException(new PageError("Chrome closed the line")); w.Dispose();
  }
  public void Dispose() { ClientWebSocket? w; lock (gate) w = line; if (w != null) Shut(w); }

  void Write(string method, object? p, string? session, Wait? wait, out int id) {
    lock (gate) {
      var w = line; if (w?.State != WebSocketState.Open) throw new PageError("Chrome closed the line"); id = ++last; if (wait != null) { wait.Session = session ?? ""; waits[id] = wait; }
      var m = new Dictionary<string, object?> { ["id"] = id, ["method"] = method, ["params"] = p ?? new Dictionary<string, object?>() }; if (session != null) m["sessionId"] = session;
      var bytes = new ArraySegment<byte>(Encoding.UTF8.GetBytes(Json.Write(m)));
      sending = sending.ContinueWith(async _ => { try { await w.SendAsync(bytes, WebSocketMessageType.Text, true, CancellationToken.None).ConfigureAwait(false); } catch (Exception) { Shut(w); } }, CancellationToken.None, TaskContinuationOptions.None, TaskScheduler.Default).Unwrap();
    }
  }
  public void Post(string method, object? p, string? session) { try { Write(method, p, session, null, out _); } catch (PageError) { } }
  public async Task<J> Send(string method, object? p, string? session, double limit, CancellationToken stop) {
    var w = new Wait(); Write(method, p, session, w, out var id); using var cut = CancellationTokenSource.CreateLinkedTokenSource(stop);
    var end = await Task.WhenAny(w.Done.Task, Task.Delay(TimeSpan.FromSeconds(limit), cut.Token)); cut.Cancel();
    if (end == w.Done.Task) return await w.Done.Task; lock (gate) waits.Remove(id); stop.ThrowIfCancellationRequested();
    throw new PageError($"Chrome gave no answer within {limit.ToString("0.#", CultureInfo.InvariantCulture)} s");
  }
  void Take(J m) {
    if (m["id"].Try(out var n)) {
      Wait? w; lock (gate) { if (!waits.TryGetValue((int)n, out w)) return; waits.Remove((int)n); }
      if (m["error"].Empty) w.Done.TrySetResult(m["result"]); else w.Done.TrySetException(new PageError(m["error"]["message"].Text)); return;
    }
    var method = m["method"].Text; var p = m["params"]; var session = m["sessionId"].Text;
    if (session.Length == 0 || method.StartsWith("Target.", StringComparison.Ordinal)) {
      lock (gate) switch (method) {
        case "Target.targetCreated": case "Target.targetInfoChanged": { var t = p["targetInfo"]; var id = t["targetId"].Text; if (id.Length > 0) list[id] = new Tab { Id = id, Url = t["url"].Text, Title = t["title"].Text, Type = t["type"].Text, Opener = t["openerId"].Text }; break; }
        case "Target.targetDestroyed": { var id = p["targetId"].Text; list.Remove(id); foreach (var s in sheets.Values.Where(x => x.Tab == id).Select(x => x.Id).ToList()) sheets.Remove(s); Lose(id); break; }
        case "Target.detachedFromTarget": sheets.Remove(p["sessionId"].Text); Fail(p["sessionId"].Text, "the page closed"); break;
      }
      return;
    }
    Sheet? g; lock (gate) sheets.TryGetValue(session, out g); g?.Take(method, p);
    if (method == "Page.javascriptDialogOpening") lock (gate) Fail(session, "the page has put up a question");
  }
  void Fail(string session, string why) { foreach (var x in waits.Where(x => x.Value.Session == session).ToList()) { waits.Remove(x.Key); x.Value.Done.TrySetException(new PageError(why)); } }

  // ---- tabs
  static bool Shows(Tab t) => t.Type == "page" && !t.Url.StartsWith("devtools:", StringComparison.Ordinal);
  public List<Tab> Tabs() { lock (gate) return list.Values.Where(Shows).ToList(); }
  public HashSet<string> Known() { lock (gate) return new(list.Keys); }
  public Tab? Get(string id) { lock (gate) return list.TryGetValue(id, out var t) ? t : null; }
  // Tabs of its own, by name. Each helper has names of its own: "w1", a line break and the name.
  static string Key(string name, string lane) => (lane.Length == 0 ? "" : lane + "\n") + name.Trim().ToLowerInvariant();
  static bool In(string key, string lane) => lane.Length == 0 ? key.IndexOf('\n') < 0 : key.StartsWith(lane + "\n", StringComparison.Ordinal);
  /// <summary>Whether Claudi opened this tab. With a lane: whether that one did.</summary>
  public bool Own(string id, string? lane = null) { lock (gate) return mine.Any(x => x.Value == id && (lane == null || In(x.Key, lane))); }
  public Tab? OpenedBy(string id, HashSet<string> before) { lock (gate) return list.Values.FirstOrDefault(t => t.Type == "page" && t.Opener == id && !before.Contains(t.Id)); }
  /// <summary>A tab that one of ours opened belongs to us as well.</summary>
  public void Adopt(string id, string lane = "") { lock (gate) { var n = 1; while (mine.ContainsKey(Key("opened-" + n, lane))) n++; mine[Key("opened-" + n, lane)] = id; touched[id] = Now; } Tend(); }
  /// <summary>The user was shown this tab, so it is theirs now and stays open.</summary>
  public void Give(string id) { lock (gate) { Lose(id); if (Seen(id) is { Lit: true } g) Focus(g, false); } }

  public static string Flat(string u) {
    string s; try { s = Uri.UnescapeDataString(u); } catch (Exception) { s = u; } s = s.ToLowerInvariant(); var at = s.IndexOf("://", StringComparison.Ordinal); if (at >= 0) s = s.Substring(at + 3);
    if (s.StartsWith("www.", StringComparison.Ordinal)) s = s.Substring(4); return s.TrimEnd('/', '#');
  }
  static string Norm(string s) {
    var o = new StringBuilder(); foreach (var c in s.ToLowerInvariant()) { if (c is >= '\u0591' and <= '\u05c7' && c != '\u05be' || "\"'\u05f3\u05f4`".IndexOf(c) >= 0) continue; o.Append(c switch { 'ם' => 'מ', 'ן' => 'נ', 'ץ' => 'צ', 'ף' => 'פ', 'ך' => 'כ', '-' or '\u05be' => ' ', _ => c }); } return o.ToString();
  }
  static string[] Words(string s) => Norm(s).Split([' ', '\t', '\n', '\u00a0'], StringSplitOptions.RemoveEmptyEntries);

  /// <summary>Titles as they are now: Chrome tells of a new address by itself, but not always of a new title.</summary>
  public async Task Renew(CancellationToken stop) {
    J r; try { r = await Send("Target.getTargets", new Dictionary<string, object?>(), null, 3, stop); } catch (PageError) { return; }
    lock (gate) foreach (var t in r["targetInfos"].Items) if (list.TryGetValue(t["targetId"].Text, out var o)) list[o.Id] = new Tab { Id = o.Id, Url = t["url"].Text, Title = t["title"].Text, Type = t["type"].Text, Opener = o.Opener };
  }
  public async Task<Tab> Front(CancellationToken stop) {
    await Renew(stop);
    var (url, title) = host.Front(); if (url.Length == 0 && title.Length == 0) throw new PageError("Chrome is not the window in front; name the tab by words of its title, or use look and act");
    var all = Tabs(); bool Named(Tab t) => t.Title.Length > 0 && title.StartsWith(t.Title, StringComparison.Ordinal);
    var fit = all.FindAll(t => t.Url == url); if (fit.Count == 0) fit = all.FindAll(Named); if (fit.Count == 0 && url.Length > 0) { var f = Flat(url); fit = all.FindAll(t => Flat(t.Url) == f); }
    if (fit.Count > 1) { var by = fit.FindAll(Named); if (by.Count > 0) fit = by; }
    if (fit.Count > 1) foreach (var ask in new[] { "document.visibilityState === 'visible' && document.hasFocus()", "document.visibilityState === 'visible'" }) {
      foreach (var t in fit) try { if ((await Js(await Open(t, stop), ask, 1, false, stop)).Yes) return t; } catch (PageError) { }
    }
    return fit.FirstOrDefault() ?? throw new PageError($"the page in front ({(title.Length > 0 ? title : url)}) cannot be read from the inside; use look and act");
  }
  public Tab? Named(string words, bool own, string lane = "") {
    lock (gate) { if (mine.TryGetValue(Key(words, lane), out var id) && list.TryGetValue(id, out var t)) return t; }
    if (own) return null; var w = Words(words); if (w.Length == 0) return null; Tab? best = null; var low = int.MaxValue;
    foreach (var t in Tabs()) { var n = Fits(t, w); if (n < low) { low = n; best = t; } } return best;
  }
  /// <summary>How far a tab is from these words: lower is nearer, and the highest number is no match at all.</summary>
  static int Fits(Tab t, string[] w) {
    var title = Norm(t.Title); var parts = Words(t.Title); var full = Flat(t.Url); var near = Regex.Replace(Regex.Replace(full, "\\?.*$", ""), "#(?![!/]).*$", ""); var bits = Regex.Split(near, "[^\\p{L}\\p{N}]+"); var score = Math.Min(t.Title.Length, 400);
    foreach (var x in w) {
      if (Array.IndexOf(parts, x) >= 0 || x.Length > 2 && title.Contains(x)) continue;
      var hit = x.Contains("?") ? full.Contains(Flat(x)) : Regex.IsMatch(x, "[^\\p{L}\\p{N}]") ? near.Contains(Flat(x)) : bits.Any(b => b == x || x.Length > 2 && b.StartsWith(x, StringComparison.Ordinal));
      if (!hit) return int.MaxValue; score += 1000;
    }
    return score;
  }
  /// <summary>A new tab of our own. Hidden where Chrome knows how, else in the background.</summary>
  public async Task<Tab> Fresh(string name, CancellationToken stop, string lane = "") {
    J r; try { r = await Send("Target.createTarget", new Dictionary<string, object?> { ["url"] = "about:blank", ["hidden"] = true }, null, 10, stop); }
    catch (PageError) { r = await Send("Target.createTarget", new Dictionary<string, object?> { ["url"] = "about:blank", ["background"] = true }, null, 10, stop); }
    var id = r["targetId"].Text; if (id.Length == 0) throw new PageError("Chrome did not open a tab");
    Tab at; lock (gate) { var k = Key(name, lane); mine[k] = id; made.Add(id); past.Remove(k); touched[id] = Now; at = list.TryGetValue(id, out var t) ? t : list[id] = new Tab { Id = id, Type = "page", Url = "about:blank" }; } Tend(); return at;
  }
  public void Close(string id) => Post("Target.closeTarget", new Dictionary<string, object?> { ["targetId"] = id }, null);
  /// <summary>The end of a helper: its own tabs close.</summary>
  public void Drop(string lane) {
    if (!On) return; List<string> gone; lock (gate) { gone = mine.Where(x => In(x.Key, lane)).Select(x => x.Value).ToList(); foreach (var id in gone) Lose(id); } foreach (var id in gone) Close(id);
  }

  // ---- one page
  static Dictionary<string, object?> P(params (string, object?)[] p) => p.ToDictionary(x => x.Item1, x => x.Item2);
  static readonly Lazy<string> script = new(() => { using var s = typeof(Chrome).Assembly.GetManifestResourceStream("page.js") ?? throw new PageError("page.js is missing"); using var r = new StreamReader(s, Encoding.UTF8); return r.ReadToEnd(); });
  /// <summary>With work the page is awake from here on; with hold it is held until Free, and nobody puts it to sleep or away in the middle.</summary>
  public async Task<Sheet> Open(Tab t, CancellationToken stop, bool work = true, bool hold = false) {
    lock (gate) if (Seen(t.Id) is { } have) { if (work) have.Used = Now; if (hold) have.Hold(); if (work && have.Own && !have.Lit && mine.ContainsValue(t.Id)) { have.Woke = Now; Focus(have, true); } return have; }
    var id = (await Send("Target.attachToTarget", P(("targetId", t.Id), ("flatten", true)), null, 10, stop))["sessionId"].Text; if (id.Length == 0) throw new PageError("Chrome did not open that page");
    var g = new Sheet(id, t.Id, Own(t.Id)); if (!work) g.Used = 0; if (hold) g.Hold(); lock (gate) sheets[id] = g;
    Post("Page.enable", null, id); Post("Log.enable", null, id); Post("Network.enable", P(("maxTotalBufferSize", 4 << 20), ("maxResourceBufferSize", 1 << 20), ("maxPostDataSize", 100_000)), id);
    if (g.Own) {
      if (t.Type != "page") Post("Emulation.setDeviceMetricsOverride", P(("width", 1440), ("height", 900), ("deviceScaleFactor", 1), ("mobile", false)), id);
      if (work) Focus(g, true);
      Post("Page.addScriptToEvaluateOnNewDocument", P(("source", "window.open = u => { if (u) location.href = u; return window }")), id);
    }
    Post("Page.addScriptToEvaluateOnNewDocument", P(("source", script.Value), ("worldName", "claudi"), ("runImmediately", true)), id);
    await Frame(g, stop); return g;
  }
  async Task Frame(Sheet g, CancellationToken stop) { var f = (await Send("Page.getFrameTree", null, g.Id, 10, stop))["frameTree"]["frame"]["id"].Text; lock (g.Key) g.Frame = f; }
  async Task<int> World(Sheet g, double limit, CancellationToken stop) {
    string frame; lock (g.Key) { if (g.World is { } have) return have; frame = g.Frame; }
    var n = (await Send("Page.createIsolatedWorld", P(("frameId", frame), ("worldName", "claudi")), g.Id, limit, stop))["executionContextId"].Int;
    var there = await Send("Runtime.evaluate", P(("expression", "typeof C"), ("contextId", n), ("returnByValue", true)), g.Id, limit, stop);
    if (there["result"]["value"].Text != "object") await Send("Runtime.evaluate", P(("expression", script.Value + "\n;0"), ("contextId", n), ("returnByValue", true)), g.Id, limit, stop);
    lock (g.Key) if (g.Frame == frame) g.World = n; return n;
  }
  static readonly Regex moved = new("context|navigated|frame with the given|No frame", RegexOptions.IgnoreCase);
  /// <summary>Runs code beside the page, in a world of its own. When the page changes under it, it runs again in the new one.</summary>
  public async Task<J> Js(Sheet g, string code, double limit, bool handle, CancellationToken stop, bool work = true) {
    var end = Now + limit; if (work) g.Used = Now;
    while (true) {
      try {
        var left = Math.Max(0.2, end - Now); var w = await World(g, left, stop);
        var r = await Send("Runtime.evaluate", P(("expression", code), ("contextId", w), ("awaitPromise", true), ("returnByValue", !handle), ("userGesture", true)), g.Id, left, stop); var x = r["exceptionDetails"];
        if (!x.Empty) { var d = x["exception"]["description"].Text; if (d.Length == 0) d = x["exception"]["value"].Text; if (d.Length == 0) d = x["text"].Text; throw new PageError("in the page: " + d.Split('\n')[0]); }
        return handle ? r["result"]["objectId"] : r["result"]["value"];
      } catch (PageError e) when (!e.Message.StartsWith("in the page", StringComparison.Ordinal) && moved.IsMatch(e.Message) && Now < end) {
        lock (g.Key) g.World = null; await Task.Delay(20, stop); try { await Frame(g, stop); } catch (PageError f) when (moved.IsMatch(f.Message)) { }
      }
    }
  }
}
