// Sound: the ear and the mouth as one thing for the stage. What it tells comes on the thread of the windows.
using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Threading;

namespace Claudi;

public sealed class Sound : IDisposable {
  readonly Store store; readonly Dispatcher ui = Dispatcher.CurrentDispatcher; readonly Speech speech = new(); Mouth mouth; Ears? ears; bool working, skip; volatile bool talking;
  internal Parts Parts;
  /// <summary>Called by name; told to stop; told goodbye.</summary>
  public event Action? Called, Stop, Bye; public event Action<string>? Live, Said;
  /// <summary>Asked to use its voice or to leave it; the ear opened for a sentence or closed; the mouth began or ended.</summary>
  public event Action<bool>? Voice, Opened, Talking; public event Action<double>? Loud; public event Action<Ear>? Changed;
  public Ear State { get; private set; } = Ear.Off; public bool IsOpen { get; private set; } public bool Talks => talking;
  /// <summary>For the checks: sound that is put in by hand, and sentences that are not sent anywhere.</summary>
  internal bool Still; internal Func<string, bool>? Catch; internal Ears? Ears => ears;

  public Sound(Store store, string folder) { this.store = store; Parts = new(Path.Combine(folder, "hearing"), Parts.Kind); mouth = Make("40D"); }
  void On(Action f) => ui.BeginInvoke(f);
  Mouth Make(string language) {
    var m = new Mouth(language); m.Saying += s => ears?.Do(h => h.Listener.Own(s)); m.Loud += v => On(() => Loud?.Invoke(v));
    m.Talking += on => { talking = on; ears?.Do(h => h.Listener.Talking(on, h.Now)); On(() => Talking?.Invoke(on)); }; return m;
  }
  internal void Tongue(string language) { mouth.Dispose(); mouth = Make(language); }

  // ---- hearing
  public bool Can => Parts.Kind != null; public bool Hears => store.Yes("hear") && Parts.Ready; public bool Speaks { get => store.Yes("voice"); set { store.Set("voice", value); if (!value) Hush(); ears?.Do(h => h.Listener.Silent = !value); } }
  public void Listen(bool on) { store.Set("hear", on); if (on) Start(); else Shut(); }
  public void Start() {
    if (State == Ear.Broken) Shut(); if (ears != null || !Hears) return; var e = new Ears(Parts, Still); Listener? l = null; var open = false;
    e.Changed += s => On(() => { if (ears != e) return; State = s; Changed?.Invoke(s); });
    e.Born += x => {
      l = x; x.Silent = !Speaks; if (working) x.Working(true, 0); void To(Action f) => On(() => { if (ears == e) f(); });
      x.Called = () => To(() => Called?.Invoke()); x.Bye = () => To(() => Bye?.Invoke()); x.Live = s => To(() => Live?.Invoke(s)); x.Said = s => To(() => { if (Catch?.Invoke(s) != true) Said?.Invoke(s); }); x.Voice = on => To(() => Voice?.Invoke(on));
      // Quiet comes first: the mouth stops on this very thread, and the rest of that answer stays in writing.
      x.Stop = () => { mouth.Hush(); To(() => { Hush(); Stop?.Invoke(); }); }; x.Hush = () => { mouth.Hush(); To(Hush); };
    };
    e.Loud += v => { var now = l!.Awake; if (now != open) { open = now; On(() => { if (ears == e) { IsOpen = now; Opened?.Invoke(now); } }); } if (now && !talking) On(() => Loud?.Invoke(v)); };
    ears = e; e.Start();
  }
  void Shut() { var e = ears; ears = null; State = Ear.Off; if (IsOpen) { IsOpen = false; Opened?.Invoke(false); } if (e != null) Task.Run(e.Dispose); }
  /// <summary>Listens without the name: a click, a key.</summary>
  public void Open() => ears?.Do(h => h.Listener.Open(h.Now));
  public void Close() => ears?.Do(h => h.Listener.Close());
  public void Working(bool on) { working = on; if (on) { speech.Rest(); skip = false; mouth.Hush(); } else Aloud(speech.Rest()); ears?.Do(h => h.Listener.Working(on, h.Now)); }

  // ---- speaking
  /// <summary>The answer as it is until now: each sentence is said as soon as it is whole.</summary>
  /// <summary>Something said on its own, outside a turn: the answer of a helper.</summary>
  public void Bring(string s) { speech.Rest(); skip = false; Aloud(speech.Add(s)); Aloud(speech.Rest()); }
  public void Answer(string soFar) => Aloud(speech.Add(soFar));
  /// <summary>A tool starts: what was said before it is not kept waiting.</summary>
  public void Pause() => Aloud(speech.Flush());
  void Aloud(System.Collections.Generic.List<string> all) { if (Speaks && !skip) foreach (var s in all) mouth.Say(s); }
  public void Say(string s) { if (Speaks) mouth.Say(Speech.Clean(s)); }
  void Hush() { skip = true; mouth.Hush(); }
  public void Dispose() { mouth.Dispose(); ears?.Dispose(); ears = null; }
}
