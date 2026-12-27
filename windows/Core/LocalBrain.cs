// LocalBrain: the brain when a model on this computer does the thinking. It keeps the same manners as Brain, so the agent does not care which of them answers.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

/// <summary>What the agent needs of whoever thinks. Everything here is called, and answers, only from the agent's turns.</summary>
public interface IBrain : IDisposable {
  event Action<string>? Word, Tool, Trouble, Retry; event Action? Done, Missing, Broke;
  bool Busy { get; } bool Ready { get; }
  /// <summary>What stopped it last.</summary>
  Reason? Fault { get; }
  /// <summary>It takes the user's own words and nothing else: no notes from Claudi, no news of the background.</summary>
  bool Bare { get; }
  void Start(); void Say(string text); void Stop(); void Renew(); void Pack(int most);
}

public sealed class LocalBrain(Turns q, LocalHouse house) : IBrain {
  public Func<bool, string> System = _ => ""; public Func<bool> Linked = () => false; public Func<string> Effort = () => "low";
  public Func<LocalCall, Task<LocalOut>> Run = _ => Task.FromResult(new LocalOut(""));
  /// <summary>What goes on before it can answer: the model is being loaded. Null: nothing.</summary>
  public event Action<string?>? State;
  public event Action<string>? Word, Tool, Trouble; public event Action? Done;
  event Action<string>? IBrain.Retry { add { } remove { } } event Action? IBrain.Missing { add { } remove { } } event Action? IBrain.Broke { add { } remove { } }          // these are Claude Code's
  /// <summary>How long each step of waiting for a server takes. Tests make it short.</summary>
  public double Beat = 1;

  LocalTalk? talk; string from = ""; volatile bool released; bool stale, over, resting; DateTime last = DateTime.UtcNow; CancellationTokenSource? run, load; Task turn = Task.CompletedTask; readonly List<string> waiting = [], extra = [];
  public bool Busy => run != null || waiting.Count > 0; public bool Ready => talk != null && !stale && load == null; public Reason? Fault => null; public bool Bare => false;

  public void Start() { over = false; if (talk == null && load == null) Load(); }
  public void Dispose() { over = true; Drop(); talk = null; }
  void Drop() { run?.Cancel(); load?.Cancel(); run = load = null; resting = false; waiting.Clear(); lock (extra) extra.Clear(); }
  /// <summary>A new conversation. The model that was chosen may be another one now.</summary>
  public void Renew() { over = false; Drop(); talk = null; from = ""; stale = released = false; Load(); }
  public void Pack(int most) { }                              // it keeps itself short
  public void Say(string text) {
    if (over) return; if (run != null) { lock (extra) extra.Add(text); return; }
    waiting.Add(text); released = false; if (resting) { load?.Cancel(); load = null; resting = false; }          // no point in waiting for the next try: they are here now
    if (talk != null && !stale && load == null) Go(); else Load();
  }
  /// <summary>The work of now is over as soon as the tool that ended it answers.</summary>
  public void Release() => released = true;
  public void Stop() {
    if (!Busy) return; run?.Cancel(); run = null; waiting.Clear(); lock (extra) extra.Clear(); last = DateTime.UtcNow; Done?.Invoke();
  }
  /// <summary>The user has just called: a model that was let go in the meantime is brought back while they are still speaking.</summary>
  public void Near() { if (over || talk is not { } t || run != null || load != null || DateTime.UtcNow - last < TimeSpan.FromMinutes(25)) return; last = DateTime.UtcNow; Load(); }

  void On(CancellationTokenSource mine, Action a) => q.Post(() => { if (!over && !mine.IsCancellationRequested) a(); });
  /// <summary>Something only the agent's turns may touch, asked for from outside them.</summary>
  Task<T> From<T>(CancellationTokenSource mine, Func<T> what) { var t = new TaskCompletionSource<T>(TaskCreationOptions.RunContinuationsAsynchronously); q.Post(() => { if (over || mine.IsCancellationRequested) t.TrySetCanceled(); else try { t.TrySetResult(what()); } catch (Exception e) { t.TrySetException(e); } }); return t.Task; }

  /// <summary>Finds the server and the model and has it loaded. A server that is not open yet is opened when it can be, and waited for.</summary>
  void Load() {
    if (load != null || over) return; var mine = load = new CancellationTokenSource(); var old = talk; var oldFrom = from;
    _ = Task.Run(async () => {
      int n = 0, told = 0; bool opened = false, open = false; var stop = mine.Token; Task Wait(double s) => Task.Delay(TimeSpan.FromSeconds(s * Beat), stop);
      try {
        while (true) {
          Exception fault;
          try {
            await house.Look().ConfigureAwait(false); stop.ThrowIfCancellationRequested();
            var p = house.Pick ?? throw new LocalFault(house.Servers.Count == 0 ? 0 : LocalFault.None, ""); On(mine, () => State?.Invoke(LocalHouse.Waits));
            var keep = old != null && oldFrom == p.Id && old.Lines.Count > 0; var room = LocalServer.RoomFor(p.Model, LocalHouse.Memory(), p.Server.Kind);
            await Settled(turn).ConfigureAwait(false);
            var t = await From(mine, () => new LocalTalk(p.Server, p.Model, room, System(keep), LocalWords.Tools(p.Model.Sees, Linked()), Effort())).ConfigureAwait(false); var t0 = DateTime.UtcNow; if (keep) t.Lines.AddRange(old!.Lines);
            await t.Warm(stop).ConfigureAwait(false); Log.Write($"local: {p.Model.Name} on {p.Server.Title}, room {room}, ready in {(DateTime.UtcNow - t0).TotalSeconds:0.0} s");
            On(mine, () => { load = null; resting = false; talk = t; from = p.Id; stale = false; last = DateTime.UtcNow; State?.Invoke(null); if (waiting.Count > 0) Go(); }); return;
          } catch (Exception e) when (e is not OperationCanceledException) { fault = e; }
          Log.Write("local: " + fault.Message); var gone = fault is LocalFault { Code: 0 };
          if (gone && !opened && house.Typed.Length == 0) { opened = true; if (house.Open()) { open = true; On(mine, () => State?.Invoke(LocalHouse.Waits)); await Wait(3).ConfigureAwait(false); continue; } }
          if (gone && open && n < 4) { n++; await Wait(2).ConfigureAwait(false); continue; }                  // it takes a moment to open
          var why = LocalWhy.Told(fault); var first = told++ == 0; On(mine, () => { if (gone) resting = true; else load = null; State?.Invoke(null); if (Busy || first) { waiting.Clear(); Trouble?.Invoke(why); } }); if (!gone) return;
          n++; await Wait(Math.Min(60, 5 * n)).ConfigureAwait(false);
        }
      } catch (OperationCanceledException) { } catch (Exception e) { Log.Write("local: " + e); On(mine, () => { load = null; State?.Invoke(null); waiting.Clear(); Trouble?.Invoke(LocalWhy.Told(e)); }); }
    });
  }

  void Go() {
    if (talk is not { } t || run != null || waiting.Count == 0) return; var mine = run = new CancellationTokenSource(); var said = string.Join("\n", waiting); waiting.Clear(); released = false;
    var ways = new LocalWays {
      Text = w => On(mine, () => Word?.Invoke(w)), Tool = n => On(mine, () => { Word?.Invoke("\n"); Tool?.Invoke(n); }), Run = c => Run(c), Over = () => released,
      Extra = () => { lock (extra) { if (extra.Count == 0) return null; var s = string.Join("\n", extra); extra.Clear(); return s; } },
    };
    var before = turn;
    turn = Task.Run(async () => {
      Exception? fault = null; await Settled(before).ConfigureAwait(false);
      try { t.User(said); await t.Turn(ways, mine.Token).ConfigureAwait(false); } catch (Exception e) { fault = e; } finally { t.Repair(); }
      On(mine, () => {
        run = null; last = DateTime.UtcNow; lock (extra) { waiting.AddRange(extra); extra.Clear(); }
        if (fault != null) { Log.Write("local: " + fault.Message); stale = fault is not LocalFault { Code: 401 }; waiting.Clear(); Trouble?.Invoke(LocalWhy.Told(fault)); return; }
        if (waiting.Count > 0) { Go(); return; } Done?.Invoke();
      });
    });
  }
  /// <summary>A turn that was stopped still has a moment to go before the lines are free.</summary>
  static Task Settled(Task t) => Task.WhenAny(t, Task.Delay(15_000));
}
