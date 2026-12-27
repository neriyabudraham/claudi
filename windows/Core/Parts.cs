// Parts: the files that let Claudi hear. They come once, from the people who made them, and each one is checked against the fingerprint written here before it is used.
// The model:  zipformer2-66m-streaming-he by Yakov Kolani, published by ivrit.ai under CC-BY-4.0.
// The engine: sherpa-onnx (Apache-2.0) with ONNX Runtime (MIT).
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

sealed class Parts {
  internal sealed class Piece(string name, long size, string hash, string from) { public readonly string Name = name, Hash = hash, From = from; public readonly long Size = size; }
  const string Hub = "https://huggingface.co/ivrit-ai/zipformer2-66m-streaming-he/resolve/ee769a2a13b887f91572eec349458bfb0fe79e7a/sherpa-onnx/", Nuget = "https://api.nuget.org/v3-flatcontainer/org.k2fsa.sherpa.onnx.runtime.";
  static readonly Piece[] Words = {
    new("tokens.txt", 17086, "e4ebb5e72a6aeef47437a55fa2308ebbedb7c51c557de7a89bf965c23ea9af4a", Hub),
    new("joiner.int8.onnx", 771805, "1d2c6d8e6dabc5eb52de52e95718e9bdfbffbfe7ead3808fb5ffd74e83bd9cae", Hub),
    new("decoder.int8.onnx", 1049105, "feb03e7c8aa761593a9284a6fa1e91259be3702de75f630062256c1a59c5a906", Hub),
    new("encoder.int8.onnx", 70478964, "6c6febcb74a09435315a1d872a6539f6e7fc2c333533f14c74edc0e85c49ffcd", Hub),
  };
  static readonly Dictionary<string, Piece> Engines = new() {
    ["win-x64"] = new("engine.zip", 9050858, "0be6ec94ff038281433a58a7f88d28f44efd33f6b2e7d72d2200e02df3f7d40d", Nuget + "win-x64/2.0.4/org.k2fsa.sherpa.onnx.runtime.win-x64.2.0.4.nupkg"),
    ["win-arm64"] = new("engine.zip", 8621019, "21ccfff7ef5a69c539ec89fd762b4724f9aba9e1d44bae26db2efb4959fe961e", Nuget + "win-arm64/2.0.4/org.k2fsa.sherpa.onnx.runtime.win-arm64.2.0.4.nupkg"),
  };
  const string Thanks = "Claudi hears with the work of others:\r\n\r\nzipformer2-66m-streaming-he, by Yakov Kolani, published by ivrit.ai. License: CC-BY-4.0. Not changed.\r\nhttps://huggingface.co/ivrit-ai/zipformer2-66m-streaming-he\r\n\r\nsherpa-onnx. License: Apache-2.0.\r\nhttps://github.com/k2-fsa/sherpa-onnx\r\n\r\nONNX Runtime, by Microsoft. License: MIT.\r\nhttps://github.com/microsoft/onnxruntime\r\n";

  /// The kind of this very process: an engine of another kind cannot be loaded into it. null = there is no engine for it.
  public static string? Kind => RuntimeInformation.ProcessArchitecture switch { Architecture.X64 => "win-x64", Architecture.Arm64 => "win-arm64", _ => null };
  public readonly string Folder; readonly string? kind; readonly HttpMessageHandler? net; readonly Piece[] words = Words; readonly Dictionary<string, Piece> engines = Engines;
  public string Engine => Path.Combine(Folder, kind ?? "none");
  public Parts(string folder, string? kind, HttpMessageHandler? net = null) { Folder = folder; this.kind = kind; this.net = net; }
  /// Small files of the tests in place of the real ones.
  internal Parts(string folder, string kind, HttpMessageHandler net, Piece[] words, Piece engine) : this(folder, kind, net) { this.words = words; engines = new() { [kind] = engine }; }

  /// Whole files only: a name without ".part" is given after the check.
  public bool Ready => kind != null && words.All(p => Same(Path.Combine(Folder, p.Name), p.Size)) && Model.Engine.All(n => File.Exists(Path.Combine(Engine, n)));
  static bool Same(string path, long size) => new FileInfo(path) is { Exists: true } f && f.Length == size;
  public static double Megabytes(string? kind) => (Words.Sum(p => p.Size) + (kind != null && Engines.TryGetValue(kind, out var e) ? e.Size : 0)) / 1e6;

  /// null when everything is here, else a sentence for the user. `far` goes from 0 to 1.
  public async Task<string?> Get(Action<double> far, CancellationToken stop = default) {
    if (kind == null || !engines.TryGetValue(kind, out var engine)) return "השמיעה עוד לא עובדת במחשב מהסוג הזה. אפשר להמשיך לכתוב לי.";
    try {
      Directory.CreateDirectory(Folder); var need = words.Where(p => !Same(Path.Combine(Folder, p.Name), p.Size)).ToList(); if (!Model.Engine.All(n => File.Exists(Path.Combine(Engine, n)))) need.Add(engine);
      var free = new DriveInfo(Path.GetPathRoot(Path.GetFullPath(Folder))!).AvailableFreeSpace; if (free < 300_000_000) return "אין מספיק מקום פנוי בכונן. צריך כ-300 מ״ב.";
      double all = need.Sum(p => p.Size), done = 0;
      using var http = net == null ? new HttpClient() : new HttpClient(net, false); http.Timeout = Timeout.InfiniteTimeSpan; http.DefaultRequestHeaders.UserAgent.ParseAdd("Claudi");
      foreach (var p in need) { var to = Path.Combine(Folder, p.Name); await Fetch(http, p, to, n => far(Math.Min(1, (done + n) / all)), stop).ConfigureAwait(false); if (p == engine) { Open(to); File.Delete(to); } done += p.Size; }
      File.WriteAllText(Path.Combine(Folder, "LICENSES.txt"), Thanks); far(1); return null;
    } catch (OperationCanceledException) when (stop.IsCancellationRequested) { return "ההורדה הופסקה. אפשר להמשיך אותה בכל רגע."; }
    catch (UnauthorizedAccessException e) { Log.Write("hear: " + e.Message); return "Windows לא נתן לשמור את קובצי השמיעה."; }
    catch (InvalidDataException e) { Log.Write("hear: " + e.Message); return "קובץ אחד הגיע פגום, ולכן לא השתמשתי בו. אפשר לנסות שוב."; }
    catch (Exception e) when (e is HttpRequestException or IOException or TaskCanceledException or TimeoutException) { Log.Write("hear: " + (e.InnerException ?? e).Message); return "ההורדה נעצרה באמצע. כדאי לבדוק את החיבור לאינטרנט ולנסות שוב, היא תמשיך מאותה נקודה."; }
  }

  internal static async Task Fetch(HttpClient http, Piece p, string to, Action<long> far, CancellationToken stop) {
    var part = to + ".part"; await Whole(http, p.From.EndsWith("/", StringComparison.Ordinal) ? p.From + p.Name : p.From, part, p.Size, far, stop).ConfigureAwait(false);
    string hash; using (var s = File.OpenRead(part)) using (var h = SHA256.Create()) hash = string.Concat(h.ComputeHash(s).Select(b => b.ToString("x2")));
    if (hash != p.Hash) { File.Delete(part); throw new InvalidDataException(p.Name + " is not the file that was expected"); }
    if (File.Exists(to)) File.Delete(to); File.Move(part, to);
  }
  /// A line that breaks is picked up where it stopped, up to five times with nothing new in between.
  internal static async Task Whole(HttpClient http, string from, string part, long size, Action<long> far, CancellationToken stop) {
    for (var tries = 0; ;) {
      var had = new FileInfo(part) is { Exists: true } f ? f.Length : 0; if (had > size) { File.Delete(part); had = 0; }
      if (had == size) return;
      try { await Read(http, from, part, had, size, far, stop).ConfigureAwait(false); }
      catch (Exception e) when (!stop.IsCancellationRequested && e is HttpRequestException or IOException or TaskCanceledException or TimeoutException) {
        var now = new FileInfo(part) is { Exists: true } g ? g.Length : 0; tries = now > had ? 1 : tries + 1; if (tries >= 5) throw; await Task.Delay(700 * tries, stop).ConfigureAwait(false);
      }
    }
  }
  static async Task Read(HttpClient http, string from, string part, long had, long size, Action<long> far, CancellationToken stop) {
    using var ask = new HttpRequestMessage(HttpMethod.Get, from); if (had > 0) ask.Headers.Range = new RangeHeaderValue(had, null);
    using var r = await Within(http.SendAsync(ask, HttpCompletionOption.ResponseHeadersRead, stop), 40).ConfigureAwait(false); r.EnsureSuccessStatusCode();
    var on = had > 0 && r.StatusCode == System.Net.HttpStatusCode.PartialContent; using var s = await r.Content.ReadAsStreamAsync().ConfigureAwait(false); using var w = new FileStream(part, on ? FileMode.Append : FileMode.Create, FileAccess.Write);
    var n = on ? had : 0; var b = new byte[128 * 1024];
    while (true) {
      // Some servers hold a dead line open for ever.
      var got = await Within(s.ReadAsync(b, 0, b.Length, stop), 40).ConfigureAwait(false); if (got == 0) break; n += got; if (n > size) throw new InvalidDataException("more than expected"); w.Write(b, 0, got); far(n);
    }
    if (n < size) throw new IOException("the line ended early");
  }
  internal static async Task<T> Within<T>(Task<T> t, int seconds) { if (await Task.WhenAny(t, Task.Delay(seconds * 1000)).ConfigureAwait(false) != t) { _ = t.ContinueWith(x => x.Exception, TaskScheduler.Default); throw new TimeoutException("no answer"); } return await t.ConfigureAwait(false); }

  /// Only the two libraries leave the package, by their known names.
  void Open(string zip) {
    Directory.CreateDirectory(Engine); using var s = File.OpenRead(zip); using var z = new ZipArchive(s, ZipArchiveMode.Read);
    foreach (var name in Model.Engine) {
      var e = z.Entries.FirstOrDefault(x => x.FullName == "runtimes/" + kind + "/native/" + name) ?? throw new InvalidDataException(name + " is missing"); var to = Path.Combine(Engine, name);
      using (var r = e.Open()) using (var w = File.Create(to + ".part")) r.CopyTo(w); if (File.Exists(to)) File.Delete(to); File.Move(to + ".part", to);
    }
  }
}
