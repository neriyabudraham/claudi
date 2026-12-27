// The connections of this computer: which there are, what each of them can do, and using one. The list is a small file; what a system offers is remembered, so a conversation starts at once.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

public enum LinkStep { Idle, Checking, Ready, Trouble }
public sealed record LinkState(LinkStep Step, LinkTrouble? Why = null);
public sealed record LinkKnown(IReadOnlyList<LinkTool> Tools, string About = "", double At = 0);
public sealed record LinkJob(Link Link, LinkTool Tool, Dictionary<string, object?> Args, string Risk) { public string Name => Link.Id + "." + Tool.Name; public string What => Name + " " + Links.Steady(Args); }

/// <summary>The keys of the connections, each closed by Windows for this user alone. A key that cannot be kept is not used.</summary>
public sealed class LinkKeys(string file, Func<byte[], byte[]> close, Func<byte[], byte[]> open) {
  readonly object l = new(); Dictionary<string, object?>? all;
  Dictionary<string, object?> All() { if (all != null) return all; try { all = File.Exists(file) && Json.TryParse(File.ReadAllText(file), out var j) ? new(j.Fields) : []; } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return []; } return all; }
  public string Get(string id) {
    lock (l) try { return All().TryGetValue(id, out var v) && v is string s ? Encoding.UTF8.GetString(open(Convert.FromBase64String(s))) : ""; }
    catch (Exception e) when (e is FormatException or System.Security.Cryptography.CryptographicException) { Log.Write("tool " + id + ": the key cannot be opened"); return ""; }
  }
  public bool Set(string id, string secret) {
    lock (l) try {
      var now = new Dictionary<string, object?>(All()); if (secret.Length == 0) { if (!now.Remove(id)) return true; } else now[id] = Convert.ToBase64String(close(Encoding.UTF8.GetBytes(secret)));
      Store.Put(file, Json.Write(now)); all = now; return true;
    } catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.Security.Cryptography.CryptographicException) { Log.Write("tool " + id + ": the key was not kept"); return false; }
  }
}

public sealed partial class Links(string folder, LinkKeys keys) : IDisposable {
  /// <summary>Where secrets are kept.</summary>
  public LinkKeys Keys => keys;
  readonly object l = new(); List<Link> links = []; Dictionary<string, LinkKnown> known = []; readonly Dictionary<string, LinkState> states = []; readonly Dictionary<string, ILinkWire> wires = [];
  readonly Dictionary<string, DateTime> used = []; readonly List<(string Key, string Text, DateTime At)> last = []; bool posing;
  static readonly LinkState idle = new(LinkStep.Idle), checking = new(LinkStep.Checking), ready = new(LinkStep.Ready);
  /// <summary>Something in the list or in its state is different. Comes from any thread.</summary>
  public event Action? Changed;
  void Tell() => Changed?.Invoke();

  // The list
  public List<Link> All { get { lock (l) return [.. links]; } }
  public Link? Get(string id) { lock (l) return links.Find(x => x.Id == id); }
  public LinkState State(string id) { lock (l) return states.TryGetValue(id, out var s) ? s : idle; }
  public IReadOnlyList<LinkTool> Tools(string id) { if (Get(id) is not { } k) return []; IReadOnlyList<LinkTool> t; lock (l) t = known.TryGetValue(id, out var n) ? n.Tools : []; return k.Kind == LinkKind.Api ? [Request, .. t] : t; }
  string At(string n) => Path.Combine(folder, n);
  static J Open(string file) { try { return File.Exists(file) && Json.TryParse(File.ReadAllText(file), out var j) ? j : default; } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return default; } }
  public Links Load() {
    var ls = Open(At("links.json")).Items.Select(Link.From).OfType<Link>().ToList(); var ks = new Dictionary<string, LinkKnown>();       // one that cannot be read does not take the others along
    foreach (var e in Open(At("links-cache.json")).Fields) {
      var j = new J(e.Value); if (!ls.Exists(x => x.Id == e.Key)) continue;
      ks[e.Key] = new(j["tools"].Items.Select(t => new LinkTool(t["name"].Text, t["about"].Text, t["schema"].TextOrNull ?? "{}", t["read"].Yes, t["harsh"].Yes, t["route"].Text)).Where(t => t.Name.Length > 0).ToList(), j["about"].Text, j["at"].Number);
    }
    lock (l) { links = ls; known = ks; } return this;
  }
  /// <summary>Made-up services, for the pictures of the pages. From here on nothing is written.</summary>
  public void Pose(IEnumerable<(Link Link, LinkKnown Known, LinkState State)> a) { lock (l) { posing = true; links = []; known = []; states.Clear(); foreach (var (k, n, s) in a) { links.Add(k); known[k.Id] = n; states[k.Id] = s; } } Tell(); }
  void Save() {
    string a, b; lock (l) {
      if (posing) return; a = Json.Write(links.Select(x => (object?)x.Plain()).ToList());
      b = Json.Write(known.ToDictionary(x => x.Key, x => (object?)new Dictionary<string, object?> { ["about"] = x.Value.About, ["at"] = x.Value.At, ["tools"] = x.Value.Tools.Select(t => (object?)new Dictionary<string, object?> { ["name"] = t.Name, ["about"] = t.About, ["schema"] = t.Schema, ["read"] = t.Read, ["harsh"] = t.Harsh, ["route"] = t.Route }).ToList() }));
      try { Store.Put(At("links.json"), a); Store.Put(At("links-cache.json"), b); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("tools: " + e.Message); }
    }
  }
  void Set(string id, LinkState s) { lock (l) states[id] = s; Tell(); }
  static string Slot(string id) => "tool:" + id;
  ILinkWire? Unwire(string id) { if (!wires.TryGetValue(id, out var w)) return null; wires.Remove(id); return w; }

  public bool Add(Link k, string secret = "", LinkKnown? tools = null) {
    // A new address under an old name starts clean: the old key never goes to it, and the old line is closed
    var was = Get(k.Id); var moved = was != null && (was.Url != k.Url || !was.Run.SequenceEqual(k.Run));
    if (moved && secret.Length == 0) { keys.Set(Slot(k.Id), ""); if (keys.Get(Slot(k.Id)).Length > 0) return false; }
    if (secret.Length > 0 && !keys.Set(Slot(k.Id), secret)) return false; ILinkWire? old;
    lock (l) { links.RemoveAll(x => x.Id == k.Id); links.Add(k); if (tools != null) known[k.Id] = tools; else if (moved) known.Remove(k.Id); states[k.Id] = tools == null ? idle : ready; old = Unwire(k.Id); }
    old?.Close(); Save(); Tell(); return true;
  }
  public void Drop(string id) { ILinkWire? w; lock (l) { links.RemoveAll(x => x.Id == id); known.Remove(id); states.Remove(id); w = Unwire(id); } w?.Close(); keys.Set(Slot(id), ""); Save(); Tell(); }
  public void Turn(string id, bool on) {
    ILinkWire? w = null; lock (l) { var i = links.FindIndex(x => x.Id == id); if (i < 0) return; links[i] = links[i] with { On = on }; if (!on) { states[id] = idle; w = Unwire(id); } }
    w?.Close(); Save(); Tell(); if (on) _ = Task.Run(() => Refresh(id));
  }
  public void Rename(string id, string name) { lock (l) { var i = links.FindIndex(x => x.Id == id); if (i < 0) return; links[i] = links[i] with { Name = name }; } Save(); Tell(); }

  static readonly HashSet<string> plain = ["mcp", "api", "www", "app", "com", "co", "il", "org", "net", "io", "dev", "ai", "local"];
  /// <summary>A short name for Claude: "https://mcp.notion.com/mcp" is notion.</summary>
  public string Id(string from) {
    var s = from.ToLowerInvariant(); string w;
    if (Uri.TryCreate(s, UriKind.Absolute, out var u) && u.Host.Length > 0) w = u.Host.Split('.').LastOrDefault(x => x.Length > 0 && !plain.Contains(x)) ?? u.Host;
    else { w = s.Split('/', '\\').LastOrDefault(x => x.Length > 0) ?? s; foreach (var x in new[] { "mcp-server-", "server-", "mcp-", "-mcp-server", "-mcp", "-server" }) w = w.Replace(x, ""); }
    w = string.Concat(w.Where(c => c is >= 'a' and <= 'z' or >= '0' and <= '9' or '-' or '_').Take(24)); if (w.Length == 0) w = "tool";
    var have = new HashSet<string>(All.Select(x => x.Id)); if (!have.Contains(w)) return w; for (var i = 2; ; i++) if (!have.Contains(w + i)) return w + i;
  }

  // What each can do
  static double Now => (DateTime.UtcNow - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalSeconds;
  /// <summary>In the background, and a program is not started just for this more than once in three days.</summary>
  public void Warm() { foreach (var k in All) { double at; lock (l) at = known.TryGetValue(k.Id, out var n) ? n.At : 0; if (k.On && Now - at > (k.Kind == LinkKind.Local ? 72 : 6) * 3600) _ = Task.Run(() => Refresh(k.Id)); } }
  public async Task<LinkState> Refresh(string id) {
    if (Get(id) is not { On: true } k) return idle; Set(id, checking);
    try { var n = await Learn(k).ConfigureAwait(false); lock (l) if (links.Exists(x => x.Id == id)) known[id] = n; Save(); Set(id, ready); return ready; }
    catch (Exception e) when (e is LinkTrouble or OperationCanceledException) { var t = e as LinkTrouble ?? new LinkTrouble(Snag.Offline); Log.Write("tool " + id + ": " + t.Code); var s = new LinkState(LinkStep.Trouble, t); Set(id, s); return s; }
  }
  public async Task<LinkKnown> Learn(Link k, ILinkWire? given = null) {
    if (k.Kind == LinkKind.Api) return k.Note.Length == 0 ? new([], "", Now) : new((await Described(k.Note).ConfigureAwait(false)).Tools, "", Now);
    var w = given ?? Wire(k); var all = new List<LinkTool>(); string? next = null;
    for (var i = 0; i < 40; i++) {
      var r = await w.Call("tools/list", next == null ? new Dictionary<string, object?>() : new() { ["cursor"] = next }, 40).ConfigureAwait(false); all.AddRange(r["tools"].Items.Select(Tool).OfType<LinkTool>());
      next = r["nextCursor"].TextOrNull; if (string.IsNullOrEmpty(next) || all.Count > 2000) break;
    }
    return new(all, Short(w.Hello["instructions"].Text, 1200), Now);
  }
  public static LinkTool? Tool(J t) {
    var n = t["name"].Text; if (n.Length is 0 or > 128) return null; var a = t["annotations"];
    var s = Json.Write(Slim(t["inputSchema"].Raw ?? new Dictionary<string, object?>(), true)); if (s.Length > 9000) s = Json.Write(Slim(t["inputSchema"].Raw ?? new Dictionary<string, object?>(), false));
    return new(n, Cut(t["description"].TextOrNull ?? t["title"].Text, 1500), s, a["readOnlyHint"].Yes, a["destructiveHint"].Yes);
  }
  public static object? Slim(object? o, bool words, int depth = 0) {
    switch (o) {
      case Dictionary<string, object?> d:
        if (depth > 7) return new Dictionary<string, object?> { ["type"] = d.TryGetValue("type", out var t) ? t : "object" }; var r = new Dictionary<string, object?>();
        foreach (var e in d) if (e.Key is not ("$schema" or "examples" or "example") && !(e.Key == "title" && e.Value is string) && (words || !(e.Key == "description" && e.Value is string))) r[e.Key] = Slim(e.Value, words, depth + 1);
        return r;
      case List<object?> a: return a.Select(x => Slim(x, words, depth + 1)).ToList();
      case string { Length: > 400 } s: return Cut(s, 400) + "…";
      default: return o;
    }
  }
  /// <summary>The first n signs, without half of one at the end.</summary>
  public static string Cut(string s, int n) => s.Length <= n ? s : s.Substring(0, n > 0 && char.IsHighSurrogate(s[n - 1]) ? n - 1 : n);
  public static string Short(string s, int n) {
    var t = string.Join(" ", s.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries)); var i = t.IndexOf(". ", StringComparison.Ordinal); if (i >= 0 && i <= n && n < 400) return t.Substring(0, i);
    if (t.Length <= n) return t; var c = Cut(t, n); var gap = c.LastIndexOf(' '); return (gap >= 0 ? c.Substring(0, gap) : c) + "…";
  }

  // What Claude reads about them
  public string Card(int limit = 6000) {
    var on = All.Where(k => k.On && !(State(k.Id).Step == LinkStep.Idle && Tools(k.Id).Count == 0)).ToList(); if (on.Count == 0) return "";
    string Draw(Link k, int level, int room) {
      var head = k.Id + " (" + k.Name + ")"; if (State(k.Id).Why is { } t) head += ", right now " + t.Text; var ts = Tools(k.Id);
      if (level < 2) return string.Join("\n", ts.Select(t => { var a = Short(t.About, level == 0 ? 110 : 50); return "- " + t.Sign + (a.Length == 0 ? "" : ": " + a); }).Prepend(head + ":"));
      if (level == 2) return head + ": " + string.Join("; ", ts.Select(t => t.Sign));
      var n = 0; var s = head + ": "; foreach (var x in ts) { if (s.Length + x.Name.Length > room) break; s += (n == 0 ? "" : ", ") + x.Name; n++; }
      return n < ts.Count ? s + ", and " + (ts.Count - n) + " more, found with `tools`" : s;
    }
    var level = new int[on.Count]; var text = on.Select(k => Draw(k, 0, 0)).ToArray(); var room = Math.Max(300, limit / on.Count);
    while (text.Sum(x => x.Length) > limit) {
      var i = -1; for (var n = 0; n < text.Length; n++) if (level[n] < 3 && (i < 0 || text[n].Length > text[i].Length)) i = n;
      if (i < 0) break; level[i]++; text[i] = Draw(on[i], level[i], room);
    }
    return string.Join("\n", text);
  }
  static readonly Regex apart = new(@"[^\p{L}\p{N}]+", RegexOptions.CultureInvariant);
  public string Find(string words) {
    var want = words.Trim().ToLowerInvariant(); var q = apart.Split(want).Where(x => x.Length > 0).ToList(); var hits = new List<(int N, Link K, LinkTool T)>();
    foreach (var k in All.Where(x => x.On)) foreach (var t in Tools(k.Id)) {
      var name = (k.Id + "." + t.Name).ToLowerInvariant(); var body = (k.Name + " " + t.About + " " + t.Sign + " " + t.Route).ToLowerInvariant(); if (name == want) { hits.Add((1000, k, t)); continue; }
      var n = 0; foreach (var w in q) n += Has(name, w) ? 5 : Has(body, w) ? 2 : w.Length > 4 && Has(body, w.Substring(0, w.Length - 1)) ? 1 : 0; if (n > 0) hits.Add((n, k, t));
    }
    hits = [.. hits.OrderByDescending(x => x.N)]; if (hits.Count == 0) { var c = Card(); return c.Length == 0 ? "Nothing is connected yet" : "Nothing matches these words. This is what there is:\n" + c; }
    var best = hits.Take(hits[0].N == 1000 ? 1 : 8).ToList(); var more = hits.Count - best.Count;
    var o = best.Select(h => h.K.Id + "." + h.T.Name + ": " + Cut(h.T.About, 700) + "\nargs: " + Cut(h.T.Schema, h.N == 1000 ? 9000 : 2600)).ToList();
    foreach (var id in best.Select(x => x.K.Id).Distinct().OrderBy(x => x, StringComparer.Ordinal)) { string a; lock (l) a = known.TryGetValue(id, out var n) ? n.About : ""; if (a.Length > 0) o.Add("What the makers of " + id + " say about using it: " + a); }
    return string.Join("\n\n", o) + (more > 0 ? "\n\n(" + more + " more match: narrower words find them)" : "");
  }
  static bool Has(string s, string w) => s.IndexOf(w, StringComparison.Ordinal) >= 0;

  // Using one
  public (LinkJob? Job, string Wrong) Plan(string name, J given) {
    var n = name.Trim(); var a = given.TextOrNull is { } s && Json.TryParse(s, out var j) ? j.Fields : given.Fields;
    var i = n.IndexOf('/'); if (i > 0 && Get(n.Substring(0, i)) != null) n = n.Substring(0, i) + "." + n.Substring(i + 1);
    i = n.IndexOf('.'); var k = i < 0 ? null : Get(n.Substring(0, i)); var tail = n.Substring(i + 1); var t = k == null ? null : Tools(k.Id).FirstOrDefault(x => x.Name == tail);
    if (t == null) {
      var same = All.Where(x => x.On).SelectMany(x => Tools(x.Id).Where(y => y.Name == n || string.Equals(y.Name, tail, StringComparison.OrdinalIgnoreCase)).Select(y => (x, y))).Take(2).ToList(); if (same.Count == 1) (k, t) = same[0];
    }
    if (k == null) return (null, "NOT DONE: no connection has a tool called " + n + ". " + Find(n.Replace('.', ' ')));
    if (!k.On) return (null, "NOT DONE: the user switched " + k.Name + " off, in the settings of Claudi under Tools");
    if (t == null) return (null, "NOT DONE: " + k.Id + " has no such tool. " + Find(n.Replace('.', ' ')));
    var (args, wrong) = Fit(a, t); if (wrong != null) return (null, "NOT DONE: " + wrong + ". It is " + k.Id + "." + t.Sign + "\nargs: " + Cut(t.Schema, 3000));
    return (new(k, t, args, LinkRisk.Of(k, t, args)), "");
  }
  /// <summary>A slip is caught here, before anything goes out.</summary>
  public static (Dictionary<string, object?> Args, string? Wrong) Fit(Dictionary<string, object?> a, LinkTool t) {
    var s = t.Shape; var p = s["properties"]; if (p.Fields.Count == 0) return (a, null);
    var need = s["required"].Items.Select(x => x.Text).Where(x => !a.TryGetValue(x, out var v) || v is null).ToList(); if (need.Count > 0) return (a, "missing " + string.Join(", ", need));
    var more = s["additionalProperties"]; var odd = a.Keys.Where(k => !p.Has(k)).OrderBy(x => x, StringComparer.Ordinal).ToList(); if (!more.Yes && !more.IsObject && odd.Count > 0) return (a, "it does not know " + string.Join(", ", odd));
    var r = new Dictionary<string, object?>(a);
    foreach (var e in a) if (e.Value is string x) switch (p[e.Key]["type"].Text) {
      case "integer": if (long.TryParse(x, System.Globalization.NumberStyles.AllowLeadingSign, System.Globalization.CultureInfo.InvariantCulture, out var n)) r[e.Key] = (double)n; break;
      case "number": if (double.TryParse(x, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out var d)) r[e.Key] = d; break;
      case "boolean": if (x is "true" or "false") r[e.Key] = x == "true"; break;
      case var y and ("array" or "object"): if (Json.TryParse(x, out var o) && (o.IsList || o.IsObject)) r[e.Key] = o.Raw; else if (y == "array") r[e.Key] = new List<object?> { x }; break;
    }
    return (r, null);
  }
  static object? Sorted(object? o) => o switch { Dictionary<string, object?> d => d.OrderBy(x => x.Key, StringComparer.Ordinal).ToDictionary(x => x.Key, x => Sorted(x.Value)), List<object?> a => a.Select(Sorted).ToList(), _ => o };
  /// <summary>The same call always looks the same.</summary>
  public static string Steady(Dictionary<string, object?> a) => Json.Write(Sorted(a));

  public async Task<LinkOut> Run(LinkJob j, int from = 0, bool confirmed = false, CancellationToken stop = default) {
    var key = j.What;
    if (from > 0) {
      string? t; lock (l) t = last.Where(x => x.Key == key && DateTime.UtcNow - x.At < TimeSpan.FromMinutes(10)).Select(x => x.Text).LastOrDefault(); if (t != null) return new(Part(t, from));
      if (j.Risk.Length > 0) return new("That answer is not kept any more, and doing it again would do it twice", Bad: true);
    }
    try {
      LinkOut r;
      if (j.Link.Kind == LinkKind.Api) r = await Asked(j, stop).ConfigureAwait(false);
      else {
        var p = new Dictionary<string, object?> { ["name"] = j.Tool.Name, ["arguments"] = j.Args }; if (confirmed) p["_meta"] = new Dictionary<string, object?> { ["claudi/confirmed"] = true };
        try { r = Read(await Wire(j.Link).Call("tools/call", p, 100, stop).ConfigureAwait(false)); }
        catch (LinkTrouble e) when (e.Code == Snag.Ended && j.Risk.Length == 0 && j.Link.Kind == LinkKind.Local) { r = Read(await Wire(j.Link).Call("tools/call", p, 100, stop).ConfigureAwait(false)); }     // its program stopped before a question that changes nothing: once more
      }
      if (State(j.Link.Id).Step != LinkStep.Ready) Set(j.Link.Id, ready); var text = Tight(r.Text);
      lock (l) { last.RemoveAll(x => x.Key == key); last.Add((key, text, DateTime.UtcNow)); if (last.Count > 6) last.RemoveAt(0); }
      return r with { Text = Part(text, from) };
    } catch (LinkTrouble t) {
      Log.Write("tool " + j.Name + ": " + t.Code); if (t.Code is Snag.Key or Snag.Offline or Snag.Missing or Snag.Ended) Set(j.Link.Id, new(LinkStep.Trouble, t));
      var open = j.Risk.Length > 0 && t.Code is (Snag.Quiet or Snag.Offline or Snag.Broken or Snag.Ended or Snag.Odd);
      return new((open ? "NOT KNOWN whether it was done: " : "NOT DONE: ") + j.Name + " " + t.Text + (open ? ". Look whether it happened before trying again" : ""), Bad: true);
    }
  }
  public static LinkOut Read(J r) {
    var t = new List<string>(); byte[]? pic = null;
    foreach (var c in r["content"].Items) switch (c["type"].Text) {
      case "text": t.Add(c["text"].Text); break;
      case "image": byte[]? d = null; if (pic == null) try { d = Convert.FromBase64String(c["data"].Text); } catch (FormatException) { } if (d is { Length: > 0 }) pic = d; else t.Add("[one more picture]"); break;
      case "resource": t.Add(c["resource"]["text"].TextOrNull ?? "[file " + c["resource"]["uri"].Text + "]"); break;
      case "resource_link": t.Add("[" + (c["name"].TextOrNull ?? "file") + ": " + c["uri"].Text + "]"); break;
      case var x: t.Add("[" + x + "]"); break;
    }
    if (t.All(x => x.Length == 0) && r["structuredContent"].IsObject) t = [Json.Write(r["structuredContent"].Raw)];
    var q = r["_meta"]["claudi/ask"]; return new(string.Join("\n", t), pic, r["isError"].Yes, q.IsObject ? (q["word"].TextOrNull ?? "change", q["what"].Text) : null);
  }
  public static string Part(string t, int from, int n = 16000) {
    if (from <= 0 && t.Length <= n) return t.Length == 0 ? "Done. It answered nothing" : t; from = Math.Max(0, from); if (from >= t.Length) return "That was all of it";
    var c = Cut(t.Substring(from), n); var end = from + c.Length; return c + (end < t.Length ? "\n[" + end + " of " + t.Length + " characters. The rest: the same call with from: " + end + "]" : "");
  }
  /// <summary>JSON without its empty space: the same answer, a third shorter.</summary>
  public static string Tight(string s) {
    if (s.Length <= 400 || s.TrimStart() is not { Length: > 0 } c || c[0] is not ('{' or '[') || !Json.TryParse(s, out _)) return s;
    var o = new StringBuilder(s.Length); bool text = false, skip = false;
    foreach (var b in s) {
      if (text) { o.Append(b); if (skip) skip = false; else if (b == '\\') skip = true; else if (b == '"') text = false; }
      else if (b == '"') { text = true; o.Append(b); } else if (b is not (' ' or '\n' or '\r' or '\t')) o.Append(b);
    }
    return o.ToString();
  }

  // Reaching them
  ILinkWire Wire(Link k) {
    lock (l) if (wires.TryGetValue(k.Id, out var w) && w is not LineWire { Over: true }) { Touch(k); return w; }
    ILinkWire made;
    if (k.Kind == LinkKind.Mcp) {
      var u = Address(k.Url, "", k.Auth == LinkAuth.Query ? [(k.Field, keys.Get(Slot(k.Id)))] : null) ?? throw new LinkTrouble(Snag.Unsafe);
      made = new WebWire(u, fresh => Head(k, fresh));
    } else if (k.Kind == LinkKind.Local) {
      var env = (Json.TryParse(keys.Get(Slot(k.Id)), out var e) ? e.Fields : []).Where(x => x.Value is string).ToDictionary(x => x.Key, x => (string)x.Value!);
      made = new Local(k.Run, env, Environment.GetFolderPath(Environment.SpecialFolder.UserProfile) is { Length: > 0 } home ? home : folder).Wire;
    } else throw new LinkTrouble(Snag.Offline);
    ILinkWire? spare = null; lock (l) { if (wires.TryGetValue(k.Id, out var w) && w is not LineWire { Over: true }) (spare, made) = (made, w); else wires[k.Id] = made; Touch(k); }
    spare?.Close(); return made;
  }
  void Touch(Link k) {                                           // a program that nobody needs for ten minutes is closed
    if (k.Kind != LinkKind.Local) return; lock (l) used[k.Id] = DateTime.UtcNow;
    _ = Task.Delay(TimeSpan.FromMinutes(10)).ContinueWith(_ => { ILinkWire? w = null; lock (l) if (used.TryGetValue(k.Id, out var at) && DateTime.UtcNow - at > TimeSpan.FromSeconds(590)) w = Unwire(k.Id); w?.Close(); }, TaskScheduler.Default);
  }
  public void Rest() { List<ILinkWire> ws; lock (l) { ws = [.. wires.Values]; wires.Clear(); } foreach (var w in ws) w.Close(); }
  public void Dispose() => Rest();
  async Task<Dictionary<string, string>> Head(Link k, bool fresh) {
    if (k.Auth is LinkAuth.None or LinkAuth.Query) return []; if (k.Auth == LinkAuth.OAuth) return new() { ["Authorization"] = "Bearer " + await Pass(k, fresh).ConfigureAwait(false) };
    var s = keys.Get(Slot(k.Id)); if (s.Length == 0) throw new LinkTrouble(Snag.Key); if (k.Auth == LinkAuth.Bearer) return new() { ["Authorization"] = "Bearer " + s };
    if (k.Field.Length > 0) return new() { [k.Field] = s }; return (Json.TryParse(s, out var j) ? j.Fields : []).Where(x => x.Value is string).ToDictionary(x => x.Key, x => (string)x.Value!);
  }
  static readonly Regex near = new(@"^(127|10)\.\d+\.\d+\.\d+$|^192\.168\.\d+\.\d+$|^172\.(1[6-9]|2\d|3[01])\.\d+\.\d+$", RegexOptions.CultureInvariant);
  /// <summary>Only over a secured line, except inside this computer and the home network.</summary>
  public static bool Safe(Uri u) {
    if (!u.IsAbsoluteUri || u.Host.Length == 0 || u.UserInfo.Length > 0) return false; if (u.Scheme == "https") return true; if (u.Scheme != "http") return false;
    var h = u.Host.ToLowerInvariant(); return h is "localhost" or "[::1]" or "::1" || h.EndsWith(".local", StringComparison.Ordinal) || near.IsMatch(h);
  }
  static string Coded(string s, string open) {
    var b = new StringBuilder(); foreach (var c in Encoding.UTF8.GetBytes(s)) if (c is >= (byte)'a' and <= (byte)'z' or >= (byte)'A' and <= (byte)'Z' or >= (byte)'0' and <= (byte)'9' || c < 128 && open.IndexOf((char)c) >= 0) b.Append((char)c); else b.Append('%').Append(c.ToString("X2")); return b.ToString();
  }
  public static Uri? Address(string at, string path = "", List<(string Name, string Value)>? q = null) {
    if (!Uri.TryCreate(at, UriKind.Absolute, out var u) || !Safe(u)) return null; var root = u.GetComponents(UriComponents.SchemeAndServer, UriFormat.UriEscaped); var way = u.GetComponents(UriComponents.Path | UriComponents.KeepDelimiter, UriFormat.UriEscaped); var ask = u.Query.TrimStart('?');
    if (path.Length > 0) {
      var i = path.IndexOf('?'); var p = i < 0 ? path : path.Substring(0, i); var low = p.ToLowerInvariant().Replace("%2e", "."); if (!p.StartsWith("/", StringComparison.Ordinal) || p.StartsWith("//", StringComparison.Ordinal) || Has(low, "/..") || Has(low, "\\") || Has(low, "%5c")) return null;
      way = way.TrimEnd('/') + Coded(p, "-._~!$&'()*+,;=:@/%"); ask = i < 0 ? "" : Coded(path.Substring(i + 1), "-._~!$&'()*+,;=:@/%?");
    }
    if (q is { Count: > 0 }) ask += (ask.Length > 0 ? "&" : "") + string.Join("&", q.Select(x => Coded(x.Name, "-._~,:") + "=" + Coded(x.Value, "-._~,:")));
    return Uri.TryCreate(root + way + (ask.Length > 0 ? "?" + ask : ""), UriKind.Absolute, out var to) && Net.Same(to, u) ? to : null;
  }

  // A plain web API
  public static readonly LinkTool Request = new("request", "One request to this API, by its own documentation. The key is added by itself", """{"type":"object","properties":{"method":{"type":"string","enum":["GET","POST","PUT","PATCH","DELETE"]},"path":{"type":"string","description":"begins with /"},"query":{"type":"object"},"body":{"type":"object"}},"required":["path"]}""");
  static string Value(object? v) => v as string ?? Json.Write(v);
  async Task<LinkOut> Asked(LinkJob j, CancellationToken stop) {
    var k = j.Link; var key = k.Auth == LinkAuth.None ? "" : keys.Get(Slot(k.Id)); string method, path; var q = new List<(string, string)>(); var extra = new Dictionary<string, string>(); object? body = null;
    void Pairs(string n, object? v) { if (v is List<object?> a) foreach (var x in a) q.Add((n, Value(x))); else if (v != null) q.Add((n, Value(v))); }
    var args = new J(j.Args);
    if (j.Tool.Route.Length == 0) {
      method = (args["method"].TextOrNull ?? "GET").ToUpperInvariant(); path = args["path"].TextOrNull ?? "/"; foreach (var e in args["query"].Fields.OrderBy(x => x.Key, StringComparer.Ordinal)) Pairs(e.Key, e.Value); body = args["body"].Raw;
    } else {
      var i = j.Tool.Route.IndexOf(' '); method = j.Tool.Route.Substring(0, i); path = j.Tool.Route.Substring(i + 1); var p = j.Tool.Shape["properties"]; var whole = new Dictionary<string, object?>();
      foreach (var e in j.Args.OrderBy(x => x.Key, StringComparer.Ordinal)) switch (p[e.Key]["x-in"].Text) {
        case "path": path = path.Replace("{" + e.Key + "}", Coded(Value(e.Value), "-._~")); break;
        case "query": Pairs(e.Key, e.Value); break;
        case "header": extra[e.Key] = Value(e.Value); break;
        case "whole": body = e.Value; break;
        default: whole[e.Key] = e.Value; break;
      }
      if (body == null && whole.Count > 0) body = whole;
    }
    if (k.Auth != LinkAuth.None && key.Length == 0) throw new LinkTrouble(Snag.Key); if (k.Auth == LinkAuth.Query) q.Add((k.Field, key)); var r = new Net.Ask(method, Address(k.Url, path, q) ?? throw new LinkTrouble(Snag.Unsafe));
    foreach (var e in extra) if (e.Key.ToLowerInvariant() is not ("authorization" or "cookie" or "host") && !string.Equals(e.Key, k.Field, StringComparison.OrdinalIgnoreCase)) r.Head[e.Key] = e.Value;
    r.Head["Accept"] = "application/json"; foreach (var e in await Head(k, false).ConfigureAwait(false)) r.Head[e.Key] = e.Value; if (body != null && method != "GET") r.Body = Encoding.UTF8.GetBytes(Value(body));
    var a = await Net.Send(r, 60, null, stop).ConfigureAwait(false); var type = a.Header("content-type").ToLowerInvariant(); if (a.Code == 401) throw new LinkTrouble(Snag.Key); if (a.Code == 429) throw new LinkTrouble(Snag.Busy);
    if (a.Code < 300 && type.StartsWith("image/", StringComparison.Ordinal)) return new("", a.Body);
    string t; try { t = new UTF8Encoding(false, true).GetString(a.Body); if (Has(t, "\0")) t = Keep(a.Body, type); } catch (ArgumentException) { t = Keep(a.Body, type); }
    if (key.Length > 5) t = t.Replace(key, "•••"); return a.Code < 400 ? new(t) : new("HTTP " + a.Code + ": " + (Has(type, "html") ? "a page, not data" : Cut(t, 3000)), Bad: true);
  }
  /// <summary>An answer that is a file is put aside, for `shell` and for the user.</summary>
  static string Keep(byte[] d, string type) {
    var end = type.StartsWith("application/pdf", StringComparison.Ordinal) ? "pdf" : type.StartsWith("application/zip", StringComparison.Ordinal) ? "zip" : type.StartsWith("audio/mpeg", StringComparison.Ordinal) ? "mp3" : "bin";
    try { var dir = Path.Combine(Path.GetTempPath(), "Claudi"); Directory.CreateDirectory(dir); var f = Path.Combine(dir, "answer-" + (long)(Now * 1000) + "." + end); File.WriteAllBytes(f, d); return "[a file of " + Math.Max(1, d.Length >> 10) + " KB, saved at " + f + "]"; }
    catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return "[a file that could not be saved]"; }
  }
}

/// <summary>What a call does to the world: "" only looks. Otherwise the word of the question the user is asked first.</summary>
public static class LinkRisk {
  static HashSet<string> Set(string s) => [.. s.Split(' ')];
  static readonly HashSet<string> looks = Set("get list search find read fetch lookup look check show view describe count query export download status stats preview validate verify whoami info help explain compare calculate convert translate summarize analyze suggest browse retrieve resolve inspect history report brief inbox is has"),
    sends = Set("send post publish reply respond forward broadcast share notify invite comment tweet email submit announce call dial"), ends = Set("delete remove erase purge clear cancel revoke leave reset destroy drop trash wipe kick ban uninstall terminate disconnect"),
    pays = Set("pay charge purchase buy refund checkout transfer order donate withdraw payout"),
    alters = Set("create add update set edit change insert upsert write save move rename enable disable start stop run execute trigger deploy merge approve schedule book assign complete close open mark import upload restore restart sync make put patch new copy duplicate install connect"),
    loud = Set("send publish delete remove destroy erase purge pay charge buy purchase refund cancel broadcast"),
    things = Set("status stats history report inbox info help brief view is has"),                 // POST /status makes one, POST /search looks
    letters = Set("message messages sms whatsapp email emails mail mails comment comments reply tweet notification notifications broadcast"), beside = Set("draft drafts template templates label labels folder list settings contact contacts");
  static readonly string[] order = ["", "change", "send", "delete", "pay"];
  const RegexOptions Any = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;
  static readonly Regex gone = new(@"\b(delete\s+from|drop\s+(table|database|schema|index|view|user|role)|truncate\s+(table\s+)?\w)", Any),
    altered = new(@"\b(insert\s+into|update\s+\S+\s+set|alter\s+\w|grant\s+\w|create\s+(or\s+replace\s+)?(table|index|database|user|role|view|function))\b|(^|[;}\s])mutation\b[^;]*\{", Any),
    question = new(@"^\s*(select|with|explain|show|describe|query)\b[^;]*;?\s*$|^\s*\{[^;]*$", Any);

  public static List<string> Words(string s) {
    var o = new List<string>(); var w = new StringBuilder(); var low = false; void Out() { if (w.Length > 0) o.Add(w.ToString()); w.Clear(); }
    foreach (var c in s) if (char.IsLetterOrDigit(c)) { if (char.IsUpper(c) && low) Out(); w.Append(char.ToLowerInvariant(c)); low = char.IsLower(c) || char.IsDigit(c); } else { Out(); low = false; }
    Out(); return o;
  }
  static string? One(string w) => pays.Contains(w) ? "pay" : ends.Contains(w) ? "delete" : sends.Contains(w) ? "send" : alters.Contains(w) ? "change" : looks.Contains(w) ? "" : null;
  public static string? Kind(List<string> ws) {
    if (ws.Count > 2 && ws[0] == "api" && ws[1] is ("get" or "post" or "put" or "patch" or "delete"))                                // API-post-search is the name of a door, nothing is posted
      return Kind(ws[1] is "post" or "put" or "patch" ? [.. ws.Skip(2), .. ws[1] == "post" ? Array.Empty<string>() : ["update"]] : ws.Skip(1).ToList());
    if (ws.Count > 0 && ws[0] is ("create" or "add" or "new" or "make") && ws.Exists(letters.Contains)) return ws.Exists(beside.Contains) ? "change" : "send";                 // create_message reaches a person
    var all = ws.Select(One).OfType<string>().ToList(); if (all.Count == 0) return null;
    if (all[0].Length == 0) { var i = ws.FindIndex(x => x is "and" or "or" or "then"); return i < 0 ? "" : ws.Skip(i).Select(One).FirstOrDefault(x => !string.IsNullOrEmpty(x)) ?? ""; }      // list_sent_messages looks, find_and_delete does not
    return new[] { "pay", "delete", "send", "change" }.FirstOrDefault(all.Contains) ?? all[0];
  }
  static List<string> Route(string m, string path, string name) {                                 // POST /clients named post_clients: "post" is only the method. POST /messages reaches a person
    var p = Words(path.Split('?')[0]); var n = Words(name); if (n.Count > 0 && n[0] == m.ToLowerInvariant() && n.Skip(1).All(x => p.Contains(x) || p.Contains(x + "s"))) n.RemoveAt(0);
    var o = new List<string>(p); o.AddRange(n); if (m == "POST" && p.Count > 0 && letters.Contains(p[p.Count - 1])) o.Add("send"); return o;
  }
  static string Worse(string a, string b) => Place(a) >= Place(b) ? a : b;
  static int Place(string s) { var i = Array.IndexOf(order, s); return i < 0 ? 1 : i; }
  public static string Of(Link k, LinkTool t, Dictionary<string, object?> a) {
    var g = new J(a);
    if (k.Kind == LinkKind.Api) {
      var i = t.Route.IndexOf(' '); var m = (i < 0 ? g["method"].TextOrNull ?? "GET" : t.Route.Substring(0, i)).ToUpperInvariant(); var path = i < 0 ? g["path"].Text : t.Route.Substring(i + 1); var ws = Route(m, path, i < 0 ? "" : t.Name);
      if (m is "GET" or "HEAD" or "OPTIONS") return ws.Exists(loud.Contains) ? Kind(ws.Where(loud.Contains).ToList()) ?? "" : "";
      var w = Kind(ws); if (m == "DELETE") return w == "pay" ? "pay" : "delete";
      if (m == "POST" && (w == "" && ws.Exists(x => looks.Contains(x) && !things.Contains(x)) || ws.Count > 0 && ws[ws.Count - 1] == "graphql")) return Writes(g["body"].IsObject ? g["body"].Fields : a); return string.IsNullOrEmpty(w) ? "change" : w!;
    }
    // One tool may do many things by what it is told: manage(action: remove), run_sql("drop table …")
    var told = new[] { "action", "operation", "op", "method", "mode" }.Select(x => g[x].TextOrNull).FirstOrDefault(x => x != null) is { } act ? Kind(Words(act)) : null; var inside = Writes(a);
    var v = Kind(Words(t.Name)) ?? told ?? (t.Read && !t.Harsh ? "" : "change"); if (told != null) v = Worse(v, told);
    if (v == "change" && inside.Length == 0 && (t.Read && !t.Harsh || OnlyAsks(t, a))) v = ""; return v is "" or "change" ? Worse(v, inside) : v;
  }
  static bool OnlyAsks(LinkTool t, Dictionary<string, object?> a) => Words(t.Name).Exists(x => x is "sql" or "query" or "graphql") && a.Values.OfType<string>().Any(question.IsMatch);        // run_sql with a plain question in it
  /// <summary>A question in a database language can hide a change.</summary>
  public static string Writes(Dictionary<string, object?> a) { var s = string.Join(" ; ", a.Values.OfType<string>()); return gone.IsMatch(s) ? "delete" : altered.IsMatch(s) ? "change" : ""; }
}
