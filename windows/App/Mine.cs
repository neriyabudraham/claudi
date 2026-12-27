// What is the user's own: the account that joins their computers, and the history of what was asked. The window's cards, and the way back from the browser.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Threading;
using Microsoft.Win32;

namespace Claudi;

/// <summary>The browser ends a sign-in by opening claudi://linked. Windows starts the program with it, and that start hands it to the Claudi that is already running.</summary>
static class OwnLink {
  const string Scheme = @"Software\Classes\claudi"; [DllImport("user32.dll")] static extern bool AllowSetForegroundWindow(int pid);
  /// <summary>Opens Claudi quietly, for the Claude app. When it is already open nothing happens, so a page can do nothing with it.</summary>
  public const string Waking = "claudi://wake"; public static bool Wake(string? link) => link?.TrimEnd('/') == Waking;
  static string At(string folder) => Path.Combine(folder, "link");
  public static void Register() {
    try {
      using var k = Registry.CurrentUser.CreateSubKey(Scheme); k.SetValue("", "URL:Claudi"); k.SetValue("URL Protocol", ""); using var c = k.CreateSubKey(@"shell\open\command"); c.SetValue("", "\"" + typeof(Link).Assembly.Location + "\" --link \"%1\"");
    } catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.Security.SecurityException) { Log.Write("link: " + e.Message); }
  }
  public static void Unregister() { try { Registry.CurrentUser.DeleteSubKeyTree(Scheme, false); } catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.Security.SecurityException) { Log.Write("link: " + e.Message); } }
  public static void Hand(string folder, string? link) { AllowSetForegroundWindow(-1); if (Account.Is(link)) try { Store.Put(At(folder), link!); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("link: " + e.Message); } }
  public static string? Take(string folder) {
    try { if (!File.Exists(At(folder))) return null; var s = File.ReadAllText(At(folder)); File.Delete(At(folder)); return Account.Is(s) ? s : null; } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("link: " + e.Message); return null; }
  }
}

public sealed partial class Stage {
  Account me = null!; string told = ""; DateTime met; DispatcherTimer? round;
  /// <summary>How a page is opened in the user's browser. The checks look at the address instead.</summary>
  public Action<string> Browse = to => Process.Start(new ProcessStartInfo(to) { UseShellExecute = true })?.Dispose();

  void Belong(string folder, HttpMessageHandler? by) {
    me = new(folder, b => ProtectedData.Protect(b, null, DataProtectionScope.CurrentUser), b => ProtectedData.Unprotect(b, null, DataProtectionScope.CurrentUser), by: by);
    var s = store.Shared; s.Wire = me.Wire; s.Left += me.Forget; if (s.Joined && !me.Has) s.Out(Account.Again); s.Changed += () => On(() => options?.Fresh());
    round = new() { Interval = TimeSpan.FromMinutes(10) }; round.Tick += (_, _) => Meet(); round.Start();
  }
  /// <summary>What changed on the other computers comes here. Asked for often, done at most once in a quarter of a minute.</summary>
  void Meet() { if (!store.Shared.Joined || (DateTime.UtcNow - met).TotalSeconds < 15) return; met = DateTime.UtcNow; store.Shared.Sync(); }

  public void Enter() {
    told = ""; OwnLink.Register(); var to = me.Begin(Environment.MachineName);
    try { Browse(to); } catch (Exception e) { Log.Write("account: " + e.Message); me.Give(); told = "הדפדפן לא נפתח. אפשר לנסות שוב."; }
  }
  /// <summary>The browser came back. Any page can open such an address, so one that nobody waits for opens no window.</summary>
  public async void Linked(string link) {
    var wanted = me.Waits; Log.Write("account: an answer came back" + (wanted ? "" : ", and nobody waited for it")); string? r; try { r = await me.Finish(link); } catch (Exception e) { Log.Write("account: " + e); r = "הכניסה לא הושלמה. אפשר לנסות שוב."; }
    if (r == null) { told = ""; met = DateTime.UtcNow; store.Shared.Join(); } else told = r; if (wanted) Settings(); options?.Fresh();
  }
  async Task Part() { if (!await store.Shared.Leave()) told = "המחשב נותק, אבל לא הייתה תקשורת עם החשבון. הוא עדיין מופיע שם ברשימת המכשירים, ואפשר להסיר אותו בדף החשבון."; options?.Fresh(); }
  void Web(string to) { try { Browse(to); } catch (Exception e) { Log.Write("link: " + e.Message); } }

  sealed partial class Options {
    static void Show(UIElement e, bool on) { var v = on ? Visibility.Visible : Visibility.Collapsed; if (e.Visibility != v) e.Visibility = v; }
    static string Ltr(string s) => "\u2066" + s + "\u2069";
    static string Kind(string k) => k switch { "mac" => "מק", "windows" => "ווינדוס", "iphone" => "אייפון", "android" => "אנדרואיד", _ => "" };
    Button Way(string name, string to) { var l = Look.Button(name, false, () => at.Web(to)); l.Background = System.Windows.Media.Brushes.Transparent; l.Foreground = Look.Dim; l.Padding = new(10, 0, 10, 0); return l; }
    /// <summary>A question in the place it is about, never a window on top.</summary>
    static StackPanel Sure(string ask, string yes, Action go, Action no) { var p = new StackPanel { Margin = new(0, 6, 0, 6) }; p.Children.Add(Words(ask, 15.5, Look.Ink)); p.Children.Add(Row(Look.Button(yes, true, go), Look.Button("ביטול", false, no))); return p; }

    void Mine() {
      var s = at.store.Shared; var b = Block("החשבון שלך"); var away = new StackPanel(); var here = new StackPanel(); b.Children.Add(away); b.Children.Add(here); var trouble = Words("", 15, Look.Coral, 4);
      away.Children.Add(Words("בלי חשבון הכול נשאר במחשב הזה. עם חשבון, ההנחיות, הזיכרון וההיסטוריה יופיעו בכל מחשב שמחובר אליו.", 15, Look.Dim, 2)); away.Children.Add(Words("לא נשמרים שם הקלטות, צילומי מסך או מפתחות.", 15, Look.Dim));
      var enter = Row(Look.Button("כניסה עם Google", true, () => { at.Enter(); Fresh(); }), Way("מה נשמר ואיך", Claudi.Account.Site + "/privacy")); var going = new StackPanel(); going.Children.Add(Words("ממשיכים בדפדפן", 15.5, Look.Ink)); going.Children.Add(Row(Look.Button("ביטול", false, () => { at.me.Give(); Fresh(); }))); away.Children.Add(enter); away.Children.Add(going);
      var owner = Words("", 15.5, Look.Ink); var state = Words("", 14, Look.Dim, 6); here.Children.Add(owner); here.Children.Add(state);
      here.Children.Add(Switch("לשמור גם את ההיסטוריה בחשבון", "", () => s.History, on => s.Share(on))); var off = Words("שיחות חדשות נשמרות רק במחשב הזה. מה שכבר בחשבון נשאר שם עד שמוחקים אותו.", 14, Look.Dim, 6); here.Children.Add(off);
      here.Children.Add(Words("מכשירים", 16, Look.Ink, 4, true)); var list = new StackPanel(); here.Children.Add(list); string? shown = null, asking = null; var parting = false;
      void Draw() {
        var all = s.Computers; var now = asking + "\n" + s.This + "\n" + string.Join("\n", all.Select(x => x.Id + x.Name + x.Kind)); if (now == shown) return; shown = now; list.Children.Clear();
        foreach (var m in all) {
          var name = Ltr(m.Name) + (m.Id == s.This ? ", המחשב הזה" : Kind(m.Kind) is { Length: > 0 } k ? ", " + k : "");
          if (asking == m.Id) { list.Children.Add(Sure("לנתק את " + Ltr(m.Name) + " מהחשבון? מה שכבר נמצא בו יישאר בו.", "לנתק", async () => { asking = null; Draw(); await s.Remove(m.Id); Draw(); }, () => { asking = null; Draw(); })); continue; }
          var row = new DockPanel { Margin = new(0, 0, 0, 8), MinHeight = 44 }; var t = Words(name, 15.5, Look.Ink); t.VerticalAlignment = VerticalAlignment.Center;
          if (m.Id != s.This) { var x = Look.Button("לנתק", false, () => { asking = m.Id; Draw(); }); AutomationProperties.SetName(x, "לנתק: " + m.Name); DockPanel.SetDock(x, Dock.Right); row.Children.Add(x); } row.Children.Add(t); list.Children.Add(row);
        }
      }
      var part = Row(Look.Button("ניתוק המחשב הזה", false, () => { parting = true; Fresh(); })); var sure = Sure("לנתק את המחשב הזה מהחשבון? מה שכבר נמצא במחשב יישאר בו.", "לנתק", async () => { parting = false; Fresh(); await at.Part(); }, () => { parting = false; Fresh(); }); here.Children.Add(part); here.Children.Add(sure);
      var whole = Way("הורדת הכול או מחיקת החשבון", Claudi.Account.Site + "/"); whole.HorizontalAlignment = HorizontalAlignment.Left; whole.Margin = new(0, 8, 0, 0); here.Children.Add(whole); b.Children.Add(trouble);
      fresh.Add(() => {
        var on = s.Joined; Show(away, !on); Show(here, on); Show(enter, !at.me.Waits); Show(going, at.me.Waits); Show(part, !parting); Show(sure, parting); Show(off, !s.History); Put(trouble, at.told.Length > 0 ? at.told : s.Trouble ?? "");
        Put(owner, s.Owner.Length > 0 ? Ltr(s.Owner) : "מחובר"); Put(state, s.Trouble != null ? "" : s.Busy || s.Waiting > 0 ? "שומר…" : "הכול מסונכרן"); if (on) Draw(); else { parting = false; asking = shown = null; }
      });
    }

    void Past() {
      var s = at.store.Shared; var b = Block("היסטוריה", "מה ביקשו ומה קלודי ענה."); var list = new StackPanel(); b.Children.Add(list); var most = Few; var asking = false; string? wide = null; string shown = "";
      void Draw() {
        var all = s.Turns; var now = $"{most} {asking} {wide} {s.Joined && s.History} {all.Count}\n" + string.Join("\n", all.Take(most).Select(x => x.Id + x.Answer.Length)); if (now == shown) return; shown = now; list.Children.Clear();
        if (all.Count == 0) { list.Children.Add(Words("אין עדיין בקשות.", 15.5, Look.Dim)); return; }
        foreach (var t in all.Take(most)) {
          var day = t.Day; var when = (day.Date == DateTime.Today ? "" : day.ToString("d.M") + " ") + day.ToString("HH:mm") + (t.From.Length > 0 ? ", " + Ltr(t.From) : ""); var open = wide == t.Id; var text = new StackPanel { Margin = new(0, 0, 12, 0) };
          void Piece(string x, double size, System.Windows.Media.Brush color) { var w = Words(open ? x : Shared.Cut(Shared.Tidy(x, 400), 140) + (Shared.Tidy(x, 400).Length > 140 ? "…" : ""), size, color); text.Children.Add(w); }
          text.Children.Add(Words(when, 13.5, Look.Dim)); Piece(t.Asked, 15.5, Look.Ink); if (t.Answer.Length > 0) Piece(t.Answer, 14.5, Look.Dim); var row = new DockPanel { Margin = new(0, 0, 0, 12) }; var side = new StackPanel(); DockPanel.SetDock(side, Dock.Right);
          var x = Look.Button("למחוק", false, () => { s.Forget(t.Id); Draw(); }); AutomationProperties.SetName(x, "למחוק: " + Shared.Tidy(t.Asked, 60)); side.Children.Add(x);
          if (Math.Max(Shared.Tidy(t.Asked, 400).Length, Shared.Tidy(t.Answer, 400).Length) > 140) { var more = Look.Button(open ? "לקצר" : "הכול", false, () => { wide = open ? null : t.Id; Draw(); }); AutomationProperties.SetName(more, (open ? "לקצר: " : "להציג הכול: ") + Shared.Tidy(t.Asked, 60)); more.Margin = new(0, 6, 0, 0); side.Children.Add(more); }
          row.Children.Add(side); row.Children.Add(text); list.Children.Add(row);
        }
        if (asking) { list.Children.Add(Sure("למחוק את כל ההיסטוריה" + (s.Joined && s.History ? ", בכל המכשירים" : "") + "? אי אפשר להחזיר.", "למחוק הכול", () => { asking = false; s.Forget(null); Draw(); }, () => { asking = false; Draw(); })); return; }
        var foot = new List<Button>(); if (all.Count > most) foot.Add(Look.Button("להציג עוד", false, () => { most += 20; Draw(); })); if (all.Count > 1) foot.Add(Look.Button("מחיקת כל ההיסטוריה", false, () => { asking = true; Draw(); })); if (foot.Count > 0) list.Children.Add(Row(foot.ToArray()));
      }
      fresh.Add(Draw);
    }
  }
}
