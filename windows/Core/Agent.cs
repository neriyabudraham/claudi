// Agent: between the user, Claude and the hands. It keeps going until the work is done, and it never ends in silence.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;

namespace Claudi;

public sealed class Agent : IDisposable {
  public readonly Store Store; public readonly Conversation Talk = new(); public readonly Runs Runs; public readonly Tools Tools; public readonly Brain Brain; public readonly LocalBrain Local; public readonly AppBrain App; public readonly LocalHouse House; public readonly Links Hub; public readonly Crew Crew; readonly Mcp mcp; readonly Turns q = new();
  /// <summary>Whoever thinks now: Claude Code, a model on this computer, or the Claude app.</summary>
  public IBrain Mind { get; private set; }
  /// <summary>What it is waiting for before it can answer, such as a model that is being loaded.</summary>
  public string? Note { get; private set; } public event Action? Noted;
  /// <summary>The hands as the Claude app has them, once the user connected it.</summary>
  public Guest? Guest { get; private set; }
  readonly StringBuilder text = new(); readonly List<string> past = []; bool used, nudged, any, stopping;
  /// <summary>All of these come one at a time, not on the thread of the window.</summary>
  /// <summary>What goes on in the background: commands and helpers.</summary>
  public List<string> Going => [.. Mine, .. Guest?.Going ?? []];
  List<string> Mine => [.. Runs.Going, .. Crew.Going];
  /// <summary>The answer of a helper, for the user: its title and its words.</summary>
  public event Action<string, string>? Told;
  readonly List<string> aside = []; int turns;
  public event Action<string>? Text, Doing, Trouble; public event Action<bool>? Busy; public event Action? Released, Missing;
  public const string Silent = "עצרתי באמצע, וקלוד לא אמר למה. אם כותבים ״תמשיך״, אני חוזר לזה.";
  const string Nudge = "[You stopped without telling the user anything. If what they asked for is not finished, go on with it now, to the end, without asking them whether to. If it is finished, say in one short sentence what came of it. If something stops you, say exactly what.]";

  public Agent(string folder, string home, string windows, IHands hands, Links hub) {
    Hub = hub;     Store = new(folder); Runs = new(home); Tools = new(Store, Talk, Runs, hands) { Hub = hub }; mcp = new(Tools.List, Tools.Call);
    mouse = Pointer.Of(Store); Tools.Kept += () => q.Post(() => known = Held()); Brain = new(q, Path.Combine(folder, "run")) { Url = $"http://127.0.0.1:{mcp.Port}/mcp?lane=main", Key = mcp.Key, Working = () => Tools.Working, Model = () => Store.Text("model", "claude-opus-5-6"), System = () => { known = Held(); card = Hub.Card(); return Prompt.System(Store, windows, DateTime.Now) + Tools.About(Hub) + Past(); } };
    House = new(Store, () => hub.Keys.Get("local-model"));
    Local = new(q, House) { System = kept => { known = Held(); card = Hub.Card(); return Prompt.Local(Store, card, kept ? "" : Past(2500), DateTime.Now); }, Linked = () => Hub.Card().Length > 0, Effort = () => Store.Text("effort", "low"),
      Run = async c => { var r = await Tools.Call(c.Name, new J(c.Args)).ConfigureAwait(false); return new(r.Text, r.Picture, r.Bad); } };
    Local.State += s => { if (Mind == Local) { Note = s; Noted?.Invoke(); } }; App = new(); Mind = Chosen(); Wire(Brain); Wire(Local); Wire(App);
    Tools.Released += () => { Local.Release(); q.Post(() => Released?.Invoke()); };
    Runs.Finished += note => q.Post(() => { if (Mind.Bare) return; if (!Mind.Busy) { Begin(); Talk.Alone(); } used = true; Mind.Say(note); });
    Crew = new(this, folder, windows, hands); Tools.Give = Crew.Give;
    Crew.Finished += (title, s, tell) => q.Post(() => {
      Store.Shared.Helped(title + ": " + s, "");
      if (tell || Mind.Bare) { Keep("Claudi", title + ": " + s); aside.Add($"your helper «{title}» finished and he was shown its answer: {Shared.Cut(s, 1500)}"); if (aside.Count > 5) aside.RemoveAt(0); Told?.Invoke(title, s); return; }
      if (!Mind.Busy) { Begin(); Talk.Alone(); } used = true; Mind.Say($"[your helper «{title}» finished. Its answer, which he has not seen: {Shared.Cut(s, 6000)}]");
    });
  }
  IBrain Chosen() => Store.Text("brain") switch { "local" => Local, "app" => App, _ => Brain };
  /// <summary>One that was left may still have something on its way; nobody hears it.</summary>
  void Wire(IBrain b) {
    b.Word += w => { if (b != Mind || w == "\n" && (text.Length == 0 || text[text.Length - 1] == '\n')) return; text.Append(w); if (w.Trim().Length > 0) any = true; Show(); };
    b.Tool += n => { if (b != Mind) return; used = true; any = false; Doing?.Invoke(n); };
    b.Done += () => { if (b == Mind) End(); }; b.Missing += () => { if (b != Mind) return; Missing?.Invoke(); Busy?.Invoke(false); };
    b.Trouble += w => { if (b != Mind) return; Keep("Claudi", Last()); Store.Shared.Answered(Last()); Talk.Ended(""); Busy?.Invoke(false); Trouble?.Invoke(w); };
    b.Retry += w => { if (b == Mind) Trouble?.Invoke(w.Split(["אפשר לנסות"], StringSplitOptions.None)[0].Trim() + " מנסה שוב…"); };
  }
  public void Start() => q.Post(() => Mind.Start());
  /// <summary>The user has just called.</summary>
  public void Near() => q.Post(() => { if (Mind == Local) Local.Near(); });
  /// <summary>Lends the hands to the Claude app, or takes them back.</summary>
  public void Lend(Func<Guest>? make) { if (make == null) { Guest?.Dispose(); Guest = null; } else Guest ??= make(); }
  public void Dispose() { Tools.Stop(); Guest?.Dispose(); House.Quit(); Crew.Dispose(); Runs.EndAll(); mcp.Dispose(); Hub.Dispose(); Tools.Pages?.Dispose(); var done = new System.Threading.ManualResetEventSlim(); q.Post(() => { if (Mind.Busy) Store.Shared.Answered(text.ToString()); Brain.Dispose(); Local.Dispose(); App.Dispose(); done.Set(); }); done.Wait(2000); Store.Shared.Flush(); }

  void Begin() { turns++; text.Clear(); used = nudged = any = false; Busy?.Invoke(true); }
  /// <summary>The user's own words. In the middle of work they join it.</summary>
  Mice mouse; string card = "";
  public void Ask(string s) => q.Post(() => {
    s = s.Trim(); if (s.Length == 0) return; Talk.Said(s, !Mind.Busy); Store.Shared.Said(s, Mind.Busy); Keep("User", s);
    if (!Mind.Busy) Begin(); else { text.Clear(); nudged = false; }
    if (Mind.Bare) { Mind.Say(s); return; }
    // The rules were given when the conversation began; a choice that changed since then goes with the next words.
    var m = Pointer.Of(Store); var news = News(); if (m != mouse) { mouse = m; news = Pointer.Rule(m) + (news.Length > 0 ? "\n" + news : ""); }
    var c = Hub.Card(); if (c != card) { card = c; news += (news.Length > 0 ? "\n" : "") + (c.Length > 0 ? "the connected tools have changed. Now they are:\n" + c : "no service is connected any more"); }
    if (news.Length > 0) s = "(From the settings of Claudi, not the user's words: " + news + ")\n\n" + s;
    if (aside.Count > 0) { s = "(From Claudi itself, not the user's words: " + string.Join("\n", aside) + ")\n\n" + s; aside.Clear(); }
    Mind.Say(s);
  });
  // The instructions and the memory as Claude has them. They change in the settings, and on the user's other computers.
  List<string> known = [];
  List<string> Held() => Store.Lines(true).Select(x => "- standing instruction: " + x).Concat(Store.Lines(false).Select(x => "- memory: " + x)).ToList();
  string News() {
    var now = Held(); var more = now.Except(known).ToList(); var less = known.Except(now).ToList(); known = now; if (more.Count + less.Count == 0) return "";
    return Shared.Cut((more.Count > 0 ? "From now on also:\n" + string.Join("\n", more) : "") + (more.Count > 0 && less.Count > 0 ? "\n" : "") + (less.Count > 0 ? "No longer in force:\n" + string.Join("\n", less) : ""), 6000);
  }
  public void Stop() { Tools.Stop(); Guest?.Tools.Stop(); q.Post(() => { stopping = Mind.Busy; Mind.Stop(); }); }
  /// <summary>Ends everything that runs in the background.</summary>
  public void Rest() { Crew.Stop("all"); Runs.EndAll(); Guest?.Rest(); }
  /// <summary>Seconds without a word after which he counts as away.</summary>
  public double Away = 900;
  public void Renew() { Tools.Stop(); Crew.Stop("all"); q.Post(() => { past.Clear(); aside.Clear(); Tools.Pages?.Chrome.Forget(); Mind.Renew(); Busy?.Invoke(false); }); }
  /// <summary>The same conversation on a new line: another model, another account, another mind altogether.</summary>
  public void Redial() { Tools.Stop(); q.Post(() => { var m = Chosen(); if (m != Mind) { Mind.Dispose(); Mind = m; Note = null; } Mind.Renew(); Noted?.Invoke(); Busy?.Invoke(false); }); }

  string Last() => text.ToString().Split('\n').Select(x => x.Trim()).LastOrDefault(x => x.Length > 0) ?? "";
  void Show() { var s = text.ToString().Trim('\n', ' '); if (s.Length > 0) Text?.Invoke(s); }
  void Keep(string who, string s) { if (s.Length == 0) return; past.Add(who + ": " + (s.Length > 500 ? s.Substring(0, 500) + "…" : s)); if (past.Count > 24) past.RemoveAt(0); }
  string Past(int most = 0) => past.Count == 0 ? "" : most > 0 ? "\n\n# The conversation so far\nThis was said before; it is a record, not a new request.\n" + Tail(string.Join("\n", past), most) : "\n\n# The conversation so far\nThe line to you was opened again; this is what was said before it. It is a record, not a new request.\n" + string.Join("\n", past);

  static string Tail(string s, int n) { if (s.Length <= n) return s; s = s.Substring(s.Length - n); var i = s.IndexOf('\n'); return i < 0 ? s : s.Substring(i + 1); }

  void End() {
    var last = Last(); var hanging = Mind == Brain && Mine.Count == 0 && (used && !any || any && Conversation.Promises(last));
    if (hanging && !nudged && !stopping) { nudged = true; Log.Write("agent: ended without an answer, asked to go on"); Mind.Say(Nudge); return; }
    if (used && !any && !stopping && Mind == Brain && Mine.Count == 0) { text.Append("\n" + Silent); Show(); }
    stopping = false; Keep("Claudi", text.ToString().Trim()); Store.Shared.Answered(text.ToString()); Talk.Ended(text.ToString()); Tools.Pages?.Rest(); Busy?.Invoke(false);
    // While he is away the conversation is summed up, so that his next words are answered fast.
    var n = turns; q.Later(Away, () => { if (n == turns && !Mind.Busy) Mind.Pack((int)Store.Number("pack", 150_000)); });
  }

}
