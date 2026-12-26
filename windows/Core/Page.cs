// The steps `page` can take, inside one page: finding, pressing, filling, reading, and asking the site's own data requests.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

public sealed class Page(IBrowser host, Func<Mice> mouse) : IDisposable {
  readonly Chrome chrome = new(host); readonly Dictionary<string, SemaphoreSlim> turns = [];
  public Chrome Chrome => chrome;
  public void Drop(string lane) => chrome.Drop(lane);
  public void Rest() => chrome.Rest();
  public void Dispose() => chrome.Dispose();

  /// <summary>One call of `page`. Calls about different tabs go on together, calls about the same one wait for each other.</summary>
  public async Task<Reply> Do(J a, Func<Gate, string, string?> ask, CancellationToken stop, string lane = "") {
    var name = a["tab"].Text.Trim(); if (name.Length == 0) name = "front"; var key = lane + "\n" + name.ToLowerInvariant(); SemaphoreSlim turn; lock (turns) if (!turns.TryGetValue(key, out turn!)) turns[key] = turn = new(1);
    try { await chrome.Connect(stop); } catch (PageError e) { return new(e.Message + ". Work with look and act instead", null, true); }
    await turn.WaitAsync(stop); try { return await new Walk(chrome, host, mouse(), ask, a, name, stop, lane).Go(); } catch (PageError e) { return new(e.Message, null, true); } finally { turn.Release(); }
  }

  // ---- what code may read, and what counts as a change
  const string fence = @"(() => { const fetch = undefined, XMLHttpRequest = undefined, WebSocket = undefined, EventSource = undefined, navigator = undefined, localStorage = undefined, sessionStorage = undefined, indexedDB = undefined, caches = undefined, history = undefined, open = undefined, postMessage = undefined, Worker = undefined, Function = undefined, chrome = undefined, window = { innerWidth, innerHeight, scrollX, scrollY, getComputedStyle }, self = window, globalThis = window, top = window, parent = window, frames = window; ";
  static readonly Regex banned = new(@"\b(fetch|XMLHttpRequest|sendBeacon|WebSocket|EventSource|eval|Function|constructor|import|cookie|localStorage|sessionStorage|indexedDB|caches|innerHTML|outerHTML|insertAdjacent\w*|setAttribute\w*|removeAttribute|append\w*|prepend|replace(With|Children)|remove|submit|requestSubmit|reset|dispatchEvent|click|focus|write|execCommand|defaultView|ownerDocument|contentWindow|postMessage|pushState|replaceState|serviceWorker|assign|tap|put|choose|api|aim)\s*(\(|\.|\[|=|`)|\b(location|href|src|action|value|checked|disabled|textContent|innerText|cookie)\s*=[^=]|\[\s*([""'`][^\]]*[""'`]\s*\+|[^\]]*\.(join|concat|reverse|fromCharCode))|\\u[0-9a-f{]|\\x[0-9a-f]|__proto__|Reflect|Proxy|\bcookie\b", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
  /// <summary>The first word in this code that could change something, or null when it only reads.</summary>
  public static string? Unsafe(string s) { var m = banned.Match(s); return m.Success ? m.Value.Trim() : null; }
  static string Picking(string p) => p.Length == 0 ? "" : ", d => (" + fence + "return (" + (p.Contains("=>") && !p.StartsWith("d.", StringComparison.Ordinal) && !p.StartsWith("d[", StringComparison.Ordinal) ? "(" + p + ")(d)" : p) + ")})())";
  static string Reading(string body) => "(async () => { const v = await " + fence + body + "})(); return C.show(v, 9000) })()";
  static readonly (Regex Words, Gate What)[] risky = [
    (new("delet|remov|destroy|cancel|unsubscrib|revoke|terminat|wipe|purge|trash|log.?out|sign.?out|מחק|מחיק|מחוק|הסר|הסיר|בטל"), Gate.Delete),
    (new("send|publish|broadcast|dispatch|resend|invite|שלח|שליח|לשלוח|פרסם"), Gate.Send),
    (new(@"\bpay|payment|charge|refund|purchase|checkout|transfer|withdraw|שלם|תשלום|חיוב|זיכוי"), Gate.Pay)];
  static readonly Regex undoing = new("delet|remov|destroy|unsubscrib|log.?out|sign.?out|cancel", RegexOptions.IgnoreCase);

  static readonly Dictionary<string, (string Key, string Code, int N, string Text)> named = Names();
  static Dictionary<string, (string, string, int, string)> Names() {
    var d = new Dictionary<string, (string, string, int, string)>(); void Add(string keys, string key, int n, string text = "", string? code = null) { foreach (var k in keys.Split(' ')) d[k] = (key, code ?? key, n, text); }
    Add("enter return", "Enter", 13, "\r"); Add("escape esc", "Escape", 27); Add("tab", "Tab", 9); Add("backspace", "Backspace", 8); Add("delete del", "Delete", 46); Add("space", " ", 32, " ", "Space");
    Add("up", "ArrowUp", 38); Add("down", "ArrowDown", 40); Add("left", "ArrowLeft", 37); Add("right", "ArrowRight", 39); Add("home", "Home", 36); Add("end", "End", 35); Add("pageup", "PageUp", 33); Add("pagedown", "PageDown", 34); return d;
  }

  sealed class Held(string m) : Exception(m);

  sealed class Walk(Chrome c, IBrowser host, Mice mouse, Func<Gate, string, string?> ask, J a, string name, CancellationToken stop, string lane) {
    Tab tab = new(); Sheet g = new("", "", false); bool own, front, raised, lent, closed, held; Past? again; double? began; HashSet<string> known = [];
    readonly J[] steps = a["steps"].Items.ToArray(); readonly List<string> o = [];

    static Dictionary<string, object?> P(params (string, object?)[] p) => p.ToDictionary(x => x.Item1, x => x.Item2);
    static string Q(object? x) => Json.Write(x);
    static string Cut(string s, int most) => s.Length > most ? s.Substring(0, most) : s;
    static string F(double x) => x.ToString("0.###", CultureInfo.InvariantCulture);
    Task Nap(double s) => Task.Delay(TimeSpan.FromSeconds(s), stop);
    Task<J> Js(string code, double limit = 8) => c.Js(g, code, limit, false, stop);
    Task<J> Tell(string method, object? p, double limit = 10) => c.Send(method, p, g.Id, limit, stop);
    (string Kind, string Text)? Asks { get { lock (g.Key) return g.Asks; } }
    double Moved { get { lock (g.Key) return g.Moved; } }
    bool Loading { get { lock (g.Key) return g.Loading; } }
    string Here => c.Get(tab.Id)?.Url ?? tab.Url;
    void Allow(Gate w, string what) { if (ask(w, what + " at " + Host(Here)) is { } no) throw new Held(no); }
    static string Host(string u) { var f = Chrome.Flat(u); var at = f.IndexOfAny(['/', '?', '#']); return at < 0 ? f : f.Substring(0, at); }

    public async Task<Reply> Go() {
      try { await Enter(); return await Work(); } finally { Leave(); }
    }
    /// <summary>Holds the page this goes on in, and lets go of the one before it.</summary>
    async Task Attach() { var n = await c.Open(tab, stop, hold: true); Leave(); g = n; held = true; }
    void Leave() { if (!held) return; held = false; if (lent) { lent = false; c.Post("Emulation.setFocusEmulationEnabled", P(("enabled", false)), g.Id); } g.Free(); }
    async Task<Reply> Work() {
      var bad = false; byte[]? picture = null;
      try {
        for (var i = 0; i < steps.Length; i++) {
          if (closed) { o.Add($"{i + 1}. FAILED: the tab is closed"); bad = true; break; }
          try { if (i > 0) await Settle(); o.Add($"{i + 1}. " + await Step(steps[i])); }
          catch (Held h) { o.Add($"{i + 1}. {h.Message}"); break; }
          catch (PageError e) { o.Add($"{i + 1}. FAILED: " + (Asks is { } q ? $"the page asks: \"{Cut(q.Text, 300)}\". Answer with a dialog step" : e.Message)); bad = true; break; }
        }
        if (closed) o.Add("(the tab is closed)"); else { await Settle(); picture = await Show(); }
      } catch (PageError e) { o.Add("(" + e.Message + ")"); bad = true; }
      return new(string.Join("\n", o), picture, bad);
    }
    async Task Enter() {
      if (name.ToLowerInvariant() == "front" && lane.Length > 0) throw new PageError("a helper has no page in front: give your tab a name of its own and start with a goto step");
      var now = Chrome.Now; if (name.ToLowerInvariant() == "front") { tab = await c.Front(stop); front = true; }
      else {
        await c.Renew(stop); await c.Calm(name, lane, stop); var begins = steps.Length > 0 && steps[0]["do"].Text == "goto"; if (!begins) again = c.Was(name, lane);       // one of its own that was put away: that one is meant, not a tab of the user's with such a name
        var t = c.Named(name, begins || again != null, lane);
        if (t == null && !begins && again == null) throw new PageError($"no page like \"{name}\". Open now: " + string.Join(" ; ", c.Tabs().Take(24).Select(x => Cut(x.Title.Length > 0 ? x.Title : x.Url, 40))) + ". A page of your own in the background starts with a goto step");
        tab = t ?? await c.Fresh(name, stop, lane);
      }
      await Attach(); own = Mine(tab);
      if (again != null) { await Load(again.Url); await Settle(); } else if (own && g.Woke >= now) { began = g.Woke; known = c.Known(); await Settle(); }       // it slept: what it does on waking comes first
    }

    // ---- before and after a change
    void Act() {
      if (front && mouse == Mice.Show) throw new PageError("the user chose to see the work on the screen: do this step with act, by its visible text");
      began = Chrome.Now; known = c.Known(); if (own) return;
      if (front && !raised) { raised = true; host.Raise(tab.Title); }
      if (!lent) { lent = true; c.Post("Emulation.setFocusEmulationEnabled", P(("enabled", true)), g.Id); }
    }
    /// <summary>Waits until what the last step started has finished, by what the page itself is doing, and follows it into a tab it opened.</summary>
    async Task Settle() {
      if (began is not { } t) return; began = null; await Nap(0.05);
      while (Asks == null) {
        var gone = Chrome.Now - t; var fresh = Moved >= t; if (gone > (fresh ? 9 : 3.5)) break; var (reads, writes) = g.Busy(t - 0.02);
        if (fresh && Loading || writes > 0 || reads > 0 && gone < (fresh ? 1.2 : 0.8)) { await Nap(0.03); continue; }
        J s = default; try { s = await Js("C.still()", 1.5); } catch (PageError) { }
        if (!s.Empty && (!s["busy"].Yes || gone > (fresh ? 5 : 2.8)) && s["ms"].Number >= (reads > 0 ? 450 : 110) || gone > (reads > 0 ? 2.2 : 1.4)) break; await Nap(0.03);
      }
      if (c.OpenedBy(tab.Id, known) is not { } next) return;
      if (own) c.Adopt(next.Id, lane); tab = next; await Attach(); raised = true; o.Add("(it opened a new tab, and this goes on there)"); var end = Chrome.Now + 3; await Nap(0.15);
      while (Chrome.Now < end) { try { if ((await Js("document.readyState !== 'loading' && location.href !== 'about:blank'", 1)).Yes) break; } catch (PageError) { } await Nap(0.05); }
    }

    // ---- finding
    async Task<J> Aim(J s, string what, double patience = 7) {
      var q = P(("do", what)); foreach (var k in new[] { "id", "text", "selector", "in" }) if (s[k].Raw is { } v && !(v is string z && z.Length == 0)) q[k] = v;
      var id = q.ContainsKey("id"); if (!id && !q.ContainsKey("text") && !q.ContainsKey("selector")) throw new PageError("say what: text, id or selector"); var t0 = Chrome.Now;
      while (true) {
        var f = await Js("C.aim(" + Q(q) + ")"); var t = Chrome.Now - t0;
        if (!f.Empty) { if (!f["off"].Yes && !f["hidden"].Yes || t > 1.6 || id && f["hidden"].Yes) return f; }
        else if (id) throw new PageError($"[{F(s["id"].Number)}] is not on the page any more; read it again");
        else if (t > patience) throw new PageError($"nothing like \"{(s["text"].Text.Length > 0 ? s["text"].Text : s["selector"].Text)}\" on this page");
        await Nap(0.05);
      }
    }
    static J Say(params (string, object?)[] p) => new(P(p));
    static void Able(J x) { if (x["off"].Yes) throw new PageError($"\"{x["name"].Text}\" is disabled" + (x["why"].Text.Length > 0 ? ": " + x["why"].Text : "")); }

    // ---- pressing
    async Task<double> Zoom(J x) {
      var at = g.Moved.ToString(CultureInfo.InvariantCulture) + "|" + x["z"].ToString(); if (g.Scale.At == at) return g.Scale.Zoom; var z = 1.0;
      try { z = (await Tell("Page.getLayoutMetrics", null, 2))["cssVisualViewport"]["zoom"].Number; if (z <= 0) z = 1; } catch (PageError) { } g.Scale = (z, at); return z;
    }
    async Task Press(J x) {
      var id = x["id"].Int; if (x["hidden"].Yes || x["cover"].Text.Length > 0) { await Js($"C.tap({id})"); return; }
      var z = await Zoom(x); var px = x["x"].Number * z; var py = x["y"].Number * z; var t = Chrome.Now;
      Dictionary<string, object?> E(string type, int buttons, bool left) => P(("type", type), ("x", px), ("y", py), ("button", left ? "left" : "none"), ("buttons", buttons), ("clickCount", left ? 1 : 0));
      c.Post("Input.dispatchMouseEvent", E("mouseMoved", 0, false), g.Id); c.Post("Input.dispatchMouseEvent", E("mousePressed", 1, true), g.Id);
      try { await Tell("Input.dispatchMouseEvent", E("mouseReleased", 0, true), 1.2); } catch (PageError) { }
      for (var i = 0; i < 8; i++) {
        if (Moved >= t || Asks != null || c.Get(tab.Id) == null) return; J hit; try { hit = await Js("C.clicked()", 1); } catch (PageError) { return; }
        if (hit.Yes) return; if (!hit.Empty) break; await Nap(0.02);
      }
      if (Moved < t && Asks == null) { await Js("C.disarm()"); await Js($"C.tap({id})"); }
    }
    async Task Hit(string keys) {
      var m = 0; var parts = keys.Trim().ToLowerInvariant().Split(['+'], StringSplitOptions.RemoveEmptyEntries); if (parts.Length == 0) throw new PageError("press needs a key");
      for (var i = 0; i < parts.Length - 1; i++) m |= parts[i].Trim() switch { "alt" or "option" => 1, "ctrl" or "control" => 2, "cmd" or "command" or "meta" or "win" => 4, "shift" => 8, var x => throw new PageError($"unknown key: {x}") };
      var k = parts[parts.Length - 1].Trim(); if (!named.TryGetValue(k, out var key)) { if (k.Length != 1) throw new PageError($"unknown key: {k}"); var u = char.ToUpperInvariant(k[0]); key = (k, u is >= 'A' and <= 'Z' ? "Key" + u : u is >= '0' and <= '9' ? "Digit" + u : "", u is >= 'A' and <= 'Z' or >= '0' and <= '9' ? u : 0, k); }
      var text = (m & 7) == 0 ? (m & 8) != 0 && key.Text.Length == 1 ? key.Text.ToUpperInvariant() : key.Text : "";
      var e = P(("type", text.Length > 0 ? "keyDown" : "rawKeyDown"), ("modifiers", m), ("key", key.Key), ("code", key.Code), ("windowsVirtualKeyCode", key.N), ("nativeVirtualKeyCode", key.N)); if (text.Length > 0) { e["text"] = text; e["unmodifiedText"] = text; }
      if (m == 2 && k == "a") e["commands"] = new[] { "selectAll" };
      c.Post("Input.dispatchKeyEvent", e, g.Id); try { await Tell("Input.dispatchKeyEvent", P(("type", "keyUp"), ("modifiers", m), ("key", key.Key), ("code", key.Code), ("windowsVirtualKeyCode", key.N), ("nativeVirtualKeyCode", key.N)), 2); } catch (PageError) { }
    }
    static string Bare(string s) => Regex.Replace(s, "[\\s\u200e\u200f\u202a-\u202c]", "");
    async Task Landed(double since, double most) { var end = Chrome.Now + most; while (Chrome.Now < end && !(Moved >= since)) await Nap(0.02); }

    // ---- the steps
    bool Mine(Tab t) => c.Own(t.Id, lane);
    async Task<string> Step(J s) {
      var v = s["value"].Raw switch { string t => t, double n => F(n), bool b => b ? "true" : "false", _ => "" };
      if (Asks != null && s["do"].Text != "dialog") throw new PageError("the page asks");
      if (again != null && !s["id"].Empty && s["text"].Text.Length == 0 && s["selector"].Text.Length == 0) throw new PageError("this tab had been put away and was opened again: the ids are new. Take them from the page below, or use text");
    if (lane.Length > 0 && !own && !(s["do"].Text == "wait" || s["do"].Text == "api" && s["method"].Text.ToUpperInvariant() is "" or "GET")) throw new PageError($"\"{tab!.Title}\" is the user's own open page: a helper may only read there. Open the address in a tab of your own (another name, start with goto)");
    if (lane.Length > 0 && s["do"].Text == "show") throw new PageError("a helper has no screen: put what you found in your answer");
      switch (s["do"].Text) {
        case "goto": return await Goto(s["url"].Text.Trim());
        case "back": Act(); await Js("history.back()"); return "went back";
        case "reload": { Act(); var t = Chrome.Now; await Tell("Page.reload", null); await Landed(t, 10); return "reloaded"; }
        case "click": {
          var x = await Aim(s, "click"); var n = x["name"].Text; Able(x); if ((Gate.Step("click", n) ?? Gate.Step("click", s["text"].Text)) is { } w) Allow(w, $"click \"{n}\"");
          if (x["hidden"].Yes && s["id"].Empty) throw new PageError($"\"{n}\" [{x["id"].Int}] is there but hidden{(x["why"].Text.Length > 0 ? $" ({x["why"].Text})" : "")}: open what holds it, or click it by its id");
          Act(); if (own && x["href"].Text.Length > 0) await Js($"(e => {{ e = e && e.closest('a'); if (e) e.target = '' }})(C.get({x["id"].Int}))"); await Press(x); var over = x["cover"].Text;
          return $"clicked {x["kind"].Text} \"{n}\"" + (x["hidden"].Yes ? " (it is hidden, pressed from the inside)" : over.Length == 0 ? "" : over == "outside" ? " (out of sight, pressed from the inside)" : $" (\"{over}\" lies over it, pressed from the inside)");
        }
        case "fill": case "type": {
          var x = await Aim(s, "fill"); var id = x["id"].Int; Able(x); var enter = s["enter"].Yes;
          if (enter && (await Js($"(e => !!e && (e.isContentEditable || e.localName === 'textarea'))(C.get({id}))")).Yes) Allow(Gate.Send, $"type into \"{x["name"].Text}\" and press Enter");
          Act(); var f = await Js($"C.focus({id})"); if (f.Empty) throw new PageError("that field is gone");
          if (f["plain"].Yes || v.Length == 0) await Js($"C.put({id}, {Q(v)})"); else { await Tell("Input.insertText", P(("text", v)), 5); if (Bare((await Js($"C.read({id})")).Text) != Bare(v)) await Js($"C.put({id}, {Q(v)})"); }
          var now = await Js($"C.read({id})"); if (enter) await Hit("enter"); return $"\"{x["name"].Text}\" = \"{Cut(v, 80)}\"" + (enter ? " + Enter" : "") + (now.Raw is string got && Bare(got) != Bare(v) ? $" (the field changed what was typed, it holds \"{Cut(got, 80)}\")" : "");
        }
        case "select": {
          var x = await Aim(s, "select"); Able(x); Act();
          if (x["native"].Yes) { var r = await Js($"C.choose({x["id"].Int}, {Q(v)})"); if (r["no"].IsList) throw new PageError("no such option; there are: " + string.Join(" | ", r["no"].Items.Select(i => i.Text))); return $"\"{x["name"].Text}\" = \"{r["ok"].Text}\""; }
          await Press(x); await Settle(); var b = await Aim(Say(("text", v)), "click", 4); if (Gate.Step("click", b["name"].Text) is { } w) Allow(w, $"click \"{b["name"].Text}\""); Act(); await Press(b); return $"\"{x["name"].Text}\" = \"{b["name"].Text}\"";
        }
        case "check": {
          var want = !s.Has("on") || s["on"].Yes; var x = await Aim(s, "check"); Able(x); bool Is(J y) => y["on"].Raw is bool q ? q : y["on"].Text is "on" or "true" or "checked" or "selected" or "pressed"; var n = x["name"].Text;
          if (Is(x) == want) return $"\"{n}\" was already {(want ? "on" : "off")}"; if (Gate.Step("click", n) is { } w) Allow(w, $"switch \"{n}\""); Act(); await Press(x); await Nap(0.06);
          J y = default; try { y = await Aim(Say(("id", (double)x["id"].Int)), "see", 0.3); } catch (PageError) { } return $"\"{n}\" " + (y.Empty || Is(y) == want ? want ? "on" : "off" : $"pressed, but it does not show as {(want ? "on" : "off")}");
        }
        case "press": {
          var k = s["key"].Text; if (k.Length == 0) k = v; if (Regex.IsMatch(k, "(enter|return)$", RegexOptions.IgnoreCase) && (await Js("(e => !!e && (e.isContentEditable || e.localName === 'textarea'))(document.activeElement)")).Yes) Allow(Gate.Send, "press Enter in a text box");
          Act(); await Hit(k); return "pressed " + k;
        }
        case "scroll": {
          var to = s["to"].Text; if (to.Length == 0) to = s["text"].Text; if (to.Length == 0) to = "down"; if (to is not ("top" or "bottom" or "up" or "down")) { var x = await Aim(Say(("text", to)), "see"); return $"scrolled to \"{x["name"].Text}\""; }
          began = Chrome.Now; known = c.Known(); var r = await Js("C.scroll(" + Q(to) + ")"); return "scrolled " + to + (to is "down" or "bottom" && r["left"].Number <= 2 ? ", the end" : "");
        }
        case "wait": {
          var most = Math.Min(45, s["seconds"].Try(out var n) ? n : 12); var t = s["text"].Text; if (t.Length == 0) { await Nap(Math.Max(0, Math.Min(most, 30))); return $"waited {F(most)} s"; }
          var end = Chrome.Now + most; while (true) { try { if ((await Js("C.has(" + Q(t) + ")", 2)).Yes) return $"\"{t}\" is there"; } catch (PageError) when (Asks == null) { } if (Chrome.Now > end) throw new PageError($"\"{t}\" did not come within {F(most)} s"); await Nap(0.15); }
        }
        case "upload": {
          var files = s["files"].Items.Select(x => x.Text).ToArray(); if (files.Length == 0) throw new PageError("upload needs files, with full paths"); foreach (var f in files) if (!File.Exists(f)) throw new PageError("no such file: " + f);
          Allow(Gate.Send, "upload " + string.Join(", ", files.Select(Path.GetFileName))); var x = await Aim(s, "upload"); Act(); var h = await c.Js(g, $"C.get({x["id"].Int})", 8, true, stop); if (h.Text.Length == 0) throw new PageError("that file field is gone");
          await Tell("DOM.setFileInputFiles", P(("files", files), ("objectId", h.Text))); return $"put {files.Length} file{(files.Length == 1 ? "" : "s")} in \"{x["name"].Text}\"";
        }
        case "dialog": {
          if (Asks is not { } q) throw new PageError("the page asks nothing now"); var yes = !s.Has("accept") || s["accept"].Yes;
          if (yes && q.Kind != "alert" && Risk(q.Text) is { } w) Allow(w, $"answer yes to \"{Cut(q.Text, 200)}\""); else if (yes && !own && q.Kind == "beforeunload") Allow(Gate.Wide, "leave a page with unsaved changes");
          began = Chrome.Now; known = c.Known(); var p = P(("accept", yes)); if (v.Length > 0) p["promptText"] = v; await Tell("Page.handleJavaScriptDialog", p); lock (g.Key) g.Asks = null; return (yes ? "accepted" : "dismissed") + $" \"{Cut(q.Text, 120)}\"";
        }
        case "show": {
          if (own && (c.Get(tab.Id)?.Type ?? tab.Type) != "page") { host.Visit(Here, stop); return "opened it in front of the user"; }
          await c.Send("Target.activateTarget", P(("targetId", tab.Id)), null, 5, stop); host.Raise(c.Get(tab.Id)?.Title ?? tab.Title); c.Give(tab.Id); return "it is in front of the user now";
        }
        case "close": if (!own) throw new PageError("only a tab of your own can be closed here"); c.Close(tab.Id); closed = true; return "closed";
        case "api": return await Api(s);
        case var x: throw new PageError($"unknown step: {x}");
      }
    }
    static Gate? Risk(string s) {
      if (Gate.Has(s, "delete|remove|erase|discard|מחק|מחוק|מחיק|להסיר|הסר|לצמיתות")) return Gate.Delete; if (Gate.Has(s, @"\b(pay|charge|purchase)|לשלם|תשלום|לחייב|חיוב|רכישה")) return Gate.Pay;
      if (Gate.Has(s, @"\b(send|publish|post)\b|לשלוח|שליחה|לפרסם")) return Gate.Send; return Gate.Has(s, @"\bcancel\b|לבטל|ביטול") ? Gate.Delete : null;
    }
    async Task Load(string url) { Act(); var t = Chrome.Now; var r = await Tell("Page.navigate", P(("url", url)), 20); if (r["errorText"].Text.Length > 0) throw new PageError($"{Host(url)} did not open: {r["errorText"].Text}"); if (r["loaderId"].Text.Length > 0) await Landed(t, 10); }
    async Task<string> Goto(string url) {
      if (url.Length == 0) throw new PageError("goto needs a web address"); if (!Regex.IsMatch(url, "^[a-zA-Z][a-zA-Z0-9+.-]*:(?!\\d)")) url = "https://" + url;
      if (!(url == "about:blank" || Uri.TryCreate(url, UriKind.Absolute, out var u) && u.Scheme is "http" or "https")) throw new PageError("goto needs a web address"); var t = Chrome.Now;
      if (!front) {
        if (!own) throw new PageError("that is a tab of the user's: go on in it with front, or open a page of your own under a new name");
        await Load(url); return "opened " + Host(url);
      }
      if (mouse == Mice.Show) throw new PageError("the user chose to see the work on the screen: open it with act"); known = c.Known(); await Task.Run(() => host.Visit(url, stop), stop); var want = Chrome.Flat(url);
      for (var i = 0; i < 60; i++) {
        await Nap(0.05); Tab? at = null; try { at = await c.Front(stop); } catch (PageError) { } if (at == null || !(Host(at.Url) == Host(url) || i > 30) || at.Url is "about:blank" or "") continue;
        tab = at; await Attach(); own = Mine(tab); raised = true; began = t; return "opened " + Host(url);
      }
      throw new PageError($"{Host(url)} was sent to the browser, and it is not in front yet; look");
    }

    // ---- the site's own data requests
    async Task<string> Api(J s) {
      var to = s["url"].Text.Length > 0 ? s["url"].Text : s["path"].Text; if (!Uri.TryCreate(Here, UriKind.Absolute, out var from) || !Uri.TryCreate(from, to, out var url)) throw new PageError("api needs an address of this site");
      var origin = Sheet.Origin(url.AbsoluteUri); if (origin.Length == 0 || origin != Sheet.Origin(Here) && !g.Knows(origin)) throw new PageError($"this page does not work with {url.Host}");
      var m = s["method"].Text.ToUpperInvariant(); if (m.Length == 0) m = "GET"; var body = s["body"].Raw switch { null => "", string t => t, var x => Q(x) }; var path = url.AbsolutePath; var what = $"{m} {path}";
      if (m is not ("GET" or "HEAD")) {
        var words = (Uri.UnescapeDataString(url.PathAndQuery) + " " + body).ToLowerInvariant(); if (m == "DELETE") Allow(Gate.Delete, what); else if (risky.FirstOrDefault(r => r.Words.IsMatch(words)).What is { } w) Allow(w, what);
        else if (!g.Seen().Any(k => k.Method == m && Uri.TryCreate(k.Url, UriKind.Absolute, out var z) && z.AbsolutePath == path)) Allow(Gate.Wide, what);
      } else if (undoing.IsMatch(path)) Allow(Gate.Delete, what);
      var pick = s["pick"].Text.Trim(); if (Unsafe(pick) is { } no) throw new PageError($"pick may only read, \"{no}\" is not allowed"); var heads = g.Heads(origin); var q = P(("url", url.AbsoluteUri), ("method", m), ("headers", heads)); if (body.Length > 0 && m is not ("GET" or "HEAD")) q["body"] = body;
      if (m is not ("GET" or "HEAD")) Act(); var most = s["max"].Try(out var n) ? (int)Math.Max(200, Math.Min(20000, n)) : 6000;
      var r2 = await Js("(async () => { const r = await C.api(" + Q(q) + Picking(pick) + "); return { s: r.status, t: r.type || '', n: r.n, o: C.show(r.out, " + most + ") } })()", 25); var code = r2["s"].Int; var kind = r2["t"].Text.Split(';')[0];
      return what + " → " + code + (r2["n"].Try(out var many) ? $", {F(many)} items" : "") + (kind.Length > 0 ? $" ({kind})" : "") + (code is 401 or 403 && heads.Count == 0 ? " (the page adds a key of its own to its requests, not seen yet: reload the page, then ask again)" : "") + "\n" + r2["o"].Text;
    }

    // ---- what is there now
    async Task<byte[]?> Show() {
      if (Asks is { } q) { o.Add("--- page now ---"); o.Add($"(the page asks, and waits for a dialog step: \"{Cut(q.Text, 300)}\")"); return null; }
      if (c.Get(tab.Id) == null) { o.Add("(the tab is closed)"); return null; }
      var code = a["js"].Text.Trim(); var find = a["find"].Text;
      if (code.Length > 0) {
        if (Unsafe(code) is { } no) o.Add($"js was not run: it may only read, \"{no}\" is not allowed; to act, use steps");
        else { string v; try { v = (await Js(Reading(Regex.IsMatch(code, @"(^|[;{\s])return\b") ? code : "return (" + code + ")"), 15)).Text; } catch (PageError e) { v = "failed, " + e.Message; } o.Add("js: " + v); if (steps.Length == 0 && find.Length == 0 && !a["inside"].Yes && !a["whole"].Yes && !a["image"].Yes) return null; }
      }
      var s = await Js("C.screen(" + Q(P(("whole", a["whole"].Raw is bool w ? w : steps.Length == 0 && find.Length == 0), ("find", find))) + ")", 10); o.Add("--- page now ---"); o.Add(s["head"].Text); if (own) o.Add("(your own tab, in the background: the user does not see it)");
      if (again != null) o.Add("(it had been put away after a while without use, and was opened again at its address: check that it is where you left it)"); if (lane.Length == 0 && c.Left(tab.Id) is { } open) o.Add(open); o.Add(s["text"].Text);
      if (a["inside"].Yes) {
        o.Add("--- behind the scenes ---"); try { o.Add((await Js("C.back()", 12)) is var b && b.Raw is string t ? t : Q(b.Raw)); } catch (PageError e) { o.Add("(" + e.Message + ")"); }
        var root = Sheet.Origin(Here); string Short(string u) => Cut(root.Length > 0 && u.StartsWith(root, StringComparison.OrdinalIgnoreCase) ? u.Substring(root.Length) : u, 140);
        var seen = g.Seen().Select(k => k.Method + " " + Short(k.Url) + " → " + k.Status).Distinct().ToList(); if (seen.Count > 0) { o.Add("Requests this page makes (usable in an api step):"); o.AddRange(seen.Skip(Math.Max(0, seen.Count - 30))); }
        else { try { var k = (await Js("C.calls()")).Items.Select(x => x.Raw is string t ? t : Q(x.Raw)).ToList(); if (k.Count > 0) { o.Add("Requests this page made (usable in an api step):"); o.AddRange(k.Take(30)); } } catch (PageError) { } }
        var wrong = g.Wrong(); if (wrong.Length > 0) { o.Add("Errors in the page:"); o.AddRange(wrong.Skip(Math.Max(0, wrong.Length - 8))); }
      }
      if (!a["image"].Yes) return null; byte[]? shot = null;
      if (own && (c.Get(tab.Id)?.Type ?? tab.Type) != "page") { o.Add("(no picture: this tab is hidden and Chrome does not draw it. The text above is the whole page; a show step puts it in front of the user)"); return null; }
      try { await Tell("Emulation.setFocusEmulationEnabled", P(("enabled", true)), 3); var d = (await Tell("Page.captureScreenshot", P(("format", "jpeg"), ("quality", 70), ("optimizeForSpeed", true)), 5))["data"].Text; if (d.Length > 0) shot = host.Smaller(Convert.FromBase64String(d)); } catch (PageError) { }
      if (!own) c.Post("Emulation.setFocusEmulationEnabled", P(("enabled", false)), g.Id);
      if (shot == null) o.Add("(no picture of this page)"); return shot;
    }
  }
}
