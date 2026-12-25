// Where the user's Chrome or Edge can be reached from the inside, and which of its windows is in front.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Threading;

namespace Claudi;

public sealed class Browser(Action<string, CancellationToken> visit, string? only = null) : IBrowser {
  sealed record Kind(string Exe, string Name, string Folder, string Page);
  static readonly string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
  static readonly Kind[] kinds = [new("chrome", "Chrome", Path.Combine(local, "Google", "Chrome", "User Data"), "chrome://inspect/#remote-debugging"), new("msedge", "Edge", Path.Combine(local, "Microsoft", "Edge", "User Data"), "edge://inspect/#remote-debugging")];
  static Kind? Of(IntPtr h) { if (h == IntPtr.Zero) return null; var exe = Path.GetFileNameWithoutExtension(Win.Exe(Win.Owner(h))); return kinds.FirstOrDefault(k => string.Equals(k.Exe, exe, StringComparison.OrdinalIgnoreCase)); }
  static bool Runs(Kind k) { var all = Process.GetProcessesByName(k.Exe); foreach (var p in all) p.Dispose(); return all.Length > 0; }
  /// <summary>The page's title, without what the browser adds after it.</summary>
  static string Title(IntPtr h) => Regex.Replace(Win.Title(h), " [-–—] (Google Chrome|Chromium|(.{0,60} [-–—] )?Microsoft\u200b? Edge)( .*)?$", "");

  /// <summary>The line a browser leaves open once the user switched it on. The browser in front goes first.</summary>
  public (string? Url, string Why) Where() {
    if (only != null) return Line(only) is { } u ? (u, "") : (null, "no line in the folder given"); var front = Of(Win.Front());
    var on = kinds.Where(Runs).OrderBy(k => k == front ? 0 : 1).ToList(); if (on.Count == 0) return (null, "neither Chrome nor Edge is open");
    foreach (var k in on) if (Line(k.Folder) is { } url) return (url, ""); var first = on[0];
    return (null, $"{first.Name} does not allow it yet: the user has to switch on \"Allow remote debugging\" once, at {first.Page}, and it stays on. Offer it in one short sentence when it would really help, and open that address for them if they agree");
  }
  static string? Line(string folder) {
    try {
      using var f = new FileStream(Path.Combine(folder, "DevToolsActivePort"), FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete); using var r = new StreamReader(f); var port = r.ReadLine()?.Trim() ?? ""; var path = r.ReadLine()?.Trim() ?? "";
      if (!int.TryParse(port, out var n) || n is < 1 or > 65535) return null; return $"ws://127.0.0.1:{n}" + (Regex.IsMatch(path, "^/devtools/browser[/\\w-]*$") ? path : "/devtools/browser");
    } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return null; }
  }
  /// <summary>The browser's window in front, also while a bubble of its own (translate, save a password) holds the keyboard.</summary>
  static IntPtr First() { var h = Win.Front(); return Of(h) == null ? h : Win.Main(h); }
  public (string Url, string Title) Front() { var h = First(); return Of(h) == null ? ("", "") : ("", Title(h)); }
  public bool Raise(string title) {
    var h = First(); if (Of(h) != null && Title(h).StartsWith(title, StringComparison.Ordinal)) return Win.Foreground == h || Win.Raise(h);
    foreach (var w in Win.Open()) if (Of(w) != null && title.Length > 0 && Title(w).StartsWith(title, StringComparison.Ordinal)) return Win.Raise(w); return false;
  }
  public void Visit(string url, CancellationToken stop) => visit(url, stop);
  public bool Locked => Win.Blocked(IntPtr.Zero) != null;
  public byte[]? Smaller(byte[] picture) => Stage.Smaller(picture);
}
