using System;
using System.Globalization;
using System.IO;
using System.Text;

namespace Claudi;

/// <summary>Build 0 is a copy that was built from the source: it is not installed anywhere and does not update itself.</summary>
public static class About {
  static readonly Version it = typeof(About).Assembly.GetName().Version ?? new(0, 0, 0, 0);
  public static readonly string Version = it.Major + "." + it.Minor; public static readonly int Build = Math.Max(0, it.Revision);
}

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
