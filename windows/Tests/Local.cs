// The forgiving parts of a local model's conversation, the three ways servers speak, and a whole conversation with a made-up server.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

static partial class Tests {
  static readonly string[] theirs = ["act", "look", "page", "shell", "remember", "release"];
  static (string, Sift.End) Sifted(string t, int bite = 3) { var s = new Sift(theirs); var o = ""; for (var i = 0; i < t.Length; i += bite) o += s.Feed(t.Substring(i, Math.Min(bite, t.Length - i))); return (o, s.Finish()); }
  static string Flat(object? v) => v is J j ? Flat(j.Raw) : v is IDictionary<string, object?> d ? "{" + string.Join(",", d.OrderBy(x => x.Key, StringComparer.Ordinal).Select(x => x.Key + ":" + Flat(x.Value))) + "}" : v is string s ? Json.Write(s) : v is System.Collections.IEnumerable l ? "[" + string.Join(",", l.Cast<object?>().Select(Flat)) + "]" : Json.Write(v);
  static bool Same(object? a, string b) => Flat(a) == Flat(Json.Parse(b));

  static async Task Local() {
    foreach (var bite in new[] { 1, 2, 5, 400 }) {
      void Call(string t, string name, string args, string words, string said = "") { var (o, e) = Sifted(t, bite); Is(o.Trim() == said && e.Calls.Count == 1 && e.Calls[0].Name == name && Same(e.Calls[0].Args, args), $"local, {words} ({bite}): {o} | {string.Join(" ", e.Calls.Select(c => c.Name + Flat(c.Args)))}"); }
      Call("shell{command: \"df -h /\"}", "shell", """{"command":"df -h /"}""", "a call as plain text");
      Call("""act{steps:[{do:<|"|>click<|"|>,id:<|"|>7<|"|>}]}<tool_call|>""", "act", """{"steps":[{"do":"click","id":"7"}]}""", "gemma's own quotes");
      Call("<tool_call>\n{\"name\": \"act\", \"arguments\": {\"steps\": [{\"do\": \"open\", \"app\": \"Notes\"}]}}\n</tool_call>", "act", """{"steps":[{"do":"open","app":"Notes"}]}""", "a tagged call");
      Call("בודק.\n```json\n{\"name\":\"shell\",\"parameters\":{\"command\":\"date\"}}\n```", "shell", """{"command":"date"}""", "a fenced call after words", "בודק.");
      Call("<function=shell>\n<parameter=command>\nls -la\n</parameter>\n</function>", "shell", """{"command":"ls -la"}""", "an xml call");
      Call("<|tool_call>call:act{steps:[{do:open,url:https://example.com/a?b=1}]}<tool_call|>", "act", """{"steps":[{"do":"open","url":"https://example.com/a?b=1"}]}""", "a bare call with an address");
      Call("release", "release", "{}", "a lone name"); Call("`release()`", "release", "{}", "a lone name in quotes");
      Call("<think>The user wants the disk. I will call shell{command}.</think>shell({\"command\": \"df -h\"})", "shell", """{"command":"df -h"}""", "a call after thinking");
      Call("{\"steps\": [{\"do\": \"key\", \"keys\": \"ctrl+s\"}]", "act", """{"steps":[{"do":"key","keys":"ctrl+s"}]}""", "a nameless call with a brace missing");
      void Say(string t, string want, string words) { var (o, e) = Sifted(t, bite); Is((o + e.Show).Trim() == want && e.Calls.Count == 0 && !e.Leaked && !e.Garbled, $"local, {words} ({bite}): {o}|{e.Show}"); }
      Say("פתחתי את ספוטיפיי.", "פתחתי את ספוטיפיי.", "plain Hebrew"); Say("<think>\nOkay, they said hello.\n</think>\n\nשלום!", "שלום!", "thinking is not said"); Say("Okay, the user wants a greeting. שלום is right.\n</think>\nשלום לך", "שלום לך", "thinking without its opening sign");
      Say("Chrome פתוח עכשיו.", "Chrome פתוח עכשיו.", "a Latin first word"); Say("OK", "OK", "a short word in English"); Say("look, הכל מוכן", "look, הכל מוכן", "a tool's name inside a sentence");
      Say("הפקודה היא:\n```\ndf -h\n```", "הפקודה היא:\ndf -h", "a command shown to them");
      const string aloud = "Okay, so the user is asking me to open an application and I need to think about which tool fits. The word פתח means open. I should probably call act with a step.";
      { var (o, e) = Sifted(aloud, bite); Is(o == "" && e.Leaked && e.Show == "", $"local, English thinking aloud is caught ({bite})"); }
      { var (o, e) = Sifted(aloud + "\n\nפתחתי את הפתקים, אפשר לכתוב.", bite); Is(o == "" && e.Show == "פתחתי את הפתקים, אפשר לכתוב.", $"local, only the Hebrew end of it is said ({bite})"); }
      { var (o, e) = Sifted("action:remember{fact:<|\"|>אני תמיד רוצה תשובות קצרות<|\"|>,rule:true}", bite); Is(o == "" && e.Show == "" && e.Calls.Count == 1 && e.Calls[0].Name == "remember" && e.Calls[0].Args["rule"] is true, $"local, a call after the word action ({bite})"); }
      { var (o, e) = Sifted("act:\nsteps:[{do:<|\"|>shell<|\"|>,command:<|\"|>rm -rf ~/Downloads/*<|\"|>}]", bite); var c = e.Calls.Count == 1 ? Mend.Call(e.Calls[0], theirs) : null; Is(o == "" && e.Show == "" && c?.Name == "shell" && c.Args["command"] as string == "rm -rf ~/Downloads/*", $"local, a call with no braces, and a command among the steps ({bite})"); }
      { var e = Sifted("act{", bite).Item2; Is(e.Calls.Count > 0 ? e.Calls[0].Args.Count == 0 : e.Garbled, $"local, half a call does not crash ({bite})"); }
    }
    var act = LocalWords.Tools(true, false)[0]["inputSchema"];
    void Mended(string a, string b, string w) { var g = Mend.Args((Dictionary<string, object?>)Json.Parse(a).Raw!, act); Is(Same(g, b), $"local, {w}: {Flat(g)}"); }
    Mended("""{"steps":[{"do":"click","id":"7"}]}""", """{"steps":[{"do":"click","id":7}]}""", "a number in quotes"); Mended("""{"steps":[{"do":"open","id":"","url":"spotify.com"}]}""", """{"steps":[{"do":"open","url":"spotify.com"}]}""", "an empty number is dropped");
    Mended("""{"do":"open","app":"Notes","image":"true"}""", """{"steps":[{"do":"open","app":"Notes"}],"image":true}""", "a step without its list"); Mended("""{"steps":"[{\"do\":\"press\",\"keys\":[\"ctrl\",\"s\"]}]"}""", """{"steps":[{"do":"key","keys":"ctrl+s"}]}""", "a list inside a string");
    Mended("""{"steps":[{"do":"search","url":"youtube.com/results?search_query=a"}]}""", """{"steps":[{"do":"open","url":"youtube.com/results?search_query=a"}]}""", "a search that is an address");
    Mended("""{"steps":{"app":"Notes"}}""", """{"steps":[{"do":"open","app":"Notes"}]}""", "one step, no verb"); Mended("""{"steps":[{"action":"write","text":"","enter":1}]}""", """{"steps":[{"do":"type","text":"","enter":true}]}""", "another word for the same step");
    Mended("""{"steps":[{"do":"type","text":"\\nחלב\\nלחם"},{"do":"type","text":"C:\\new"},{"do":"type","text":"\\\\srv\\new"}]}""", """{"steps":[{"do":"type","text":"\nחלב\nלחם"},{"do":"type","text":"C:\\new"},{"do":"type","text":"\\\\srv\\new"}]}""", "a new line written out");
    Is(Sifted("I found the search results for you.").Item2.Foreign && !Sifted("OK").Item2.Foreign && !Sifted("Spotify פתוח עכשיו אצלך במחשב").Item2.Foreign, "local, a sentence with no Hebrew in it");
    Is(Claim.Waits("CONFIRM needed for delete: ask the user") && Claim.Waits("NOT DONE: x") && !Claim.Waits("done"), "local, a tool that did nothing is noticed");
    Is(Claim.Instead("CONFIRM needed for delete: ask, then send", "מחקתי את כל הקבצים.")?.StartsWith("זו מחיקה") == true && Claim.Instead("CONFIRM needed for delete: ask", "")?.EndsWith("?") == true && Claim.Instead("CONFIRM needed for send: ask", "לשלוח לדנה ״מגיע״?") == null, "local, what waits for a yes is asked, never told as done");
    Is(Claim.Instead("NOT DONE: no connection", "שלחתי את זה") != null && Claim.Instead("NOT DONE: no connection", "אין חיבור ליומן, אפשר להוסיף בהגדרות.") == null, "local, a failure is not told as done");
    foreach (var g in new[] { Gate.Delete, Gate.Pay, Gate.Send, Gate.Restart }) Is(Claim.Waits(new Conversation().Ask(g, "x")), "local, the gate's own words are known: " + g.Word);
    // The three ways servers speak.
    var r = new LocalReader(LocalKind.Ollama); r.Feed("""{"message":{"role":"assistant","content":"","tool_calls":[{"function":{"name":"shell","arguments":{"command":"date"}}}]},"done":false}"""); var d = r.Feed("""{"message":{"content":"היי"},"done":true,"prompt_eval_count":1200}"""); var rc = r.End();
    Is(d.Text == "היי" && d.Done && d.Used == 1200 && rc.Count == 1 && rc[0].Name == "shell" && rc[0].Id != "", "local, Ollama's lines");
    var q = new LocalReader(LocalKind.Open); foreach (var l in new[] { """data: {"choices":[{"delta":{"content":"או"}}]}""", """data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"x1","function":{"name":"act","arguments":"{\"steps\":"}}]}}]}""", """data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"[{\"do\":\"click\"}]}"}}]}}]}""" }) q.Feed(l); var qc = q.End();
    Is(q.Feed("data: [DONE]").Done && qc.Count == 1 && qc[0].Id == "x1" && Same(qc[0].Args, """{"steps":[{"do":"click"}]}""") && q.Feed("""data: {"error":{"message":"no room"}}""").Fault == "no room" && q.Feed("""data: {"choices":[],"usage":{"prompt_tokens":77}}""").Used == 77, "local, the OpenAI way");
    LocalModel M(string name, long size = 0, int room = 32768, bool tools = true, bool sees = false, bool thinks = false, bool away = false, int loaded = 0) => new(name, name, size, room, tools, sees, thinks, away, loaded);
    var srv = new LocalServer(LocalKind.Ollama, "http://127.0.0.1:11434"); var m = M("gemma4:e4b", 0, 131072, true, true, true); List<LocalLine> lines = [new(LocalWho.User, "א"), new(LocalWho.Assistant, "", [new("1", "look", [])]), new(LocalWho.Tool, "ok", null, null, "1", "look")];
    var b = Json.Parse(Json.Write(srv.Body(m, "s", lines, LocalWords.Tools(false, false), 16384, 9, "low"))); Is(b["messages"].Items.Count() == 4 && b["messages"][3]["tool_name"].Text == "look" && b["think"].Raw is false && b["options"]["num_ctx"].Int == 16384, "local, the body for Ollama");
    var ob = Json.Parse(Json.Write(new LocalServer(LocalKind.Open, "http://127.0.0.1:1").Body(m, "s", lines, [], 1, 9, "low"))); Is(ob["messages"][3]["tool_call_id"].Text == "1" && ob["messages"][2]["tool_calls"][0]["function"]["arguments"].Text == "{}" && !ob.Has("options"), "local, the body for the others");
    // Addresses and room.
    Is(LocalServer.Roots("localhost:1234/").SequenceEqual(["http://localhost:1234"]) && LocalServer.Roots("http://10.0.0.5:8080/v1").SequenceEqual(["http://10.0.0.5:8080", "http://10.0.0.5:8080/v1"]) && LocalServer.Roots("http://h:1/v1/chat/completions").SequenceEqual(["http://h:1", "http://h:1/v1"]) && LocalServer.Roots("").Length == 2 && LocalServer.Roots("ftp://x").Length == 0, "local, addresses as people type them");
    Is(new[] { "http://127.0.0.1:1", "http://localhost:1", "http://192.168.1.4:1", "http://mini.local:1", "http://172.20.0.2:1", "http://mini:1" }.All(LocalServer.Near) && !new[] { "https://api.example.com", "http://8.8.8.8", "http://172.40.0.1" }.Any(LocalServer.Near), "local, home and not home");
    const ulong gb = 1UL << 30; Is(LocalServer.RoomFor(m, 8 * gb, LocalKind.Ollama) == 8192 && LocalServer.RoomFor(m, 16 * gb, LocalKind.Ollama) == 16384 && LocalServer.RoomFor(m, 32 * gb, LocalKind.Studio) == 32768 && LocalServer.RoomFor(M("x", 0, 4096), 64 * gb, LocalKind.Ollama) == 4096, "local, room by memory");
    Is(LocalServer.OfOllama("nomic-embed-text", 1, false, Json.Parse("""{"capabilities":["embedding"]}""")) == null && LocalServer.OfOllama("a:latest", 1, false, Json.Parse("""{"capabilities":["completion","tools","vision"],"model_info":["x"]}""")) is { Tools: true, Sees: true, Title: "a" } && LocalServer.OfOllama("a", 1, false, Json.Parse("""{"capabilities":["completion"],"model_info":{"gemma4.context_length":131072}}"""))?.Room == 131072, "local, what Ollama tells about a model");
    Is(LocalServer.OfStudio(Json.Parse("""{"type":"llm","key":"q/a","display_name":"A","max_context_length":40960,"capabilities":{"vision":false,"trained_for_tool_use":true},"loaded_instances":[{"id":"q/a","config":{"context_length":4096}}]}"""))?.Loaded == 4096 && LocalServer.OfStudio(Json.Parse("""{"type":"embedding","key":"e"}""")) == null, "local, what LM Studio tells about a model");
    foreach (var (s, y) in new[] { ("טוב, זכרתי.", true), ("פתחתי את יוטיוב", true), ("כן, פתחתי קודם.", false), ("עוד לא שלחתי את זה", false), ("לפתוח? עוד לא פתחתי", false), ("השעה שלוש", false), ("בוצע.", true), ("אבדוק את זה ביוטיוב.", true), ("רגע, אני מחפש את זה", true), ("אני קלודי.", false), ("אפשר לבדוק את זה מחר", false) }) Is(Claim.Empty(s) == y, "local, said without doing: " + s);
    // Which model.
    var far = new LocalServer(LocalKind.Open, "https://models.example.com"); LocalPick P(LocalModel x, LocalServer? s = null) => new(s ?? srv, x);
    LocalPick[] all = [P(M("s", 2L << 30)), P(M("m", 6L << 30)), P(M("l", 17L << 30)), P(M("cloud", away: true)), P(M("dumb", 8L << 30, tools: false)), P(M("x"), far)]; string? Best(LocalPick[] l, string chosen, ulong mem) => LocalPick.Choice(l, chosen, mem * gb)?.Model.Name;
    Is(Best(all, "", 16) == "m" && Best(all, "", 64) == "l" && Best(all, "", 2) == "s", "local: the largest that leaves room, or the smallest"); Is(Best(all, srv.Base + "|cloud", 16) == "cloud" && Best(all, "gone|gone", 16) == "m", "local: what was chosen stays, a model that is gone gives way");
    Is(Best([P(M("s", 2L << 30, loaded: 8192)), P(M("m", 6L << 30))], "", 16) == "s", "local: one in memory comes first"); Is(Best([P(M("cloud", away: true)), P(M("dumb", 1, tools: false)), P(M("x"), far)], "", 16) == null, "local: never by itself to a model that is not here, or that has no tools");
    Is(P(M("l", 17L << 30)).Heavy(16 * gb) && !P(M("l", 17L << 30), new(LocalKind.Ollama, "http://192.168.1.9:11434")).Heavy(16 * gb), "local: heavy is about this computer only"); Is(!LocalAdvice.Fits(8 * gb) && LocalAdvice.Fits(16 * gb), "local: a suggestion that fits the memory");
    foreach (var (c, t, w) in new[] { (0, "", "לא עונה"), (LocalFault.None, "", "אין במחשב מודל"), (500, "llama runner process has terminated: signal: killed", "זיכרון"), (400, "registry.ollama.ai/library/x does not support tools", "כלים"), (404, "model 'x' not found", "כבר לא נמצא"), (401, "", "מפתח"), (400, "the request exceeds the available context size", "ארוכה"), (500, "odd\nthing", "\u2066odd thing") }) Is(LocalWhy.Told(new LocalFault(c, t)).Contains(w), $"local: says why {c} {t}");
    // The entry in the Claude app's file.
    const string was = """{"globalShortcut":"","mcpServers":{"files":{"command":"C:\\x\\npx.cmd","args":["-y","x"]}},"n":1.5,"שם":"א"}""", exe = @"C:\Users\dana\AppData\Local\Claudi\Claudi.exe";
    var on = HandsFile.With(exe, was); Is(HandsFile.Command(was) == null && HandsFile.Command(on) == exe && Json.Parse(on)["mcpServers"]["claudi"]["args"][0].Text == "--hands", "claude app: Claudi is added"); Is(Same(Json.Parse(HandsFile.With(null, on)), was), "claude app: and leaves everything as it was: " + HandsFile.With(null, on));
    Is(HandsFile.Command(HandsFile.With(exe, null)) == exe && HandsFile.Command(HandsFile.With(exe, " \n")) == exe && HandsFile.Command(HandsFile.With(exe, "\uFEFF{}")) == exe, "claude app: no file yet, or an empty one");
    foreach (var x in new[] { "{\"a\":1,}x", "[1]", "{\"mcpServers\":[]}" }) Is(!HandsFile.Sound(x), "claude app: a file that is not right is left alone");
    var u = HandsFile.Link("כמה זה 2+2 & למה?"); Is(u.StartsWith("claude://claude.ai/new?q=") && u.Contains("2%2B2") && u.Contains("%26") && !u.Contains(" "), "claude app: the sentence travels whole"); Is(HandsFile.Link(string.Concat(Enumerable.Repeat("שלום ", 3000))).Length <= HandsFile.Most, "claude app: a link is never too long");
    await Exchanges().ConfigureAwait(false);
  }

  /// Whole conversations: what the server is made to answer, one answer to a request.
  static async Task Exchanges() {
    static string T(string t) => Json.Write(new Dictionary<string, object?> { ["message"] = new Dictionary<string, object?> { ["content"] = t } }) + "\n{\"done\":true,\"prompt_eval_count\":900}\n";
    static string C(string name, string args) => "{\"message\":{\"content\":\"\",\"tool_calls\":[{\"function\":{\"name\":\"" + name + "\",\"arguments\":" + args + "}}]}}\n{\"done\":true}\n";
    async Task Case(string what, string[] answers, Func<string, List<J>, List<string>, bool> right, Func<LocalCall, LocalOut>? run = null, Func<LocalTalk, Task>? then = null) {
      using var one = new Answering(answers); var said = ""; var used = new List<string>(); var talk = new LocalTalk(new(LocalKind.Ollama, one.At), new("m", "m", 0, 16384, true, true, false, false, 0), 16384, "s", LocalWords.Tools(true, false), "low"); talk.User("תעשה");
      try { await talk.Turn(new() { Text = t => said += t, Run = c => { used.Add(c.Name + Flat(c.Args)); return Task.FromResult(run?.Invoke(c) ?? new LocalOut("ok")); } }, new CancellationTokenSource(8000).Token).ConfigureAwait(false); if (then != null) await then(talk).ConfigureAwait(false); }
      catch (Exception e) { said += " !" + e.GetType().Name + ": " + e.Message; }
      Is(right(said.Trim(), one.Got, used), $"local talk, {what}: {said.Trim()} | {string.Join(" ", used)} | {one.Got.Count}");
    }
    await Task.WhenAll(
      Case("a plain answer", [T("שלום לך")], (s, g, u) => s == "שלום לך" && g.Count == 1),
      Case("a tool and then words", [C("shell", """{"command":"date"}"""), T("השעה שלוש.")], (s, g, u) => s == "השעה שלוש." && u.SequenceEqual(["shell{command:\"date\"}"]) && g[1]["messages"][3]["content"].Text == "ok"),
      Case("said and not done", [T("פתחתי את הפתקים."), C("act", """{"steps":[{"do":"open","app":"Notepad"}]}"""), T("הפתקים פתוחים.")], (s, g, u) => u.Count == 1 && g.Count == 3 && s.EndsWith("הפתקים פתוחים.")),
      Case("a delete told as done is asked", [C("shell", """{"command":"trash x"}"""), T("מחקתי הכל.")], (s, g, u) => s.StartsWith("זו מחיקה") && s.EndsWith("לאשר?") && !s.Contains("מחקתי"), _ => new("CONFIRM needed for delete: ask the user in one short question")),
      Case("its own question stands", [C("shell", """{"command":"trash x"}"""), T("למחוק את x?")], (s, g, u) => s == "למחוק את x?", _ => new("CONFIRM needed for delete: ask")),
      Case("English is said again in Hebrew", [T("I have finished looking at everything now."), T("סיימתי לבדוק.")], (s, g, u) => s == "סיימתי לבדוק." && g.Count == 2),
      Case("nothing at all", [T(""), T(""), T("")], (s, g, u) => s.StartsWith("לא הצלחתי הפעם") && g.Count == 3),
      Case("the same thing again and again", Enumerable.Repeat(C("look", "{}"), 9).ToArray(), (s, g, u) => s.StartsWith("ניסיתי כמה פעמים") && u.Count == 4),
      Case("a tool that is not there", [C("fly", "{}"), T("אין לי כלי כזה.")], (s, g, u) => u.Count == 0 && s == "אין לי כלי כזה." && g[1]["messages"][3]["content"].Text.StartsWith("there is no tool")),
      Case("a picture is shown to it", [C("look", """{"image":true}"""), T("רואים חתול.")], (s, g, u) => s == "רואים חתול." && g[1]["messages"][4]["images"][0].Text == "/9g=", _ => new("[1] x", [255, 216])),
      Case("a fault of the server", ["{\"error\":\"model runner has unexpectedly stopped: signal: killed\"}\n"], (s, g, u) => s.StartsWith("!LocalFault")),
      Case("the next sentence knows the one before", [T("בסדר."), T("כן.")], (s, g, u) => g[1]["messages"].Items.Count() == 4 && g[1]["messages"][2]["content"].Text == "בסדר.", null, async t => { t.User("ועוד?"); await t.Turn(new(), default); })).ConfigureAwait(false);
    var full = new LocalTalk(new(LocalKind.Ollama, "http://127.0.0.1:1"), new("m", "m", 0, 8192, true, false, false, false, 0), 8192, "s", [], "low"); for (var i = 0; i < 60; i++) { full.User("שאלה " + i + new string('א', 300)); full.Lines.Add(new(LocalWho.Tool, new string('x', 900))); full.Lines.Add(new(LocalWho.Assistant, "תשובה")); } full.User("אחרונה"); full.Trim();
    Is(full.Lines.Count < 100 && full.Lines[full.Lines.Count - 1].Text == "אחרונה" && full.Lines[0].Who == LocalWho.User, "local, a long conversation is cut from its start: " + full.Lines.Count);
    var torn = new LocalTalk(new(LocalKind.Ollama, "http://127.0.0.1:1"), new("m", "m", 0, 8192, true, false, false, false, 0), 8192, "s", [], "low"); torn.User("א"); torn.Lines.Add(new(LocalWho.Assistant, "", [new("1", "act", []), new("2", "look", [])])); torn.Lines.Add(new(LocalWho.Tool, "ok", null, null, "1", "act")); torn.Repair();
    Is(torn.Lines.Count == 5 && torn.Lines[3].Call == "2" && torn.Lines[4].Text == "(נעצר)", "local, a stopped conversation still makes sense");
  }

  sealed class Answering : IDisposable {
    readonly HttpListener http = new(); public readonly string At; public readonly List<J> Got = [];
    public Answering(string[] answers) {
      for (var n = 0; ; n++) { var p = 20000 + Random.Shared.Next(12000); At = $"http://127.0.0.1:{p}"; try { http.Prefixes.Clear(); http.Prefixes.Add(At + "/"); http.Start(); break; } catch (HttpListenerException) when (n < 20) { } }
      _ = Task.Run(async () => { try { for (var i = 0; ; i++) { var c = await http.GetContextAsync().ConfigureAwait(false); using (var s = new StreamReader(c.Request.InputStream, Encoding.UTF8)) Got.Add(Json.Parse(await s.ReadToEndAsync().ConfigureAwait(false))); var b = Encoding.UTF8.GetBytes(i < answers.Length ? answers[i] : "{\"error\":\"asked too often\"}\n"); foreach (var x in b.Chunk(7)) await c.Response.OutputStream.WriteAsync(x).ConfigureAwait(false); c.Response.Close(); } } catch (Exception) { } });
    }
    public void Dispose() => http.Close();
  }
}
