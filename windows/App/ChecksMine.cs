// The account in the window, with a small service that is made here: signing in, the computers, leaving, and the history.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using Microsoft.Win32;

namespace Claudi;

/// <summary>Stands in for the accounts service, so that a check never speaks to the real one.</summary>
sealed class Cloud : HttpMessageHandler {
  readonly List<Dictionary<string, object?>> devices = [new() { ["id"] = "d1", ["name"] = "CHECK-PC", ["kind"] = "windows", ["seen"] = 1 }, new() { ["id"] = "d2", ["name"] = "MacBook", ["kind"] = "mac", ["seen"] = 1 }]; readonly Dictionary<string, List<Dictionary<string, object?>>> book = new() { ["rules"] = [], ["notes"] = [new() { ["id"] = "n0", ["text"] = "נשמר במחשב אחר" }] };
  int n; public bool Down; public readonly List<string> Calls = [];
  protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage r, CancellationToken stop) {
    var body = r.Content == null ? "{}" : await r.Content.ReadAsStringAsync().ConfigureAwait(false); if (Down) throw new HttpRequestException("no network"); Json.TryParse(body, out var j); object o;
    lock (devices) {
      var p = r.RequestUri!.AbsolutePath.Replace("/api/v1/", "").Split('/'); Calls.Add(r.Method + " " + r.RequestUri.PathAndQuery); var kind = p.Length > 1 ? p[1] : ""; var id = p.Length > 2 ? p[2] : "";
      if (p[0] == "pair") return Say(j["code"].Text == "right" ? 200 : 400, new Dictionary<string, object?> { ["key"] = "clk_" + new string('k', 40), ["name"] = "CHECK-PC" });
      if (r.Headers.Authorization?.Parameter != "clk_" + new string('k', 40)) return Say(401, new Dictionary<string, object?>());
      if (kind == "turns") return Say(200, new Dictionary<string, object?> { ["turns"] = new List<object?>(), ["gone"] = new List<object?>(), ["cleared"] = 0, ["seq"] = ++n });
      if (kind == "devices" && r.Method == HttpMethod.Delete) devices.RemoveAll(x => (string?)x["id"] == (id == "this" ? "d1" : id));
      if (book.TryGetValue(kind, out var l)) { if (r.Method == HttpMethod.Post) l.Add(new() { ["id"] = "x" + ++n, ["text"] = j["text"].Text }); else if (r.Method == HttpMethod.Delete) l.RemoveAll(x => id.Length == 0 || (string?)x["id"] == id); }
      o = new Dictionary<string, object?> { ["this"] = "d1", ["account"] = "dana@example.com", ["devices"] = devices.ToList(), ["rules"] = book["rules"].ToList(), ["notes"] = book["notes"].ToList() };
    }
    return Say(200, o);
  }
  static HttpResponseMessage Say(int code, object o) => new((HttpStatusCode)code) { Content = new StringContent(Json.Write(o), Encoding.UTF8, "application/json") };
}

sealed partial class Checks {
  async Task Mine() {
    var s = stage.Agent.Store.Shared; var to = ""; stage.Browse = u => to = u; stage.Settings(); await Task.Delay(500); var w = stage.Panel!; var scroll = Every<ScrollViewer>(w).First();
    string Named(DependencyObject o) => AutomationProperties.GetName(o) is { Length: > 0 } x ? x : (o as ContentControl)?.Content as string ?? ""; List<Button> Buttons() => Every<Button>(w).Where(b => b.IsVisible).ToList(); bool Has(string x) => Every<TextBlock>(w).Any(t => t.IsVisible && t.Text.Contains(x));
    async Task<bool> Press(string x) { Button? b = null; if (!await Until(() => (b = Buttons().FirstOrDefault(y => Named(y) == x)) != null, 4)) return false; b!.BringIntoView(); b.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent, b)); await Task.Delay(150); return true; }
    string Part(string k) => to.Split('?', '&').FirstOrDefault(x => x.StartsWith(k + "=", StringComparison.Ordinal))?.Substring(k.Length + 1) ?? "";

    Is("signing in opens the browser", await Press("כניסה עם Google") && to.StartsWith(Account.Site + "/connect?", StringComparison.Ordinal) && Part("kind") == "windows" && Part("name").Length > 0, to.Length + " " + Part("kind")); Is("and waits for it", Has("ממשיכים בדפדפן") && !Buttons().Any(b => Named(b) == "כניסה עם Google")); Shot("account-waiting");
    using (var k = Registry.CurrentUser.OpenSubKey(@"Software\Classes\claudi\shell\open\command")) Is("Windows knows the way back", (k?.GetValue("") as string)?.EndsWith("Claudi.exe\" --link \"%1\"", StringComparison.OrdinalIgnoreCase) == true, k?.GetValue("") as string ?? "none");
    Is("it can be cancelled", await Press("ביטול") && Buttons().Any(b => Named(b) == "כניסה עם Google")); await Press("כניסה עם Google"); stage.Linked("claudi://linked?code=wrong&state=" + Part("state")); Is("a code that is not good is explained", await Until(() => Has("הכניסה פגה"), 5) && !s.Joined);
    await Press("כניסה עם Google"); w.WindowState = WindowState.Minimized; stage.Linked("claudi://linked?code=right&state=" + Part("state")); Is("the browser came back, and this computer is in", await Until(() => s.Joined && !s.Busy && s.Waiting == 0 && Has("dana@example.com") && Has("הכול מסונכרן"), 10), s.Joined + " " + s.Trouble); Is("the window comes up with it", w.WindowState == WindowState.Normal);
    Is("what was on the other computer is here", s.Texts(What.Notes).Contains("נשמר במחשב אחר") && Has("נשמר במחשב אחר"), string.Join("|", s.Texts(What.Notes))); Is("the computers are listed", Has("MacBook") && Has("CHECK-PC") && Buttons().Count(b => Named(b).StartsWith("לנתק:", StringComparison.Ordinal)) == 1); Buttons().First(b => Named(b) == "ניתוק המחשב הזה").BringIntoView(); await Task.Delay(300); Shot("account");
    cloud.Down = true; s.Add(What.Notes, "בלי רשת"); Is("without a network it is said", await Until(() => Has("אין כרגע קשר"), 6)); cloud.Down = false; s.Sync(); Is("and it passes", await Until(() => Has("הכול מסונכרן"), 6), s.Trouble ?? "");
    Is("another computer is taken out after a question", await Press("לנתק: MacBook") && Has("לנתק את") && s.Computers.Count == 2 && await Press("לנתק") && await Until(() => !Has("MacBook"), 5), "" + s.Computers.Count);

    s.Forget(null); await Task.Delay(100); for (var i = 1; i < 10; i++) { s.Said("בקשה מספר " + i, false); s.Answered(i == 9 ? string.Concat(Enumerable.Repeat("תשובה ארוכה מאוד ", 20)) + "סוף" : "בוצע " + i); } Is("the history is shown, the newest first", await Until(() => Has("בקשה מספר 9") && !Has("בקשה מספר 3"), 4) && !Has("סוף"));
    Is("a long answer opens", await Press("להציג הכול: בקשה מספר 9") && Has("סוף")); Shot("history"); Is("there is more", await Press("להציג עוד") && Has("בקשה מספר 1")); Is("one is deleted", await Press("למחוק: בקשה מספר 5") && !s.Turns.Any(t => t.Asked == "בקשה מספר 5") && !Has("בקשה מספר 5"));
    Is("all of it only after a question", await Press("מחיקת כל ההיסטוריה") && s.Turns.Count == 8 && Has("בכל המכשירים") && await Press("למחוק הכול") && s.Turns.Count == 0 && Has("אין עדיין בקשות."), "" + s.Turns.Count);
    Is("leaving takes a question too", await Press("ניתוק המחשב הזה") && s.Joined && await Press("לנתק") && await Until(() => !s.Joined && Has("בלי חשבון הכול נשאר"), 5)); Is("and what was here stays", s.Texts(What.Notes).Contains("נשמר במחשב אחר")); Is("the key is gone", !System.IO.File.Exists(System.IO.Path.Combine(folder, "account.key")));
    var calls = cloud.Calls.Count; stage.Linked("claudi://linked?code=right&state=x"); await Task.Delay(300); Is("an answer nobody asked for does nothing", !s.Joined && cloud.Calls.Count == calls); s.WipeNotes(); w.Close(); OwnLink.Unregister();
  }
  static List<T> Every<T>(DependencyObject from) where T : DependencyObject { var l = new List<T>(); void Into(DependencyObject o) { for (var i = 0; i < VisualTreeHelper.GetChildrenCount(o); i++) { var c = VisualTreeHelper.GetChild(o, i); if (c is T t) l.Add(t); Into(c); } } Into(from); return l; }
}
