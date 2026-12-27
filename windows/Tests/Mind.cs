// Whoever thinks: a model on this computer, and the Claude app with Claudi as its hands.
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

static partial class Tests {
  /// <summary>Stands in for Ollama: answers by what was said last.</summary>
  sealed class Village : IDisposable {
    HttpListener http = new(); public readonly string At; public readonly ConcurrentQueue<J> Asked = new(); public volatile bool Pulled = true, Broken; public int Loads; readonly int port;
    public Village(bool open = true) { for (var n = 0; ; n++) { port = 32000 + Random.Shared.Next(12000); At = $"http://127.0.0.1:{port}"; try { Up(); break; } catch (HttpListenerException) when (n < 20) { } } if (!open) Down(); }
    public void Up() { var h = new HttpListener(); h.Prefixes.Add(At + "/"); h.Start(); http = h; _ = Task.Run(async () => { try { while (true) { var c = await h.GetContextAsync(); _ = Task.Run(() => One(c)); } } catch (Exception e) when (e is HttpListenerException or ObjectDisposedException or InvalidOperationException) { } }); }
    public void Down() => http.Close();
    public void Dispose() => http.Close();
    static string Line(string text, string more = "") => "{\"message\":{\"role\":\"assistant\",\"content\":" + Json.Write(text) + more + "},\"done\":false}\n";
    const string End = "{\"message\":{\"role\":\"assistant\",\"content\":\"\"},\"done\":true,\"done_reason\":\"stop\",\"prompt_eval_count\":900,\"eval_count\":20}\n";
    static string Call(string name, string args) => Line("", ",\"tool_calls\":[{\"function\":{\"name\":\"" + name + "\",\"arguments\":" + args + "}}]") + End;
    async Task One(HttpListenerContext c) {
      try {
        string b; using (var s = new StreamReader(c.Request.InputStream, Encoding.UTF8)) b = await s.ReadToEndAsync(); Json.TryParse(b, out var j); var path = c.Request.Url!.AbsolutePath;
        async Task Put(string t, int code = 200) { if (code != 200) c.Response.StatusCode = code; var x = Encoding.UTF8.GetBytes(t); await c.Response.OutputStream.WriteAsync(x); await c.Response.OutputStream.FlushAsync(); }
        if (path == "/api/version") await Put("{\"version\":\"0.30.0\"}");
        else if (path == "/api/tags") await Put(Pulled ? "{\"models\":[{\"name\":\"tiny:1b\",\"size\":900000000}]}" : "{\"models\":[]}");
        else if (path == "/api/show") await Put("{\"capabilities\":[\"completion\",\"tools\"],\"model_info\":{\"x.context_length\":32768}}");
        else if (path == "/api/pull") { await Put("{\"status\":\"pulling\",\"total\":100000000,\"completed\":25000000}\n"); await Task.Delay(300); if (Broken) await Put("{\"error\":\"write: no space left on device\"}\n"); else { Pulled = true; await Put("{\"status\":\"success\"}\n"); } }
        else if (path == "/api/chat") {
          var all = j["messages"].Items.ToList(); var last = all.LastOrDefault(); var said = last["content"].Text;
          if (j["options"]["num_predict"].Try(out var few) && few <= 2 || all.Count(m => m["role"].Text == "user") == 1 && said == "שלום" && all.Count == 2 && Loads == 0) { Interlocked.Increment(ref Loads); await Put(End); }
          else if (Broken) await Put("{\"error\":\"model runner has unexpectedly stopped\"}", 500);
          else { Asked.Enqueue(j);
            if (last["role"].Text == "tool") await Put(Line("ראיתי: " + said) + End);
            else if (said.Contains("תזכור")) await Put(Call("remember", "{\"fact\":\"אוהב קפה\"}"));
            else if (said.Contains("שלח")) await Put(Call("act", "{\"steps\":[{\"do\":\"click\",\"target\":\"שלח\"}]}"));
            else if (said.Contains("לאט")) { for (var i = 0; i < 60; i++) { await Put(Line("מילה ")); await Task.Delay(100); } await Put(End); }
            else if (said.Contains("כמה")) await Put(Line("היו " + all.Count(m => m["role"].Text == "user")) + End);
            else await Put(Line("שלום ") + Line("לך") + End);
          }
        } else await Put("{}", 404);
        c.Response.Close();
      } catch (Exception e) when (e is HttpListenerException or IOException or ObjectDisposedException or InvalidOperationException) { }
    }
  }

  static Task Minds(string home) => Task.WhenAll(Homely(home), Later(home), Fetching(home), Apped(home), Lines(home));

  static async Task Homely(string home) {
    using var v = new Village(); using var o = new One(home, "mind"); o.A.Local.Beat = 0.02; o.A.House.Open = () => false; o.A.Store.Set("localURL", v.At); o.A.Store.Set("brain", "local"); o.A.Redial();
    Is(await Till(() => o.A.Mind == o.A.Local && o.A.Local.Ready, 20), "a model of this computer is chosen and warm"); Is(o.A.House.Now == LocalHouse.Stand.Ready && o.A.House.Pick?.Model.Name == "tiny:1b", "the house knows it");
    Is((await o.Ask("שלום לך")).Trim() == "שלום לך", "local, an answer: " + o.Said); Is((await o.Ask("תזכור שאני אוהב קפה")).Contains("ראיתי: saved as memory"), "local, a tool: " + o.Said); Is(o.A.Store.Lines(false).Contains("אוהב קפה"), "local, the tool did it");
    Is(v.Asked.Any(j => j["messages"].Items.First()["content"].Text.Length > 300) && v.Asked.All(j => j["tools"].Items.All(t => t["function"]["name"].Text != "delegate")), "local, its own prompt and tools, without helpers");
    Is((await o.Ask("מה השעה")).Length > 0 && o.A.Talk.Spoke == "מה השעה", "local, the words of the user are known to the gate"); var held = await o.Ask("כתוב לו טיוטה ואל תשלח"); Is(held.Contains("NOT DONE") || held.Contains("CONFIRM") || held.Contains("לאשר"), "local, sending that nobody asked for is held: " + held);
    var w = o.Ask("לאט"); await Task.Delay(700); var t = Stopwatch.StartNew(); o.A.Stop(); await w; Is(t.ElapsedMilliseconds < 2000 && !o.Busy, "local, stop"); Is((await o.Ask("שלום לך")).Trim() == "שלום לך", "local, after a stop: " + o.Said);
    v.Broken = true; o.A.Ask("שלום לך"); Is(o.Trouble() is { Length: > 5 } s && !o.Busy, "local, a fault is told"); v.Broken = false; Is((await o.Ask("שלום לך")).Trim() == "שלום לך", "local, and it goes on afterwards: " + o.Said);
    var many = await o.Ask("כמה"); Is(many.Contains("היו ") && !many.Contains("היו 1"), "local, it knows what was said: " + many); o.A.Renew(); await Task.Delay(300); Is((await o.Ask("כמה")).Contains("היו 1"), "local, a new conversation is new: " + o.Said);
    o.A.Store.Set("brain", "cli"); o.A.Redial(); await Task.Delay(300); Is(await Till(() => o.A.Mind == o.A.Brain, 5) && await o.Ask("שלום") == "שלום לך" && !o.A.Local.Busy, "back to Claude Code: " + o.Said);
  }
  static async Task Later(string home) {
    using var v = new Village(false); using var o = new One(home, "later"); o.A.Local.Beat = 0.05; o.A.House.Open = () => false; o.A.Store.Set("localURL", v.At); o.A.Store.Set("brain", "local"); o.A.Redial();
    Is(o.Trouble().Length > 5, "nobody home is told once"); Is(await Till(() => o.A.House.Now == LocalHouse.Stand.None, 5), "and known"); v.Up(); Is(await Till(() => o.A.Local.Ready, 20), "it is found when it opens"); Is((await o.Ask("שלום לך")).Trim() == "שלום לך", "and answers: " + o.Said);
    v.Down(); await o.Ask("שלום לך", 30); Is(o.Trouble().Length > 5 && !o.Busy, "a server that closed is told"); v.Up(); Is((await o.Ask("שלום לך", 30)).Trim() == "שלום לך", "and is found again: " + o.Said);
  }
  static async Task Fetching(string home) {
    using var v = new Village { Pulled = false, Broken = true }; var s = new Store(Path.Combine(home, "fetch")); s.Set("localURL", v.At); var h = new LocalHouse(s, () => "") { Open = () => false, Free = () => 1e12 }; await h.Look(); Is(h.Now == LocalHouse.Stand.Empty && h.Ollama != null, "a server without a model");
    var seen = new ConcurrentQueue<double>(); var ready = 0; h.Changed += () => { if (h.Pull?.Part is { } p) seen.Enqueue(p); }; h.Fetched += () => ready++;
    await h.Fetch("tiny:1b", 1); Is(h.Pull?.Word == "נגמר המקום בכונן באמצע ההורדה." && !h.Fetching && ready == 0, "a download that failed says why: " + h.Pull); v.Broken = false; await h.Fetch("tiny:1b", 1);
    Is(h.Pull == null && ready == 1 && h.Now == LocalHouse.Stand.Ready && seen.Contains(0.25), "a download, and how far it got"); Is(s.Text("localModel") == v.At + "|tiny:1b", "what was fetched is chosen"); h.Free = () => 1e9; await h.Fetch("big", 6.6); Is(h.Pull?.Word?.Contains("אין מספיק מקום") == !Child.Windows || h.Pull?.Word != null, "no room is told before");
  }

  static async Task Apped(string home) {
    using var o = new One(home, "app"); var to = ""; var at = AppBrain.Stand.Missing; o.A.App.Look = () => at; o.A.App.Open = u => { to = u; return true; }; o.A.Store.Set("brain", "app"); o.A.Redial(); await Till(() => o.A.Mind == o.A.App, 5); await Task.Delay(300);
    Is(await o.Ask("תפתח את היומן") == AppBrain.Get, "no Claude app"); at = AppBrain.Stand.Coming; Is(await o.Ask("תפתח את היומן") == AppBrain.Coming && to == "", "the Claude app is on its way"); at = AppBrain.Stand.Off; Is(await o.Ask("תפתח את היומן") == AppBrain.Join && to == "", "not connected"); at = AppBrain.Stand.Restart; Is(await o.Ask("תפתח את היומן") == AppBrain.Close, "not open again yet");
    at = AppBrain.Stand.Ready; Is(await o.Ask("תפתח את היומן") == AppBrain.Wrote && to.StartsWith("claude://claude.ai/new?q=" + Uri.EscapeDataString("תפתח את היומן")), "the words are put in Claude as they are: " + to); Is(!o.Busy, "and Claudi is free");
    // the hands, as the Claude app has them
    var yes = false; var asked = new List<string>(); var folder = Path.Combine(home, "app"); using var hold = new ManualResetEventSlim(true);
    o.A.Lend(() => new Guest(o.A, folder, home, new NoHands(), "the guide", (g, w) => { lock (asked) asked.Add(g.Word + ": " + w); hold.Wait(5000); return yes; })); var came = 0; o.A.Guest!.Came += () => came++; var t = o.A.Guest.Tools;
    Task<Reply> Do(string name, object a) => t.Call(name, new J(a)); var send = new Dictionary<string, object?> { ["steps"] = new List<object?>() };
    var no = await Do("act", send); Is(no.Text.StartsWith("NOT DONE") && no.Text.Contains("did not approve") && asked.Count == 1, "a step that sends waits for a yes in a window: " + no.Text); yes = true; Is((await Do("act", send)).Text == "done" && asked.Count == 2, "with a yes it goes");
    hold.Reset(); var first = Task.Run(() => Do("act", send)); await Till(() => asked.Count == 3, 5); var other = await Do("shell", new Dictionary<string, object?> { ["command"] = "echo hi" }); Is(other.Bad && other.Text.Contains("waiting for the user's answer"), "nothing else is done meanwhile: " + other.Text); hold.Set(); Is((await first).Text == "done", "and then it goes on");
    Is((await Do("delegate", new Dictionary<string, object?>())).Bad && (await Do("release", new Dictionary<string, object?>())).Bad, "helpers and release are not lent"); Is((await Do("shell", new Dictionary<string, object?> { ["command"] = "echo hello" })).Text.Contains("hello"), "a command");
    var list = Tools.Lent().Select(x => new J(x)).ToList(); Is(list.Count == 7 && list.All(x => x["annotations"]["readOnlyHint"].Yes == x["name"].Text is "look" or "tools"), "seven tools, and the truth about what only reads"); 
    Is(list.All(x => !x["inputSchema"]["properties"].Has("confirmed") && !x["inputSchema"]["properties"].Has("asked")) && !list.First(x => x["name"].Text == "shell")["description"].Text.Contains("you are told the moment"), "it cannot say yes for the user, and is promised nothing");
    // the way from the Claude app: lines, through the small process
    var claude = new AnonymousPipeServerStream(PipeDirection.Out); var relay = new AnonymousPipeClientStream(PipeDirection.In, claude.ClientSafePipeHandle); var back = new AnonymousPipeServerStream(PipeDirection.Out); using var read = new StreamReader(new AnonymousPipeClientStream(PipeDirection.In, back.ClientSafePipeHandle), Encoding.UTF8);
    var run = new Relay(Guest.Door(folder), () => false) { Patience = 2, Beat = 0.1 }.Run(relay, back); async Task<J> Line(string s) { var b = Encoding.UTF8.GetBytes(s + "\n"); await claude.WriteAsync(b); await claude.FlushAsync(); var l = read.ReadLineAsync(); return await Task.WhenAny(l, Task.Delay(8000)) == l ? Json.Parse(await l ?? "{}") : default; }
    var hi = await Line("{\"jsonrpc\":\"2.0\",\"id\":0,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2025-06-18\"}}"); Is(hi["result"]["instructions"].Text == "the guide" && hi["id"].Raw is not null && came == 1, "Claude connects through the small process, and Claudi knows");
    var say = await Line("not json\n{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}\n{\"jsonrpc\":\"2.0\",\"id\":\"a\",\"method\":\"tools/call\",\"params\":{\"name\":\"remember\",\"arguments\":{\"fact\":\"גר בחיפה\"}}}"); Is(say["id"].Text == "a" && say["result"]["content"][0]["text"].Text.StartsWith("saved"), "a tool through it, in Hebrew: " + Json.Write(say.Raw)); Is(o.A.Store.Lines(false).Contains("גר בחיפה"), "and it was done");
    o.A.Lend(null); Is(!File.Exists(Guest.Door(folder)) && o.A.Guest == null, "taken back"); var gone = await Line("{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"tools/list\"}"); Is(gone["error"]["message"].Text == Relay.Closed && gone["id"].Int == 7, "a closed Claudi is told"); claude.Dispose(); Is(await Task.WhenAny(run, Task.Delay(5000)) == run, "it ends with Claude");
  }
  static async Task Lines(string home) {
    var door = Path.Combine(home, "door.json"); var woke = 0; Mcp? m = null; var calls = 0; async Task<J> Once(Relay r, string s) { var o = new MemoryStream(); await r.Run(new MemoryStream(Encoding.UTF8.GetBytes(s + "\n")), o); return Json.TryParse(Encoding.UTF8.GetString(o.ToArray()), out var j) ? j : default; }
    void Up() { m = new Mcp(() => [], async (n, _) => { Interlocked.Increment(ref calls); await Task.Delay(50); return new(n); }); Store.Put(door, Json.Write(new Dictionary<string, object?> { ["port"] = m.Port, ["key"] = m.Key })); }
    var ok = await Once(new Relay(door, () => { woke++; Up(); return true; }) { Patience = 5, Beat = 0.1 }, "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"x\"}}"); Is(ok["result"]["content"][0]["text"].Text == "x" && woke == 1 && calls == 1, "a closed Claudi is opened, and the call is made once");
    Store.Put(door, Json.Write(new Dictionary<string, object?> { ["port"] = m!.Port, ["key"] = "old" })); Is((await Once(new Relay(door, () => false) { Patience = 0.3, Beat = 0.1 }, "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"ping\"}"))["error"]["message"].Text == Relay.Strange, "another key is told"); m.Dispose();
    var cut = new System.Net.Sockets.TcpListener(IPAddress.Loopback, 0); cut.Start(); var got = 0; _ = Task.Run(async () => { try { while (true) { using var c = await cut.AcceptTcpClientAsync(); var b = new byte[4000]; if (await c.GetStream().ReadAsync(b) > 0) got++; } } catch (Exception e) when (e is System.Net.Sockets.SocketException or ObjectDisposedException or IOException) { } });
    Store.Put(door, Json.Write(new Dictionary<string, object?> { ["port"] = ((IPEndPoint)cut.LocalEndpoint).Port, ["key"] = "k" })); Is((await Once(new Relay(door, () => false) { Patience = 3, Beat = 0.1 }, "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\"}"))["error"]["message"].Text == Relay.Late && got == 1, "a line that broke in the middle is never sent twice: " + got); cut.Stop();
  }
}
