// The Claude app: it thinks with the user's own account, the free one too, and Claudi is its hands.
using System;
using System.Collections.Generic;
using System.IO;
using System.Threading;

namespace Claudi;

/// <summary>What the Claude app has of Claudi: the same hands, with a window for every step that needs a yes.</summary>
public sealed class Guest : IDisposable {
  public readonly Tools Tools; readonly Runs runs; readonly Mcp door; readonly string file; readonly Timer rest;
  /// <summary>The Claude app has connected. Comes from any thread.</summary>
  public event Action? Came;
  public Guest(Agent a, string folder, string home, IHands hands, string guide, Func<Gate, string, bool> yes) {
    runs = new(home) { Later = "Nobody can call you when it ends: call shell again with run={0} to see how it is." };
    Tools = new(a.Store, new Conversation(), runs, hands) { Lane = "app", Hub = a.Hub, Pages = a.Tools.Pages, Pair = a.Tools.Pair, Yes = yes };
    door = new(Tools.Lent, Call) { Guide = guide }; door.Came += () => Came?.Invoke();
    file = Door(folder); Store.Put(file, Json.Write(new Dictionary<string, object?> { ["port"] = door.Port, ["key"] = door.Key }));
    rest = new(_ => { if (!Tools.Working) Tools.Pages?.Rest(); }, null, 300_000, 300_000);
  }
  /// <summary>The Claude app refuses an answer of more than about a megabyte.</summary>
  async System.Threading.Tasks.Task<Reply> Call(string name, J a) { var r = await Tools.Call(name, a).ConfigureAwait(false); return r.Picture is { Length: > 650_000 } ? r with { Picture = null, Text = r.Text + "\n(the picture was too large to pass on: look at less, or without a picture)" } : r; }
  /// <summary>Where the way in is written, for the small Claudi that the Claude app starts. In the user's own folder; new in every launch.</summary>
  public static string Door(string folder) => Path.Combine(folder, "claude-app.json");
  public bool Busy => Tools.Working;
  public List<string> Going => runs.Going;
  public void Rest() => runs.EndAll();
  public void Dispose() { rest.Dispose(); Tools.Stop(); runs.EndAll(); door.Dispose(); try { File.Delete(file); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } }
}

/// <summary>The conversation itself is in the Claude app: the user's words are put there, and they press send.</summary>
public sealed class AppBrain : IBrain {
  public enum Stand { Missing, Off, Restart, Ready, Spoilt, Coming }
  public const string Wrote = "כתבתי את זה בקלוד. נשאר ללחוץ שם על שליחה.", Close = "צריך לסגור ולפתוח את Claude פעם אחת. הכפתור בהגדרות.",
    Get = "צריך להתקין את האפליקציה של Claude. ההתקנה בהגדרות.", Coming = "האפליקציה של Claude בהתקנה. כשהיא תסתיים אפתח אותה.", Join = "נשאר לחבר את האפליקציה של Claude, בהגדרות.", Shut = "לא הצלחתי לפתוח את Claude. אפשר לפתוח אותו ולנסות שוב.";
  /// <summary>How it stands with the Claude app now, and opening an address of it. The program gives both.</summary>
  public Func<Stand> Look = () => Stand.Missing; public Func<string, bool> Open = _ => false;
#pragma warning disable CS0067
  public event Action<string>? Word, Tool, Trouble, Retry; public event Action? Done, Missing, Broke;
#pragma warning restore CS0067
  public bool Busy => false; public bool Ready => Look() == Stand.Ready; public Reason? Fault => null; public bool Bare => true;
  public void Start() { } public void Stop() { } public void Renew() { } public void Pack(int most) { } public void Dispose() { }
  public void Say(string text) {
    var at = Look(); Word?.Invoke(at switch { Stand.Missing => Get, Stand.Coming => Coming, Stand.Off or Stand.Spoilt => Join, Stand.Restart => Close, _ => HandsFile.Link(text) is { } u && Open(u) ? Wrote : Shut }); Done?.Invoke();
  }
}
