// Pages of Claudi's own that nobody works in right now. A hidden page does not show anywhere, so what is not put away here stays and costs the user their battery.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

/// <summary>How long a page is left alone (seconds) before it goes to sleep, before it is put away, before one that had to stay is asked again; and how often all of this is looked at.</summary>
public sealed record Ages(double Dim = 30, double Shut = 600, double Again = 600, double Step = 15);

/// <summary>One of its own pages, as the rule sees it. Made: Claudi opened it itself, so nobody else knows of it.</summary>
public sealed record Owned(string Key, string Id, double Used, bool Made = true, bool Lit = true, bool Busy = false, double? Refused = null);

/// <summary>A page that was put away after a while: opened again by itself when its name is used.</summary>
public sealed record Past(string Url, double At);

public sealed partial class Chrome {
  sealed record Stay(string Name, string Why, string Place, bool Told);
  public Ages Ages = new();
  bool tending; readonly HashSet<string> made = [], closing = []; readonly Dictionary<string, double> touched = [], refused = []; readonly Dictionary<string, Past> past = []; readonly Dictionary<string, Stay> stays = [];

  /// <summary>What to do now. Everything unused goes to sleep. Only pages of the conversation are put away by age, never the last one worked in; a helper's go with the helper, and a tab the user knows of is theirs to close.</summary>
  public static (List<string> Dim, List<string> Shut) Idle(IReadOnlyCollection<Owned> all, double now, Ages a) {
    var talk = all.Where(m => m.Made && In(m.Key, "") && !m.Key.StartsWith("opened-", StringComparison.Ordinal)).OrderBy(m => m.Used).ToList(); var last = talk.LastOrDefault()?.Id;
    return (all.Where(m => m.Lit && !m.Busy && now - m.Used > a.Dim).Select(m => m.Id).ToList(),
      talk.Where(m => !m.Busy && m.Id != last && now - m.Used > a.Shut && (m.Refused is not { } r || now - r > a.Again)).Select(m => m.Id).ToList());
  }

  // ---- all of these under the lock
  void Lose(string id) { made.Remove(id); touched.Remove(id); refused.Remove(id); stays.Remove(id); foreach (var k in mine.Where(x => x.Value == id).Select(x => x.Key).ToList()) mine.Remove(k); }
  void Clean() { list.Clear(); sheets.Clear(); mine.Clear(); made.Clear(); closing.Clear(); touched.Clear(); refused.Clear(); stays.Clear(); }
  Sheet? Seen(string id) => sheets.Values.FirstOrDefault(s => s.Tab == id);

  void Tend() {
    lock (gate) { if (tending) return; tending = true; }
    _ = Task.Run(async () => {
      while (true) {
        await Task.Delay(TimeSpan.FromSeconds(Ages.Step)).ConfigureAwait(false); try { await Tidy(Now).ConfigureAwait(false); } catch (Exception e) { Log.Write("pages: " + e.GetType().Name); }
        lock (gate) if (mine.Count == 0) { tending = false; return; }
      }
    });
  }
  async Task Tidy(double now) {
    var shut = new List<(string Key, string Id)>();
    lock (gate) {
      var all = mine.Select(x => { var g = Seen(x.Value); return new Owned(x.Key, x.Value, Math.Max(touched.TryGetValue(x.Value, out var t) ? t : 0, g?.Used ?? 0), made.Contains(x.Value), g?.Lit ?? false, g?.Held ?? false, refused.TryGetValue(x.Value, out var r) ? r : null); }).ToList();
      var (d, s) = Idle(all, now, Ages); foreach (var id in d) if (Seen(id) is { } g) Focus(g, false);
      foreach (var id in s) { closing.Add(id); shut.Add((all.First(x => x.Id == id).Key, id)); }
    }
    foreach (var (key, id) in shut) try { await Away(key, id).ConfigureAwait(false); } finally { lock (gate) closing.Remove(id); }
  }
  /// <summary>A page nobody looks at behaves as if it were in front, for as long as somebody works in it; the rest of the time it sleeps.</summary>
  void Focus(Sheet g, bool on) {
    lock (gate) {
      g.Lit = on; Post("Emulation.setFocusEmulationEnabled", P(("enabled", on)), g.Id); if (on || !made.Contains(g.Tab) || Get(g.Tab)?.Type == "page") return;
      // The browser shows a hidden page as visible from its first address on, whatever is switched off; stopping it for a moment and letting it go again is what makes it hidden.
      foreach (var s in new[] { "frozen", "active" }) Post("Page.setWebLifecycleState", P(("state", s)), g.Id);
    }
  }

  /// <summary>Puts one page away, unless something in it would be lost.</summary>
  async Task Away(string key, string id) {
    var t = Get(id); var url = t?.Url ?? ""; var real = url.StartsWith("http", StringComparison.Ordinal); var none = CancellationToken.None;
    void Stays(string why, string place = "") { Log.Write("a page of its own stays: " + why); lock (gate) { if (!mine.ContainsValue(id)) return; refused[id] = Now; stays[id] = new(key, why, place, stays.TryGetValue(id, out var s) && s.Why == why && s.Place == place && s.Told); } }
    if (t == null) return; Sheet g;
    try {
      g = await Open(t, none, work: false).ConfigureAwait(false); if (g.Question) { Stays("a question is open on it"); return; } if (g.Sending) { Stays("it is still sending something"); return; }
      if (real) {
        if (t.Type == "page" && (await Js(g, "document.visibilityState === 'visible'", 4, false, none, work: false).ConfigureAwait(false)).Yes) { lock (gate) refused[id] = Now; return; }       // a browser that knows no hidden pages: the user is looking at it
        var r = await Js(g, "C.unsaved(" + Json.Write(g.Sent()) + ")", 4, false, none, work: false).ConfigureAwait(false); if (!r.Empty) { Stays(r["why"].Text, r["where"].Text); return; }
      }
    } catch (PageError) { Stays("it could not be looked into"); return; }
    if (real) {
      // The page itself is asked too: one that would warn before leaving stays.
      try { var r = await Send("Page.navigate", P(("url", "about:blank")), g.Id, 6, none).ConfigureAwait(false); if (r["errorText"].Text.Length > 0) { Stays("it did not let go"); return; } }
      catch (PageError) {
        var warns = g.Question; if (warns) try { await Send("Page.handleJavaScriptDialog", P(("accept", false)), g.Id, 5, none).ConfigureAwait(false); } catch (PageError) { }
        Stays(warns ? "the page says that something in it is not saved" : "it did not let go"); return;
      }
    }
    int left; lock (gate) { if (real) { past[key] = new(url, Now); if (past.Count > 40) past.Remove(past.OrderBy(x => x.Value.At).First().Key); } Lose(id); left = mine.Count; }
    Close(id); Log.Write($"a page of its own was put away, {left} left");
  }

  /// <summary>Waits while the page of that name is being put away; one that stays is worked in from here on.</summary>
  public async Task Calm(string name, string lane, CancellationToken stop) {
    for (var i = 0; i < 240; i++) { lock (gate) { if (!mine.TryGetValue(Key(name, lane), out var id)) return; if (!closing.Contains(id)) { touched[id] = Now; return; } } await Task.Delay(50, stop); }
  }
  public Past? Was(string name, string lane) { lock (gate) return !mine.ContainsKey(Key(name, lane)) && past.TryGetValue(Key(name, lane), out var p) ? p : null; }
  /// <summary>A new conversation does not know the names of the one before it.</summary>
  public void Forget() { lock (gate) { past.Clear(); foreach (var k in stays.Keys.ToList()) stays[k] = stays[k] with { Told = false }; } }
  /// <summary>What Claude has to know of pages that had to stay; each is told once.</summary>
  public string? Left(string but) {
    List<Stay> s = []; lock (gate) foreach (var k in stays.Keys.ToList()) if (k != but && !stays[k].Told && mine.ContainsValue(k)) { s.Add(stays[k]); stays[k] = stays[k] with { Told = true }; }
    return s.Count == 0 ? null : "(still open in the background with something unfinished: " + string.Join("; ", s.Take(6).Select(x => $"\"{x.Name}\", {x.Why}" + (x.Place.Length > 0 ? $" ({Shared.Cut(x.Place, 60)})" : ""))) + ". Finish it if it is part of the work, tell the user if it is theirs to decide, or close it with a close step if nobody needs it)";
  }
  /// <summary>The end of a turn. What a page of ours opened may be what the user waited for: it is theirs now. Our own pages stay, and are put away when nobody goes on in them.</summary>
  public void Rest() {
    if (!On) return; List<string> given, old;
    lock (gate) { given = mine.Where(x => x.Key.StartsWith("opened-", StringComparison.Ordinal)).Select(x => x.Value).ToList(); old = sheets.Values.Where(s => Now - s.Used > 600 && !s.Held && !mine.ContainsValue(s.Tab)).Select(s => s.Id).ToList(); }
    foreach (var id in given) Give(id); foreach (var s in old) Post("Target.detachFromTarget", P(("sessionId", s)), null);
  }
}
