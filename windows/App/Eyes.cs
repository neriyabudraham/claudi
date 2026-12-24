// Eyes: the window in front, read as a numbered list through Windows' accessibility tree, and a picture of it when asked.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows.Automation;

namespace Claudi;

public sealed class Node {
  public int Id; public string Kind = "", Name = "", State = ""; public string? Value; public Rectangle Box; public bool Shown, Live, On = true; public AutomationElement El = null!;
  /// <summary>What a person would call it.</summary>
  public string Label => Name.Length > 0 ? Name : Value ?? "";
  public string Line() { var b = new StringBuilder("[").Append(Id).Append("] ").Append(Kind); if (Name.Length > 0) b.Append(" \"").Append(Name).Append('"'); if (Value != null) b.Append(" = \"").Append(Value).Append('"'); if (State.Length > 0) b.Append(" (").Append(State).Append(')'); return b.ToString(); }
}

public sealed class View {
  public IntPtr Window; public string Title = "", App = ""; public Rectangle Frame; public readonly List<Node> Nodes = []; public string? Trouble;
  public string Sign => Window + "|" + Title + "|" + string.Join("|", Nodes.Where(n => n.Shown).Select(n => n.Kind + n.Name + n.Value + n.State));
}

public sealed class Eyes {
  const int Most = 6000, Listed = 330;
  static readonly CacheRequest want = Want();
  static CacheRequest Want() {
    var c = new CacheRequest { TreeScope = TreeScope.Subtree, TreeFilter = Automation.ControlViewCondition, AutomationElementMode = AutomationElementMode.Full };
    foreach (var p in new[] { AutomationElement.ControlTypeProperty, AutomationElement.NameProperty, AutomationElement.BoundingRectangleProperty, AutomationElement.IsOffscreenProperty, AutomationElement.IsEnabledProperty, AutomationElement.IsPasswordProperty,
      AutomationElement.HasKeyboardFocusProperty, AutomationElement.IsKeyboardFocusableProperty, AutomationElement.AutomationIdProperty, AutomationElement.HelpTextProperty, ValuePattern.ValueProperty, TogglePattern.ToggleStateProperty, SelectionItemPattern.IsSelectedProperty, ExpandCollapsePattern.ExpandCollapseStateProperty }) c.Add(p);
    return c;
  }
  static readonly Dictionary<ControlType, string> kinds = new() {
    [ControlType.Button] = "button", [ControlType.SplitButton] = "button", [ControlType.CheckBox] = "checkbox", [ControlType.RadioButton] = "radio", [ControlType.ComboBox] = "choice", [ControlType.Edit] = "field", [ControlType.Document] = "field", [ControlType.Hyperlink] = "link",
    [ControlType.ListItem] = "item", [ControlType.TreeItem] = "item", [ControlType.DataItem] = "row", [ControlType.MenuItem] = "menu", [ControlType.TabItem] = "tab", [ControlType.Slider] = "slider", [ControlType.Spinner] = "field", [ControlType.Text] = "text", [ControlType.Image] = "image", [ControlType.HeaderItem] = "header", [ControlType.ProgressBar] = "progress",
  };
  readonly Dictionary<string, int> ids = []; int next = 1; IntPtr of; View? told; readonly object key = new();
  /// <summary>The last picture: a point in it × Scale + At = a point on the screen.</summary>
  public (Point At, double Scale)? Shot { get; private set; }

  // ---- reading
  /// <summary>Reads the window in front. A window that does not answer costs six seconds and a sentence, never a freeze.</summary>
  public View Read() {
    var h = Win.Front(); var v = new View { Window = h };
    if (h == IntPtr.Zero) { v.Trouble = "no window is open"; return v; }
    v.Title = Clean(Win.Title(h), 160); v.App = Win.App(h); v.Frame = Win.Frame(h);
    var job = Task.Run(() => { var l = new List<Node>(); foreach (var w in Win.Over(h)) Walk(w, l); Walk(h, l); return l; });
    try { if (!job.Wait(6000)) { v.Trouble = "this window does not answer questions about what is in it; use image=true"; _ = job.ContinueWith(t => _ = t.Exception); return v; } v.Nodes.AddRange(job.Result); }
    catch (AggregateException e) { Log.Write("eyes: " + e.InnerException?.GetType().Name); v.Trouble = "the window closed or changed while it was read; look again"; }
    lock (key) Number(v); return v;
  }
  static void Walk(IntPtr h, List<Node> l) {
    AutomationElement root; try { root = AutomationElement.FromHandle(h).GetUpdatedCache(want); } catch (ElementNotAvailableException) { return; }
    var frame = Win.Frame(h); var left = Most; Into(root, l, frame, null, 0, ref left);
  }
  static T Get<T>(AutomationElement e, AutomationProperty p, T or) { var v = e.GetCachedPropertyValue(p, true); return v is T t ? t : or; }
  static void Into(AutomationElement e, List<Node> l, Rectangle frame, Node? above, int deep, ref int left) {
    if (deep > 70 || --left < 0) return;
    var type = e.Cached.ControlType; if (type == ControlType.TitleBar || type == ControlType.ScrollBar || type == ControlType.Thumb) return;
    var kids = e.CachedChildren; Node? n = null; var focusable = Get(e, AutomationElement.IsKeyboardFocusableProperty, false);
    if (!kinds.TryGetValue(type, out var kind) && focusable && type != ControlType.Window && type != ControlType.Pane && kids.Count < 40) kind = "item";
    if (type == ControlType.Document && kids.Cast<AutomationElement>().Any(k => k.Cached.ControlType != ControlType.ScrollBar)) kind = null;                                   // a page, not a place to write in
    if (kind != null) {
      var r = e.Cached.BoundingRectangle; var name = Clean(e.Cached.Name, 160); var live = kind is not ("text" or "image" or "header" or "progress");
      n = new Node { Kind = kind, Name = name, Live = live, On = e.Cached.IsEnabled, El = e, Box = r.IsEmpty || double.IsInfinity(r.Width) ? Rectangle.Empty : new((int)r.X, (int)r.Y, (int)r.Width, (int)r.Height) };
      n.Shown = !e.Cached.IsOffscreen && n.Box.Width > 1 && n.Box.Height > 1 && frame.IntersectsWith(n.Box);
      if (live && name.Length == 0) n.Name = Clean(string.Join(" ", Words(e, 0).Take(6)), 160) is { Length: > 0 } w ? w : Clean(e.Cached.HelpText, 80);
      if (e.Cached.IsPassword) n.Value = "•••"; else if (kind is "field" or "choice" or "slider") { n.Value = Value(e, kind); if (kind == "field" && n.Value == name && name.Length > 0 && !e.Cached.IsKeyboardFocusable) { n.Kind = "text"; n.Value = null; } }
      n.State = States(e, n);
      if (live ? n.Name.Length > 0 || n.Value != null || n.Box.Width > 1 : name.Length > 0 && name != above?.Name && !(above is { Live: true } && above.Name.Contains(name))) l.Add(n); else n = null;
    }
    foreach (AutomationElement k in kids) Into(k, l, frame, n ?? above, deep + 1, ref left);
  }
  static IEnumerable<string> Words(AutomationElement e, int deep) { if (deep > 5) yield break; foreach (AutomationElement k in e.CachedChildren) { if (!string.IsNullOrWhiteSpace(k.Cached.Name)) yield return k.Cached.Name; else foreach (var w in Words(k, deep + 1)) yield return w; } }
  static string? Value(AutomationElement e, string kind) {
    var s = e.GetCachedPropertyValue(ValuePattern.ValueProperty, true) as string; if (s is { Length: > 0 }) return Clean(s, 400);
    if (kind != "field") return s;
    try { return e.TryGetCurrentPattern(TextPattern.Pattern, out var p) ? Clean(((TextPattern)p).DocumentRange.GetText(800), 400) : s; } catch (Exception x) when (x is ElementNotAvailableException or InvalidOperationException or System.Runtime.InteropServices.COMException) { return null; }
  }
  static string States(AutomationElement e, Node n) {
    var l = new List<string>(); if (!n.On) l.Add("disabled"); if (Get(e, AutomationElement.HasKeyboardFocusProperty, false)) l.Add("focused");
    if (n.Kind is "checkbox" or "button" or "item" or "menu") switch (Get(e, TogglePattern.ToggleStateProperty, (ToggleState)9)) { case ToggleState.On: l.Add("on"); break; case ToggleState.Off when n.Kind != "item": l.Add("off"); break; }
    if (Get(e, SelectionItemPattern.IsSelectedProperty, false)) l.Add("selected");
    if (Get(e, ExpandCollapsePattern.ExpandCollapseStateProperty, ExpandCollapseState.LeafNode) == ExpandCollapseState.Expanded) l.Add("open");
    return string.Join(", ", l);
  }
  /// <summary>One line, without marks nobody sees, not too long.</summary>
  public static string Clean(string? s, int most) { if (string.IsNullOrEmpty(s)) return ""; if (s!.Length > most * 4) s = s.Substring(0, most * 4); s = Regex.Replace(Regex.Replace(s, "[\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff\ufffc]", ""), @"\s+", " ").Trim(); return s.Length > most ? s.Substring(0, most) + "…" : s; }

  // ---- numbers that stay with their element
  void Number(View v) {
    if (v.Window != of) { of = v.Window; ids.Clear(); next = 1; told = null; }
    var seen = new Dictionary<string, int>();
    foreach (var n in v.Nodes) { var s = n.Kind + "|" + (n.Live && n.Kind == "field" && n.El.Cached.AutomationId.Length > 0 ? n.El.Cached.AutomationId : n.Name); seen.TryGetValue(s, out var c); seen[s] = c + 1; s += "|" + c; if (!ids.TryGetValue(s, out n.Id)) ids[s] = n.Id = next++; }
  }

  // ---- telling
  /// <summary>The whole list in a new window; in the same one only what is different since Claude last saw it.</summary>
  public string Tell(View v, bool whole = false) {
    lock (key) {
      var b = new StringBuilder("window: \"").Append(v.Title).Append('"'); if (v.App.Length > 0 && !v.Title.Contains(v.App)) b.Append(" (").Append(v.App).Append(')'); b.Append('\n');
      if (v.Trouble != null) { told = null; return b.Append(v.Trouble).ToString(); }
      var now = v.Nodes.Where(n => n.Shown).ToList(); var old = told; told = v; var away = v.Nodes.Count(n => !n.Shown && n.Live);
      if (!whole && old != null && old.Window == v.Window) {
        var was = new Dictionary<int, string>(); foreach (var n in old.Nodes) if (n.Shown) was[n.Id] = n.Line();
        var fresh = now.Where(n => !was.TryGetValue(n.Id, out var l) || l != n.Line()).ToList(); var here = new HashSet<int>(now.Select(n => n.Id)); var gone = was.Keys.Where(i => !here.Contains(i)).ToList();
        if (fresh.Count == 0 && gone.Count == 0) return b.Append("the same window, nothing in it changed").ToString();
        if (fresh.Count + gone.Count < Math.Max(12, now.Count * 0.6)) {
          b.Append("the same window; only what changed:\n"); foreach (var n in fresh.Take(Listed)) b.Append(n.Line()).Append('\n');
          if (gone.Count > 0) b.Append("gone: ").Append(string.Join(", ", gone.Take(40).Select(i => "[" + i + "]"))).Append(gone.Count > 40 ? " and more\n" : "\n"); return b.ToString().TrimEnd();
        }
      }
      foreach (var n in now.Take(Listed)) b.Append(n.Line()).Append('\n');
      if (now.Count > Listed) b.Append("and ").Append(now.Count - Listed).Append(" more that are not listed\n"); if (away > 0) b.Append(away).Append(" more outside what is visible; a step that names one by its text scrolls to it\n");
      if (now.Count == 0) b.Append("nothing in this window can be read; use image=true\n");
      var rest = Win.Open().Where(h => h != v.Window).Select(h => Clean(Win.Title(h), 60)).Distinct().Take(12).ToList(); if (rest.Count > 0) b.Append("other open windows: ").Append(string.Join(" · ", rest.Select(t => "\"" + t + "\"")));
      return b.ToString().TrimEnd();
    }
  }
  /// <summary>Claude starts over, so the next answer is the whole list.</summary>
  public void Forget() { lock (key) told = null; }

  // ---- finding by words
  static string Bare(string s) => Regex.Replace(Clean(s, 400).ToLowerInvariant(), @"[\u0591-\u05c7""'״׳`*:…]|\.\.\.", "").Trim();
  static double Match(Node n, string w, bool field) {
    double Of(string s) { s = Bare(s); if (s.Length == 0) return 0; if (s == w) return 100; if (s.StartsWith(w, StringComparison.Ordinal)) return 82 - Math.Min(20, (s.Length - w.Length) / 8.0); var i = s.IndexOf(w, StringComparison.Ordinal); if (i < 0) return 0; return (i == 0 || !char.IsLetterOrDigit(s[i - 1]) ? 64 : 46) - Math.Min(20, (s.Length - w.Length) / 8.0); }
    var m = Math.Max(Of(n.Name), n.Kind == "field" ? Of(n.Value ?? "") * 0.6 : 0); if (m <= 20) return 0;
    return m + (n.Live ? 14 : 0) + (n.Shown ? 9 : 0) + (n.On ? 4 : 0) + (field ? n.Kind == "field" ? 40 : -30 : 0);
  }
  public static Node? Find(View v, string text, bool field) { var w = Bare(text); if (w.Length == 0) return null; Node? best = null; double top = 0; foreach (var n in v.Nodes) { var m = Match(n, w, field); if (m > top) { top = m; best = n; } } return best; }
  public static bool Has(View v, string text) { var w = Bare(text); return Bare(v.Title).Contains(w) || v.Nodes.Any(n => n.Shown && n.Kind != "field" && Bare(n.Name).Contains(w)); }

  // ---- a picture
  public byte[]? Picture(Rectangle f) {
    f.Intersect(System.Windows.Forms.SystemInformation.VirtualScreen); if (f.Width < 8 || f.Height < 8) return null;
    using var full = new Bitmap(f.Width, f.Height, PixelFormat.Format24bppRgb); using (var g = Graphics.FromImage(full)) Win.Without(() => { g.CopyFromScreen(f.Location, Point.Empty, f.Size); return true; });
    var k = Math.Max(1, Math.Max(f.Width / 1400.0, f.Height / 1000.0)); Shot = (f.Location, k);
    using var small = k > 1 ? new Bitmap((int)(f.Width / k), (int)(f.Height / k), PixelFormat.Format24bppRgb) : null;
    if (small != null) { using var g = Graphics.FromImage(small); g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.DrawImage(full, 0, 0, small.Width, small.Height); }
    using var m = new MemoryStream(); using var q = new EncoderParameters(1); q.Param[0] = new(System.Drawing.Imaging.Encoder.Quality, 82L);
    (small ?? full).Save(m, ImageCodecInfo.GetImageEncoders().First(c => c.FormatID == ImageFormat.Jpeg.Guid), q); return m.ToArray();
  }
}
