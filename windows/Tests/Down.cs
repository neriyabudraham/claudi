// What is read aloud, and the download of the hearing on a line that breaks, lies or is stopped.
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Security.Cryptography;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

static partial class Tests {
  static void Aloud() {
    static string J(List<string> l) => string.Join("|", l);
    // the answer grows letter by letter, and each sentence comes once
    static List<string> Grow(string s, Speech speech) { var all = new List<string>(); for (var i = 1; i <= s.Length; i++) all.AddRange(speech.Add(s.Substring(0, i).Trim())); all.AddRange(speech.Rest()); return all; }
    void Said(string s, string want) { var got = J(Grow(s, new Speech())); Is(got == want, "aloud «" + s.Replace("\n", "\\n") + "» -> " + got); }
    Said("פתחתי את היומן. יש מחר שתי פגישות!", "פתחתי את היומן.|יש מחר שתי פגישות!"); Said("מצאתי שלושה:\n- אחד\n- שניים", "מצאתי שלושה:|אחד|שניים"); Said("הגרסה היא 1.2 והיא מוכנה.", "הגרסה היא 1.2 והיא מוכנה.");
    Said("כתבתי קובץ:\n```\nx = 1. y = 2.\n```\nהוא רץ.", "כתבתי קובץ:|הוא רץ."); Said("הכול ב[מסמך](https://example.com/a?b=c) אחד.", "הכול במסמך אחד."); Said("ראיתי ב-https://www.example.com/long/path עכשיו.", "ראיתי ב-example.com עכשיו."); Said("**חשוב** 🎉", "חשוב"); Said("```\nרק קוד", "");
    var s = new Speech(); Is(J(s.Add("פותח את היומן")) == "" && J(s.Flush()) == "פותח את היומן" && J(s.Add("פותח את היומן\n\nיש פגישה אחת. עוד")) == "יש פגישה אחת." && J(s.Rest()) == "עוד", "a tool in the middle of an answer");
    s.Add("תשובה ראשונה. והמשך"); Is(J(s.Add("משהו אחר. וגם")) == "משהו אחר.", "a new answer starts from its beginning");
  }

  /// <summary>A server that breaks the line after so many bytes, a given number of times.</summary>
  sealed class Line(Dictionary<string, byte[]> files) : HttpMessageHandler {
    public int Break, Asked; public long After = long.MaxValue; public bool Ranges = true, Slow; public readonly List<long> From = [];
    sealed class Broken(byte[] all, long from, long after, bool slow) : Stream {
      long at = from; public override int Read(byte[] b, int o, int n) { if (at - from >= after) throw new IOException("broken"); if (slow) Thread.Sleep(20); n = (int)Math.Min(Math.Min(n, slow ? 500 : 4000), Math.Min(all.Length - at, after - (at - from))); Array.Copy(all, at, b, o, n); at += n; return n; }
      public override bool CanRead => true; public override bool CanSeek => false; public override bool CanWrite => false; public override long Length => throw new NotSupportedException(); public override long Position { get => at; set => throw new NotSupportedException(); }
      public override void Flush() { } public override long Seek(long a, SeekOrigin b) => throw new NotSupportedException(); public override void SetLength(long v) => throw new NotSupportedException(); public override void Write(byte[] a, int b, int c) => throw new NotSupportedException();
    }
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage r, CancellationToken stop) {
      Asked++; var name = r.RequestUri!.Segments.Last(); if (!files.TryGetValue(name, out var all)) return Task.FromResult(new HttpResponseMessage(HttpStatusCode.NotFound));
      var from = Ranges ? r.Headers.Range?.Ranges.First().From ?? 0 : 0; From.Add(from); var cut = Break > 0; if (cut) Break--;
      return Task.FromResult(new HttpResponseMessage(from > 0 ? HttpStatusCode.PartialContent : HttpStatusCode.OK) { Content = new StreamContent(new Broken(all, from, cut ? After : long.MaxValue, Slow)) });
    }
  }
  static async Task Down(string home) {
    static byte[] Some(int n, int seed) { var b = new byte[n]; new Random(seed).NextBytes(b); return b; }
    static string Hash(byte[] b) => string.Concat(SHA256.HashData(b).Select(x => x.ToString("x2")));
    var big = Some(90_000, 1); var small = Some(700, 2); var pack = new MemoryStream();
    using (var z = new ZipArchive(pack, ZipArchiveMode.Create, true)) foreach (var n in Model.Engine.Append("evil.dll")) using (var w = z.CreateEntry("runtimes/win-x64/native/" + n).Open()) w.Write(Some(3000, 3), 0, 3000);
    var files = new Dictionary<string, byte[]> { ["big"] = big, ["small"] = small, ["pack"] = pack.ToArray() };
    (Parts P, Line L) New(string name, Action<Line>? set = null, string? wrong = null) {
      var l = new Line(files); set?.Invoke(l); return (new Parts(Path.Combine(home, "down-" + name), "win-x64", l, [new("small", 700, Hash(small), "http://x/"), new("big", 90_000, wrong ?? Hash(big), "http://x/")], new("engine.zip", files["pack"].Length, Hash(files["pack"]), "http://x/pack")), l);
    }
    bool Whole(Parts p) => p.Ready && File.ReadAllBytes(Path.Combine(p.Folder, "big")).SequenceEqual(big) && !Directory.GetFiles(p.Folder, "*.part").Any() && !File.Exists(Path.Combine(p.Folder, "engine.zip")) && !Directory.GetFiles(p.Folder, "evil*", SearchOption.AllDirectories).Any();

    var plain = New("plain"); double last = 0; var back = false; Is(!plain.P.Ready && await plain.P.Get(v => { back |= v < last; last = v; }) == null && Whole(plain.P) && last == 1 && !back, "a plain download, and only the known files leave the package"); Is(await plain.P.Get(_ => { }) == null && plain.L.Asked == 3, "what is here is not brought again: " + plain.L.Asked);
    var cut = New("cut", l => { l.Break = 3; l.After = 20_000; }); Is(await cut.P.Get(_ => { }) == null && Whole(cut.P) && cut.L.From.SequenceEqual(new long[] { 0, 0, 20_000, 40_000, 0 }) || Whole(cut.P) && cut.L.From.Count(x => x > 0) >= 2, "a broken line goes on from where it was: " + string.Join(" ", cut.L.From));
    var deaf = New("deaf", l => { l.Break = 2; l.After = 30_000; l.Ranges = false; }); Is(await deaf.P.Get(_ => { }) == null && Whole(deaf.P), "a server that always starts from the beginning");
    var bad = New("bad", null, Hash(small)); Is((await bad.P.Get(_ => { }))?.Contains("פגום") == true && !bad.P.Ready && !File.Exists(Path.Combine(bad.P.Folder, "big")) && !File.Exists(Path.Combine(bad.P.Folder, "big.part")), "another file than the expected one is thrown away");
    using (var stop = new CancellationTokenSource()) {
      var halt = New("halt", l => l.Slow = true); var r = await halt.P.Get(v => { if (v > .3) stop.Cancel(); }, stop.Token); Is(r?.Contains("הופסקה") == true && !halt.P.Ready && File.Exists(Path.Combine(halt.P.Folder, "big.part")), "stopped in the middle: " + r);
      halt.L.Slow = false; halt.L.From.Clear(); Is(await halt.P.Get(_ => { }) == null && Whole(halt.P) && halt.L.From[0] > 10_000, "and goes on later from the same place: " + string.Join(" ", halt.L.From));
    }
    files.Remove("small"); var gone = New("gone"); Is((await gone.P.Get(_ => { }))?.Contains("נעצרה") == true && gone.L.Asked == 5, "no such file: five tries and a sentence, " + gone.L.Asked);
    Is(await new Parts(Path.Combine(home, "down-none"), null, new Line(files)).Get(_ => { }) is { } none && none.Contains("לא עובדת"), "a computer without an engine");

    // the installer of the Claude app: only from where Anthropic keeps it
    const string b = "https://downloads.claude.ai/releases/win32/x64/20.3155.1/Claude-0a1b2c";
    Is(Bring.Pick(b + ".msix", "x64") == b + ".exe" && Bring.Pick(b + ".exe", "x64") == b + ".exe", "the installer lies beside the package");
    foreach (var no in new[] { null, "", "/releases/win32/x64/1.2/Claude-0a.msix", b + ".msix?x=1", b + ".msix#x", b + ".zip", b + ".msix%0a", b.Replace("https:", "http:") + ".msix", b.Replace("claude.ai", "claude.ai.evil.com") + ".msix", b.Replace("https://", "https://a" + "@") + ".msix", b.Replace("claude.ai/", "claude.ai:8443/") + ".msix", b.Replace("x64", "arm64") + ".msix", b.Replace("20.3155.1", "..") + ".msix", b.Replace("20.3155.1", "1.2/../../evil") + ".msix", b.Replace("Claude-", "Other-") + ".msix" }) Is(Bring.Pick(no, "x64") == null, "not an address of the installer: " + no);
    var way = new Way(big, b + ".msix"); var at = Path.Combine(home, "down-claude"); Directory.CreateDirectory(at); File.WriteAllText(Path.Combine(at, "Claude-old.exe"), "old"); Bring Get() => new(at, way) { Free = () => way.Room };
    way.Break = 2; double got = 0; var file = await Get().Get("x64", v => got = v, default); Is(File.ReadAllBytes(file).SequenceEqual(big) && got == 1 && Path.GetFileName(file) == "Claude-0a1b2c.exe" && Directory.GetFiles(at).Length == 1 && way.From.Any(x => x > 0), "the installer comes whole over a broken line, and the old one is gone: " + string.Join(" ", way.From));
    way.From.Clear(); Is(await Get().Get("x64", _ => { }, default) == file && way.From.Count == 0, "one that is here is not fetched again");
    File.Delete(file); using (var stop = new CancellationTokenSource()) { try { await Get().Get("x64", v => { if (v > .3) stop.Cancel(); }, stop.Token); Is(false, "it did not stop"); } catch (OperationCanceledException) { Is(!File.Exists(file) && File.Exists(file + ".part"), "stopped, and what came is kept"); } }
    way.From.Clear(); await Get().Get("x64", _ => { }, default); Is(way.From.Single() > 0 && File.ReadAllBytes(file).SequenceEqual(big), "and it goes on from there"); File.Delete(file);
    way.Room = 1000; try { await Get().Get("x64", _ => { }, default); Is(false, "no room and it went on"); } catch (Bring.NoRoom) { Is(!File.Exists(file), "no room"); } way.Room = long.MaxValue;
    using (File.Open(Path.Combine(at, "held.exe"), FileMode.Create, FileAccess.Write, FileShare.None)) if (Path.DirectorySeparatorChar == '\\') Is(!Bring.Clear(at) && Directory.Exists(at), "a file that is still held"); // only Windows holds a file like that
    Is(Bring.Clear(at) && !Directory.Exists(at) && Bring.Clear(at), "nothing is left, and that is fine twice"); Directory.CreateDirectory(at);
    way.To = "https://evil.com/Claude-0a.msix"; way.From.Clear(); try { await Get().Get("x64", _ => { }, default); Is(false, "another place was asked"); } catch (HttpRequestException) { Is(way.From.Count == 0 && !way.Hosts.Contains("evil.com"), "another place is never asked"); }
  }
  /// <summary>The page that answers with an address, and the file at it.</summary>
  sealed class Way(byte[] all, string to) : HttpMessageHandler {
    public string To = to; public int Break; public long Room = long.MaxValue; public readonly List<long> From = []; public readonly HashSet<string> Hosts = [];
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage r, CancellationToken stop) {
      Hosts.Add(r.RequestUri!.Host); if (r.RequestUri.Host == "claude.ai") { var m = new HttpResponseMessage(HttpStatusCode.TemporaryRedirect); m.Headers.Location = new(To); return Task.FromResult(m); }
      if (r.Method == HttpMethod.Head) { var m = new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent([]) }; m.Content.Headers.ContentLength = all.Length; return Task.FromResult(m); }
      var from = (int)(r.Headers.Range?.Ranges.First().From ?? 0); From.Add(from); var cut = Break > 0; if (cut) Break--;
      return Task.FromResult(new HttpResponseMessage(from > 0 ? HttpStatusCode.PartialContent : HttpStatusCode.OK) { Content = new StreamContent(new Piece(all, from, cut ? from + 20_000 : all.Length)) });
    }
    sealed class Piece(byte[] all, int from, int until) : MemoryStream(all, from, all.Length - from, false) {
      public override int Read(byte[] b, int o, int n) { if (from + Position >= until && until < all.Length) throw new IOException("broken"); return base.Read(b, o, Math.Min(n, 4000)); }
      public override Task<int> ReadAsync(byte[] b, int o, int n, CancellationToken stop) { if (stop.IsCancellationRequested) return Task.FromCanceled<int>(stop); try { return Task.FromResult(Read(b, o, n)); } catch (IOException e) { return Task.FromException<int>(e); } }
      public override ValueTask<int> ReadAsync(Memory<byte> m, CancellationToken stop = default) { if (stop.IsCancellationRequested) return ValueTask.FromCanceled<int>(stop); var b = new byte[Math.Min(m.Length, 4000)]; try { var n = Read(b, 0, b.Length); b.AsMemory(0, n).CopyTo(m); return new(n); } catch (IOException e) { return ValueTask.FromException<int>(e); } }
    }
  }
}
