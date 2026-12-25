using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
namespace Claudi;

/// <summary>Helpers: long or separate tasks go on in the background, each with a Claude of its own, while the user goes on talking.</summary>
public sealed class Crew(Agent agent, string folder, string windows, IHands hands) : IDisposable {
  /// <summary>One task, from the words that began it to its answer.</summary>
  sealed class One(string title, string task, bool tell, Conversation talk) {
    public readonly string Title = title, Task = task; public readonly bool Tell = tell; public readonly Conversation Talk = talk;
    public string Lane = ""; public Tools? Tools; public Mcp? Mcp; public Action? Close; public volatile bool Over;
  }
  public const int Most = 4;
  readonly object key = new(); readonly List<One> at = []; readonly List<One> line = []; bool gone;
  public event Action? Changed;
  /// <summary>Its title, its answer, and whether the answer goes straight to the user.</summary>
  public event Action<string, string, bool>? Finished;
  public List<string> Going { get { lock (key) return at.Concat(line).Select(x => x.Title).ToList(); } }

  public string Give(J a) {
    if (a["stop"].Text.Trim() is { Length: > 0 } name) return Stop(name) is { Count: > 0 } l ? "stopped: " + string.Join(", ", l) : "ERROR: no helper by that name. At work: " + (Going is { Count: > 0 } g ? string.Join(", ", g) : "none");
    var task = a["task"].Text.Trim(); if (task.Length == 0) return "ERROR: say in task everything the helper has to know";
    var title = a["title"].Text.Trim(); if (title.Length == 0) title = "משימה"; if (title.Length > 60) title = title.Substring(0, 60).Trim();
    var tell = a["then"].Text != "return"; bool now;
    lock (key) {
      if (gone) return "ERROR: Claudi is closing"; if (line.Count >= 20) return "ERROR: twenty tasks are already waiting in line";
      var n = 2; var bare = title; while (at.Concat(line).Any(x => x.Title == title)) title = bare + " " + n++;
      line.Add(new(title, task, tell, agent.Talk.Lend())); now = at.Count < Most;
    }
    Next(); Changed?.Invoke();
    return $"«{title}» " + (now ? "is under way. " : $"waits in line: {Most} are already at work. ") + (tell ? "Its answer goes straight to the user; you will be told what it was." : "Its answer comes back to you.") + " Stay free for the user.";
  }

  /// <summary>Ends a helper by its title, or all of them. What it was doing gives no answer.</summary>
  public List<string> Stop(string name) {
    List<One> l; var all = name.Trim().ToLowerInvariant() is "all" or "הכול" or "הכל";
    lock (key) { l = at.Concat(line).Where(x => all || x.Title == name.Trim()).ToList(); if (l.Count == 0 && !all) l = at.Concat(line).Where(x => x.Title.IndexOf(name.Trim(), StringComparison.OrdinalIgnoreCase) >= 0).ToList(); foreach (var x in l) line.Remove(x); }
    foreach (var x in l) End(x, null); return l.Select(x => x.Title).ToList();
  }
  public void Dispose() { lock (key) gone = true; Stop("all"); SpinWait.SpinUntil(() => Volatile.Read(ref closing) == 0, 2000); }
  int closing;

  void Next() {
    while (true) {
      One o;
      lock (key) {
        if (gone || at.Count >= Most || line.Count == 0) return;
        o = line[0]; line.RemoveAt(0); o.Lane = Enumerable.Range(1, Most).Select(n => "w" + n).First(w => at.All(x => x.Lane != w)); at.Add(o);
      }
      try { Begin(o); } catch (Exception e) when (e is IOException or InvalidOperationException or UnauthorizedAccessException or System.Net.Sockets.SocketException) { End(o, "לא הצלחתי להתחיל. " + e.Message); }
    }
  }

  void Begin(One o) {
    var store = agent.Store; var q = new Turns(); var text = new StringBuilder(); var sent = false; var nudged = false; var began = DateTime.UtcNow;
    var t = new Tools(store, o.Talk, agent.Runs, hands) { Hub = agent.Hub, Lane = o.Lane, Pages = agent.Tools.Pages }; t.Small = agent.Tools.Small;
    var m = new Mcp(Tools.Helper, t.Call);
    // A line that had to be opened again still knows what it was asked.
    var b = new Brain(q, Path.Combine(folder, "run", o.Lane)) {
      Url = $"http://127.0.0.1:{m.Port}/mcp?lane={o.Lane}", Key = m.Key, Silence = 60, Find = () => agent.Brain.Find(), Working = () => t.Working, Model = () => store.Text("helper", "claude-opus-5-6"),
      System = () => Prompt.Helper(store, windows, DateTime.Now) + Tools.About(agent.Hub) + (sent ? "\n\n# The task you were given\n" + o.Task : ""),
    };
    b.Word += w => text.Append(w);
    b.Tool += _ => text.Clear();
    b.Broke += () => text.Clear();       // half an answer from a line that fell is not part of the answer
    b.Done += () => {
      var s = text.ToString().Trim(); text.Clear();
      if (s.Length == 0 && !nudged) { nudged = true; b.Say("[You stopped without an answer. If the task is not finished, finish it now, and then write the answer for the user.]"); return; }
      Log.Write($"helper {o.Lane}: {(s.Length > 0 ? "done" : "no answer")} in {(DateTime.UtcNow - began).TotalSeconds:0} s"); End(o, s.Length > 0 ? s : "לא הצלחתי לסיים. העוזר עצר בלי תשובה.");
    };
    b.Trouble += w => { Log.Write($"helper {o.Lane}: fell"); End(o, "לא הצלחתי לסיים. " + w); };
    b.Missing += () => End(o, "לא הצלחתי לסיים. Claude Code לא נמצא במחשב.");
    // Closing goes through the same line of turns, so that nothing is opened after it.
    lock (key) if (!o.Over) { o.Tools = t; o.Mcp = m; o.Close = () => { Interlocked.Increment(ref closing); q.Post(() => { try { b.Dispose(); } finally { Interlocked.Decrement(ref closing); } }); }; }
    if (o.Over) { m.Dispose(); return; }
    Log.Write($"helper {o.Lane}: started");
    var spoke = o.Talk.Spoke; q.Post(() => { if (o.Over) return; b.Say(o.Task + (spoke.Length > 0 ? "\n\n[The user's own words: " + Shared.Cut(spoke, 3000) + "]" : "")); sent = true; });
  }

  /// <summary>Everything of its own closes first, and only then the place is free for the next in line.</summary>
  void End(One o, string? text) {
    lock (key) { if (o.Over) return; o.Over = true; }
    o.Tools?.Stop(); o.Close?.Invoke(); o.Mcp?.Dispose(); if (o.Lane.Length > 0) agent.Tools.Pages?.Drop(o.Lane);
    lock (key) at.Remove(o); Next(); Changed?.Invoke();
    if (text != null) Finished?.Invoke(o.Title, text, o.Tell);
  }
}
