// Kit: the user's connected services in the window: one card on the first page, and a page of its own where they are connected, switched off and removed.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;

namespace Claudi;

public sealed partial class Stage {
  Links hub = null!; Linking kit = null!;
  internal Links Hub => hub;

  /// <summary>Keys are kept encrypted for this Windows user. What was connected before is here at once, before anything goes to the network.</summary>
  static Links Services(string folder) => new Links(folder, new LinkKeys(Path.Combine(folder, "links-keys"), b => ProtectedData.Protect(b, null, DataProtectionScope.CurrentUser), b => ProtectedData.Unprotect(b, null, DataProtectionScope.CurrentUser))).Load();
  void Equip(string home) {
    hub = Agent.Hub; kit = new(hub, home); hub.Visit = u => On(() => { try { Browse(u.AbsoluteUri); } catch (Exception e) { Log.Write("browser: " + e.Message); } });
    hub.Changed += () => On(() => options?.Fresh()); kit.Changed += () => On(() => options?.Fresh()); kit.Joined += () => On(Connect);
    Agent.Tools.Small = Smaller; Agent.Tools.Wanted += () => On(Connect);
    Agent.Tools.Away += n => On(() => { if (busy) Card.Status(n.Length > 0 ? "עובד ברקע: \u2068" + n + "\u2069" : "חושב…", true); });
  }
  /// <summary>The settings, open at the services.</summary>
  public void Connect() { Settings(); options?.Turn(true); }

  /// <summary>A picture that a service sent, small enough for Claude. What is no picture is not passed on.</summary>
  internal static byte[]? Smaller(byte[] from) {
    try {
      using var s = new MemoryStream(from); using var full = System.Drawing.Image.FromStream(s); var k = Math.Max(1, Math.Max(full.Width, full.Height) / 1400.0); if ((long)full.Width * full.Height > 60_000_000) return null;
      using var small = new Bitmap(Math.Max(1, (int)(full.Width / k)), Math.Max(1, (int)(full.Height / k)), PixelFormat.Format24bppRgb);
      using (var g = Graphics.FromImage(small)) { g.Clear(Color.White); g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.DrawImage(full, 0, 0, small.Width, small.Height); }
      using var m = new MemoryStream(); using var q = new EncoderParameters(1); q.Param[0] = new(System.Drawing.Imaging.Encoder.Quality, 82L); small.Save(m, ImageCodecInfo.GetImageEncoders().First(c => c.FormatID == ImageFormat.Jpeg.Guid), q); return m.ToArray();
    } catch (Exception e) { Log.Write("picture: " + e.GetType().Name); return null; }
  }

  sealed partial class Options {
    readonly StackPanel tools = new() { Margin = new(22, 18, 22, 22) }; StackPanel into = null!; ScrollViewer view = null!; Button enter = null!, back = null!; double left; string? dropping;

    static async void Do(Task t) { try { await t; } catch (Exception e) { Log.Write("tools: " + e.GetType().Name + " " + e.Message); } }
    /// <summary>To the page of the services and back, each where it was left.</summary>
    internal void Turn(bool on) {
      if (view.Content == tools == on) return; if (on) left = view.VerticalOffset; else dropping = null; view.Content = on ? tools : page; view.UpdateLayout(); view.ScrollToVerticalOffset(on ? 0 : left); Fresh(); (on ? back : enter).Focus();
    }
    void Kit() {
      var b = Block("הכלים שלך", "יומן, משימות ושירותים שקלודי עובד איתם ישירות ברקע, בלי לפתוח מסך ובלי לתפוס את העכבר."); var note = Words("", 15.5, Look.Ink); b.Children.Add(note); fresh.Add(() => Put(note, Linking.Note(at.hub)));
      enter = Look.Button("חיבור כלים", false, () => Turn(true)); b.Children.Add(Row(enter));
    }
    static TextBox Line(string name, bool ltr) { var t = new TextBox { Padding = new(12, 10, 12, 10), MinHeight = 44, FontSize = 15.5, VerticalContentAlignment = VerticalAlignment.Center, FlowDirection = ltr ? FlowDirection.LeftToRight : FlowDirection.RightToLeft }; AutomationProperties.SetName(t, name); t.SetResourceReference(FrameworkElement.StyleProperty, "Field"); return t; }
    static DockPanel Beside(UIElement main, Button go) { go.VerticalAlignment = VerticalAlignment.Center; DockPanel.SetDock(go, Dock.Right); var d = new DockPanel { Margin = new(0, 0, 0, 10) }; d.Children.Add(go); d.Children.Add(main); return d; }
    static StackPanel Pair(string title, string why) { var t = Two(title, why); t.Margin = new(0, 0, 12, 0); t.VerticalAlignment = VerticalAlignment.Center; return t; }
    /// <summary>The border around a part, to hide it whole.</summary>
    static UIElement Frame(StackPanel inner) => (UIElement)inner.Parent;

    void Services() {
      var k = at.kit; var hub = at.hub; into = tools; back = Look.Button("חזרה להגדרות", false, () => Turn(false)); var top = Row(back); top.Margin = new(0, 0, 0, 14); tools.Children.Add(top);
      Block("הכלים שלך", "קלודי עובד עם מה שמחובר כאן ישירות וברקע. המפתחות נשמרים מוצפנים במחשב הזה. קלוד לא רואה אותם, והם לא עוברים לחשבון.");

      // What is going on now: one thing at a time
      var now = Block("חיבור"); var frame = Frame(now); var word = Words("", 15.5, Look.Ink); AutomationProperties.SetLiveSetting(word, AutomationLiveSetting.Polite); now.Children.Add(word); var stop = Row(Look.Button("ביטול", false, k.Stop)); now.Children.Add(stop);
      var ask = new StackPanel(); var who = Words("", 16, Look.Ink, 4); ask.Children.Add(who); ask.Children.Add(Words("יוצרים אותו בדרך כלל באתר של השירות, בהגדרות, תחת \u2066API\u2069.", 14, Look.Dim, 8)); var key = new PasswordBox { Padding = new(12, 10, 12, 10), MinHeight = 44, FontSize = 15.5, FlowDirection = FlowDirection.LeftToRight, VerticalContentAlignment = VerticalAlignment.Center }; AutomationProperties.SetName(key, "מפתח גישה");
      void Open() { var t = key.Password; if (t.Trim().Length == 0) { key.Focus(); return; } key.Clear(); Do(k.Unlock(t)); } key.KeyDown += (_, e) => { if (e.Key == Key.Enter) { e.Handled = true; Open(); } }; ask.Children.Add(key); ask.Children.Add(Row(Look.Button("חיבור", true, Open), Look.Button("ביטול", false, () => { key.Clear(); k.Close(); }))); now.Children.Add(ask);
      var run = new StackPanel(); var what = Words("", 16, Look.Ink, 4); run.Children.Add(what); var line = Words("", 14.5, Look.Dim, 8); line.FlowDirection = FlowDirection.LeftToRight; run.Children.Add(line); run.Children.Add(Words("יש לה גישה לקבצים שלך. מחברים רק תוכנה ממקור שסומכים עליו.", 14.5, Look.Ink)); run.Children.Add(Row(Look.Button("הפעלה וחיבור", true, () => Do(k.Begin())), Look.Button("ביטול", false, k.Close))); now.Children.Add(run);
      var seen = "";
      fresh.Add(() => {
        var going = k.Busy.Length > 0; Put(word, going ? "מחבר את \u2068" + k.Busy + "\u2069. אם נפתח דפדפן, ממשיכים בו." : k.Word); Show(stop, going); Show(ask, !going && k.Wants != null); Show(run, !going && k.Draft != null);
        if (k.Wants != null) Put(who, "\u2068" + k.Wants.Name + "\u2069 מבקש מפתח גישה"); if (k.Draft != null) { Put(what, "\u2068" + k.Draft.Link.Name + "\u2069 הוא תוכנה שתרוץ במחשב הזה"); Put(line, string.Join(" ", k.Draft.Link.Run)); }
        var s = going ? "busy" + k.Busy : k.Wants != null ? "key" + k.Wants.Name : k.Draft != null ? "run" + k.Draft.Link.Name : k.Word; Show(frame, s.Length > 0); if (s != seen) { seen = s; if (s.Length > 0 && view.Content == tools) view.ScrollToTop(); }
      });

      // What is connected
      var mine = Block("מחוברים"); var have = new StackPanel(); mine.Children.Add(have); string? shown = null;
      void Draw() {
        var all = hub.All; var sign = dropping + "\n" + string.Join("\n", all.Select(x => x.Id + x.Name + x.On + Linking.Say(x, hub.State(x.Id), hub.Tools(x.Id).Count))); if (sign == shown) return; shown = sign; Show(Frame(mine), all.Count > 0); have.Children.Clear();
        foreach (var x in all) {
          if (dropping == x.Id) { have.Children.Add(Sure("להסיר את \u2068" + x.Name + "\u2069? המפתח שלו יימחק מהמחשב הזה.", "להסיר", () => { dropping = null; hub.Drop(x.Id); Draw(); }, () => { dropping = null; Draw(); })); continue; }
          var s = hub.State(x.Id); var c = new CheckBox { Content = Two(x.Name, Linking.Say(x, s, hub.Tools(x.Id).Count)), IsChecked = x.On, VerticalAlignment = VerticalAlignment.Center }; AutomationProperties.SetName(c, x.Name); AutomationProperties.SetHelpText(c, Linking.Say(x, s, hub.Tools(x.Id).Count)); c.Click += (_, _) => { hub.Turn(x.Id, !x.On); Draw(); };
          var no = Look.Button("הסרה", false, () => { dropping = x.Id; Draw(); }); AutomationProperties.SetName(no, "הסרה: " + x.Name); var row = Beside(c, no); have.Children.Add(row);
          if (x.On && s.Step == LinkStep.Trouble) { var again = Look.Button("חיבור מחדש", false, () => Do(k.Again(x))); AutomationProperties.SetName(again, "חיבור מחדש: " + x.Name); again.Margin = new(0, 0, 10, 0); DockPanel.SetDock(again, Dock.Right); again.VerticalAlignment = VerticalAlignment.Center; row.Children.Insert(1, again); }
        }
      }
      fresh.Add(Draw);

      // One press
      var easy = Block("חיבור בלחיצה", "הכניסה נעשית בדפדפן, בחשבון שלך בשירות."); var offers = new List<(Linking.Offer Offer, UIElement Row, Button Go)>();
      foreach (var o in Linking.Ready) { var go = Look.Button("חיבור", false, () => Do(k.Reach(o.Url, o.Name))); AutomationProperties.SetName(go, "חיבור: " + o.Name); var row = Beside(Pair(o.Name, o.About), go); easy.Children.Add(row); offers.Add((o, row, go)); }
      fresh.Add(() => { var all = hub.All; var left = 0; foreach (var (o, row, go) in offers) { var on = !all.Any(x => x.Url == o.Url); if (on) left++; Show(row, on); go.IsEnabled = k.Busy.Length == 0; } Show(Frame(easy), left > 0); });

      // Anything else
      var other = Block("כל שירות אחר", "מדביקים כתובת, או את הקטע שהשירות נותן להעתקה. קלודי בודק לבד מה זה ואיך מתחברים."); var box = Line("כתובת או קטע להדבקה", true); box.AcceptsReturn = false; box.MaxLength = 20000; other.Children.Add(box);
      void Try() { if (box.Text.Trim().Length == 0) { box.Focus(); return; } var t = box.Text; Do(k.Look(t)); } box.KeyDown += (_, e) => { if (e.Key == Key.Enter) { e.Handled = true; Try(); } };
      var check = Look.Button("בדיקה וחיבור", false, Try); other.Children.Add(Row(check)); var many = 0; fresh.Add(() => { check.IsEnabled = k.Busy.Length == 0; if (hub.All.Count > many && k.Busy.Length == 0) box.Clear(); many = hub.All.Count; });

      // What other programs here already use
      var near = Block("כבר מחובר לתוכנה אחרת במחשב", "קלודי יכול לחפש חיבורים שהוגדרו ב-\u2066Claude Code\u2069, ב-\u2066Claude\u2069, ב-\u2066Cursor\u2069 ובתוכנות דומות, ולהציע אותם. מחובר רק מה שבוחרים."); var found = new StackPanel(); near.Children.Add(found); var none = Words("לא נמצא חיבור חדש.", 15.5, Look.Ink); near.Children.Add(none); near.Children.Add(Row(Look.Button("חיפוש במחשב הזה", false, () => Do(k.Search()))));
      IReadOnlyList<LinkDraft>? last = null;
      fresh.Add(() => {
        Show(none, k.Here is { Count: 0 }); if (ReferenceEquals(last, k.Here)) return; last = k.Here; found.Children.Clear();
        foreach (var d in k.Here ?? []) { var go = Look.Button("חיבור", false, () => Do(k.Take(d))); AutomationProperties.SetName(go, "חיבור: " + d.Link.Name); found.Children.Add(Beside(Pair(d.Link.Name.Length > 0 ? d.Link.Name : "שירות", d.Link.Kind == LinkKind.Local ? "תוכנה במחשב" : Ltr(d.Link.Url)), go)); }
      });
      into = page;
    }
  }
}
