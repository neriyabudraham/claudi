// A newer Claudi: is there one, is it really ours, and does it come up. The news is signed with a key that is only in the hands of whoever publishes Claudi;
// this file holds the public half. Nothing is taken without the signature, from another address, or when a single byte of the program is different.
using System;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

public sealed class News(string version, int build, string url, long size, string hash, string what) {
  public readonly string Version = version, Url = url, Hash = hash, What = what; public readonly int Build = build; public readonly long Size = size;
}

public sealed class Update {
#if TRIAL
  // Only in the rehearsal on a clean computer: a key made there and then, and an address of the same computer. It is never published.
  const string Site = Trial.Site, Key = Trial.Key;
#else
  const string Site = "https://claudi.botomat.co.il/windows/", Key = "sklrCHi1vZicCfcXBirYwqkKVBGby/t4hNHjDBbc92uA78AKtmthLXfqzWpsMxs+axqeCOxoC3MDyrqSTW3Huw=="; // the public half: it can only check a signature. gitleaks:allow
#endif
  readonly int build; readonly byte[] key; readonly HttpMessageHandler? net;
  public Update(int build, string key = Key, HttpMessageHandler? net = null) { this.build = build; this.key = Convert.FromBase64String(key); this.net = net; }
  HttpClient Line(int seconds) { var h = net == null ? new HttpClient() : new HttpClient(net, false); h.Timeout = seconds > 0 ? TimeSpan.FromSeconds(seconds) : Timeout.InfiniteTimeSpan; h.DefaultRequestHeaders.UserAgent.ParseAdd("Claudi"); return h; }

  /// <summary>The newer version, or null when this is the last one. Throws when there is no way to know.</summary>
  public async Task<News?> Look(CancellationToken stop = default) {
    using var http = Line(25); http.MaxResponseContentBufferSize = 64 * 1024; http.DefaultRequestHeaders.CacheControl = new() { NoCache = true };
    using var r = await http.GetAsync(Site + "latest.json", stop).ConfigureAwait(false); r.EnsureSuccessStatusCode();
    var n = Read(await r.Content.ReadAsStringAsync().ConfigureAwait(false)); return n.Build > build ? n : null;
  }
  public News Read(string text) {
    var j = Json.Parse(text); byte[] news, sign; try { news = Convert.FromBase64String(j["news"].Text); sign = Convert.FromBase64String(j["sign"].Text); } catch (FormatException) { throw new InvalidDataException("not news"); }
    if (!Ours(news, sign)) throw new InvalidDataException("the news is not signed by us");
    var n = Json.Parse(Encoding.UTF8.GetString(news)); var it = new News(n["version"].Text, (int)n["build"].Number, n["url"].Text, (long)n["size"].Number, n["sha256"].Text, n["what"].TextOrNull ?? "");
    if (!Regex.IsMatch(it.Version, @"^\d{1,3}\.\d{1,3}\z") || it.Build < 1 || it.Size is < 1000 or > 200_000_000 || !Regex.IsMatch(it.Hash, @"^[0-9a-f]{64}\z") || !Home(it.Url)) throw new InvalidDataException("the news makes no sense");
    return it;
  }
  bool Ours(byte[] news, byte[] sign) {
    if (key.Length != 64 || sign.Length != 64) return false; byte[] x = new byte[32], y = new byte[32]; Buffer.BlockCopy(key, 0, x, 0, 32); Buffer.BlockCopy(key, 32, y, 0, 32);
    using var k = ECDsa.Create(new ECParameters { Curve = ECCurve.NamedCurves.nistP256, Q = new ECPoint { X = x, Y = y } }); return k.VerifyData(news, sign, HashAlgorithmName.SHA256);
  }
  public static bool Home(string url) {
#if TRIAL
    return url.StartsWith(Site, StringComparison.Ordinal);
#else
    return Uri.TryCreate(url, UriKind.Absolute, out var u) && u.Scheme == "https" && u.IsDefaultPort && u.UserInfo.Length == 0 && url.IndexOf("..", StringComparison.Ordinal) < 0
      && (u.Host == "claudi.botomat.co.il" && u.AbsolutePath.StartsWith("/windows/", StringComparison.Ordinal) || u.Host == "github.com" && u.AbsolutePath.StartsWith("/neriyabudraham/claudi/releases/download/", StringComparison.Ordinal));
#endif
  }

  /// <summary>null when the whole file is at `to`, else a sentence for the user.</summary>
  public async Task<string?> Fetch(News n, string to, Action<double> far, CancellationToken stop = default) {
    try {
      foreach (var old in new[] { to, to + ".part" }) File.Delete(old);
      using var http = Line(0); await Parts.Fetch(http, new Parts.Piece(Path.GetFileName(to), n.Size, n.Hash, n.Url), to, b => far(Math.Min(1, (double)b / n.Size)), stop).ConfigureAwait(false); return null;
    }
    catch (OperationCanceledException) when (stop.IsCancellationRequested) { return "עצרתי. הגרסה לא השתנתה."; }
    catch (InvalidDataException e) { Log.Write("update: " + e.Message); return "הקובץ שהגיע לא זהה לזה שפרסמנו, ולכן הוא לא הותקן."; }
    catch (UnauthorizedAccessException e) { Log.Write("update: " + e.Message); return "אין הרשאה להחליף את הקובץ. אפשר להוריד את הגרסה החדשה מהאתר."; }
    catch (Exception e) when (e is IOException or HttpRequestException or TimeoutException or TaskCanceledException) { Log.Write("update: " + e.Message); return "ההורדה נקטעה. אפשר לנסות שוב."; }
    finally { try { File.Delete(to + ".part"); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } }
  }

  // ---- what the user says
  public enum Word { None, Look, Go }
  const string It = "(?:ה?גרסה|ה?גירסה|ה?גרסא|ה?גירסא)(?: (?:ה?חדשה|ה?אחרונה|שלך|של קלודי|של עצמך))?";
  static Regex Whole(string s) => new("^(?:" + s + ")$", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
  static readonly Regex Go = Whole("תתעדכ(?:ן|ני)(?: לבד| לגרסה (?:ה?חדשה|ה?אחרונה))?|(?:תעדכ(?:ן|ני)|עדכ(?:ן|ני)|תשדרגי?|שדרג)(?: לי)? (?:את )?(?:עצמך|קלודי|" + It + "|לגרסה (?:ה?חדשה|ה?אחרונה)|עצמך לגרסה (?:ה?חדשה|ה?אחרונה))|(?:תתקין|תוריד|תוריד ותתקין)(?: לי)? (?:את )?(?:ה?עדכון(?: שלך)?|" + It + ")|update yourself|update claudi"),
    Ask = Whole("(?:תבדוק|תבדקי|בדוק)(?: לי)?(?: אם)?(?: יש)?(?: לך)? (?:עדכונים|עדכון|" + It + ")(?: שלך| לך| לקלודי)?|(?:האם )?יש(?: לך)? (?:עדכון(?: (?:חדש|לקלודי|לך))?|" + It + ")|אתה (?:מעודכן|בגרסה האחרונה)|check for updates");
  /// <summary>Only a whole sentence about Claudi itself: "תעדכן את הגרסה במסמך" is work like any other.</summary>
  public static Word Asked(string s) {
    var w = string.Join(" ", Spoken.Words(Spoken.AfterWake(s) is { Length: > 0 } rest ? rest : s)); return Go.IsMatch(w) ? Word.Go : Ask.IsMatch(w) ? Word.Look : Word.None;
  }
}

/// <summary>The new file takes the place of the old one, in one folder. A program that runs may be renamed, not overwritten, so the old one waits beside it until the new one is up.</summary>
public static class Swap {
  public static string New(string exe) => Beside(exe, "new"); public static string Old(string exe) => Beside(exe, "old"); public static string Bad(string exe) => Beside(exe, "bad");
  static string Beside(string exe, string what) => Path.Combine(Path.GetDirectoryName(exe)!, Path.GetFileNameWithoutExtension(exe) + "." + what + Path.GetExtension(exe));
  /// An antivirus holds a file that just arrived for a moment.
  static void Move(string from, string to) { for (var i = 0; ; i++) try { Clear(to, i > 3); File.Move(from, to); return; } catch (Exception e) when (i < 12 && e is IOException or UnauthorizedAccessException && File.Exists(from)) { Thread.Sleep(250); } }
  /// <summary>One that still runs, for the Claude app, cannot be deleted but can be renamed. It is deleted another time.</summary>
  static void Clear(string f, bool aside) { try { File.Delete(f); } catch (Exception e) when (aside && e is IOException or UnauthorizedAccessException) { File.Move(f, Path.Combine(Path.GetDirectoryName(f)!, "left-" + Guid.NewGuid().ToString("n") + ".exe")); } }
  static string[] Left(string exe) { try { return Directory.GetFiles(Path.GetDirectoryName(exe)!, "left-*.exe"); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return []; } }
  public static void In(string exe) {
    var had = File.Exists(exe); if (had) Move(exe, Old(exe));
    try { Move(New(exe), exe); } catch { if (had) Move(Old(exe), exe); throw; }
  }
  public static void Back(string exe) { if (!File.Exists(Old(exe))) throw new FileNotFoundException("the old one is gone"); if (File.Exists(exe)) Move(exe, Bad(exe)); Move(Old(exe), exe); }
  /// <summary>false while something is still held, as the one before is for a moment after the new one came up.</summary>
  public static bool Tidy(string exe) { var all = true; foreach (var f in new[] { New(exe), New(exe) + ".part", Old(exe), Bad(exe) }.Concat(Left(exe))) try { File.Delete(f); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { all = false; } return all; }
}
