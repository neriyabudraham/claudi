// Hands: opens, clicks, types and scrolls like a person, waits for every target by itself, and stops at the first thing that does not work.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Automation;

namespace Claudi;

public sealed class Hands : IHands {
  public readonly Eyes Eyes = new();
  /// <summary>True while the mouse and the keyboard are in use.</summary>
  public event Action<bool>? Using;
  /// <summary>No glide of the pointer.</summary>
  public bool Calm;
  /// <summary>What the user chose about the mouse, asked at every step.</summary>
  public Func<Mice> Chosen = () => Mice.Smart;
  bool Still => Chosen() == Mice.Never;
  sealed class Halt(string why) : Exception(why);

  public Task<Reply> Look(bool image, CancellationToken stop) => Task.Run(() => { var v = Eyes.Read(); if (v.Trouble == null && v.Nodes.Count(n => n.Shown) < 4) { Nap(500, stop); v = Eyes.Read(); } return End(v, "", image, false, true); }, stop);

  public Task<Reply> Act(J a, Func<Gate, string, string?> ask, CancellationToken stop) => Task.Run(() => {
    var steps = a["steps"].Items.ToList(); if (steps.Count == 0) return new Reply("ERROR: steps is missing", null, true);
    var done = 0; Using?.Invoke(true);
    try {
      foreach (var s in steps) {
        var kind = s["do"].Text; if (kind != "open" && Win.Blocked(Win.Front()) is { } no) throw new Halt(no);
        if (Step(kind, s, ask, stop) is { } held) return End(Settle(stop), Did(done, steps.Count) + held, false, false, false);
        done++;
      }
      return End(Settle(stop), Notes(), a["image"].Yes, false, false);
    } catch (Halt e) {
      return End(Settle(stop), Did(done, steps.Count) + "ERROR in step " + (done + 1) + " (" + Eyes.Clean(steps[done].ToString(), 160) + "): " + e.Message, a["image"].Yes, true, false);
    } finally { notes.Clear(); Using?.Invoke(false); }
  }, stop);
  readonly List<string> notes = [];
  string Notes() => string.Join("\n", notes);
  static string Did(int n, int all) => n == 0 ? "" : "steps 1-" + n + " of " + all + " are done. ";
  Reply End(View v, string say, bool image, bool bad, bool whole) {
    var t = Eyes.Tell(v, whole); byte[]? p = null; if (image && v.Window != IntPtr.Zero) { p = Eyes.Picture(Win.Frame(v.Window)); if (p == null) t += "\n(no picture: the window is not on the screen)"; }
    return new(say.Length > 0 ? say + "\n\n" + t : t, p, bad);
  }
  static void Nap(int ms, CancellationToken stop) { if (stop.WaitHandle.WaitOne(ms)) throw new OperationCanceledException(stop); }

  /// <summary>Reads until two readings in a row are the same, up to about two seconds.</summary>
  View Settle(CancellationToken stop) {
    Nap(90, stop); var v = Eyes.Read(); var t = Stopwatch.StartNew();
    while (t.ElapsedMilliseconds < 1800) { Nap(130, stop); var w = Eyes.Read(); if (w.Trouble == null && w.Sign == v.Sign) return w; v = w; }
    return v;
  }

  // ---- one step. null = done, a text = the gate holds it
  string? Step(string kind, J s, Func<Gate, string, string?> ask, CancellationToken stop) {
    switch (kind) {
      case "open": if (s["url"].Text.Length > 0) Url(s["url"].Text, s["new_tab"].Yes, stop); else App(s["app"].Text, stop); return null;
      case "window": Window(s["text"].Text, stop); return null;
      case "click": case "double_click": case "right_click": case "move": {
        var (p, label, el) = Aim(s, false, stop); if (Gate.Step(kind, label) is { } g && ask(g, label) is { } held) return held;
        if (Still) { Press(kind, el, label, stop); return null; }
        Glide(p, stop); if (kind == "move") return null; Click(kind == "right_click", kind == "double_click", stop); return null;
      }
      case "type": Type(s, stop); return null;
      case "key": Chord(s["keys"].Text); Nap(60, stop); return null;
      case "scroll": Scroll(s, stop); return null;
      case "drag": Drag(s, stop); return null;
      case "wait": Target(s["text"].Text, false, s["seconds"].Try(out var n) ? Math.Max(1, Math.Min(150, n)) : 20, stop); return null;
      case "search": Search(s, stop); return null;
      default: throw new Halt("there is no step named " + kind);
    }
  }

  // ---- where
  Node Target(string text, bool field, double seconds, CancellationToken stop) {
    if (text.Trim().Length == 0) throw new Halt("the step needs an id or a text");
    var t = Stopwatch.StartNew(); var scrolled = false;
    while (true) {
      var v = Eyes.Read(); var n = Eyes.Find(v, text, field);
      if (n != null && !n.Shown && !scrolled) { scrolled = true; if (Reveal(n)) { Nap(180, stop); continue; } }
      if (n is { Shown: true } && (n.On || t.Elapsed.TotalSeconds > Math.Min(4, seconds))) return n.On ? n : throw new Halt("\"" + text + "\" is there but disabled");
      if (t.Elapsed.TotalSeconds > seconds) throw new Halt(v.Trouble ?? (n != null ? "\"" + text + "\" is outside what is visible; scroll to it" : "nothing on the screen is called \"" + text + "\""));
      Nap(160, stop);
    }
  }
  static bool Reveal(Node n) { try { if (n.El.TryGetCurrentPattern(ScrollItemPattern.Pattern, out var p)) { ((ScrollItemPattern)p).ScrollIntoView(); return true; } } catch (Exception e) when (e is ElementNotAvailableException or InvalidOperationException or System.Runtime.InteropServices.COMException) { } return false; }
  Node ById(int id, CancellationToken stop) {
    for (var i = 0; ; i++) {
      var n = Eyes.Read().Nodes.FirstOrDefault(x => x.Id == id); if (n == null) { if (i < 3) { Nap(150, stop); continue; } throw new Halt("[" + id + "] is not in this window any more"); }
      if (n.Shown) return n.On ? n : throw new Halt("[" + id + "] \"" + n.Label + "\" is disabled"); if (i > 0 || !Reveal(n)) throw new Halt("[" + id + "] is outside what is visible; scroll to it"); Nap(180, stop);
    }
  }
  static Point Middle(Node n) { var r = n.Box; r.Intersect(Win.Outer(Win.Front())); if (r.Width < 2 || r.Height < 2) r = n.Box; return new(r.X + r.Width / 2, r.Y + r.Height / 2); }
  (Point, string, AutomationElement?) Aim(J s, bool field, CancellationToken stop) {
    if (s["id"].Try(out var id)) { var n = ById((int)id, stop); return (Middle(n), n.Label, n.El); }
    if (s["x"].Try(out var x) && s["y"].Try(out var y)) {
      if (Eyes.Shot is not { } shot) throw new Halt("x and y are pixels in a screenshot, and there is none yet; ask for image=true first"); var p = new Point(shot.At.X + (int)(x * shot.Scale), shot.At.Y + (int)(y * shot.Scale));
      var e = At(p); return (p, Name(e), e);
    }
    var t = Target(s["text"].Text, field, 8, stop); return (Middle(t), t.Label, t.El);
  }
  static AutomationElement? At(Point p) { try { var j = Task.Run(() => AutomationElement.FromPoint(new System.Windows.Point(p.X, p.Y))); return j.Wait(1500) ? j.Result : null; } catch (AggregateException) { return null; } }
  static string Name(AutomationElement? e) { if (e == null) return ""; try { var j = Task.Run(() => e.Current.Name); return j.Wait(1500) ? Eyes.Clean(j.Result, 160) : ""; } catch (AggregateException) { return ""; } }

  // ---- without the mouse: the control itself is pressed, and the pointer stays where it is
  static Halt Needs(string what) => new(what + " needs the mouse, and the user chose to work without moving it. Do it with `key` or another way; if there is none, say so in one sentence, and that saying \"תשתמש בעכבר\" allows it");
  static bool Soon(Func<bool> f) { // a button that opens a window may answer only when that window closes
    var j = Task.Run(f); try { return !j.Wait(1500) || j.Result; } catch (AggregateException e) when (e.InnerException is ElementNotAvailableException or ElementNotEnabledException or InvalidOperationException or System.Runtime.InteropServices.COMException or ArgumentException) { return false; }
  }
  static bool Focus(AutomationElement? e) => e != null && Soon(() => { e.SetFocus(); return true; });
  static bool Push(AutomationElement e) {
    AutomationElement? at = e;
    for (var i = 0; at != null && i < 3; i++, at = TreeWalker.ControlViewWalker.GetParent(at)) {
      if (at.TryGetCurrentPattern(InvokePattern.Pattern, out var p)) { ((InvokePattern)p).Invoke(); return true; }
      if (at.TryGetCurrentPattern(TogglePattern.Pattern, out p)) { ((TogglePattern)p).Toggle(); return true; }
      if (at.TryGetCurrentPattern(SelectionItemPattern.Pattern, out p)) { ((SelectionItemPattern)p).Select(); return true; }
      if (i == 0 && at.TryGetCurrentPattern(ExpandCollapsePattern.Pattern, out p)) { var x = (ExpandCollapsePattern)p; if (x.Current.ExpandCollapseState == ExpandCollapseState.Collapsed) x.Expand(); else x.Collapse(); return true; }
      if (i == 0 && at.Current.IsKeyboardFocusable && (at.Current.ControlType == ControlType.Edit || at.Current.ControlType == ControlType.Document)) { at.SetFocus(); return true; }
    }
    return false;
  }
  static void Press(string kind, AutomationElement? e, string label, CancellationToken stop) {
    var what = label.Length > 0 ? "\"" + label + "\"" : "that place"; if (kind == "move") throw Needs("moving to " + what);
    var ok = kind switch { "right_click" => Focus(e), "double_click" => e != null && (Soon(() => { if (!e.TryGetCurrentPattern(SelectionItemPattern.Pattern, out var p)) return false; ((SelectionItemPattern)p).Select(); return true; }) | Focus(e)), _ => e != null && Soon(() => Push(e)) };
    if (!ok) throw Needs("pressing " + what); if (kind == "right_click") Chord("shift+f10"); if (kind == "double_click") Chord("enter"); Nap(90, stop);
  }
  void Roll(AutomationElement? e, string to, int n, CancellationToken stop) {
    var across = to is "left" or "right"; var by = to is "up" or "left" ? ScrollAmount.LargeDecrement : ScrollAmount.LargeIncrement; var times = Math.Max(1, (n + 3) / 6);
    ScrollPattern? Of(AutomationElement? x) { for (var i = 0; x != null && i < 12; i++, x = TreeWalker.ControlViewWalker.GetParent(x)) if (x.TryGetCurrentPattern(ScrollPattern.Pattern, out var p) && (across ? ((ScrollPattern)p).Current.HorizontallyScrollable : ((ScrollPattern)p).Current.VerticallyScrollable)) return (ScrollPattern)p; return null; }
    var done = Soon(() => { var p = Of(e) ?? Of(AutomationElement.FocusedElement); if (p == null) return false; for (var i = 0; i < times; i++) { if (across) p.ScrollHorizontal(by); else p.ScrollVertical(by); Thread.Sleep(40); } return true; });
    if (!done) { if (across) throw Needs("scrolling sideways here"); for (var i = 0; i < times; i++) { Chord(to == "up" ? "pageup" : "pagedown"); Nap(60, stop); } }
    Nap(120, stop);
  }
  /// <summary>A small turn of the pointer and back to its place, so that the user sees what "the mouse" means here.</summary>
  public Task Wave() => Task.Run(() => {
    var at = Win.Cursor; var d = Win.Frame(Win.Front()); var side = at.X > 200 ? -1 : 1; Using?.Invoke(true);
    try { for (var i = 0; i <= 90; i++) { var a = i / 90.0 * 2 * Math.PI; Win.MoveTo(at.X + (int)(side * 70 * (1 - Math.Cos(a))), at.Y + (int)(70 * Math.Sin(a))); Thread.Sleep(11); } } finally { Win.MoveTo(at.X, at.Y); Using?.Invoke(false); }
  });

  // ---- the mouse
  void Glide(Point to, CancellationToken stop) {
    var from = Win.Cursor; var far = Math.Sqrt(Math.Pow(to.X - from.X, 2) + Math.Pow(to.Y - from.Y, 2)); var time = Calm || far < 6 ? 0 : Math.Min(240, 90 + far / 9); var t = Stopwatch.StartNew();
    while (t.ElapsedMilliseconds < time) { var k = t.ElapsedMilliseconds / time; k = 1 - Math.Pow(1 - k, 3); Win.MoveTo((int)(from.X + (to.X - from.X) * k), (int)(from.Y + (to.Y - from.Y) * k)); Nap(7, stop); }
    Win.MoveTo(to.X, to.Y); Nap(35, stop);
  }
  static void Click(bool right, bool twice, CancellationToken stop) { for (var i = 0; i < (twice ? 2 : 1); i++) { Win.Press(right, true); Thread.Sleep(28); Win.Press(right, false); if (twice) Thread.Sleep(60); } Nap(70, stop); }
  void Scroll(J s, CancellationToken stop) {
    if (Still) { var to = s["direction"].Text.ToLowerInvariant(); if (to is not ("up" or "down" or "left" or "right")) throw new Halt("direction is up, down, left or right"); Roll(s.Has("id") || s.Has("x") ? Aim(s, false, stop).Item3 : null, to, s["amount"].Try(out var m) ? (int)Math.Max(1, Math.Min(60, Math.Abs(m))) : 6, stop); return; }
    if (s.Has("id") || s.Has("x")) Glide(Aim(s, false, stop).Item1, stop); else { var f = Win.Frame(Win.Front()); if (!f.Contains(Win.Cursor)) Glide(new(f.X + f.Width / 2, f.Y + f.Height / 2), stop); }
    var d = s["direction"].Text.ToLowerInvariant(); var n = s["amount"].Try(out var a) ? (int)Math.Max(1, Math.Min(60, Math.Abs(a))) : 6; var across = d is "left" or "right"; if (!across && d is not ("up" or "down")) throw new Halt("direction is up, down, left or right");
    for (var i = 0; i < n; i++) { Win.Wheel(d is "up" or "right" ? 120 : -120, across); Nap(16, stop); }
    Nap(120, stop);
  }
  void Drag(J s, CancellationToken stop) {
    if (Still) throw Needs("dragging");
    var from = Aim(s, false, stop).Item1; var to = Aim(s["to"], false, stop).Item1; Glide(from, stop); Win.Press(false, true);
    try { Nap(120, stop); for (var i = 1; i <= 24; i++) { Win.MoveTo(from.X + (to.X - from.X) * i / 24, from.Y + (to.Y - from.Y) * i / 24); Nap(12, stop); } Nap(150, stop); } finally { Win.Press(false, false); }
    Nap(120, stop);
  }

  // ---- the keyboard
  static void Chord(string keys) { var k = Keys.Of(keys) ?? throw new Halt("unknown keys: " + keys); if (k.Count == 1 && k[0] is >= 0x30 and <= 0x5A) Win.Letters(keys.Trim()); else Win.Chord(k); }
  void Type(J s, CancellationToken stop) {
    if (s.Has("id") || s.Has("x")) { var (p, label, el) = Aim(s, true, stop); if (!Still) { Glide(p, stop); Click(false, false, stop); } else if (!Focus(el)) throw Needs("writing in \"" + label + "\""); else Nap(60, stop); }
    if (s["clear"].Yes) { Chord("ctrl+a"); Nap(30, stop); if (s["text"].Text.Length == 0) Chord("delete"); }
    Write(s["text"].Text, stop); if (s["enter"].Yes) { Nap(60, stop); Chord("enter"); } Nap(50, stop);
  }
  /// <summary>Long texts and texts with lines are pasted, so that a new line never sends a half message; whatever text was copied before comes back.</summary>
  static void Write(string t, CancellationToken stop) {
    if (t.Length == 0) return; t = t.Replace("\r\n", "\n");
    // The text control of the new Notepad reads letters late, and then every one of them is the last one that was sent.
    var late = Win.Focused().StartsWith("RichEditD2D", StringComparison.Ordinal);
    if (t.Length > 280 || t.Contains("\n") || late) {
      if (Clip.Lend(t, out var back)) { Win.Chord([0x11, 0x56]); Thread.Sleep(260); Clip.Return(back); return; }
    }
    for (var i = 0; i < t.Length;) {
      if (t[i] == '\n') { Win.Chord([0x10, 0x0D]); i++; Nap(12, stop); continue; }
      var end = t.IndexOf('\n', i); if (end < 0) end = t.Length; var n = late ? 1 : Math.Min(12, end - i); if (late && char.IsHighSurrogate(t[i]) && i + 1 < end) n = 2; if (n > 1 && char.IsHighSurrogate(t[i + n - 1])) n--; Win.Letters(t.Substring(i, n)); i += n; Nap(late ? 32 : 9, stop);
    }
  }

  // ---- programs, windows, addresses
  static bool Named(IntPtr h, string w) { var t = Win.Title(h); var a = Win.App(h); var e = System.IO.Path.GetFileNameWithoutExtension(Win.Exe(Win.Owner(h))); return new[] { t, a, e }.Any(x => x.IndexOf(w, StringComparison.OrdinalIgnoreCase) >= 0); }
  void Window(string text, CancellationToken stop) {
    if (text.Trim().Length == 0) throw new Halt("the step needs a text"); var words = text.Split([' '], StringSplitOptions.RemoveEmptyEntries); var open = Win.Open();
    var h = open.FirstOrDefault(w => Win.Title(w).IndexOf(text, StringComparison.OrdinalIgnoreCase) >= 0); if (h == IntPtr.Zero) h = open.FirstOrDefault(w => words.All(x => Named(w, x)));
    if (h == IntPtr.Zero) throw new Halt("no open window has \"" + text + "\" in its title"); if (!Win.Raise(h)) throw new Halt("Windows did not bring that window to the front"); Nap(120, stop);
  }
  void App(string name, CancellationToken stop) {
    name = name.Trim(); if (name.Length == 0) throw new Halt("the step needs an app or a url"); var also = Apps.Known(name); var before = Win.Open();
    foreach (var h in before) if (new[] { name, also }.Any(w => w is { Length: > 2 } && !w.Contains(":") && Is(h, w))) { if (Hold(h, stop)) return; }
    if (!Apps.Start(name, also, out var near)) throw new Halt("there is no program named \"" + name + "\" here" + (near.Count > 0 ? "; similar ones: " + string.Join(", ", near) : ""));
    var t = Stopwatch.StartNew(); var had = new HashSet<IntPtr>(before);
    while (t.Elapsed.TotalSeconds < 20) { Nap(120, stop); var h = Win.Open().FirstOrDefault(w => !had.Contains(w)); if (h != IntPtr.Zero) { Nap(200, stop); if (Win.Alive(h)) { if (!Hold(h, stop)) notes.Add("(it opened, and Windows keeps another window in front of it)"); return; } } }
    notes.Add("(the program was started, and no new window appeared yet)");
  }
  /// <summary>In front, and still there a moment later: the search of Windows sometimes comes up over a program that just opened.</summary>
  static bool Hold(IntPtr h, CancellationToken stop) { for (var i = 0; i < 4; i++) { var up = Win.Raise(h); Nap(up ? 180 : 300, stop); if (up && Win.Foreground == h) return true; if (!Win.Alive(h)) return false; if (Win.Owner(Win.Foreground) == Win.Owner(h)) return true; } return false; }
  static bool Is(IntPtr h, string w) => string.Equals(Win.App(h), w, StringComparison.OrdinalIgnoreCase) || string.Equals(System.IO.Path.GetFileNameWithoutExtension(Win.Exe(Win.Owner(h))), w, StringComparison.OrdinalIgnoreCase) || Win.Title(h).EndsWith(w, StringComparison.OrdinalIgnoreCase);
  static readonly string[] browsers = ["chrome", "msedge", "firefox", "brave", "opera", "vivaldi"];
  static bool Browser(IntPtr h) => h != IntPtr.Zero && Array.IndexOf(browsers, System.IO.Path.GetFileNameWithoutExtension(Win.Exe(Win.Owner(h))).ToLowerInvariant()) >= 0;
  IntPtr mine; string host = "";                                                // the tab Claudi itself opened last: it goes on in it instead of opening more
  void Url(string url, bool fresh, CancellationToken stop) {
    if (!Regex.IsMatch(url, "^[a-zA-Z][a-zA-Z0-9+.-]*:")) url = "https://" + url;
    if (!Uri.TryCreate(url, UriKind.Absolute, out var u) || u.Scheme is not ("http" or "https" or "mailto" or "tel" or "ms-settings")) throw new Halt("only web addresses and ms-settings: can be opened this way");
    var web = u.Scheme is "http" or "https"; var front = Win.Front();
    if (web && !fresh && front == mine && Browser(front) && Win.Title(front).Length > 0 && host == u.Host) { Chord("ctrl+l"); Nap(80, stop); Write(u.AbsoluteUri, stop); Nap(40, stop); Chord("enter"); Nap(400, stop); return; }
    using (Process.Start(new ProcessStartInfo(u.AbsoluteUri) { UseShellExecute = true })) { }
    if (!web) { Nap(900, stop); return; }
    var t = Stopwatch.StartNew(); while (t.Elapsed.TotalSeconds < 15) { Nap(150, stop); var h = Win.Front(); if (Browser(h)) { mine = h; host = u.Host; Nap(500, stop); return; } }
    notes.Add("(the address was sent to the browser, and its window is not in front yet)");
  }
  /// <summary>An address in the browser the user sees, for work that goes on inside the page.</summary>
  internal void Visit(string url, CancellationToken stop) { try { Url(url, true, stop); } catch (Halt e) { throw new PageError(e.Message); } }
  void Search(J s, CancellationToken stop) {
    var texts = s["texts"].Items.Select(x => x.Text.Trim()).Where(x => x.Length > 0).ToList(); if (texts.Count == 0) throw new Halt("search needs texts"); var tried = new List<string>();
    foreach (var t in texts) {
      if (s["url"].Text.Length > 0) Url(s["url"].Text.Replace("{q}", Uri.EscapeDataString(t)), false, stop);
      else { var n = s["id"].Try(out var id) ? ById((int)id, stop) : Target(s["text"].Text.Length > 0 ? s["text"].Text : "חיפוש", true, 4, stop); if (!Still) { Glide(Middle(n), stop); Click(false, false, stop); } else if (!Focus(n.El)) throw Needs("the search field"); Chord("ctrl+a"); Nap(30, stop); Write(t, stop); Nap(250, stop); Chord("enter"); }
      var v = Settle(stop); for (var i = 0; i < 4 && !Found(v, t); i++) { Nap(350, stop); v = Eyes.Read(); }
      if (Found(v, t)) { notes.Add("found with \"" + t + "\"" + (tried.Count > 0 ? ", after nothing for " + string.Join(", ", tried.Select(x => "\"" + x + "\"")) : "")); return; }
      tried.Add(t);
    }
    notes.Add("nothing found for " + string.Join(", ", tried.Select(x => "\"" + x + "\"")));
  }
  static bool Found(View v, string t) {
    var words = t.Split([' '], StringSplitOptions.RemoveEmptyEntries); if (v.Nodes.Any(n => n.Shown && Regex.IsMatch(n.Name, "(no results|nothing found|not found|did not match|לא נמצא|אין תוצאות|0 תוצאות)", RegexOptions.IgnoreCase) && n.Name.Length < 140)) return false;
    return v.Nodes.Any(n => n.Shown && n.Kind is not ("field" or "tab") && words.All(w => n.Name.IndexOf(w, StringComparison.OrdinalIgnoreCase) >= 0));
  }
}

/// <summary>The clipboard, borrowed for one paste.</summary>
static class Clip {
  static bool On(Func<bool> f) { var ok = false; var t = new Thread(() => { for (var i = 0; i < 6; i++) try { ok = f(); return; } catch (System.Runtime.InteropServices.ExternalException) { Thread.Sleep(40); } }) { IsBackground = true }; t.SetApartmentState(ApartmentState.STA); t.Start(); return t.Join(2500) && ok; }
  /// <summary>false when something that cannot be put back is there, such as a picture or files.</summary>
  public static bool Lend(string text, out string back) {
    var old = ""; var ok = On(() => { if (System.Windows.Forms.Clipboard.ContainsText()) old = System.Windows.Forms.Clipboard.GetText(); else if (System.Windows.Forms.Clipboard.GetDataObject()?.GetFormats(false).Length > 0) return false; System.Windows.Forms.Clipboard.SetDataObject(text.Replace("\n", "\r\n"), true, 5, 40); return true; });
    back = old; return ok;
  }
  public static void Return(string back) => On(() => { if (back.Length > 0) System.Windows.Forms.Clipboard.SetDataObject(back, true, 5, 40); else System.Windows.Forms.Clipboard.Clear(); return true; });
}
