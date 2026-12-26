// The page tool against a real browser: Tests --page <ws address of the browser> <address of tools/page-win/site.mjs>
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
using Claudi;

static class PageTests {
  sealed class Fake(string ws) : IBrowser {
    public string Title = ""; public Chrome? Line; public int Raised; public string Went = ""; public string? Why; public bool Shut;
    public (string? Url, string Why) Where() => Why != null ? (null, Why) : (ws, "");
    public (string Url, string Title) Front() => ("", Title);
    public bool Raise(string title) { Raised++; return true; }
    public void Visit(string url, CancellationToken stop) { Went = url; var id = Line!.Send("Target.createTarget", new Dictionary<string, object?> { ["url"] = url }, null, 10, stop).Result["targetId"].Text; for (var i = 0; i < 60; i++) { Thread.Sleep(50); var t = Line.Tabs().Find(x => x.Id == id); Line.Renew(stop).Wait(); if (t != null && t.Title.Length > 0 && !t.Title.Contains("127.0.0.1") && t.Url.StartsWith("http")) { Title = t.Title; return; } } }
    public bool Locked => Shut; public byte[]? Smaller(byte[] picture) => picture;
  }
  static int good, bad; static void Is(string what, bool ok, string saw = "") { if (ok) good++; else { bad++; Console.WriteLine("bad: " + what + "\n     " + (saw.Length > 900 ? saw.Substring(0, 900) : saw).Replace("\n", "\n     ")); } }
  static Dictionary<string, object?> S(string what, params (string, object?)[] p) { var d = new Dictionary<string, object?> { ["do"] = what }; foreach (var (k, v) in p) d[k] = v; return d; }

  public static async Task<int> Run(string ws, string site) {
    var fake = new Fake(ws); var mice = Mice.Smart; var page = new Page(fake, () => mice); fake.Line = page.Chrome; page.Chrome.Ages = new(Step: 0.2); var asked = new List<string>(); var yes = false; var stop = new CancellationTokenSource(TimeSpan.FromSeconds(170)).Token; var times = new List<(double S, string What)>();
    async Task<Reply> Do(string tab, object[]? steps = null, params (string, object?)[] more) {
      var lane = tab.StartsWith("w1:") || tab.StartsWith("w2:") ? tab.Substring(0, 2) : ""; if (lane.Length > 0) tab = tab.Substring(3);
      var a = new Dictionary<string, object?> { ["tab"] = tab }; if (steps != null) a["steps"] = steps; foreach (var (k, v) in more) a[k] = v; var w = Stopwatch.StartNew();
      var r = await page.Do(Json.Parse(Json.Write(a)), (g, what) => { asked.Add(g.Word + ": " + what); return yes ? null : "HELD " + what; }, stop, lane); times.Add((w.Elapsed.TotalSeconds, tab + " " + string.Join(",", (steps ?? []).Cast<Dictionary<string, object?>>().Select(x => x["do"] + " " + (x.TryGetValue("text", out var t) ? t : ""))))); return r;
    }
    void Has(string what, Reply r, params string[] want) => Is(what, !r.Bad && want.All(r.Text.Contains), r.Text);

    fake.Why = "neither Chrome nor Edge is open"; var r0 = await Do("front"); Is("no browser: said why", r0.Bad && r0.Text.Contains("neither Chrome") && r0.Text.Contains("look and act"), r0.Text); fake.Why = null;
    fake.Shut = true; Is("locked: nothing", (await Do("front")).Text.Contains("locked")); fake.Shut = false;
    Is("nothing in front", (await Do("front")).Text.Contains("not the window in front")); var none = await Do("אין כזה דף בכלל"); Is("unknown tab", none.Bad && none.Text.Contains("no page like"), none.Text);

    var r = await Do("shop", [S("goto", ("url", site))]); Has("own tab opens", r, "1. opened 127.0.0.1", "הזמנות", "שמירה", "your own tab"); Is("nothing was raised", fake.Raised == 0);
    r = await Do("shop"); Has("reads the whole page", r, "כפתור בתחתית", "שם מלא"); r = await Do("shop", null, ("find", "ייצוא")); Is("find is short", !r.Bad && r.Text.Length < 900, r.Text);
    r = await Do("shop", [S("fill", ("text", "שם מלא"), ("value", "דנה לוי")), S("fill", ("text", "טלפון"), ("value", "050-000-0000")), S("fill", ("text", "תאריך"), ("value", "2026-12-25")), S("select", ("text", "עיר"), ("value", "באר שבע")), S("check", ("text", "אישור תנאים")), S("fill", ("text", "הודעה"), ("value", "שלום")), S("click", ("text", "שמירה"))]);
    Has("a whole form in one call", r, "= \"דנה לוי\"", "the field changed what was typed", "0500000000", "= \"באר שבע\"", "on", "נשמר: דנה לוי / 0500000000 / bs / true / שלום");
    Has("already on", await Do("shop", [S("check", ("text", "אישור תנאים"))]), "was already on"); Has("off", await Do("shop", [S("check", ("text", "אישור תנאים"), ("on", false))]), "\" off");
    Has("enter", await Do("shop", [S("fill", ("text", "שם מלא"), ("value", "אבי"), ("enter", true))]), "+ Enter", "אנטר: אבי"); Has("waits for a late button", await Do("shop", [S("click", ("text", "טעינה איטית")), S("click", ("text", "עכשיו אפשר"))]), "הגיע");
    r = await Do("shop", [S("click", ("text", "סיום"))]); Is("disabled says so", r.Bad && r.Text.Contains("is disabled"), r.Text); r = await Do("shop", [S("click", ("text", "ייצוא לקובץ"))]); Is("hidden says so", r.Bad && r.Text.Contains("hidden"), r.Text);
    Has("menu then item", await Do("shop", [S("click", ("text", "עוד פעולות")), S("click", ("text", "ייצוא לקובץ"))]), "יוצא קובץ"); Has("under a cover", await Do("shop", [S("click", ("text", "מתחת לכיסוי"))]), "נלחץ מתחת", "lies over it"); Has("far below", await Do("shop", [S("click", ("text", "כפתור בתחתית"))]), "למטה");
    r = await Do("shop", [S("click", ("text", "אין דבר כזה בכלל"))]); Is("nothing like it", r.Bad && r.Text.Contains("nothing like"), r.Text);

    asked.Clear(); r = await Do("shop", [S("click", ("text", "מחיקת הכול")), S("click", ("text", "שמירה"))]); Is("a wiping button is held, and what follows it", r.Text.Contains("HELD") && !r.Text.Contains("2. ") && !r.Text.Contains("הכול נמחק") && asked.Count == 1, r.Text + string.Join("|", asked));
    yes = true; Has("and goes on with a yes", await Do("shop", [S("click", ("text", "מחיקת הכול"))]), "הכול נמחק"); yes = false;
    r = await Do("shop", [S("click", ("text", "שאלה"))]); Is("a question is told", r.Text.Contains("the page asks") && r.Text.Contains("למחוק את ההזמנה"), r.Text); r = await Do("shop", [S("dialog", ("accept", true))]); Is("a risky yes is held", r.Text.Contains("HELD"), r.Text);
    Has("no needs nobody", await Do("shop", [S("dialog", ("accept", false))]), "dismissed", "לא"); r = await Do("shop", [S("press", ("key", "escape"))]); Is("press", !r.Bad, r.Text);
    Has("ctrl+b", await Do("shop", [S("fill", ("text", "הערות"), ("value", "שורה")), S("press", ("key", "ctrl+b"))]), "מודגש"); r = await Do("shop", [S("fill", ("text", "הודעה"), ("value", "היי"), ("enter", true))]); Is("Enter in a message box is held", r.Text.Contains("HELD"), r.Text);

    r = await Do("shop", [S("click", ("text", "רשימה"))], ("inside", true)); Has("inside", r, "נטענו 240", "GET /api/orders → 200", "behind the scenes"); Is("the site's own key is never shown", !r.Text.Contains("k-made-up"), r.Text);
    r = await Do("shop", [S("api", ("url", "/api/orders"), ("pick", "d.orders.filter(x => x.total > 2300).map(x => x.name)"))]); Has("api with a pick", r, "→ 200", "9 items", "הזמנה 240"); Is("no key there either", !r.Text.Contains("k-made-up"));
    r = await Do("shop", [S("api", ("url", "/api/orders"), ("pick", "fetch('/x')"))]); Is("a pick only reads", r.Bad && r.Text.Contains("may only read"), r.Text); r = await Do("shop", [S("api", ("url", "https://example.com/api"))]); Is("only this site", r.Bad && r.Text.Contains("does not work with"), r.Text);
    foreach (var (m, u, k) in new[] { ("DELETE", "/api/orders/5", "delete"), ("POST", "/api/orders/send", "send"), ("POST", "/api/payment", "pay"), ("PUT", "/api/orders/7", "wide"), ("GET", "/api/orders/5/delete", "delete") }) { asked.Clear(); r = await Do("shop", [S("api", ("method", m), ("url", u))]); Is($"{m} {u} is held", r.Text.Contains("HELD") && asked.Count == 1 && asked[0].StartsWith(k, StringComparison.OrdinalIgnoreCase), r.Text.Split('\n')[0] + string.Join("|", asked)); }
    using (var http = new HttpClient()) { var log = await http.GetStringAsync(site + "/log"); Is("and nothing of these left", !log.Contains("DELETE") && !log.Contains("POST") && !log.Contains("PUT") && !log.Contains("delete"), log); }

    Has("js reads", await Do("shop", null, ("js", "document.querySelectorAll('button').length")), "js: "); r = await Do("shop", null, ("js", "document.querySelector('button').click()")); Is("js does not act", r.Text.Contains("js was not run"), r.Text); r = await Do("shop", null, ("js", "document.cookie")); Is("js does not read cookies", r.Text.Contains("js was not run"), r.Text);
    var file = Path.Combine(Path.GetTempPath(), "claudi-try.txt"); File.WriteAllText(file, "x"); r = await Do("shop", [S("upload", ("text", "קובץ מצורף"), ("files", new[] { file }))]); Is("upload is held", r.Text.Contains("HELD"), r.Text); yes = true; Has("upload", await Do("shop", [S("upload", ("text", "קובץ מצורף"), ("files", new[] { file }))]), "קובץ: claudi-try.txt"); yes = false;
    var pic = await Do("shop", null, ("image", true)); Is("a hidden tab has no picture and says so", pic.Picture == null && pic.Text.Contains("hidden"), pic.Text); Has("scroll", await Do("shop", [S("scroll", ("to", "bottom"))]), "the end"); Has("wait", await Do("shop", [S("wait", ("text", "הזמנות"))]), "is there");
    Has("a slow page is waited for", await Do("shop", [S("click", ("text", "דף איטי"))]), "הגענו"); Has("back", await Do("shop", [S("back")]), "הזמנות"); Has("reload", await Do("shop", [S("reload")]), "עוד לא קרה כלום"); Has("own tab keeps one tab", await Do("shop", [S("click", ("text", "דף שני")), S("click", ("text", "כפתור בשני"))]), "נלחץ בשני");
    r = await Do("bad", [S("goto", ("url", site + "/evil"))]); Is("a page cannot fake what is read", r.Text.Contains("תוכן אמיתי") && !r.Text.Contains("זויף"), r.Text);

    var w2 = Stopwatch.StartNew(); var many = await Task.WhenAll(Enumerable.Range(1, 5).Select(i => Do("p" + i, [S("goto", ("url", site + "/slow?" + i))]))); Is("five at once", many.All(x => !x.Bad && x.Text.Contains("הגענו")) && w2.Elapsed.TotalSeconds < 2.5, w2.Elapsed.TotalSeconds + "\n" + many[0].Text);
    r = await Do("shop", [S("goto", ("url", "file:///etc/passwd"))]); Is("only web addresses", r.Bad && r.Text.Contains("web address"), r.Text); r = await Do("gone", [S("goto", ("url", "http://127.0.0.1:9/"))]); Is("a dead address says so", r.Bad && r.Text.Contains("did not open"), r.Text);

    fake.Visit(site, stop); r = await Do("front"); Has("the page in front", r, "הזמנות"); Is("not called its own", !r.Text.Contains("your own tab")); var seen = await Do("front", null, ("image", true)); Is("picture", seen.Picture is { Length: > 2000 }, seen.Text); var up = fake.Raised; Has("works in it", await Do("front", [S("fill", ("text", "שם מלא"), ("value", "רון")), S("click", ("text", "שמירה"))]), "נשמר: רון"); Is("and brings it up once", fake.Raised == up + 1);
    mice = Mice.Show; r = await Do("front", [S("click", ("text", "שמירה"))]); Is("the visible mouse is respected", r.Bad && r.Text.Contains("on the screen"), r.Text); Has("reading is still fine", await Do("front"), "נשמר"); mice = Mice.Smart;
    Has("a link to a new tab is followed", await Do("front", [S("click", ("text", "דף שני"))]), "opened a new tab", "כפתור בשני"); Has("by words of its title", await Do("הדף השני"), "כפתור בשני"); r = await Do("הדף השני", [S("close")]); Is("the user's tab is not closed", r.Bad && r.Text.Contains("only a tab of your own"), r.Text);
    Has("goto in front", await Do("front", [S("goto", ("url", site + "/second")), S("click", ("text", "כפתור בשני"))]), "נלחץ בשני"); Is("through the user's window", fake.Went.EndsWith("/second"));

    var pair = await Task.WhenAll(Do("w1:work", [S("goto", ("url", site)), S("fill", ("text", "שם מלא"), ("value", "אבי")), S("click", ("text", "שמירה"))]), Do("w2:work", [S("goto", ("url", site + "/second")), S("click", ("text", "כפתור בשני"))]));
    Is("two helpers, one name, a page each", pair[0].Text.Contains("נשמר: אבי") && pair[1].Text.Contains("נלחץ בשני"), pair[0].Text + "\n" + pair[1].Text);
    r = await Do("w1:work"); Is("and it is still there on the next call", !r.Bad && r.Text.Contains("אבי"), r.Text);
    r = await Do("w1:front"); Is("a helper has no page in front", r.Bad && r.Text.Contains("no page in front"), r.Text);
    r = await Do("w1:הדף השני"); Is("it may read what the user has open", !r.Bad && r.Text.Contains("כפתור בשני"), r.Text);
    r = await Do("w1:הדף השני", [S("click", ("text", "כפתור בשני"))]); Is("and only read", r.Bad && r.Text.Contains("may only read"), r.Text);
    r = await Do("w1:work", [S("show")]); Is("nothing to show on the screen", r.Bad && r.Text.Contains("no screen"), r.Text);
    var had = await All(); page.Drop("w1"); for (var i = 0; i < 40 && await All() != had - 1; i++) await Task.Delay(50);
    r = await Do("w2:work"); Is("one helper's end closes only its own", await All() == had - 1 && !r.Bad && r.Text.Contains("נלחץ בשני"), had + " → " + await All() + "\n" + r.Text); page.Drop("w2"); for (var i = 0; i < 40 && await All() != had - 2; i++) await Task.Delay(50); Is("and the other's too", await All() == had - 2);

    async Task<int> All() => (await page.Chrome.Send("Target.getTargets", new Dictionary<string, object?>(), null, 5, stop))["targetInfos"].Items.Count(t => t["url"].Text.StartsWith(site)); var before = await All(); r = await Do("p1", [S("close")]); Has("closes its own", r, "closed");
    page.Rest(); await Task.Delay(400); Is("the end of a turn closes nothing of ours", await All() == before - 1, before + " → " + await All()); r = await Do("shop"); Has("and the next one goes on in it", r, "נלחץ בשני");

    // Pages nobody works in: asleep at once, put away after a while, and never at the price of something unfinished.
    var a = new Ages(); Owned K(string key, double used, bool made = true, bool lit = false, bool busy = false, double? no = null) => new(key, key, used, made, lit, busy, no); string Shut(params Owned[] k) => string.Join(",", Chrome.Idle(k, 10_000, a).Shut); string Dim(params Owned[] k) => string.Join(",", Chrome.Idle(k, 10_000, a).Dim);
    Is("rule: the oldest first, the last one stays", Shut(K("b", 9000), K("a", 8000), K("c", 9100)) == "a,b"); Is("rule: alone it stays", Shut(K("a", 10)) == ""); Is("rule: not before its time", Shut(K("a", 9500), K("b", 9990)) == "");
    Is("rule: helpers, the user's and busy ones", Shut(K("w1\na", 10), K("opened-1", 10), K("a", 10, made: false), K("b", 10, busy: true), K("c", 9990)) == ""); Is("rule: refused waits, then again", Shut(K("a", 10, no: 9900), K("b", 10, no: 9000), K("c", 9990)) == "b");
    Is("rule: asleep after half a minute", Dim(K("a", 9960, lit: true), K("b", 9980, lit: true), K("c", 10), K("d", 10, lit: true, busy: true), K("w1\ne", 10, lit: true)) == "a,w1\ne");

    await Do("typed", [S("goto", ("url", site)), S("fill", ("text", "שם מלא"), ("value", "טקסט שלא נשלח"))]); await Do("asks", [S("goto", ("url", site)), S("click", ("text", "שאלה"))]); await Do("talk", [S("goto", ("url", site + "/talk")), S("fill", ("text", "תשובה"), ("value", "תשובה ארוכה שכבר יצאה לדרך")), S("click", ("text", "העברה"))]); await Do("talk2", [S("goto", ("url", site + "/talk")), S("fill", ("text", "תשובה"), ("value", "תשובה ארוכה שעוד לא יצאה"))]);
    await Do("guard", [S("goto", ("url", site + "/guard")), S("click", ("text", "הדלקה"))]); await Do("eyes", [S("goto", ("url", site + "/eyes"))]); for (var i = 0; i < 10; i++) await Do("name " + i, [S("goto", ("url", site + "/second?" + i))]); await Do("w1:side", [S("goto", ("url", site + "/second?side"))]); var most = await All();
    page.Chrome.Ages = new(1, 60, 60, 0.2); await Task.Delay(2500); Is("nothing goes before its time", await All() == most, most + " → " + await All()); r = await Do("eyes"); Has("it slept, and woke when used", r, "hidden visible");
    page.Chrome.Ages = new(0.5, 3, 1.5, 0.2); var work = Do("name 1", [S("wait", ("seconds", 7)), S("click", ("text", "כפתור בשני"))]); await Do("name 9"); async Task<bool> Open(string n) { await page.Chrome.Renew(stop); return page.Chrome.Named(n, true) != null; }
    for (var i = 0; i < 120 && (await Open("name 0") || await Open("talk") || await Open("eyes") || await Open("name 8")); i++) await Task.Delay(100);
    Is("many names do not pile up", !await Open("name 0") && !await Open("name 5") && !await Open("name 8") && !await Open("eyes") && !await Open("shop"), most + " → " + await All()); Is("what was sent goes too", !await Open("talk")); Is("typed and not sent stays", await Open("typed") && await Open("talk2")); Is("a question stays", await Open("asks")); Is("one that warns before leaving stays", await Open("guard")); Is("the last one stays", await Open("name 9")); Is("a helper's page stays with it", page.Chrome.Named("side", true, "w1") != null);
    var told = await work; Has("a page in the middle of work stays", told, "נלחץ בשני"); r = await Do("name 9"); Has("told of what stayed", new Reply(told.Text + "\n" + r.Text, null, false), "still open in the background", "typed and not sent", "\"asks\", a question is open on it", "\"guard\", the page says"); r = await Do("name 9"); Is("once", !r.Text.Contains("still open"), r.Text);
    r = await Do("name 5", [S("click", ("id", 1))]); Is("old ids are not used in a reopened page", r.Bad && r.Text.Contains("the ids are new"), r.Text); for (var i = 0; i < 80 && await Open("name 5"); i++) { await Do("name 9"); await Task.Delay(100); }
    r = await Do("name 5", [S("click", ("text", "כפתור בשני"))]); Has("going on in one that was put away", r, "נלחץ בשני", "had been put away"); Has("the unsent text is still there", await Do("typed"), "טקסט שלא נשלח"); Has("and the one that warns is as it was", await Do("guard"), "מזהיר"); for (var i = 0; i < 80 && await Open("name 5"); i++) { await Do("name 9"); await Task.Delay(100); } page.Chrome.Forget(); r = await Do("name 5"); Is("a new conversation does not know the old names", r.Bad && r.Text.Contains("no page like"), r.Text);
    page.Drop("w1"); await Do("asks", [S("dialog", ("accept", false))]); await Do("name 9"); for (var i = 0; i < 80 && await Open("asks"); i++) { await Do("name 9"); await Task.Delay(100); } Is("once answered it goes", !await Open("asks"));
    page.Dispose(); Has("the line comes back by itself", await Do("again", [S("goto", ("url", site))]), "הזמנות"); page.Dispose();
    Console.WriteLine($"PAGE good {good} bad {bad}"); foreach (var (t, what) in times.OrderByDescending(x => x.S).Take(7)) Console.WriteLine($"   {t:0.00}s {what}"); Console.WriteLine($"   middle {times.Select(x => x.S).OrderBy(x => x).ElementAt(times.Count / 2):0.00}s"); return bad == 0 ? 0 : 1;
  }
}
