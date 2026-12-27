// Checks: Claudi.exe --check <file.json> [--shots <folder>] [--brain]. Tries the real thing on this computer, in a folder of its own, and writes what it saw.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Gdi = System.Drawing;

namespace Claudi;

sealed partial class Checks(Stage stage, string folder, string shots, Cloud cloud) {
  readonly List<object?> all = []; int bad;
  void Is(string what, bool ok, string saw = "") { if (!ok) bad++; all.Add(new Dictionary<string, object?> { ["what"] = what, ["ok"] = ok, ["saw"] = Eyes.Clean(saw, 900) }); }
  /// <summary>Told, not judged.</summary>
  void Note(string what, string saw) => all.Add(new Dictionary<string, object?> { ["what"] = what, ["ok"] = null, ["saw"] = Eyes.Clean(saw, 900) });
  static J Steps(params object[] steps) => Json.Parse(Json.Write(new Dictionary<string, object?> { ["steps"] = steps.ToList() }));
  static Dictionary<string, object?> S(params (string K, object? V)[] all) => all.ToDictionary(x => x.K, x => x.V is int i ? (double)i : x.V);
  static async Task<bool> Until(Func<bool> f, double seconds) { var t = Stopwatch.StartNew(); while (t.Elapsed.TotalSeconds < seconds) { if (f()) return true; await Task.Delay(60); } return f(); }
  void Shot(string name) { var r = System.Windows.Forms.SystemInformation.VirtualScreen; using var b = new Gdi.Bitmap(r.Width, r.Height); using (var g = Gdi.Graphics.FromImage(b)) g.CopyFromScreen(r.Location, Gdi.Point.Empty, r.Size); b.Save(Path.Combine(shots, name + ".png"), ImageFormat.Png); }
  Task<Reply> Do(params object[] steps) => stage.Agent.Tools.Call("act", Steps(steps));

  public async Task<int> Run(string file, bool brain, string? clips) {
    Directory.CreateDirectory(shots); var t = Stopwatch.StartNew(); var hearing = clips != null; if (!hearing) stage.Agent.Store.Set("ear", true); // the hearing is not offered in the middle of the others
    foreach (var (name, f) in hearing ? new (string, Func<Task>)[] { ("download", Download), ("hearing", () => Hearing(clips!)), ("voice", () => Voice(clips!, brain)) } : new (string, Func<Task>)[] { ("body", Look), ("windows", Windows), ("hands", Hand), ("shell", Shell), ("keys", Keys), ("settings", Panel), ("account", Mine), ("who thinks", Who), ("tools", Kit), ("pages", Pages), ("claude", brain ? Claude : () => Task.CompletedTask) })
      try { await f(); } catch (Exception e) { Is(name + " ran to its end", false, e.ToString()); Shot("wrong-" + name); }
    var log = Log.Path != null && File.Exists(Log.Path) ? File.ReadAllText(Log.Path) : ""; Is("nothing crashed", !log.Contains("crash:") && !log.Contains("window:"), log);
    File.WriteAllText(file, Json.Write(new Dictionary<string, object?> { ["good"] = (double)all.Cast<Dictionary<string, object?>>().Count(c => c["ok"] is true), ["bad"] = (double)bad, ["seconds"] = Math.Round(t.Elapsed.TotalSeconds, 1), ["checks"] = all, ["log"] = log })); return bad;
  }

  /// <summary>Every mood of the body, side by side.</summary>
  async Task Look() {
    var row = new StackPanel { Orientation = Orientation.Horizontal, Background = new SolidColorBrush(Color.FromRgb(40, 60, 90)) }; var each = new List<Body>(); foreach (Mood m in Enum.GetValues(typeof(Mood))) { var b = new Body { Width = 200, Height = 200, Mood = m, Voice = m == Mood.Speaking ? 0.6 : 0 }; each.Add(b); row.Children.Add(b); }
    var w = new Window { Content = row, SizeToContent = SizeToContent.WidthAndHeight, WindowStyle = WindowStyle.None, ShowActivated = false, Left = 0, Top = 0 }; w.Show(); await Task.Delay(1500);
    var pic = new RenderTargetBitmap((int)row.ActualWidth, (int)row.ActualHeight, 96, 96, PixelFormats.Pbgra32); pic.Render(row); var p = new PngBitmapEncoder(); p.Frames.Add(BitmapFrame.Create(pic)); using (var f = File.Create(Path.Combine(shots, "moods.png"))) p.Save(f);
    var px = new byte[pic.PixelWidth * pic.PixelHeight * 4]; pic.CopyPixels(px, pic.PixelWidth * 4, 0); var warm = 0; for (var i = 0; i < px.Length; i += 4) if (px[i + 2] > 150 && px[i + 2] > px[i] + 50) warm++;
    Is("the body is drawn", warm > 20_000, warm + " warm pixels of " + px.Length / 4); w.Close();
  }

  async Task Windows() {
    var b = stage.Ball.Place; var d = System.Windows.Forms.Screen.PrimaryScreen.WorkingArea; Is("Claudi stands whole on the screen", d.Contains(b), b + " in " + d);
    var r = await Do(S(("do", "open"), ("app", "notepad")));
    if (Win.Class(Win.Foreground) == "CASCADIA_HOSTING_WINDOW_CLASS") { Console.WriteLine("the machine opened a window of its own: " + Win.Title(Win.Foreground)); r = await Do(S(("do", "open"), ("app", "notepad"))); } // the installer of WSL, on a new Windows
    Is("Notepad opened", !r.Bad && Win.App(Win.Front()).IndexOf("notepad", StringComparison.OrdinalIgnoreCase) >= 0, r.Text); var front = Win.Foreground;
    stage.Card.Asked("תפתח את פנקס הרשימות ותכתוב שם שלום"); stage.Card.Status("עובד על המסך…", true); stage.Ball.Body.Mood = Mood.Acting; await Task.Delay(700); Is("the bubble does not take the keyboard", Win.Foreground == front && front != IntPtr.Zero, Win.Title(Win.Foreground)); Shot("working");
    stage.Card.Answer("פנקס הרשימות פתוח, וכתבתי בו שלום. לשמור את הקובץ בשם מסוים?"); stage.Card.Status("", false); stage.Ball.Body.Mood = Mood.Speaking; await Task.Delay(500); Shot("answer");
    var c = stage.Card.Place; Is("the bubble is whole on the screen and beside the body", d.Contains(c) && !c.IntersectsWith(Gdi.Rectangle.Inflate(b, -30, -30)), c + " body " + b);
    using (var before = Grab(b)) Is("people who share the screen see Claudi", Warm(before) > 600, Warm(before) + " warm pixels"); var raw = stage.Hands.Eyes.Picture(d); File.WriteAllBytes(Path.Combine(shots, "own-eyes.jpg"), raw ?? []); await Task.Delay(300);
    if (raw != null) { using var s = new MemoryStream(raw); using var pic = new Gdi.Bitmap(s); var k = stage.Hands.Eyes.Shot!.Value.Scale; using var cut = pic.Clone(new((int)((b.X - d.X) / k), (int)((b.Y - d.Y) / k), (int)(b.Width / k) - 1, (int)(b.Height / k) - 1), Gdi.Imaging.PixelFormat.Format24bppRgb); Is("its own pictures are without it", Warm(cut) < 200, Warm(cut) + " warm pixels"); } else Is("its own pictures are without it", false, "no picture");
    using (var after = Grab(b)) Is("and it is back right after", Warm(after) > 600, Warm(after) + " warm pixels"); stage.Card.Close(false); stage.Ball.Body.Mood = Mood.Ready;
  }
  static Gdi.Bitmap Grab(Gdi.Rectangle r) { var b = new Gdi.Bitmap(r.Width, r.Height, Gdi.Imaging.PixelFormat.Format24bppRgb); using var g = Gdi.Graphics.FromImage(b); g.CopyFromScreen(r.Location, Gdi.Point.Empty, r.Size); return b; }
  static int Warm(Gdi.Bitmap b) { var n = 0; for (var y = 0; y < b.Height; y += 2) for (var x = 0; x < b.Width; x += 2) { var c = b.GetPixel(x, y); if (c.R > 150 && c.R > c.B + 60 && c.G < c.R - 40) n++; } return n; }

  async Task Hand() {
    // A new Windows may open a window of its own over the program just now (seen: the installer of WSL). It is their screen, so the program is brought back like a user would.
    if (Win.App(Win.Foreground).IndexOf("notepad", StringComparison.OrdinalIgnoreCase) < 0) { Console.WriteLine("in front was: " + Win.App(Win.Foreground) + " " + Win.Title(Win.Foreground)); await Do(S(("do", "open"), ("app", "notepad"))); }
    const string words = "שלום, זה קלודי. Hello 123"; var t = Stopwatch.StartNew(); var r = await Do(S(("do", "type"), ("text", words))); Is("typing arrives, in Hebrew too", Written().Contains(words), Written() + " | " + r.Text); Is("a step is quick", t.ElapsedMilliseconds < 4000, t.ElapsedMilliseconds + " ms");
    r = await Do(S(("do", "type"), ("text", "שורה חדשה"), ("clear", true))); Is("clear replaces what was there", Written().Trim() == "שורה חדשה", Written()); r = await Do(S(("do", "key"), ("keys", "ctrl+z"))); Is("keys work", Written().Trim() != "שורה חדשה", Written());
    var v = await Task.Run(() => stage.Hands.Eyes.Read()); Is("the window is read in numbered lines", v.Nodes.Count(n => n.Shown) >= 4 && v.Trouble == null, v.Nodes.Count + " " + stage.Hands.Eyes.Tell(v, true)); Is("Claudi does not read itself", v.App.IndexOf("claudi", StringComparison.OrdinalIgnoreCase) < 0, v.App);
    r = await stage.Agent.Tools.Call("look", Json.Parse("{\"image\":true}")); Is("look returns words and a picture", r.Text.Length > 40 && r.Picture?.Length > 3000, r.Text.Length + " " + r.Picture?.Length);
    var menu = v.Nodes.FirstOrDefault(n => n.Shown && n.On && (n.Name is "File" or "קובץ")); if (menu != null) { r = await Do(S(("do", "click"), ("text", menu.Name))); await Task.Delay(300); Shot("menu"); Is("a menu opens and is read", r.Text.Contains("Save") || r.Text.Contains("שמירה"), r.Text); await Do(S(("do", "key"), ("keys", "escape"))); await Do(S(("do", "key"), ("keys", "escape"))); } else Is("a menu opens and is read", false, "no File menu");
    r = await Do(S(("do", "click"), ("text", "no such button anywhere"))); Is("a missing thing is said, not guessed", r.Text.Contains("ERROR") || r.Bad || r.Text.IndexOf("not", StringComparison.OrdinalIgnoreCase) >= 0, r.Text);
    // the same work without the mouse: the pointer is put in a corner and has to be there at the end
    stage.Agent.Store.Set("pointer", "never"); var spot = new Gdi.Point(7, 9); void Park() => Win.MoveTo(spot.X, spot.Y); bool Kept() { var c = Win.Cursor; return Math.Abs(c.X - spot.X) < 3 && Math.Abs(c.Y - spot.Y) < 3; } Park();
    if (menu != null) { r = await Do(S(("do", "click"), ("text", menu.Name))); await Task.Delay(300); Shot("menu-still"); Is("without the mouse a menu opens too", r.Text.Contains("Save") || r.Text.Contains("שמירה"), r.Text); Is("and the pointer stayed", Kept(), Win.Cursor.ToString()); await Do(S(("do", "key"), ("keys", "escape"))); await Do(S(("do", "key"), ("keys", "escape"))); }
    var pad = (await Task.Run(() => stage.Hands.Eyes.Read())).Nodes.Where(n => n.Shown && n.Value != null).OrderByDescending(n => n.Box.Width * (long)n.Box.Height).FirstOrDefault();
    if (pad != null) { r = await Do(S(("do", "type"), ("id", pad.Id), ("text", "בלי עכבר"), ("clear", true))); Is("and writes in a place it chose", Written().Trim() == "בלי עכבר" && Kept(), Written() + " | " + Win.Cursor + " | " + r.Text); } else Is("a place to write in is seen", false);
    r = await Do(S(("do", "drag"), ("x", 300), ("y", 300))); Is("dragging is refused, with the reason", r.Text.Contains("תשתמש בעכבר") && Kept(), r.Text);
    var circle = stage.Hands.Wave(); var moved = await Until(() => !Kept(), 2); await circle; Is("the small demonstration moves the pointer and brings it back", moved && Kept(), moved + " " + Win.Cursor); stage.Agent.Store.Set("pointer", "smart");
    r = await Do(S(("do", "open"), ("app", "מחשבון"))); Is("an app opens by its Hebrew name, or says it is not here", r.Text.Length > 0, Win.App(Win.Front()) + " | " + r.Text); Shot("app");
  }
  string Written() { var v = stage.Hands.Eyes.Read(); return v.Nodes.Where(n => n.Value != null).OrderByDescending(n => n.Box.Width * (long)n.Box.Height).FirstOrDefault()?.Value ?? ""; }

  async Task Shell() {
    Task<Reply> Run(string c, bool sure = false) => stage.Agent.Tools.Call("shell", Json.Parse(Json.Write(new Dictionary<string, object?> { ["command"] = c, ["confirmed"] = sure })));
    var r = await Run("'שלום ' + (40+2); Get-Location"); Is("a command runs, Hebrew comes back whole", r.Text.Contains("שלום 42"), r.Text); r = await Run("cmd /c exit 3"); Is("a failed command says so", r.Bad || r.Text.Contains("3"), r.Text);
    var f = Path.Combine(folder, "קובץ לסל.txt"); File.WriteAllText(f, "x"); r = await Run("trash '" + f + "'"); Is("trash moves a file to the Recycle Bin", !File.Exists(f), r.Text);
    var t = Stopwatch.StartNew(); r = await stage.Agent.Tools.Call("shell", Json.Parse("{\"command\":\"Start-Sleep 3; 'done late'\",\"background\":true,\"title\":\"המתנה קצרה\"}")); Is("a background command returns at once", t.ElapsedMilliseconds < 2500, t.ElapsedMilliseconds + " ms " + r.Text); await Until(() => stage.Agent.Runs.Going.Count == 0, 12); Is("and ends", stage.Agent.Runs.Going.Count == 0);
  }

  async Task Keys() {
    Is("there is a key that opens Claudi", stage.Keys.Name.Length > 0, stage.Keys.Name); await Do(S(("do", "open"), ("app", "notepad"))); var front = Win.Foreground; string? said = null; stage.Card.Said += Heard; void Heard(string s) => said = s;
    int[] chord = stage.Keys.Name switch { "Ctrl+Alt+Space" => [0x11, 0x12, 0x20], "Ctrl+Shift+Space" => [0x11, 0x10, 0x20], _ => [0x11, 0x12, 0x4B] }; await Task.Run(() => Win.Chord(chord));
    Is("the key opens the line to write in", await Until(() => stage.Card.Writing && stage.Card.Box.IsKeyboardFocused, 4), "writing " + stage.Card.Writing + ", focus " + stage.Card.Box.IsKeyboardFocused); await Task.Run(() => Win.Letters("בדיקה 7")); await Until(() => stage.Card.Box.Text == "בדיקה 7", 2); Is("what is typed is in it", stage.Card.Box.Text == "בדיקה 7", stage.Card.Box.Text); Shot("writing");
    await Task.Run(() => Win.Chord([0x1B])); Is("Escape closes it", await Until(() => !stage.Card.Writing, 2)); Is("and the keyboard goes back to the program", await Until(() => Win.Foreground == front, 2), Win.Title(Win.Foreground));
    Is("the bubble leaves the face free", stage.Card.Place.Bottom <= stage.Ball.Place.Y + stage.Ball.Place.Height / 6, stage.Card.Place + " " + stage.Ball.Place); Is("the menu has what it needs", stage.Words.Contains("שיחה חדשה") && stage.Words.Contains("יציאה"), string.Join(" | ", stage.Words)); stage.ShowMenu(); await Task.Delay(500); Shot("tray"); await Task.Run(() => Win.Chord([0x1B])); stage.Card.Said -= Heard;
  }

  /// <summary>The settings window: every choice works at once, and what changed elsewhere is seen in it.</summary>
  async Task Panel() {
    var s = stage.Agent.Store; var had = s.Lines(true).Count; s.Set("pointer", "smart"); for (var i = 0; i < 7; i++) s.Shared.Add(What.Rules, "הנחיה לבדיקה " + (i + 1)); s.Shared.Add(What.Notes, "המסמכים נמצאים בתיקייה עבודה"); stage.Say("תפתח את ההגדרות של קלודי"); await Task.Delay(900);
    var w = stage.Panel; Is("asking for the settings opens them", w is { IsVisible: true }, "" + w); if (w == null) return; var d = System.Windows.Forms.Screen.FromHandle(new System.Windows.Interop.WindowInteropHelper(w).Handle).WorkingArea; var at = w.PointToScreen(new Point(0, 0)); Is("the window fits the screen", w.ActualHeight <= SystemParameters.WorkArea.Height && w.ActualWidth <= SystemParameters.WorkArea.Width, w.ActualWidth + "x" + w.ActualHeight + " in " + d + " " + at);
    List<T> All<T>() where T : DependencyObject { var l = new List<T>(); void Into(DependencyObject o) { for (var i = 0; i < VisualTreeHelper.GetChildrenCount(o); i++) { var c = VisualTreeHelper.GetChild(o, i); if (c is T t) l.Add(t); Into(c); } } Into(w!); return l; }
    string Name(DependencyObject o) => System.Windows.Automation.AutomationProperties.GetName(o) is { Length: > 0 } n ? n : (o as ContentControl)?.Content as string ?? ""; void Press(System.Windows.Controls.Primitives.ButtonBase b) => b.RaiseEvent(new RoutedEventArgs(System.Windows.Controls.Primitives.ButtonBase.ClickEvent, b));
    Shot("settings-1"); var mice = All<RadioButton>().Where(r => Pointer.All.Select(Pointer.Title).Contains(Name(r))).ToList(); Is("the mouse has its three choices", string.Join("|", mice.Select(Name)) == string.Join("|", Pointer.All.Select(Pointer.Title)) && mice[0].IsChecked == true, string.Join("|", mice.Select(Name)));
    Press(mice[1]); Is("a choice works at once", Pointer.Of(s) == Mice.Show && mice[1].IsChecked == true && mice[0].IsChecked != true); Pointer.Set(s, Mice.Never); Is("what was said elsewhere is seen here", await Until(() => mice[2].IsChecked == true, 3)); s.Set("pointer", "smart");
    var before = Win.Cursor; var demo = All<Button>().First(b => Name(b).StartsWith("הדגמה")); Press(demo); Is("the demonstration moves the mouse", await Until(() => Win.Cursor != before, 3)); Is("and the window stays", await Until(() => demo.IsEnabled, 8) && w.WindowState == WindowState.Normal, "" + w.WindowState);
    Is("nothing here is without a name", All<Control>().Where(c => c.IsVisible && c is (Button or CheckBox or RadioButton or TextBox)).All(c => Name(c).Length > 0)); Is("everything is big enough to press", All<Button>().Where(b => b.IsVisible).All(b => b.ActualHeight >= 44), string.Join(",", All<Button>().Select(b => Name(b) + " " + b.ActualHeight).Take(4)));
    var scroll = All<ScrollViewer>().First(); var gone = All<Button>().First(b => Name(b) == "למחוק: הנחיה לבדיקה 2"); Press(gone); await Task.Delay(200); Is("one line is deleted", !s.Lines(true).Contains("הנחיה לבדיקה 2") && s.Lines(true).Count == had + 6, string.Join("|", s.Lines(true)));
    var box = All<TextBox>().First(b => Name(b) == "הנחיה חדשה"); box.Text = "לענות בקצרה"; Press(All<Button>().First(b => Name(b) == "להוסיף הנחיה")); Is("a line is added", s.Lines(true).Contains("לענות בקצרה") && box.Text == ""); Press(All<Button>().First(b => Name(b).StartsWith("להציג את כל"))); await Task.Delay(300); Is("and all of them can be seen", All<Button>().Any(b => Name(b) == "למחוק: לענות בקצרה"));
    for (var i = 2; i < 9 && scroll.VerticalOffset < scroll.ScrollableHeight - 1; i++) { scroll.ScrollToVerticalOffset(scroll.VerticalOffset + scroll.ViewportHeight * 0.9); await Task.Delay(250); Shot("settings-" + i); }
    var r = await Do(S(("do", "wait"), ("seconds", 0.2))); Is("while Claudi works the window goes aside", await Until(() => w.WindowState == WindowState.Minimized, 3), w.WindowState + " " + r.Text); stage.Settings(); Is("asked again, it is the same window", stage.Panel == w && await Until(() => w.WindowState == WindowState.Normal, 2)); w.Close(); Is("and it closes", stage.Panel == null);
    foreach (var l in s.Lines(true).Skip(had).ToList()) s.Drop(true, l); s.Drop(false, "המסמכים נמצאים בתיקייה עבודה"); stage.Card.Close(true); await Task.Delay(300);
  }

  /// <summary>The whole way: the installation, a request, the hands, the answer. The model is a stand-in, so nobody's account is used.</summary>
  async Task Claude() {
    var had = Brain.Installed() != null; stage.Alone = true; stage.Agent.Start();
    if (!had) {
      bool Going() => stage.Card.Doing.StartsWith("מתקין את Claude Code"); Is("without Claude Code it is installed at once, and nobody is asked", await Until(Going, 8) && stage.Card.Buttons.Count == 0, stage.Card.Doing + string.Join(" | ", stage.Card.Buttons)); await Task.Delay(300); Is("and it says what is going on", stage.Card.Shown.Contains("אני מתקין אותה עכשיו"), stage.Card.Shown); Shot("missing");
      stage.Halt(); Is("stopped, there is a button", await Until(() => stage.Card.Buttons.Contains("להתקין את Claude Code"), 8) && stage.Card.Shown.Contains("הופסקה"), stage.Card.Shown); Shot("missing-stopped"); stage.Agent.Redial(); await Task.Delay(700); Is("and it does not begin again by itself", !Going() && Brain.Installed() == null);
      stage.Card.Press("להתקין את Claude Code"); Is("the button installs", await Until(Going, 4) && await Until(() => Brain.Installed() != null, 200)); if (!await Until(() => !Going(), 60)) return; await Until(() => stage.Card.Buttons.Count > 0, 30); Shot("missing-came"); stage.Card.Offer(); stage.Agent.Redial();
    }
    await Task.Run(() => { foreach (var p in Process.GetProcessesByName("notepad")) try { p.Kill(); } catch (Exception e) when (e is InvalidOperationException or System.ComponentModel.Win32Exception) { } }); await Task.Delay(800);
    var t = Stopwatch.StartNew(); stage.Say("תפתח את פנקס הרשימות ותכתוב בו שלום מקלודי"); Is("it starts to work", await Until(() => stage.Busy, 10)); await Task.Delay(900); Shot("thinking"); var done = await Until(() => !stage.Busy, 90); Shot("done");
    Is("it finishes and says so", done && stage.Card.Shown.Contains("כתבתי"), t.ElapsedMilliseconds + " ms, " + stage.Card.Shown); var w = await Task.Run(Written); Is("Notepad has the words", w.Contains("שלום מקלודי"), w);
    t.Restart(); stage.Say("עוד פעם"); await Until(() => stage.Busy, 5); await Until(() => !stage.Busy, 60); Is("a second request is quicker than starting again", t.ElapsedMilliseconds < 30_000, t.ElapsedMilliseconds + " ms, " + stage.Card.Shown);
  }
}
