// The user's services in the window, with a small service that is made here: connecting, a key, a program, using one, and taking it out.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;

namespace Claudi;

/// <summary>A service on this computer, so that a check never speaks to a real one. "/keyed" wants a key.</summary>
sealed class Shop : IDisposable {
  readonly HttpListener door = new(); public readonly string Url; public int Calls;
  public Shop() { var free = new TcpListener(IPAddress.Loopback, 0); free.Start(); var port = ((IPEndPoint)free.LocalEndpoint).Port; free.Stop(); Url = "http://localhost:" + port; door.Prefixes.Add(Url + "/"); door.Start(); _ = Task.Run(Serve); }
  async Task Serve() { while (door.IsListening) { try { var c = await door.GetContextAsync(); _ = Task.Run(() => Answer(c)); } catch (Exception) { return; } } }
  async Task Answer(HttpListenerContext c) {
    var a = c.Response; try {
      var path = c.Request.Url!.AbsolutePath; using var r = new System.IO.StreamReader(c.Request.InputStream, Encoding.UTF8); var body = await r.ReadToEndAsync(); if (path is not ("/mcp" or "/keyed")) { a.StatusCode = 404; return; }
      if (path == "/keyed" && c.Request.Headers["Authorization"] != "Bearer right-key") { a.StatusCode = 401; return; } if (c.Request.HttpMethod != "POST" || !Json.TryParse(body, out var j)) { a.StatusCode = 405; return; }
      var m = j["method"].Text; if (!j["id"].Try(out var id)) { a.StatusCode = 202; return; } if (m == "tools/call") { Calls++; if (j["params"]["name"].Text == "list_slowly") await Task.Delay(2500); }
      Dictionary<string, object?> Tool(string name, string about) => new() { ["name"] = name, ["description"] = about, ["inputSchema"] = new Dictionary<string, object?> { ["type"] = "object", ["properties"] = new Dictionary<string, object?> { ["text"] = new Dictionary<string, object?> { ["type"] = "string" } } } };
      object o = m == "initialize" ? new Dictionary<string, object?> { ["protocolVersion"] = "2025-06-18", ["capabilities"] = new Dictionary<string, object?> { ["tools"] = new Dictionary<string, object?>() }, ["serverInfo"] = new Dictionary<string, object?> { ["name"] = path == "/mcp" ? "יומן" : "משימות", ["version"] = "1" } }
        : m == "tools/list" ? new Dictionary<string, object?> { ["tools"] = new List<object?> { Tool("list_events", "List the events"), Tool("list_slowly", "List them slowly"), Tool("delete_event", "Delete an event") } }
        : new Dictionary<string, object?> { ["content"] = new List<object?> { new Dictionary<string, object?> { ["type"] = "text", ["text"] = "פגישה בשעה 10" } } };
      var b = Encoding.UTF8.GetBytes(Json.Write(new Dictionary<string, object?> { ["jsonrpc"] = "2.0", ["id"] = id, ["result"] = o })); a.ContentType = "application/json"; a.OutputStream.Write(b, 0, b.Length);
    } catch (Exception e) { Log.Write("shop: " + e.Message); } finally { try { a.Close(); } catch (Exception) { } }
  }
  public void Dispose() => door.Close();
}

sealed partial class Checks {
  async Task Kit() {
    using var shop = new Shop(); var hub = stage.Hub; stage.Settings(); await Task.Delay(400); var w = stage.Panel!;
    string Named(DependencyObject o) => AutomationProperties.GetName(o) is { Length: > 0 } x ? x : (o as ContentControl)?.Content as string ?? ""; List<Button> Buttons() => Every<Button>(w).Where(b => b.IsVisible).ToList(); bool Has(string x) => Every<TextBlock>(w).Any(t => t.IsVisible && t.Text.Contains(x));
    async Task<bool> Press(string x) { Button? b = null; if (!await Until(() => (b = Buttons().FirstOrDefault(y => Named(y) == x && y.IsEnabled)) != null, 4)) return false; b!.BringIntoView(); b.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent, b)); await Task.Delay(150); return true; }
    async Task<bool> Paste(string s) { var t = Every<TextBox>(w).FirstOrDefault(x => x.IsVisible && Named(x) == "כתובת או קטע להדבקה"); if (t == null) return false; t.Text = s; return await Press("בדיקה וחיבור"); }

    Is("the services have a card", Has("הכלים שלך") && Has("עוד לא חובר כלום")); Is("and a page of their own", await Press("חיבור כלים") && Has("חיבור בלחיצה") && !Has("עכבר ומקלדת") && Buttons().Count(b => Named(b).StartsWith("חיבור: ", StringComparison.Ordinal)) == Linking.Ready.Length); await Task.Delay(200); Shot("tools-empty");
    Is("words that are no address are explained", await Paste("שלום") && await Until(() => Has("לא הצלחתי להבין"), 3));
    Is("an address is enough", await Paste(shop.Url + "/mcp") && await Until(() => Has("מחובר, עם 3 כלים."), 15), string.Join("|", hub.All.Select(x => x.Id + " " + x.Name))); Is("it is in the list", hub.All.Count == 1 && Has("מחוברים") && Has("3 כלים"));
    Is("one that wants a key asks for it", await Paste(shop.Url + "/keyed") && await Until(() => Has("מבקש מפתח גישה"), 15) && hub.All.Count == 1); await Task.Delay(200); Shot("tools-key"); var box = Every<PasswordBox>(w).FirstOrDefault(x => x.IsVisible);
    if (box != null) box.Password = "wrong-key"; Is("a wrong key is said", box != null && await Press("חיבור") && box.Password.Length == 0 && await Until(() => Has("לא הצליח") || Has("מבקש מפתח גישה"), 15) && hub.All.Count == 1);
    if (!Has("מבקש מפתח גישה")) { await Paste(shop.Url + "/keyed"); await Until(() => Has("מבקש מפתח גישה"), 15); } box = Every<PasswordBox>(w).FirstOrDefault(x => x.IsVisible); if (box != null) box.Password = "right-key"; Is("the right one connects", box != null && await Press("חיבור") && await Until(() => hub.All.Count == 2 && Has("מחובר, עם 3 כלים."), 15));
    var kept = System.IO.Path.Combine(folder, "links-keys"); var files = System.IO.Directory.Exists(kept) ? System.IO.Directory.GetFiles(kept) : System.IO.File.Exists(kept) ? [kept] : []; Is("the key is kept, and cannot be read in the file", files.Length > 0 && !files.Any(f => Encoding.UTF8.GetString(System.IO.File.ReadAllBytes(f)).Contains("right-key")), "" + files.Length);
    Is("a program is shown before it runs", await Paste("npx -y some-tools-here") && await Until(() => Has("הוא תוכנה שתרוץ במחשב הזה") && Has("npx -y some-tools-here"), 4) && hub.All.Count == 2); await Task.Delay(200); Shot("tools-program"); Is("and not run when given up", await Press("ביטול") && !Has("הוא תוכנה שתרוץ") && hub.All.Count == 2);
    Is("looking on this computer", await Press("חיפוש במחשב הזה") && await Until(() => Has("לא נמצא חיבור חדש.") || Buttons().Count(b => Named(b).StartsWith("חיבור: ", StringComparison.Ordinal)) > Linking.Ready.Length, 15));

    // Claude's own hands on it
    var t = stage.Agent.Tools; var id = hub.All.First(x => x.Url.EndsWith("/mcp", StringComparison.Ordinal)).Id; var said = new List<string>(); void Hear(string n) { lock (said) said.Add(n); } t.Away += Hear; Task<Reply> Use(string tool) => Task.Run(() => t.Call("use", Json.Parse("{\"tool\":\"" + id + "." + tool + "\",\"args\":{\"text\":\"a\"}}")));
    var r = await Use("list_events"); Is("Claude uses it", !r.Bad && r.Text.Contains("פגישה בשעה 10"), r.Text); lock (said) Is("quick work is not shown", said.All(x => x.Length == 0)); r = await Use("list_slowly"); lock (said) Is("long work says where", said.Any(x => x.Length > 0) && said.Last().Length == 0, string.Join("|", said)); t.Away -= Hear;
    var calls = shop.Calls; r = await Use("delete_event"); Is("deleting waits for the user's word", r.Text.StartsWith("CONFIRM needed", StringComparison.Ordinal) && shop.Calls == calls, r.Text); Is("Claude knows what is connected", Tools.About(hub).Contains(id + " (") && !Tools.About(hub).Contains("right-key"));
    using (var big = new System.Drawing.Bitmap(3000, 1200)) using (var m = new System.IO.MemoryStream()) { big.Save(m, System.Drawing.Imaging.ImageFormat.Png); var small = t.Small(m.ToArray()); using var back = small == null ? null : System.Drawing.Image.FromStream(new System.IO.MemoryStream(small)); Is("a picture from a service is made smaller", back is { Width: 1400, Height: 560 } && t.Small([1, 2, 3]) == null, back?.Width + ""); }

    var one = Every<CheckBox>(w).FirstOrDefault(x => x.IsVisible && Named(x) == hub.Get(id)!.Name); one?.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent, one)); Is("it can be off for a while", one != null && await Until(() => hub.Get(id) is { On: false } && Has("כבוי"), 4)); Every<ScrollViewer>(w).First().ScrollToTop(); await Task.Delay(250); Shot("tools");
    var name = hub.Get(id)!.Name; Is("it is taken out after a question", await Press("הסרה: " + name) && hub.All.Count == 2 && Has("המפתח שלו יימחק") && await Press("להסיר") && await Until(() => hub.All.Count == 1 && !Buttons().Any(b => Named(b) == "הסרה: " + name), 4));
    Is("back where it was", await Press("חזרה להגדרות") && Has("עכבר ומקלדת") && Has("כלי אחד מחובר")); await Task.Run(() => t.Call("tools", Json.Parse("{\"settings\":true}"))); Is("Claude can open the page", await Until(() => Has("חיבור בלחיצה"), 4)); foreach (var x in hub.All) hub.Drop(x.Id); w.Close(); await Task.Delay(200);
  }
}
