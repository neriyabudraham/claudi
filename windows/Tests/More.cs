// The line to Claude and the agent, against a Claude Code of our own that behaves well, badly, and not at all.
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

static partial class Tests {
  sealed class NoHands : IHands {
    public Task<Reply> Act(J a, Func<Gate, string, string?> ask, CancellationToken stop) => Task.FromResult(new Reply(ask(Gate.Send, "שלח") ?? "done"));
    public async Task<Reply> Look(bool image, CancellationToken stop) { await Task.Delay(20000, stop); return new("seen"); }
  }
  sealed class One : IDisposable {
    public readonly Agent A; readonly BlockingCollection<string> trouble = []; string text = ""; public string Said => text; public bool Busy; public int Missing; readonly SemaphoreSlim ended = new(0);
    public One(string home, string name, string mode = "") {
      var folder = Path.Combine(home, name); A = new Agent(folder, home, "11", new NoHands(), new Links(folder, new LinkKeys(Path.Combine(folder, "keys"), x => x, x => x))); File.WriteAllText(Path.Combine(folder, "mode"), mode);
      A.Brain.Find = () => (Environment.ProcessPath!, [.. Environment.ProcessPath!.Contains("Tests") ? Array.Empty<string>() : [typeof(Tests).Assembly.Location], "--claude", Path.Combine(folder, "mode")]);
      A.Text += s => text = s; A.Trouble += s => trouble.Add(s); A.Missing += () => { Missing++; ended.Release(); }; A.Busy += b => { Busy = b; if (!b) ended.Release(); };
    }
    public async Task<string> Ask(string s, int seconds = 20) { while (ended.Wait(0)) { } text = ""; A.Ask(s); return await ended.WaitAsync(seconds * 1000) ? text : "TIMEOUT " + text; }
    public string Trouble(int seconds = 15) => trouble.TryTake(out var s, seconds * 1000) ? s : "";
    public void Dispose() => A.Dispose();
  }

  private static async Task More(string home) {
    Reasons(); await Task.WhenAll(Talking(home), Falling(home), Refused(home), Helping(home), Away(home));
  }
  static void Reasons() {
    var now = new DateTime(2026, 12, 24, 22, 0, 0);
    Is(Why.Find("Invalid API key · Please run /login") == Reason.Out && Why.Find("", "overloaded_error") == Reason.Busy && Why.Find("", "", 529) == Reason.Busy && Why.Find("", "rate_limit", 429, true) == Reason.Quota, "reasons");
    Is(Why.Of("You've hit your session limit", "rate_limit", 429, now.AddHours(3), now) == "נגמרה המכסה בחשבון של קלוד. היא מתחדשת מחר ב-01:00.", "when the quota comes back"); Is(Why.Of("something new", "", 0).Contains("something new"), "an unknown reason is shown as it is");
  }
  static async Task Talking(string home) {
    using var o = new One(home, "talk"); o.A.Start();
    Is(await o.Ask("שלום") == "שלום לך", "an answer"); Is(await o.Ask("זיכרון") == "נשמר: saved as memory", "a tool: " + string.Join("|", o.A.Store.Lines(false))); Is(o.A.Store.Lines(false).SequenceEqual(new[] { "אוהב תה" }), "the tool did it");
    Is((await o.Ask("שתיקה פעם")).EndsWith("סיימתי, הכול תקין."), "silence is asked about once"); Is((await o.Ask("שתיקה תמיד")).EndsWith(Agent.Silent), "a stop without a word is told");
    Is((await o.Ask("כלי שליחה")).Contains("CONFIRM"), "sending that nobody asked for is held"); Is((await o.Ask("תשלח לו את זה, כלי שליחה")).Contains("done"), "sending that was asked for goes");
    var w = o.Ask("לאט"); await Task.Delay(700); var t = Stopwatch.StartNew(); o.A.Stop(); await w; Is(t.ElapsedMilliseconds < 3000 && !o.Busy, "stop: " + t.ElapsedMilliseconds); Is(await o.Ask("שלום") == "שלום לך", "after a stop");
    w = o.Ask("מבט"); await Task.Delay(1200); t.Restart(); o.A.Stop(); await w; Is(t.ElapsedMilliseconds < 3000, "stop in the middle of a tool: " + t.ElapsedMilliseconds);
    w = o.Ask("לאט"); await Task.Delay(500); o.A.Ask("ועוד משהו"); var m = await w; Is(m.Contains("גם: ועוד משהו"), "a sentence in the middle of work: " + m);
    o.A.Runs.Patience = TimeSpan.FromSeconds(1); Is((await o.Ask("ברקע")).EndsWith("זה רץ ברקע."), "work in the background is a fine end"); for (var i = 0; i < 250 && !o.Busy; i++) await Task.Delay(100); for (var i = 0; i < 250 && o.Busy; i++) await Task.Delay(100); Is(o.A.Runs.Going.Count == 0, "it ended"); Is(o.Said.EndsWith("הבנייה הסתיימה."), "and was told: " + o.Said);
  }
  static async Task Falling(string home) {
    using var o = new One(home, "fall"); o.A.Brain.Silence = 3; o.A.Start(); await o.Ask("שלום");
    Is((await o.Ask("קריסה", 30)).EndsWith("המשכתי: User: קריסה"), "it falls and goes on, knowing what was said"); Is((await o.Ask("תקוע", 40)).EndsWith("חזרתי."), "a stuck line is freed");
    var p = Directory.GetFiles(Path.Combine(home, "fall", "run")); Is(p.Length == 2, "one key file and one prompt while it runs: " + p.Length); o.A.Dispose(); Is(Directory.GetFiles(Path.Combine(home, "fall", "run")).Length == 0, "nothing is left behind");
  }
  static async Task<bool> Till(Func<bool> f, double seconds) { var t = Stopwatch.StartNew(); while (!f()) { if (t.Elapsed.TotalSeconds > seconds) return false; await Task.Delay(40); } return true; }
  static async Task Helping(string home) {
    using var o = new One(home, "help"); var told = new ConcurrentQueue<(string Title, string Text)>(); o.A.Told += (t, s) => told.Enqueue((t, s)); o.A.Start();
    Is((await o.Ask("עוזר מהר")).StartsWith("נתתי: «מהר» is under way"), "a helper gets a task: " + o.Said); Is(await Till(() => told.Count == 1, 20) && told.TryPeek(out var a) && a == ("מהר", "תשובה מהירה"), "its answer goes to the user, without what came before it: " + string.Join("|", told));
    var m = await o.Ask("מה חדש"); Is(m.Contains("שמעתי") && m.Contains("«מהר»") && m.Contains("תשובה מהירה"), "Claude hears of it with the next words: " + m); m = await o.Ask("מה חדש"); Is(m == "כלום", "only once: " + m);
    await o.Ask("עוזר מהר להחזיר"); Is(await Till(() => o.Said.EndsWith("קיבלתי: תשובה מהירה"), 20) && told.Count == 1, "an answer that comes back goes on with the work: " + o.Said); await Till(() => !o.Busy, 5);
    m = await o.Ask("חמישה"); Is(m.Contains("waits in line") && o.A.Going.Count == 5, "four at work and one in line: " + m); Is(await o.Ask("שלום") == "שלום לך" && o.A.Going.Count > 0, "and Claudi is free for the user meanwhile");
    var files = 0; await Till(() => (files = Directory.GetDirectories(Path.Combine(home, "help", "run")).Length) == 4, 10); Is(files == 4, "each with a place of its own: " + files); Is(await Till(() => told.Count == 6, 40) && await Till(() => o.A.Going.Count == 0, 5), "all five answered: " + string.Join("|", told.Select(x => x.Title)));
    Is(told.Select(x => x.Title).Distinct().Count() == 6, "the same title twice gets a number");
    await o.Ask("עוזר תקיעה"); Is((await o.Ask("עצור עוזרים")).Contains("stopped: תקיעה") && o.A.Going.Count == 0, "stopped by its title: " + o.Said); await o.Ask("עוזר תקיעה"); var w = Stopwatch.StartNew(); o.A.Rest(); Is(o.A.Going.Count == 0 && w.ElapsedMilliseconds < 2000, "and by the user"); await Task.Delay(400); Is(told.Count == 6, "one that was stopped says nothing");
    await o.Ask("עוזר שתיקה"); Is(await Till(() => told.Count == 7, 20) && told.Last().Text.StartsWith("לא הצלחתי לסיים"), "one without an answer says so: " + told.Last().Text);
    await o.Ask("עוזר נפילה"); Is(await Till(() => told.Count == 8, 40) && told.Last().Text == "המשכתי: משימה: נפילה", "one that fell still knows its task: " + told.Last().Text);
    await o.Ask("עוזר מחיקה"); Is(await Till(() => told.Count == 9, 20) && told.Last().Text.StartsWith("מחכה: NOT DONE"), "deleting that nobody asked for is not done: " + told.Last().Text);
    await o.Ask("תמחק את התיקייה הישנה"); Is(await Till(() => told.Count == 10, 20) && told.Last().Text == "בוצע", "deleting they asked for is done: " + told.Last().Text);
    await o.Ask("עוזר מבט"); Is(await Till(() => told.Count == 11, 20) && told.Last().Text.Contains("not a helper's tool"), "no eyes and no hands"); await o.Ask("עוזר תקיעה"); o.A.Dispose();
    Is(Directory.GetFiles(Path.Combine(home, "help", "run"), "*", SearchOption.AllDirectories).Length == 0, "nothing of theirs is left");
  }
  static async Task Away(string home) {
    using var o = new One(home, "away"); var trouble = 0; o.A.Trouble += _ => trouble++; o.A.Away = 0.4; o.A.Start();
    await o.Ask("שלום"); await Task.Delay(900); Is(await o.Ask("כמה סיכומים") == "0", "a short conversation is left as it is"); await o.Ask("ארוך"); await Task.Delay(1900); Is(!o.Busy, "summing up is not work the user sees"); var m = await o.Ask("כמה סיכומים"); Is(m == "1", "a long one is summed up while they are away: " + m);
    await o.Ask("ארוך"); await Task.Delay(700); var t = Stopwatch.StartNew(); m = await o.Ask("שלום"); Is(m == "שלום לך" && t.ElapsedMilliseconds < 700 && !o.Busy && trouble == 0, $"their word puts it off: {m} in {t.ElapsedMilliseconds}"); Is(await o.Ask("שלום") == "שלום לך", "and it goes on as usual");
  }
  static async Task Refused(string home) {
    using (var o = new One(home, "out", "out")) { o.A.Start(); Is(o.Trouble().StartsWith("קלוד לא מחובר לחשבון"), "not signed in is told at once"); File.WriteAllText(Path.Combine(home, "out", "mode"), ""); Is(await o.Ask("שלום") == "שלום לך", "and it works right after signing in"); }
    using (var o = new One(home, "quota")) { o.A.Start(); await o.Ask("מכסה"); var w = o.Trouble(); Is(w.StartsWith("נגמרה המכסה") && w.Contains("מתחדשת"), "quota: " + w); Is(await o.Ask("שלום") == "שלום לך", "after the quota"); }
    using (var o = new One(home, "dead", "dead")) { o.A.Start(); await o.Ask("שלום", 40); var w = o.Trouble(); Is(w.Contains("cannot run here"), "one that cannot start says why: " + w); }
    using (var o = new One(home, "none")) { o.A.Brain.Find = () => null; await o.Ask("שלום"); Is(o.Missing == 1, "not installed"); }
  }

  // ---- a Claude Code of our own
  static int Fake(string[] args) {
    var mode = File.ReadAllText(args[1]); if (mode == "dead") { Console.Error.WriteLine("this program cannot run here"); return 3; }
    var o = new StreamWriter(Console.OpenStandardOutput(), new UTF8Encoding(false)) { AutoFlush = true }; var i = new StreamReader(Console.OpenStandardInput(), new UTF8Encoding(false));
    string At(string k) => args[Array.IndexOf(args, k) + 1];
    var server = Json.Parse(File.ReadAllText(At("--mcp-config")))["mcpServers"]["pc"]; var prompt = File.ReadAllText(At("--system-prompt-file"));
    var lines = new BlockingCollection<string>(); var cut = new ManualResetEventSlim(); var later = new ConcurrentQueue<string>(); var sums = 0; using var h = new HttpClient();
    new Thread(() => { while (i.ReadLine() is { } l) { var j = Json.Parse(l); if (j["type"].Text == "control_request") cut.Set(); else lines.Add(j["message"]["content"].Text); } lines.CompleteAdding(); }) { IsBackground = true }.Start();
    void Out(object x) => o.WriteLine(Json.Write(x)); static Dictionary<string, object?> D(params (string, object?)[] p) => p.ToDictionary(x => x.Item1, x => x.Item2);
    void Event(Dictionary<string, object?> e) => Out(D(("type", "stream_event"), ("event", e)));
    void Say(string s) { Event(D(("type", "message_start"))); foreach (var w in s.Split(' ').Select((x, n) => n == 0 ? x : " " + x)) Event(D(("type", "content_block_delta"), ("delta", D(("type", "text_delta"), ("text", w))))); Event(D(("type", "message_stop"))); }
    string Tool(string n, Dictionary<string, object?> a) {
      Event(D(("type", "message_start"))); Event(D(("type", "content_block_start"), ("content_block", D(("type", "tool_use"), ("name", "mcp__pc__" + n))))); Event(D(("type", "message_stop")));
      var q = new HttpRequestMessage(HttpMethod.Post, server["url"].Text) { Content = new StringContent(Json.Write(D(("jsonrpc", "2.0"), ("id", 1), ("method", "tools/call"), ("params", D(("name", n), ("arguments", a))))), Encoding.UTF8, "application/json") }; q.Headers.TryAddWithoutValidation("Authorization", server["headers"]["Authorization"].Text);
      return Json.Parse(h.Send(q).Content.ReadAsStringAsync().Result)["result"]["content"][0]["text"].Text;
    }
    void End(bool wrong = false, string sub = "success", string text = "") => Out(D(("type", "result"), ("subtype", sub), ("is_error", wrong), ("result", text)));
    foreach (var whole in lines.GetConsumingEnumerable()) {
      var s = whole.StartsWith("(From ") && !whole.EndsWith("מה חדש") ? whole.Split([")\n\n"], StringSplitOptions.None).Last() : whole;
      Out(D(("type", "system"), ("subtype", "init"), ("mcp_servers", new object[0]))); cut.Reset();
      if (s.StartsWith("(warm-up")) { if (mode == "out") { Out(D(("type", "assistant"), ("error", "authentication_failed"), ("message", D(("content", new object[] { D(("type", "text"), ("text", "Not logged in · Please run /login")) }))))); End(true); } else { Say("ok"); End(); } continue; }
      if (s.StartsWith("[You stopped")) { if (later.TryDequeue(out var x) && x == "once") Say("סיימתי, הכול תקין."); End(); continue; }
      if (s.StartsWith("[The line to you fell")) { Say("המשכתי: " + prompt.Split('\n').Last()); End(); continue; }
      if (s.StartsWith("[The line to you got")) { Say("חזרתי."); End(); continue; }
      if (s.StartsWith("/compact")) { sums++; cut.Wait(1200); if (!cut.IsSet) Out(D(("type", "system"), ("subtype", "compact_boundary"), ("compact_metadata", D(("post_tokens", 9000))))); End(cut.IsSet, cut.IsSet ? "error_during_execution" : "success"); continue; }
      if (s.StartsWith("[your helper")) { Say("קיבלתי: " + s.Split(["not seen: "], StringSplitOptions.None)[1].TrimEnd(']')); End(); continue; }
      if (s.EndsWith("מה חדש")) { Say(s.StartsWith("(From Claudi itself") ? "שמעתי " + s : "כלום"); End(); continue; }
      if (s.StartsWith("משימה: ")) {
        switch (s.Substring(7).Split('\n')[0]) {
          case "מהר": Say("אני בודק"); Tool("remember", D(("fact", "אוהב תה"))); Say("תשובה מהירה"); break;
          case "לאט": Thread.Sleep(3000); Say("גמרתי"); break;
          case "תקיעה": cut.Wait(20000); break;
          case "נפילה": Say("מתחיל"); return 7;
          case "מבט": Say(Tool("look", [])); break;
          case "מחיקה": { var c = "rm -rf /tmp/claudi-no-such-folder"; var x = Tool("shell", D(("command", c))); if (x.StartsWith("NOT DONE") && s.Contains("own words: תמחק")) x = Tool("shell", D(("command", c), ("asked", "תמחק את התיקייה הישנה"))); Say(x.StartsWith("NOT DONE") ? "מחכה: " + x : "בוצע"); break; }
        }
        End(); continue;
      }
      if (s.StartsWith("עוזר ")) { var p = s.Split(' '); Say("נתתי: " + Tool("delegate", D(("title", p[1]), ("task", "משימה: " + p[1]), ("then", p.Length > 2 ? "return" : "tell")))); End(); continue; }
      if (s.StartsWith("[The background")) { Say("הבנייה הסתיימה."); End(); continue; }
      switch (s) {
        case "חמישה": { var all = ""; for (var n = 0; n < 5; n++) all += Tool("delegate", D(("title", "לאט"), ("task", "משימה: לאט"))) + "\n"; Say(all); End(); break; }
        case "עצור עוזרים": Say(Tool("delegate", D(("stop", "תקיעה")))); End(); break;
        case "תמחק את התיקייה הישנה": Tool("delegate", D(("title", "מחיקה"), ("task", "משימה: מחיקה"))); Say("מוחק"); End(); break;
        case "ארוך": Event(D(("type", "message_start"), ("message", D(("usage", D(("input_tokens", 5), ("cache_read_input_tokens", 200000))))))); Event(D(("type", "content_block_delta"), ("delta", D(("type", "text_delta"), ("text", "ארוך"))))); End(); break;
        case "כמה סיכומים": Say(sums.ToString()); End(); break;
        case "זיכרון": Say("נשמר: " + Tool("remember", D(("fact", "אוהב תה")))); End(); break;
        case "שתיקה פעם": Tool("remember", D(("fact", "אוהב תה"))); later.Enqueue("once"); End(); break;
        case "שתיקה תמיד": Tool("remember", D(("fact", "אוהב תה"))); later.Enqueue("never"); End(); break;
        case "קריסה": Say("מתחיל"); return 7;
        case "תקוע": Event(D(("type", "message_start"))); cut.Wait(); End(true, "error_during_execution"); break;
        case "ברקע": Tool("shell", D(("command", Child.Windows ? "Start-Sleep 3" : "sleep 3"), ("background", true), ("title", "בנייה"))); Say("זה רץ ברקע."); End(); break;
        case "מבט": { var t = Task.Run(() => Tool("look", [])); while (!t.IsCompleted && !cut.IsSet) Thread.Sleep(20); End(true, "error_during_execution"); break; }
        case "מכסה": Out(D(("type", "rate_limit_event"), ("rate_limit_info", D(("status", "rejected"), ("resetsAt", DateTimeOffset.UtcNow.AddHours(2).ToUnixTimeSeconds()))))); Out(D(("type", "assistant"), ("error", "rate_limit"), ("message", D(("content", new object[] { D(("type", "text"), ("text", "You've hit your session limit")) }))))); End(true); break;
        case "לאט": { Event(D(("type", "message_start"))); var n = 0; while (n++ < 30 && !cut.IsSet) { Event(D(("type", "content_block_delta"), ("delta", D(("type", "text_delta"), ("text", n + " "))))); Thread.Sleep(60); } if (cut.IsSet) { End(true, "error_during_execution"); break; } if (lines.TryTake(out var more)) Say("גם: " + more); End(); break; }
        default: Say(s.Contains("כלי שליחה") ? "יצא: " + Tool("act", []) : "שלום לך"); End(); break;
      }
    }
    return 0;
  }
}
