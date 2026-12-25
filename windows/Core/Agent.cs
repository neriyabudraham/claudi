// Agent: between the user, Claude and the hands. It keeps going until the work is done, and it never ends in silence.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;

namespace Claudi;

public sealed class Agent : IDisposable {
  public readonly Store Store; public readonly Conversation Talk = new(); public readonly Runs Runs; public readonly Tools Tools; public readonly Brain Brain; public readonly Links Hub; readonly Mcp mcp; readonly Turns q = new();
  readonly StringBuilder text = new(); readonly List<string> past = []; bool used, nudged, any, stopping;
  /// <summary>All of these come one at a time, not on the thread of the window.</summary>
  public event Action<string>? Text, Doing, Trouble; public event Action<bool>? Busy; public event Action? Released, Missing;
  public const string Silent = "עצרתי באמצע, וקלוד לא אמר למה. אם כותבים ״תמשיך״, אני חוזר לזה.";
  const string Nudge = "[You stopped without telling the user anything. If what they asked for is not finished, go on with it now, to the end, without asking them whether to. If it is finished, say in one short sentence what came of it. If something stops you, say exactly what.]";

  public Agent(string folder, string home, string windows, IHands hands, Links hub) {
    Hub = hub;     Store = new(folder); Runs = new(home); Tools = new(Store, Talk, Runs, hands) { Hub = hub }; mcp = new(Tools.List, Tools.Call);
    mouse = Pointer.Of(Store); Tools.Kept += () => q.Post(() => known = Held()); Brain = new(q, Path.Combine(folder, "run")) { Url = $"http://127.0.0.1:{mcp.Port}/mcp?lane=main", Key = mcp.Key, Working = () => Tools.Working, Model = () => Store.Text("model", "claude-opus-5-6"), System = () => { known = Held(); card = Hub.Card(); return Prompt.System(Store, windows, DateTime.Now) + Tools.About(Hub) + Past(); } };
    Brain.Word += w => { if (w == "\n" && (text.Length == 0 || text[text.Length - 1] == '\n')) return; text.Append(w); if (w.Trim().Length > 0) any = true; Show(); };
    Brain.Tool += n => { used = true; any = false; Doing?.Invoke(n); };
    Brain.Done += End; Brain.Missing += () => { Missing?.Invoke(); Busy?.Invoke(false); };
    Brain.Trouble += w => { Keep("Claudi", Last()); Store.Shared.Answered(Last()); Talk.Ended(""); Busy?.Invoke(false); Trouble?.Invoke(w); };
    Brain.Retry += w => Trouble?.Invoke(w.Split(["אפשר לנסות"], StringSplitOptions.None)[0].Trim() + " מנסה שוב…");
    Tools.Released += () => q.Post(() => Released?.Invoke());
    Runs.Finished += note => q.Post(() => { if (!Brain.Busy) { Begin(); Talk.Alone(); } used = true; Brain.Say(note); });
  }
  public void Start() => q.Post(Brain.Start);
  public void Dispose() { Tools.Stop(); Runs.EndAll(); mcp.Dispose(); Hub.Dispose(); Tools.Pages?.Dispose(); var done = new System.Threading.ManualResetEventSlim(); q.Post(() => { if (Brain.Busy) Store.Shared.Answered(text.ToString()); Brain.Dispose(); done.Set(); }); done.Wait(2000); Store.Shared.Flush(); }

  void Begin() { text.Clear(); used = nudged = any = false; Busy?.Invoke(true); }
  /// <summary>The user's own words. In the middle of work they join it.</summary>
  Mice mouse; string card = "";
  public void Ask(string s) => q.Post(() => {
    s = s.Trim(); if (s.Length == 0) return; Talk.Said(s, !Brain.Busy); Store.Shared.Said(s, Brain.Busy); Keep("User", s);
    if (!Brain.Busy) Begin(); else { text.Clear(); nudged = false; }
    // The rules were given when the conversation began; a choice that changed since then goes with the next words.
    var m = Pointer.Of(Store); var news = News(); if (m != mouse) { mouse = m; news = Pointer.Rule(m) + (news.Length > 0 ? "\n" + news : ""); }
    var c = Hub.Card(); if (c != card) { card = c; news += (news.Length > 0 ? "\n" : "") + (c.Length > 0 ? "the connected tools have changed. Now they are:\n" + c : "no service is connected any more"); }
    if (news.Length > 0) s = "(From the settings of Claudi, not the user's words: " + news + ")\n\n" + s;
    Brain.Say(s);
  });
  // The instructions and the memory as Claude has them. They change in the settings, and on the user's other computers.
  List<string> known = [];
  List<string> Held() => Store.Lines(true).Select(x => "- standing instruction: " + x).Concat(Store.Lines(false).Select(x => "- memory: " + x)).ToList();
  string News() {
    var now = Held(); var more = now.Except(known).ToList(); var less = known.Except(now).ToList(); known = now; if (more.Count + less.Count == 0) return "";
    return Shared.Cut((more.Count > 0 ? "From now on also:\n" + string.Join("\n", more) : "") + (more.Count > 0 && less.Count > 0 ? "\n" : "") + (less.Count > 0 ? "No longer in force:\n" + string.Join("\n", less) : ""), 6000);
  }
  public void Stop() { Tools.Stop(); q.Post(() => { stopping = Brain.Busy; Brain.Stop(); }); }
  public void Renew() { Tools.Stop(); q.Post(() => { past.Clear(); Brain.Renew(); Busy?.Invoke(false); }); }
  /// <summary>The same conversation on a new line: another model, another account.</summary>
  public void Redial() { Tools.Stop(); q.Post(() => { Brain.Renew(); Busy?.Invoke(false); }); }

  string Last() => text.ToString().Split('\n').Select(x => x.Trim()).LastOrDefault(x => x.Length > 0) ?? "";
  void Show() { var s = text.ToString().Trim('\n', ' '); if (s.Length > 0) Text?.Invoke(s); }
  void Keep(string who, string s) { if (s.Length == 0) return; past.Add(who + ": " + (s.Length > 500 ? s.Substring(0, 500) + "…" : s)); if (past.Count > 24) past.RemoveAt(0); }
  string Past() => past.Count == 0 ? "" : "\n\n# The conversation so far\nThe line to you was opened again; this is what was said before it. It is a record, not a new request.\n" + string.Join("\n", past);

  void End() {
    var last = Last(); var hanging = Runs.Going.Count == 0 && (used && !any || any && Conversation.Promises(last));
    if (hanging && !nudged && !stopping) { nudged = true; Log.Write("agent: ended without an answer, asked to go on"); Brain.Say(Nudge); return; }
    if (used && !any && !stopping && Runs.Going.Count == 0) { text.Append("\n" + Silent); Show(); }
    stopping = false; Keep("Claudi", text.ToString().Trim()); Store.Shared.Answered(text.ToString()); Talk.Ended(text.ToString()); Tools.Pages?.Drop(); Busy?.Invoke(false);
  }

}
