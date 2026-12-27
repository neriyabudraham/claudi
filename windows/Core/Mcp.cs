// Mcp: Claudi's hands as a tool server, only on this computer and only with the key of this launch.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

public sealed record Reply(string Text, byte[]? Picture = null, bool Bad = false);

public sealed class Mcp : IDisposable {
  readonly TcpListener door = new(IPAddress.Loopback, 0); readonly CancellationTokenSource life = new(); readonly SemaphoreSlim seats = new(32);
  readonly Func<string, J, Task<Reply>> call; readonly Func<IEnumerable<object>> list;
  public int Port { get; }
  public string Key { get; } = Secret();
  /// <summary>What a client is told when it connects, and a word that one did.</summary>
  public string Guide = ""; public event Action? Came;
  public static string Secret() { var b = new byte[32]; using var r = RandomNumberGenerator.Create(); r.GetBytes(b); return string.Concat(b.Select(x => x.ToString("x2"))); }

  public Mcp(Func<IEnumerable<object>> list, Func<string, J, Task<Reply>> call) {
    this.list = list; this.call = call; door.Start(); Port = ((IPEndPoint)door.LocalEndpoint).Port; _ = Task.Run(Listen);
  }
  public void Dispose() { life.Cancel(); door.Stop(); }

  async Task Listen() {
    while (!life.IsCancellationRequested) {
      TcpClient c; try { c = await door.AcceptTcpClientAsync().ConfigureAwait(false); } catch (Exception e) when (e is SocketException or ObjectDisposedException or InvalidOperationException) { if (life.IsCancellationRequested) return; await Task.Delay(50).ConfigureAwait(false); continue; }
      _ = Task.Run(async () => {
        using (c) {
          if (!seats.Wait(0)) return;
          try { c.NoDelay = true; await Serve(new Wire(c.GetStream())).ConfigureAwait(false); }
          catch (Exception e) when (e is IOException or SocketException or ObjectDisposedException or FormatException) { }
          finally { seats.Release(); }
        }
      });
    }
  }

  async Task Serve(Wire w) {
    while (!life.IsCancellationRequested) {
      var r = await w.Read().ConfigureAwait(false); if (r == null) return;
      var h = r.Head; string At(string k) => h.TryGetValue(k, out var v) ? v : "";
      // A web page can send requests here, but it cannot leave out where it comes from, and it does not know the key.
      if (At("host") != $"127.0.0.1:{Port}" || h.ContainsKey("origin")) { await w.Write(403, "").ConfigureAwait(false); return; }
      if (!Same(At("authorization"), "Bearer " + Key)) { await w.Write(401, "").ConfigureAwait(false); return; }
      if (r.Path.Split('?')[0] != "/mcp") { await w.Write(404, "").ConfigureAwait(false); continue; }
      if (r.Verb != "POST") { await w.Write(405, "").ConfigureAwait(false); continue; }
      if (!Json.TryParse(r.Body, out var j)) { await w.Write(400, Fault(null, -32700, "not JSON")).ConfigureAwait(false); continue; }
      if (j.IsList) { var all = new List<string>(); foreach (var x in j.Items) if (await Answer(x).ConfigureAwait(false) is { } a) all.Add(a); await w.Write(all.Count > 0 ? 200 : 202, all.Count > 0 ? "[" + string.Join(",", all) + "]" : "").ConfigureAwait(false); continue; }
      var one = await Answer(j).ConfigureAwait(false); await w.Write(one == null ? 202 : 200, one ?? "").ConfigureAwait(false);
    }
  }
  static bool Same(string a, string b) { var x = Encoding.UTF8.GetBytes(a); var y = Encoding.UTF8.GetBytes(b); var d = x.Length ^ y.Length; for (var i = 0; i < y.Length; i++) d |= y[i] ^ (i < x.Length ? x[i] : 0); return d == 0; }
  static string Fault(object? id, int code, string say) => Json.Write(new Dictionary<string, object?> { ["jsonrpc"] = "2.0", ["id"] = id, ["error"] = new Dictionary<string, object?> { ["code"] = code, ["message"] = say } });

  async Task<string?> Answer(J j) {
    var id = j["id"].Raw; if (!j.Has("id") || !j.Has("method")) return null;
    object? r;
    switch (j["method"].Text) {
      case "initialize":
        r = new Dictionary<string, object?> { ["protocolVersion"] = j["params"]["protocolVersion"].TextOrNull ?? "2025-06-18", ["capabilities"] = new Dictionary<string, object?> { ["tools"] = new Dictionary<string, object?>() }, ["serverInfo"] = new Dictionary<string, object?> { ["name"] = "claudi", ["version"] = About.Version } };
        if (Guide.Length > 0) ((Dictionary<string, object?>)r)["instructions"] = Guide; Came?.Invoke(); break;
      case "ping": r = new Dictionary<string, object?>(); break;
      case "tools/list": r = new Dictionary<string, object?> { ["tools"] = list() }; break;
      case "tools/call": {
        Reply a; try { a = await call(j["params"]["name"].Text, j["params"]["arguments"]).ConfigureAwait(false); } catch (Exception e) { a = new("ERROR: " + e.Message, null, true); Log.Write("tool " + j["params"]["name"].Text + ": " + e); }
        var c = new List<object> { new Dictionary<string, object?> { ["type"] = "text", ["text"] = a.Text } };
        if (a.Picture != null) c.Add(new Dictionary<string, object?> { ["type"] = "image", ["data"] = Convert.ToBase64String(a.Picture), ["mimeType"] = a.Picture.Length > 1 && a.Picture[0] == 0xFF ? "image/jpeg" : "image/png" });
        r = new Dictionary<string, object?> { ["content"] = c, ["isError"] = a.Bad }; break;
      }
      default: return Fault(id, -32601, "no such method");
    }
    return Json.Write(new Dictionary<string, object?> { ["jsonrpc"] = "2.0", ["id"] = id, ["result"] = r });
  }

  sealed class Ask { public string Verb = "", Path = "", Body = ""; public Dictionary<string, string> Head = new(StringComparer.OrdinalIgnoreCase); }
  /// <summary>As much of HTTP/1.1 as a tool client speaks.</summary>
  sealed class Wire(NetworkStream s) {
    readonly byte[] b = new byte[16384]; int at, n;
    async Task<bool> More() { at = 0; n = await s.ReadAsync(b, 0, b.Length).ConfigureAwait(false); return n > 0; }
    async Task<string?> Line() {
      var l = new List<byte>();
      while (true) {
        if (at == n && !await More().ConfigureAwait(false)) return null;
        var c = b[at++]; if (c == '\n') { if (l.Count > 0 && l[l.Count - 1] == '\r') l.RemoveAt(l.Count - 1); return Encoding.UTF8.GetString(l.ToArray()); }
        l.Add(c); if (l.Count > 16384) throw new FormatException("a line that never ends");
      }
    }
    async Task Bytes(MemoryStream to, long count) {
      if (count < 0 || to.Length + count > 32 << 20) throw new FormatException("too big");
      while (count > 0) { if (at == n && !await More().ConfigureAwait(false)) throw new IOException("cut"); var k = (int)Math.Min(count, n - at); to.Write(b, at, k); at += k; count -= k; }
    }
    public async Task<Ask?> Read() {
      var first = await Line().ConfigureAwait(false); if (first == null) return null;
      var p = first.Split(' '); if (p.Length != 3) throw new FormatException("not HTTP");
      var r = new Ask { Verb = p[0], Path = p[1] };
      while (await Line().ConfigureAwait(false) is { } l) {
        if (l.Length == 0) break; var i = l.IndexOf(':'); if (i < 1 || r.Head.Count > 100) throw new FormatException("bad header");
        r.Head[l.Substring(0, i)] = l.Substring(i + 1).Trim();
      }
      if (r.Head.TryGetValue("expect", out var x) && x.StartsWith("100", StringComparison.Ordinal)) { var go = Encoding.ASCII.GetBytes("HTTP/1.1 100 Continue\r\n\r\n"); await s.WriteAsync(go, 0, go.Length).ConfigureAwait(false); }
      var m = new MemoryStream();
      if (r.Head.TryGetValue("transfer-encoding", out var t) && t.IndexOf("chunked", StringComparison.OrdinalIgnoreCase) >= 0)
        while (true) {
          var size = Convert.ToInt64((await Line().ConfigureAwait(false) ?? "").Split(';')[0].Trim(), 16);
          if (size == 0) { while (await Line().ConfigureAwait(false) is { Length: > 0 }) { } break; }
          await Bytes(m, size).ConfigureAwait(false); await Line().ConfigureAwait(false);
        }
      else if (r.Head.TryGetValue("content-length", out var c)) await Bytes(m, long.TryParse(c, out var k) ? k : throw new FormatException("bad length")).ConfigureAwait(false);
      r.Body = Encoding.UTF8.GetString(m.ToArray()); return r;
    }
    public async Task Write(int code, string body) {
      var d = Encoding.UTF8.GetBytes(body);
      var h = Encoding.ASCII.GetBytes($"HTTP/1.1 {code} {(HttpStatusCode)code}\r\nContent-Type: application/json\r\nContent-Length: {d.Length}\r\nCache-Control: no-store\r\n{(code is 401 or 403 ? "Connection: close\r\n" : "")}\r\n");
      var all = new byte[h.Length + d.Length]; h.CopyTo(all, 0); d.CopyTo(all, h.Length); await s.WriteAsync(all, 0, all.Length).ConfigureAwait(false);
    }
  }
}
