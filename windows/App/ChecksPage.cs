// Working inside a web page, in the real Chrome and Edge of this computer, with a folder of their own and a small site that is made here.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

sealed class Site : IDisposable {
  readonly HttpListener door = new(); public readonly string Url;
  const string Home = "<!doctype html><html lang=\"he\" dir=\"rtl\"><meta charset=\"utf-8\"><title>חנות הבדיקה</title><h1>הזמנות</h1><p id=\"said\">עוד לא קרה כלום</p><label>שם מלא <input id=\"name\"></label> <button onclick=\"said.textContent = 'נשמר: ' + document.getElementById('name').value\">שמירה</button> <button onclick=\"said.textContent = 'הכול נמחק'\">מחיקת הכול</button></html>";
  public Site() { var free = new TcpListener(IPAddress.Loopback, 0); free.Start(); var port = ((IPEndPoint)free.LocalEndpoint).Port; free.Stop(); Url = "http://localhost:" + port + "/"; door.Prefixes.Add(Url); door.Start(); _ = Task.Run(Serve); }
  async Task Serve() { while (door.IsListening) try { var c = await door.GetContextAsync(); var b = Encoding.UTF8.GetBytes(Home); c.Response.ContentType = "text/html; charset=utf-8"; c.Response.ContentLength64 = b.Length; await c.Response.OutputStream.WriteAsync(b, 0, b.Length); c.Response.Close(); } catch (Exception) { if (!door.IsListening) return; } }
  public void Dispose() { try { door.Stop(); door.Close(); } catch (Exception) { } }
}

sealed partial class Checks {
  async Task Pages() {
    var programs = new[] { Environment.SpecialFolder.ProgramFiles, Environment.SpecialFolder.ProgramFilesX86 }.Select(Environment.GetFolderPath).Distinct().ToList();
    var found = new[] { ("Chrome", @"Google\Chrome\Application\chrome.exe"), ("Edge", @"Microsoft\Edge\Application\msedge.exe") }.Select(k => (Name: k.Item1, Exe: programs.Select(p => Path.Combine(p, k.Item2)).FirstOrDefault(File.Exists))).Where(k => k.Exe != null).ToList();
    Is("a browser to work in", found.Count > 0); using var site = new Site(); foreach (var (name, exe) in found) await Inside(name, exe!, site.Url);
  }
  async Task Inside(string name, string exe, string url) {
    var data = Path.Combine(folder, "browser-" + name); Directory.CreateDirectory(data); var rest = $"--user-data-dir=\"{data}\" --no-first-run --no-default-browser-check --disable-sync --hide-crash-restore-bubble";
    void Go(string more) { using var p = Process.Start(new ProcessStartInfo(exe, rest + " " + more) { UseShellExecute = false }); }
    var asked = new List<string>(); var browser = new Browser((u, _) => Go("\"" + u + "\""), data); using var page = new Page(browser, () => Mice.Smart); using var stop = new CancellationTokenSource(TimeSpan.FromSeconds(60));
    async Task<Reply> Ask(string tab, bool image, params (string, object?)[][] steps) {
      if (tab == "front") await Until(() => browser.Raise("חנות הבדיקה"), 5);       // a window of the computer itself may have come over it
      var a = new Dictionary<string, object?> { ["tab"] = tab, ["image"] = image, ["steps"] = steps.Select(s => s.ToDictionary(x => x.Item1, x => x.Item2)).Cast<object?>().ToList() };
      return await Task.Run(() => page.Do(Json.Parse(Json.Write(a)), (g, what) => { lock (asked) asked.Add(g + ": " + what); return "HELD " + what; }, stop.Token));
    }
    (string, object?)[] S(string what, params (string, object?)[] p) => [("do", what), .. p];
    try {
      Go("--remote-debugging-port=0 --new-window \"" + url + "\""); Is(name + " opens its line", await Until(() => File.Exists(Path.Combine(data, "DevToolsActivePort")), 25));
      Is(name + " is in front", await Until(() => Win.Title(Win.Front()).Contains("חנות הבדיקה"), 20), Win.Title(Win.Front())); await Task.Delay(500);
      var r = await Ask("front", false); Is(name + ": the page in front is read", !r.Bad && r.Text.Contains("הזמנות") && r.Text.Contains("שם מלא"), r.Text + " | in front: " + Win.Title(Win.Front()) + " / " + Win.Class(Win.Front()) + " / " + Win.Title(Win.Main(Win.Front())));
      var t = Stopwatch.StartNew(); r = await Ask("front", true, S("fill", ("text", "שם מלא"), ("value", "דנה")), S("click", ("text", "שמירה"))); Is(name + ": filled and saved", r.Text.Contains("נשמר: דנה"), r.Text); Is(name + ": with a picture", r.Picture is { Length: > 1000 }, r.Text); Is(name + ": quickly", t.Elapsed.TotalSeconds < 4, t.Elapsed.TotalSeconds + "s"); Shot("page-" + name);
      r = await Ask("front", false, S("click", ("text", "מחיקת הכול"))); Is(name + ": deleting waits for the user", r.Text.Contains("HELD") && asked.Count == 1 && !r.Text.Contains("הכול נמחק"), r.Text);
      var before = Win.Front(); r = await Ask("side", false, S("goto", ("url", url)), S("fill", ("text", "שם מלא"), ("value", "אבי")), S("click", ("text", "שמירה"))); Is(name + ": a page of its own, behind", r.Text.Contains("נשמר: אבי") && (Win.Front() == before || Win.Owner(Win.Front()) != Win.Owner(before)), r.Text + " | in front: " + Win.Title(Win.Front())); Shot("page-behind-" + name);
      r = await Ask("front", false); Is(name + ": the user's page is as it was", r.Text.Contains("דנה") && !r.Text.Contains("אבי"), r.Text);
      page.Drop(); page.Chrome.Post("Browser.close", null, null); await Until(() => !Win.Title(Win.Front()).Contains("חנות הבדיקה"), 6);
    } finally { stop.Cancel(); }
  }
}
