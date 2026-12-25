// Account: how this computer is let into the user's account, and how it is spoken to afterwards.
// The user signs in with Google in the browser. The browser hands back a code that is worth nothing without the secret that was made here for this one sign-in.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

namespace Claudi;

public sealed class Account : IDisposable {
  public const string Site = "https://my-claudi.botomat.co.il", Again = "צריך להיכנס שוב לחשבון, פעם אחת. Windows לא נתן לקלודי לקרוא את מפתח הכניסה הקודם. מה שנשמר במחשב ובחשבון נשאר.";
  readonly string site, file; readonly Func<byte[], byte[]> close, open; readonly HttpClient net; readonly object l = new(); string? key; string verifier = "", state = ""; DateTime until;

  /// <summary>close, open: how the key is locked to this user of this computer before it is written.</summary>
  public Account(string folder, Func<byte[], byte[]> close, Func<byte[], byte[]> open, string site = Site, HttpMessageHandler? by = null) {
    this.site = site; this.close = close; this.open = open; file = Path.Combine(folder, "account.key");
    net = new(by ?? new HttpClientHandler { AllowAutoRedirect = false, UseCookies = false }) { Timeout = TimeSpan.FromSeconds(15), MaxResponseContentBufferSize = 8 << 20 }; net.DefaultRequestHeaders.UserAgent.ParseAdd("Claudi");
    try { if (File.Exists(file)) { var k = Encoding.UTF8.GetString(this.open(Convert.FromBase64String(File.ReadAllText(file)))); if (Proper(k)) key = k; } } catch (Exception e) when (e is CryptographicException or FormatException or IOException or UnauthorizedAccessException) { Log.Write("account: the key cannot be read, " + e.GetType().Name); }
  }
  public void Dispose() => net.Dispose();
  static bool Proper(string k) => Regex.IsMatch(k, @"^clk_[\w-]{20,200}$");
  public bool Has { get { lock (l) return key != null; } }
  /// <summary>A sign-in was opened in the browser and has not come back yet.</summary>
  public bool Waits { get { lock (l) return state.Length > 0 && DateTime.UtcNow < until; } }
  public void Give() { lock (l) { verifier = state = ""; } }
  public void Forget() { lock (l) key = null; try { File.Delete(file); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("account: " + e.Message); } }

  static string Url(byte[] b) => Convert.ToBase64String(b).TrimEnd('=').Replace('+', '-').Replace('/', '_');
  static string Chance() { var b = new byte[32]; using var r = RandomNumberGenerator.Create(); r.GetBytes(b); return Url(b); }

  /// <summary>The page to open in the browser. One sign-in at a time: a new one makes the older one worthless.</summary>
  public string Begin(string name) {
    string v = Chance(), s = Chance(); lock (l) { verifier = v; state = s; until = DateTime.UtcNow.AddMinutes(15); }
    using var h = SHA256.Create(); return site + "/connect?challenge=" + Url(h.ComputeHash(Encoding.ASCII.GetBytes(v))) + "&state=" + s + "&kind=windows&name=" + Uri.EscapeDataString(Shared.Tidy(name, 40));
  }
  /// <summary>Is this an answer of a sign-in at all? Any page can open such an address, so it is only a question to look into.</summary>
  public static bool Is(string? link) => link is { Length: < 2000 } && link.StartsWith("claudi://linked", StringComparison.OrdinalIgnoreCase);

  /// <summary>What the browser brought back. Nothing = this computer is in; otherwise a sentence for the user, empty when they themselves said no.</summary>
  public async Task<string?> Finish(string link) {
    var q = new Dictionary<string, string>(); var at = link.IndexOf('?'); if (at >= 0) foreach (var p in link.Substring(at + 1).Split('&')) { var i = p.IndexOf('='); if (i > 0) q[p.Substring(0, i)] = Uri.UnescapeDataString(p.Substring(i + 1).Replace('+', ' ')); }
    string Of(string k) => q.TryGetValue(k, out var x) ? x : ""; string v;
    lock (l) {
      if (state.Length == 0 || Of("state") != state) return "התשובה לא שייכת לכניסה הזאת. אפשר לנסות שוב.";     // a sign-in that is under way goes on
      v = verifier; verifier = state = ""; if (DateTime.UtcNow > until) return "הכניסה פגה לפני שהושלמה. אפשר לנסות שוב.";
    }
    if (Of("error").Length > 0) return Of("error") == "cancelled" ? "" : "הכניסה לא הושלמה. אפשר לנסות שוב."; if (Of("code").Length == 0) return "הכניסה לא הושלמה. אפשר לנסות שוב.";
    (int Code, J Body) r; try { r = await Talk("POST", "/api/v1/pair/finish", new Dictionary<string, object?> { ["code"] = Of("code"), ["verifier"] = v }, null).ConfigureAwait(false); } catch (Exception e) { Log.Write("account: " + e.GetType().Name); return "אין חיבור לשרת כרגע. אפשר לנסות שוב."; }
    var k = r.Body["key"].Text; if (r.Code is 408 or 429 or >= 500) return "אין חיבור לשרת כרגע. אפשר לנסות שוב."; if (r.Code != 200 || !Proper(k)) return "הכניסה פגה לפני שהושלמה. אפשר לנסות שוב.";
    try { Store.Put(file, Convert.ToBase64String(close(Encoding.UTF8.GetBytes(k)))); } catch (Exception e) when (e is CryptographicException or IOException or UnauthorizedAccessException) { Log.Write("account: the key was not kept, " + e.GetType().Name); return "Windows לא שמר את מפתח הכניסה, ולכן החיבור לא הושלם."; }
    lock (l) key = k; return null;
  }

  /// <summary>For Shared: a request about this user's own things.</summary>
  public Task<(int Code, J Body)> Wire(string method, string path, object? body) { string? k; lock (l) k = key; if (k == null) throw new InvalidOperationException("no key"); return Talk(method, "/api/v1/me" + (path.Length == 0 ? "" : "/" + path), body, k); }
  async Task<(int, J)> Talk(string method, string path, object? body, string? key) {
    using var m = new HttpRequestMessage(new HttpMethod(method), site + path); if (key != null) m.Headers.Authorization = new AuthenticationHeaderValue("Bearer", key);
    if (body != null) m.Content = new StringContent(Json.Write(body), new UTF8Encoding(false), "application/json");
    using var a = await net.SendAsync(m).ConfigureAwait(false); var t = await a.Content.ReadAsStringAsync().ConfigureAwait(false);
    // A page of a hotel's network, or of a proxy, is not an answer of the account.
    if (!Json.TryParse(t, out var j) || !j.IsObject) throw new HttpRequestException("not an answer of the account: " + (int)a.StatusCode); return ((int)a.StatusCode, j);
  }
}
