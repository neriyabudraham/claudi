// Options: the settings, in one window. Every choice works at once, and each second the window shows what is true now.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Claudi;

public sealed partial class Stage {
  Options? options;
  /// <summary>One window at most: asked for again, it comes to the front.</summary>
  public void Settings() {
    if (options == null) { options = new(this); options.Closed += (_, _) => { options = null; Win.Mine = [Ball.Handle, Card.Handle]; }; options.Show(); }
    options.Up();
  }
  public Window? Panel => options;

  sealed partial class Options : Window {
    readonly Stage at; readonly StackPanel page = new() { Margin = new(22, 18, 22, 22) }; readonly List<Action> fresh = []; readonly DispatcherTimer each = new() { Interval = TimeSpan.FromSeconds(1) };
    bool? inside; bool asking, demo; DateTime asked; const int Few = 6;

    public Options(Stage stage) {
      at = stage; Title = "קלודי, הגדרות"; FlowDirection = FlowDirection.RightToLeft; Background = Look.Floor; Foreground = Look.Ink; FontFamily = Look.Font(at.store.Folder); FontSize = 15.5; UseLayoutRounding = true;
      var room = SystemParameters.WorkArea; Width = Math.Min(580, room.Width - 20); Height = Math.Min(760, room.Height - 30); MinWidth = 340; MinHeight = 320; WindowStartupLocation = WindowStartupLocation.CenterScreen;
      using (var s = typeof(Stage).Assembly.GetManifestResourceStream("claudi.ico")) if (s != null) Icon = BitmapFrame.Create(s, BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
      into = page; Thinks(); Account(); Mouse(); if (at.Sound.Can) Voices(); Kit(); Services(); Lines(true); Lines(false); Past(); Mine(); Program(); Foot();
      Content = view = new ScrollViewer { Content = page, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, Focusable = false };
      SourceInitialized += (_, _) => { var h = new WindowInteropHelper(this).Handle; Win.Dark(h); Win.Mine = [at.Ball.Handle, at.Card.Handle, h]; };
      // While Claudi works on the screen this window is not in its way.
      void Aside(bool on) => Dispatcher.BeginInvoke(() => { if (on && !demo) WindowState = WindowState.Minimized; }); at.Hands.Using += Aside;
      each.Tick += (_, _) => { if (IsVisible && WindowState != WindowState.Minimized) Fresh(); }; each.Start(); Activated += (_, _) => { Who(); at.Meet(); Fresh(); }; Closed += (_, _) => { each.Stop(); at.Hands.Using -= Aside; };
      PreviewKeyDown += (_, e) => { if (e.Key == Key.Escape) { e.Handled = true; if (view.Content == tools) Turn(false); else Close(); } }; Fresh();
    }
    public void Up() { if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal; Activate(); }
    internal void Fresh() { foreach (var f in fresh.ToArray()) f(); }

    // ---- the parts
    static TextBlock Words(string s, double size, Brush color, double under = 0, bool bold = false) => new() { Text = s, FontSize = size, Foreground = color, TextWrapping = TextWrapping.Wrap, Margin = new(0, 0, 0, under), FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal };
    StackPanel Block(string title, string? line = null) {
      var inner = new StackPanel(); var t = Words(title, 18, Look.Ink, line == null ? 10 : 2, true); inner.Children.Add(t); if (line != null) inner.Children.Add(Words(line, 15, Look.Dim, 10));
      into.Children.Add(new Border { Background = Look.Weak, CornerRadius = new(16), Padding = new(18, 15, 18, 16), Margin = new(0, 0, 0, 14), Child = inner }); return inner;
    }
    static StackPanel Row(params Button[] all) { var r = new StackPanel { Orientation = Orientation.Horizontal, Margin = new(0, 8, 0, 0) }; foreach (var b in all) { b.Margin = new(0, 0, 10, 0); r.Children.Add(b); } return r; }
    static StackPanel Two(string title, string why) { var s = new StackPanel(); s.Children.Add(Words(title, 16, Look.Ink)); if (why.Length > 0) s.Children.Add(Words(why, 14, Look.Dim)); return s; }
    RadioButton Choice(string group, string title, string why, Func<bool> now, Action go) {
      var r = new RadioButton { GroupName = group, Content = Two(title, why), IsChecked = now() }; AutomationProperties.SetName(r, title); if (why.Length > 0) AutomationProperties.SetHelpText(r, why);
      r.Click += (_, _) => { if (!now()) go(); Fresh(); }; fresh.Add(() => { if (r.IsChecked != now()) r.IsChecked = now(); }); return r;
    }
    /// <summary>Shows what is true, not what was pressed: hearing that still has to be downloaded stays off until it is here.</summary>
    CheckBox Switch(string title, string why, Func<bool> now, Action<bool> go) {
      var c = new CheckBox { Content = Two(title, why), IsChecked = now() }; AutomationProperties.SetName(c, title); if (why.Length > 0) AutomationProperties.SetHelpText(c, why);
      c.Click += (_, _) => { go(!now()); Fresh(); }; fresh.Add(() => { if (c.IsChecked != now()) c.IsChecked = now(); }); return c;
    }

    // ---- the mouse and the keyboard
    void Mouse() {
      var b = Block("עכבר ומקלדת", "קלודי יכול להזיז את העכבר, ללחוץ ולהקליד.");
      foreach (var m in Pointer.All) b.Children.Add(Choice("mouse", Pointer.Title(m), Pointer.Why(m), () => Pointer.Of(at.store) == m, () => Pointer.Set(at.store, m)));
      Button show = null!; show = Look.Button("הדגמה", false, async () => { if (demo || at.busy) return; demo = true; show.IsEnabled = false; try { await at.Hands.Wave(); } finally { demo = false; show.IsEnabled = true; } });
      AutomationProperties.SetName(show, "הדגמה: להזיז עכשיו את העכבר"); b.Children.Add(Row(show));
      var stop = at.Keys.Name.Length > 0 ? "עוצרים אותו בכל רגע עם \u2066" + at.Keys.Name + "\u2069. " : ""; b.Children.Add(Words(stop + "אפשר גם לומר או לכתוב ״תשתמש בעכבר״ או ״אל תיגע בעכבר״. בתוכנה שרצה כמנהל המחשב Windows לא נותן לו ללחוץ.", 14, Look.Dim, 0)); ((FrameworkElement)b.Children[b.Children.Count - 1]).Margin = new(0, 12, 0, 0);
    }

    // ---- hearing and speaking
    void Voices() {
      var b = Block("שמיעה וקול");
      b.Children.Add(Switch("להקשיב ל״היי קלודי״", "ההקשבה נעשית במחשב עצמו, והקול לא יוצא ממנו.", () => at.Sound.Hears, on => { if (on) { at.Open(); at.Hear(true); } else at.Sound.Listen(false); }));
      var state = Words("", 14, Look.Coral, 4); var open = Row(Look.Button("להגדרות המיקרופון", false, Microphone)); b.Children.Add(state); b.Children.Add(open);
      fresh.Add(() => { var s = !at.Sound.Hears ? "" : at.Sound.State == Ear.Blocked ? "Windows חוסם את המיקרופון." : at.Sound.State == Ear.NoMicrophone ? "אין מיקרופון מחובר." : ""; Put(state, s); open.Visibility = at.Sound.Hears && at.Sound.State == Ear.Blocked ? Visibility.Visible : Visibility.Collapsed; });
      b.Children.Add(Switch("לענות בקול", "", () => at.Sound.Speaks, on => { at.Open(); at.Voice(on); }));
    }
    static void Put(TextBlock t, string s) { if (t.Text != s) t.Text = s; t.Visibility = s.Length > 0 ? Visibility.Visible : Visibility.Collapsed; }

    // ---- what to hold to, and what is remembered
    void Lines(bool rule) {
      var b = rule ? Block("הנחיות", "איך לעבוד. קלודי פועל לפיהן תמיד.") : Block("זיכרון", "מה שקלודי יודע. הוא גם מוסיף לכאן בעצמו כשמבקשים ממנו לזכור.");
      var list = new StackPanel(); b.Children.Add(list); var whole = false; string? shown = null; var note = Words("", 14.5, Look.Coral); note.Margin = new(0, 6, 0, 0); note.Visibility = Visibility.Collapsed; AutomationProperties.SetLiveSetting(note, AutomationLiveSetting.Polite); void Say(string x) => Put(note, x);
      void Draw() {
        var all = at.store.Lines(rule); var now = whole + "\n" + string.Join("\n", all); if (now == shown) return; shown = now; list.Children.Clear();
        foreach (var line in whole ? all : all.Take(Few)) {
          var x = Look.Button("למחוק", false, () => { at.store.Drop(rule, line); Say(""); Draw(); }); AutomationProperties.SetName(x, "למחוק: " + line); x.VerticalAlignment = VerticalAlignment.Center; DockPanel.SetDock(x, Dock.Right);
          var t = Words(line, 15.5, Look.Ink); t.VerticalAlignment = VerticalAlignment.Center; t.Margin = new(0, 0, 12, 0); var row = new DockPanel { Margin = new(0, 0, 0, 8) }; row.Children.Add(x); row.Children.Add(t); list.Children.Add(row);
        }
        if (all.Count > Few) list.Children.Add(Row(Look.Button(whole ? "להציג פחות" : "להציג את כל " + all.Count, false, () => { whole = !whole; Draw(); })));
      }
      fresh.Add(Draw); var box = new TextBox { MaxLength = Shared.Long(rule ? What.Rules : What.Notes), Padding = new(12, 10, 12, 10), MinHeight = 44, FontSize = 15.5, VerticalContentAlignment = VerticalAlignment.Center }; AutomationProperties.SetName(box, rule ? "הנחיה חדשה" : "דבר חדש לזכור"); box.SetResourceReference(FrameworkElement.StyleProperty, "Field");
      var hint = Words(rule ? "הנחיה חדשה" : "משהו שכדאי לזכור", 15.5, Look.Dim); hint.IsHitTestVisible = false; hint.Margin = new(14, 0, 14, 0); hint.VerticalAlignment = VerticalAlignment.Center; box.TextChanged += (_, _) => hint.Visibility = box.Text.Length > 0 ? Visibility.Hidden : Visibility.Visible;
      void Add() { if (box.Text.Trim().Length == 0) { box.Focus(); return; } var r = at.store.Shared.Add(rule ? What.Rules : What.Notes, box.Text); if (r is Added.Saved or Added.Known) box.Clear(); Say(r == Added.Known ? "זה כבר רשום." : r == Added.Full ? "יש כאן מקום ל-" + Shared.Most(rule ? What.Rules : What.Notes) + " שורות. כדי להוסיף צריך למחוק אחת." : ""); Draw(); box.Focus(); }
      box.PreviewKeyDown += (_, e) => { if (e.Key == Key.Enter) { e.Handled = true; Add(); } }; var over = new Grid(); over.Children.Add(box); over.Children.Add(hint);
      var frame = new Border { CornerRadius = new(12), BorderThickness = new(2), BorderBrush = Look.Edge, Child = over }; box.GotKeyboardFocus += (_, _) => frame.BorderBrush = Look.Ink; box.LostKeyboardFocus += (_, _) => frame.BorderBrush = Look.Edge;
      var add = Look.Button("להוסיף", false, Add); AutomationProperties.SetName(add, rule ? "להוסיף הנחיה" : "להוסיף לזיכרון"); add.Margin = new(10, 0, 0, 0); DockPanel.SetDock(add, Dock.Right); var line = new DockPanel { Margin = new(0, 4, 0, 0) }; line.Children.Add(add); line.Children.Add(frame); b.Children.Add(line); b.Children.Add(note);
    }

    // ---- Claude
    void Account() {
      var b = account = Block("חשבון Claude"); var state = Words("", 15.5, Look.Ink); b.Children.Add(state); Button go = null!; go = Look.Button("", false, () => { at.Open(); if (Brain.Installed() == null) at.Install(); else at.SignIn(); asked = default; }); b.Children.Add(Row(go));
      fresh.Add(() => {
        var here = Brain.Installed() != null; Put(state, !here ? "Claude Code עוד לא מותקן. דרכו קלודי מתחבר לחשבון." : inside == null ? "בודק…" : inside == true ? "מחובר." : "לא מחובר."); var word = !here ? "להתקין את Claude Code" : inside == true ? "להחליף חשבון" : "להיכנס לחשבון Claude";
        if (go.Content as string != word) go.Content = word; go.IsEnabled = !at.setting;
      });
      var models = Words("מודל", 16, Look.Ink, 0, true); models.Margin = new(0, 16, 0, 4); b.Children.Add(models);
      foreach (var m in Models) b.Children.Add(Choice("model", m.Name, "", () => at.store.Text("model", Models[0].Id) == m.Id, () => { at.store.Set("model", m.Id); at.Agent.Redial(); }));
    }
    async void Who() {
      if (asking || (DateTime.UtcNow - asked).TotalSeconds < 15) return; asking = true; asked = DateTime.UtcNow;
      try { inside = await Task.Run(() => Setup.In()); } catch (Exception e) { Log.Write("account: " + e.Message); } finally { asking = false; } Fresh();
    }

    // ---- the program itself
    void Program() {
      var b = Block("קלודי במחשב"); b.Children.Add(Switch("להפעיל עם Windows", "", () => Boots, Boot));
      var state = Words("", 15.5, Look.Ink); state.Margin = new(0, 10, 0, 0); b.Children.Add(state);
      if (!Home.Renews) { Put(state, "גרסה " + N(About.Version) + ". העותק הזה לא מותקן במחשב, ולכן הוא לא מתעדכן לבד."); return; }
      var look = Look.Button("לבדוק עכשיו", false, () => { at.Open(); at.Seek(true); }); var go = Look.Button("לעדכן עכשיו", true, () => { at.Open(); at.Go(); }); b.Children.Add(Row(go, look));
      fresh.Add(() => { var n = at.news; Put(state, n == null ? "גרסה " + N(About.Version) + "." : "גרסה " + N(About.Version) + ". יש גרסה חדשה, " + N(n.Version) + "."); go.Visibility = n == null ? Visibility.Collapsed : Visibility.Visible; look.Visibility = n == null ? Visibility.Visible : Visibility.Collapsed; });
      var daily = Switch("לבדוק פעם ביום אם יש גרסה חדשה", "", () => at.store.Yes("daily", true), on => at.store.Set("daily", on)); daily.Margin = new(0, 8, 0, 0); b.Children.Add(daily);
      b.Children.Add(Switch("להתעדכן לבד", "רק כשאין עבודה פתוחה.", () => at.store.Yes("alone"), on => at.store.Set("alone", on)));
    }

    void Foot() {
      var row = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Center };
      foreach (var (name, to) in new[] { ("נבנה בבוטומט", "https://botomat.co.il/?utm_source=claudi&utm_medium=windows"), ("פרטיות", "https://claudi.botomat.co.il/privacy"), ("נגישות", "https://claudi.botomat.co.il/accessibility") }) {
        var l = Look.Button(name, false, () => { try { Process.Start(new ProcessStartInfo(to) { UseShellExecute = true })?.Dispose(); } catch (Exception e) { Log.Write("link: " + e.Message); } }); l.Background = Brushes.Transparent; l.Foreground = Look.Dim; l.Padding = new(10, 0, 10, 0); row.Children.Add(l);
      }
      page.Children.Add(row); var free = Words("פרויקט עצמאי, לא קשור ל-Anthropic ולא מאושר על ידה.", 13.5, Look.Dim); free.TextAlignment = TextAlignment.Center; page.Children.Add(free);
    }
  }
}
