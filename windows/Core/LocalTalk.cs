// A conversation with a model that runs on the user's own computer: ask, run the tools it wants, hand back what they said, until it answers.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

/// What the conversation needs from outside. Extra = something the user added in the middle; Over = the work ended by itself.
public sealed class LocalWays { public Action<string> Text = _ => { }, Tool = _ => { }; public Action Alive = () => { }; public Func<LocalCall, Task<LocalOut>> Run = _ => Task.FromResult(new LocalOut("")); public Func<string?> Extra = () => null; public Func<bool> Over = () => false; }

public sealed class LocalTalk {
  readonly LocalServer server; readonly LocalModel model; readonly int room; readonly string system, effort; readonly List<J> tools; readonly List<string> names; readonly int most;
  public readonly List<LocalLine> Lines = []; double ratio = 2.6; public int Used { get; private set; }          // characters to a token, learned from what the server counts
  public LocalTalk(LocalServer server, LocalModel model, int room, string system, IEnumerable<J> tools, string effort) {
    this.server = server; this.model = model; this.room = room; this.system = system; this.effort = effort; this.tools = tools.ToList(); names = this.tools.Select(t => t["name"].Text).ToList(); most = system.Length + this.tools.Sum(t => t.ToString().Length);
  }
  void Add(LocalWho who, string text, List<LocalCall>? calls = null, List<byte[]>? pics = null, LocalCall? of = null) => Lines.Add(new(who, text, calls, pics, of?.Id ?? "", of?.Name ?? ""));
  public void User(string text) => Add(LocalWho.User, text);
  int Size(LocalLine l) => l.Text.Length + l.Calls.Sum(c => c.Name.Length + Json.Write(c.Args).Length) + 12 + (int)(l.Pics.Count * 900 * ratio);
  int All() => Lines.Sum(Size);
  static bool Asked(LocalLine l) => l.Who == LocalWho.User && !l.Text.StartsWith("[", StringComparison.Ordinal);
  public void Trim() {
    var p = Lines.FindLastIndex(l => l.Pics.Count > 0); for (var i = 0; i < p; i++) Lines[i].Pics = [];          // an old picture of the screen only misleads
    var top = (int)((room - 2048) * ratio) - most; if (All() <= top * 8L / 10) return; var now = Math.Max(0, Lines.FindLastIndex(Asked));
    for (var i = 0; i < Lines.Count - 2; i++) if (Lines[i].Who == LocalWho.Tool && Lines[i].Text.Length > 300) { Lines[i].Text = Lines[i].Text.Substring(0, 200) + "\n(shortened)"; if (All() < top * 6L / 10) return; }
    while (All() > top / 2 && now > 0) { var n = Lines.FindIndex(1, Asked); if (n <= 0 || n > now) break; Lines.RemoveRange(0, n); now -= n; }
  }
  /// After a stop the conversation must still make sense to the server.
  public void Repair() {
    if (Lines.LastOrDefault(l => l.Who == LocalWho.Assistant) is { Calls.Count: > 0 } a) { var done = new HashSet<string>(Lines.Where(l => l.Who == LocalWho.Tool).Select(l => l.Call)); foreach (var c in a.Calls) if (!done.Contains(c.Id)) Add(LocalWho.Tool, "stopped by the user", of: c); }
    if (Lines.Count > 0 && Lines[Lines.Count - 1].Who != LocalWho.Assistant) Add(LocalWho.Assistant, "(נעצר)");
  }
  /// The model in memory and the long prompt read, before they speak: the first answer then starts at once.
  public async Task Warm(CancellationToken stop) {
    await server.Load(model, room, stop).ConfigureAwait(false); var b = server.Body(model, system, [new(LocalWho.User, "שלום")], tools, room, 1, "low"); var r = new LocalReader(server.Kind); string? bad = null;
    await server.Stream(b, l => bad ??= r.Feed(l).Fault, stop).ConfigureAwait(false); if (bad != null) throw new LocalFault(500, bad);
  }
  public async Task Turn(LocalWays w, CancellationToken stop) {
    int nudges = 0, same = 0; var last = ""; bool acted = false, bad = false, check = false, told = false; string? held = null;
    void Say(string t) { Add(LocalWho.Assistant, t); w.Text(t + "\n"); }
    for (var round = 0; round < 25; round++) {
      stop.ThrowIfCancellationRequested(); Trim(); var sent = most + All(); var sift = new Sift(names); var r = new LocalReader(server.Kind); var spoke = ""; string? fault = null;
      void Put(string t) { if (t.Length == 0) return; if (held != null) { spoke += t; return; } var mute = check && !acted && !spoke.Any(char.IsLetter); spoke += t; if (!mute) w.Text(t); else if (spoke.Any(char.IsLetter)) w.Text(spoke); }
      await server.Stream(server.Body(model, system, Lines, tools, room, effort == "high" ? 6000 : 3000, effort), l => {
        w.Alive(); var b = r.Feed(l); fault ??= b.Fault; if (fault != null) return; Put(sift.Feed(b.Text)); if (b.Used > 0) { Used = b.Used; if (sent > 4000) ratio = Math.Min(6, Math.Max(1.2, (double)sent / b.Used)); }
      }, stop).ConfigureAwait(false);
      if (fault != null) throw new LocalFault(500, fault); stop.ThrowIfCancellationRequested(); var end = sift.Finish(); var calls = r.End();
      if (calls.Count == 0) { calls = end.Calls; if (end.Foreign && calls.Count == 0 && !told) { told = true; Add(LocalWho.Assistant, end.Show); Add(LocalWho.User, "[Say that in Hebrew, in one short sentence. If they asked for words in another language, say those words.]"); continue; } Put(end.Show); }
      calls = calls.Select(c => Mend.Call(c, names)).ToList(); foreach (var c in calls) if (tools.FirstOrDefault(t => t["name"].Text == c.Name)["inputSchema"] is { IsObject: true } s) c.Args = Mend.Args(c.Args, s);
      var words = spoke.Trim();
      if (held is { } h) { held = null; if (calls.Count == 0 && Claim.Instead(h, words) is { } t) { Say(t); return; } if (words.Length > 0) w.Text(words); }          // nothing is said to be done while it waits for their yes
      if (calls.Count == 0) {
        if (check && !acted && words.Length > 0 && !words.Any(char.IsLetter)) { Lines.RemoveAt(Lines.Count - 1); return; }           // it had nothing to do after all
        if (!acted && !check && Claim.Empty(words)) { check = true; Add(LocalWho.Assistant, words); w.Text("\n"); Add(LocalWho.User, "[You called no tool, so nothing happened yet. If they asked for an action, call the tool now. If they did not, answer with a single dot.]"); continue; }
        if (words.Length > 0) { Add(LocalWho.Assistant, words); w.Text("\n"); if (w.Extra() is not { } x) return; User(x); continue; }
        if (++nudges > 2) { Say(acted && !bad ? "בוצע." : "לא הצלחתי הפעם. אפשר לנסות לבקש במילים אחרות?"); return; }
        Add(LocalWho.Assistant, "…"); Add(LocalWho.User, end.Garbled ? "[That tool call could not be read. Make the call again, as a real tool call.]" : end.Leaked ? "[Do not think aloud. Call a tool now, or answer in Hebrew in one short sentence.]"
          : acted ? "[Tell them in one short Hebrew sentence what was done or found.]" : "[Your answer was empty. Call a tool now, or answer in Hebrew in one short sentence.]"); continue;
      }
      Add(LocalWho.Assistant, words, calls); if (words.Length > 0) w.Text("\n"); byte[]? pic = null;
      foreach (var c in calls) {
        stop.ThrowIfCancellationRequested(); w.Tool(c.Name); var sign = c.Name + Json.Write(c.Args); same = sign == last ? same + 1 : 0; last = sign; LocalOut o;
        if (same >= 4) { Add(LocalWho.Tool, "stopped: the same call again and again", of: c); const string t = "ניסיתי כמה פעמים וזה לא הסתדר. אפשר לנסות לבקש אחרת."; Repair(); Lines[Lines.Count - 1].Text = t; w.Text(t + "\n"); return; }
        if (!names.Contains(c.Name)) o = new($"there is no tool named {c.Name}. The tools are: {string.Join(", ", names)}", null, true); else { o = await w.Run(c).ConfigureAwait(false); acted = true; }
        stop.ThrowIfCancellationRequested(); bad = o.Bad; var text = o.Text; if (Claim.Waits(text)) held = text; if (same >= 2) text += $"\n(You made this exact call {same + 1} times. Try something else, or tell them what is in the way.)";
        var top = Math.Max(1500, (int)(room * ratio * 0.3)); if (text.Length > top) text = text.Substring(0, top) + "\n(cut: there was more)"; Add(LocalWho.Tool, text.Length == 0 ? "ok" : text, of: c); if (o.Jpeg != null && model.Sees) pic = o.Jpeg;
      }
      if (pic != null) Add(LocalWho.User, "[The picture from the last tool.]", null, [pic]);
      if (w.Over()) return; if (w.Extra() is { } more) User(more);
    }
    Say("זה נהיה ארוך מדי, אז עצרתי כאן. להמשיך?");
  }
}
