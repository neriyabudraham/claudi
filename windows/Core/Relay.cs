// `Claudi.exe --hands`: the Claude app starts this small process and speaks to it in lines; each line goes to the Claudi that is open.
// It prints nothing of its own and writes no file: under a Claude from the Store, what it writes would land in the Store's own copy of the folder.
using System;
using System.Collections.Generic;
using System.IO;
using System.Net.Http;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

public sealed class Relay(string door, Func<bool> wake) {
  /// <summary>How long it waits for a Claudi that is closed, and how often it looks. Tests make both short.</summary>
  public double Patience = 25, Beat = 0.7;
  public const string Closed = "Claudi is not open on this computer. Open it, then try again.", Strange = "Claudi did not recognise this connection. In Claudi's settings, disconnect the Claude app and connect it again.",
    Late = "Claudi did not answer in time. Look at the screen before doing it again.";
  readonly object l = new(); DateTime asked = DateTime.MinValue; Stream to = Stream.Null;
  readonly HttpClient line = new(new HttpClientHandler { UseProxy = false, UseCookies = false, AllowAutoRedirect = false, MaxConnectionsPerServer = 24 }) { Timeout = TimeSpan.FromMinutes(10) };

  /// <summary>Until Claude closes the line.</summary>
  public async Task Run(Stream from, Stream to) {
    this.to = to; var open = new List<Task>(); using var r = new StreamReader(from, new UTF8Encoding(false));
    while (await r.ReadLineAsync().ConfigureAwait(false) is { } s) {
      if (!Json.TryParse(s, out var j) || !j.IsObject) continue;
      open.RemoveAll(t => t.IsCompleted); open.Add(Task.Run(() => Pass(s, j)));
    }
    await Task.WhenAny(Task.WhenAll(open), Task.Delay(3000)).ConfigureAwait(false);
  }
  void Put(string s) { var b = new UTF8Encoding(false).GetBytes(s + "\n"); lock (l) try { to.Write(b, 0, b.Length); to.Flush(); } catch (Exception e) when (e is IOException or ObjectDisposedException) { } }

  async Task Pass(string body, J j) {
    var end = DateTime.UtcNow.AddSeconds(Patience); var told = Closed; var answer = j.Has("id");
    while (true) {
      if (Way() is { } w && await Open(w.Port).ConfigureAwait(false)) {
        using var q = new HttpRequestMessage(HttpMethod.Post, $"http://127.0.0.1:{w.Port}/mcp?lane=app") { Content = new StringContent(body, new UTF8Encoding(false), "application/json") }; q.Headers.TryAddWithoutValidation("Authorization", "Bearer " + w.Key);
        try {
          using var a = await line.SendAsync(q).ConfigureAwait(false); var code = (int)a.StatusCode; if (code == 202 || !answer) return;
          if (code == 200) { Put(await a.Content.ReadAsStringAsync().ConfigureAwait(false)); return; }
          told = code == 401 ? Strange : "Claudi answered " + code; if (code != 401) break;                // 401: the file may be of a Claudi that is just changing places with a newer one
        } catch (Exception e) when (e is HttpRequestException or OperationCanceledException or IOException) { told = Late; break; }                // it may have been done: never twice
      } else { told = Closed; Wake(); }
      if (DateTime.UtcNow > end) break; await Task.Delay(TimeSpan.FromSeconds(Beat)).ConfigureAwait(false);
    }
    if (answer) Put(Json.Write(new Dictionary<string, object?> { ["jsonrpc"] = "2.0", ["id"] = j["id"].Raw, ["error"] = new Dictionary<string, object?> { ["code"] = -32000, ["message"] = told } }));
  }
  (int Port, string Key)? Way() {
    try { return Json.TryParse(File.ReadAllText(door), out var j) && j["port"].Int is > 0 and < 65536 and var p && j["key"].Text is { Length: > 0 } k ? (p, k) : null; } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return null; }
  }
  static async Task<bool> Open(int port) {
    using var c = new TcpClient(); try { var t = c.ConnectAsync("127.0.0.1", port); if (await Task.WhenAny(t, Task.Delay(3000)).ConfigureAwait(false) != t) { _ = t.ContinueWith(x => x.Exception, TaskScheduler.Default); return false; } await t.ConfigureAwait(false); return true; } catch (Exception e) when (e is SocketException or ObjectDisposedException) { return false; }
  }
  void Wake() { lock (l) { if (DateTime.UtcNow - asked < TimeSpan.FromSeconds(10)) return; asked = DateTime.UtcNow; } wake(); }
}
