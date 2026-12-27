// Bring: fetches the installer of the Claude app from Anthropic's own address. App/GetClaude.cs looks at who signed it, and runs it.
using System;
using System.IO;
using System.Net.Http;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

public sealed class Bring(string folder, HttpMessageHandler? net = null) {
  const string Host = "downloads.claude.ai", User = "Claudi"; const long Most = 1_500_000_000;
  /// <summary>Room for the installer, and for what it unpacks beside it.</summary>
  public const long Room = 2_000_000_000;
  public Func<long> Free = () => new DriveInfo(Path.GetPathRoot(Path.GetFullPath(folder))!).AvailableFreeSpace;

  /// <summary>Where the newest one is. The page answers with the address of a package; beside it, under the same name, is the installer that asks nobody for a password.</summary>
  public static string Page(string arch) => $"https://claude.ai/api/desktop/win32/{arch}/msix/latest/redirect";
  /// <summary>Only an address of theirs, in the shape that is known. Anything else is left alone.</summary>
  public static string? Pick(string? to, string arch) =>
    Uri.TryCreate(to, UriKind.Absolute, out var u) && u.Scheme == "https" && u.Host == Host && u.IsDefaultPort && u.UserInfo.Length == 0 && u.Query.Length == 0 && u.Fragment.Length == 0
      && Regex.Match(u.AbsolutePath, $@"\A(/releases/win32/{Regex.Escape(arch)}/[0-9]+(?:\.[0-9]+)+/Claude-[0-9a-f]+)\.(?:msix|exe)\z") is { Success: true } m ? $"https://{Host}{m.Groups[1].Value}.exe" : null;

  /// <summary>The installer, whole. `far` goes from 0 to 1. What has come stays when it stops, and the next time goes on from there.</summary>
  public async Task<string> Get(string arch, Action<double> far, CancellationToken stop) {
    Directory.CreateDirectory(folder); if (Free() < Room) throw new NoRoom();
    using var http = net == null ? new HttpClient(new HttpClientHandler { AllowAutoRedirect = false }) : new HttpClient(net, false); http.Timeout = Timeout.InfiniteTimeSpan; http.DefaultRequestHeaders.UserAgent.ParseAdd(User);
    string from; using (var r = await Parts.Within(http.GetAsync(Page(arch), HttpCompletionOption.ResponseHeadersRead, stop), 40).ConfigureAwait(false)) from = Pick(r.Headers.Location?.OriginalString, arch) ?? throw new HttpRequestException("no address, " + (int)r.StatusCode);
    long size; using (var ask = new HttpRequestMessage(HttpMethod.Head, from)) using (var r = await Parts.Within(http.SendAsync(ask, HttpCompletionOption.ResponseHeadersRead, stop), 40).ConfigureAwait(false)) { r.EnsureSuccessStatusCode(); size = r.Content.Headers.ContentLength ?? 0; }
    if (size is < 1_000 or > Most) throw new InvalidDataException("a size of " + size);
    var to = Path.Combine(folder, from.Substring(from.LastIndexOf('/') + 1)); foreach (var f in Directory.GetFiles(folder)) if (f != to && f != to + ".part") File.Delete(f); // of an older version
    if (new FileInfo(to) is { Exists: true } had && had.Length == size) { far(1); return to; }
    await Parts.Whole(http, from, to + ".part", size, n => far((double)n / size), stop).ConfigureAwait(false); if (File.Exists(to)) File.Delete(to); File.Move(to + ".part", to); return to;
  }
  /// <summary>Takes away what was fetched. False while Windows still holds a file of it, as it does for a moment after an installer ended.</summary>
  public static bool Clear(string folder) {
    try { if (Directory.Exists(folder)) Directory.Delete(folder, true); return true; } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
  }
  public sealed class NoRoom : Exception;
}
