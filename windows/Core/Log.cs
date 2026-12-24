using System;
using System.Globalization;
using System.IO;
using System.Text;

namespace Claudi;

public static class About { public const string Version = "0.1"; }

/// <summary>What happened, for when something goes wrong. Never what was said, typed or read.</summary>
public static class Log {
  static readonly object key = new(); public static string? Path;
  public static void Write(string s) {
    if (Path == null) return;
    lock (key) try {
      if (File.Exists(Path) && new FileInfo(Path).Length > 1_000_000) { File.Copy(Path, Path + ".1", true); File.Delete(Path); }
      File.AppendAllText(Path, DateTime.UtcNow.ToString("MM-dd HH:mm:ss.fff ", CultureInfo.InvariantCulture) + s.Replace("\r", "").Replace("\n", " | ") + "\n", new UTF8Encoding(false));
    } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
  }
}
