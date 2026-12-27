// LocalHouse: which local servers and models there are, for the settings and for the brain that uses them; and the way to fetch a model.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

/// <summary>A model that is on its way. Part = how much of it is here; Word = why it did not end well.</summary>
public sealed record LocalPull(string Name, double? Part = null, string? Word = null);

public sealed class LocalHouse(Store store, Func<string> key) {
  public enum Stand { Looking, None, Empty, Ready }
  public const string Waits = "המודל נטען…";
  readonly object l = new(); int turn; CancellationTokenSource? job; volatile IReadOnlyList<LocalServer> servers = []; volatile IReadOnlyList<LocalPick> picks = [];
  public IReadOnlyList<LocalServer> Servers { get => servers; set => servers = value; }
  public IReadOnlyList<LocalPick> Picks { get => picks; set => picks = value; }
  public Stand Now = Stand.Looking; public LocalPull? Pull;
  /// <summary>For pictures: nothing is really asked.</summary>
  public bool Still;
  /// <summary>Something here changed. Comes on any thread.</summary>
  public event Action? Changed; public event Action? Fetched;
  public string Typed => store.Text("localURL").Trim(); public string Key => key();
  public List<LocalPick> Able => picks.Where(p => p.Model.Tools).ToList();
  public LocalPick? Pick => LocalPick.Choice(Able, store.Text("localModel"), Memory());
  public LocalServer? Ollama => servers.FirstOrDefault(s => s.Kind == LocalKind.Ollama);

  /// <summary>Who is there and what they have.</summary>
  public async Task Look() {
    if (Still) return; var me = Interlocked.Increment(ref turn); var all = await LocalServer.Find(Typed, Key).ConfigureAwait(false); var got = new List<LocalPick>();
    foreach (var s in all) try { got.AddRange((await s.Models().ConfigureAwait(false)).Select(m => new LocalPick(s, m))); } catch (Exception e) { Log.Write($"local: {s.Title} did not list its models: {e.Message}"); }
    lock (l) { if (me != turn || Still) return; servers = all; picks = got; Now = all.Count == 0 ? Stand.None : Able.Count == 0 ? Stand.Empty : Stand.Ready; }          // a later look may have begun already
    Changed?.Invoke();
  }

  // ---- Ollama on this computer
  static string Own(params string[] p) => Path.Combine([Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "Ollama", .. p]);
  public static string App => Own("ollama app.exe");
  public static bool Installed => Child.Windows && File.Exists(App);
  /// <summary>Opens Ollama without its window.</summary>
  public Func<bool> Open = () => {
    if (!Installed) return false;
    try { Process.Start(new ProcessStartInfo(App, "--hide") { UseShellExecute = false, WorkingDirectory = Own() })?.Dispose(); return true; } catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { Log.Write("local: Ollama did not open: " + e.Message); return false; }
  };

  // ---- the computer
  [StructLayout(LayoutKind.Sequential)] struct Status { public uint Length, Load; public ulong Total, Free, PageTotal, PageFree, VirtualTotal, VirtualFree, Extended; }
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool GlobalMemoryStatusEx(ref Status s);
  static ulong size;
  public static ulong Memory() {
    if (size > 0) return size; ulong n = 0;
    if (Child.Windows) { var s = new Status { Length = (uint)Marshal.SizeOf<Status>() }; if (GlobalMemoryStatusEx(ref s)) n = s.Total; }
    else try { n = ulong.Parse(File.ReadLines("/proc/meminfo").First().Split([' '], StringSplitOptions.RemoveEmptyEntries)[1]) * 1024; } catch (Exception e) when (e is IOException or FormatException or IndexOutOfRangeException) { }
    return size = n > 0 ? n : 8UL << 30;
  }
  /// <summary>Free space where Ollama keeps its models.</summary>
  public Func<double> Free = () => {
    var at = Environment.GetEnvironmentVariable("OLLAMA_MODELS") is { Length: > 0 } m ? m : Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
    try { return new DriveInfo(Path.GetPathRoot(Path.GetFullPath(at))!).AvailableFreeSpace; } catch (Exception e) when (e is IOException or ArgumentException or UnauthorizedAccessException or NotSupportedException) { return double.MaxValue; }
  };

  /// <summary>Fetches a model through Ollama, which shows how far it got.</summary>
  public async Task Fetch(string name, double gb) {
    if (Ollama is not { } s) return; CancellationToken t;
    lock (l) { if (job != null) return; job = new(); t = job.Token; }
    void Put(LocalPull? p) { Pull = p; Changed?.Invoke(); }
    try {
      if (s.Own && Free() < (gb + 3) * 1e9) { Put(new(name, null, $"אין מספיק מקום פנוי בכונן. צריך בערך {(int)(gb + 3)} ג״ב.")); return; }
      Put(new(name)); var fine = false; var shown = DateTime.MinValue;
      await s.Lines(s.Base + "/api/pull", new Dictionary<string, object?> { ["model"] = name, ["stream"] = true }, line => {
        if (!Json.TryParse(line, out var j) || !j.IsObject) return; if (j["error"].TextOrNull is { } e) throw new LocalFault(500, e); if (j["status"].Text == "success") fine = true;
        var all = j["total"].Number; if (all > 50_000_000 && DateTime.UtcNow - shown > TimeSpan.FromSeconds(0.4)) { shown = DateTime.UtcNow; Put(new(name, Math.Min(1, Math.Max(0, j["completed"].Number / all)))); }
      }, t).ConfigureAwait(false);
      if (!fine) throw new LocalFault(0, ""); store.Set("localModel", s.Base + "|" + name); await Look().ConfigureAwait(false); Put(null); Fetched?.Invoke();
    } catch (OperationCanceledException) { Put(null); }
    catch (LocalFault f) {
      Log.Write($"local: fetching {name}: {f.Code} {f.Message}"); var w = f.Message;
      Put(new(name, null, w.Contains("newer version") ? "צריך לעדכן את Ollama כדי להוריד את המודל הזה." : w.Contains("no space") || w.Contains("not enough space") ? "נגמר המקום בכונן באמצע ההורדה." : "ההורדה נעצרה באמצע. ניסיון נוסף ממשיך מאותו מקום."));
    } finally { lock (l) { job?.Dispose(); job = null; } Changed?.Invoke(); }
  }
  public bool Fetching { get { lock (l) return job != null; } }
  public void Quit() { lock (l) job?.Cancel(); }
}
