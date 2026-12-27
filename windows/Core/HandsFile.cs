// The entry that lets the Claude app use Claudi's hands. Whatever else is in the file stays as it was.
using System;
using System.Collections.Generic;

namespace Claudi;

public static class HandsFile {
  public sealed class Spoilt : Exception;                    // the file is there and is not what it should be: it is left alone
  static Dictionary<string, object?> Read(string? t) {
    t = t?.TrimStart('\uFEFF'); if (string.IsNullOrWhiteSpace(t)) return []; J j; try { j = Json.Parse(t!); } catch (Exception) { throw new Spoilt(); }
    if (j.Raw is not Dictionary<string, object?> d || d.TryGetValue("mcpServers", out var s) && s is not Dictionary<string, object?>) throw new Spoilt(); return d;
  }
  /// The program this file starts for Claudi, if any.
  public static string? Command(string? t) { try { return new J(Read(t))["mcpServers"]["claudi"]["command"].TextOrNull; } catch (Spoilt) { return null; } }
  public static bool Sound(string? t) { try { Read(t); return true; } catch (Spoilt) { return false; } }
  /// The file with Claudi in it, or without: command null.
  public static string With(string? command, string? t) {
    var j = Read(t); var s = j.TryGetValue("mcpServers", out var o) && o is Dictionary<string, object?> d ? d : [];
    if (command != null) s["claudi"] = new Dictionary<string, object?> { ["command"] = command, ["args"] = new List<object?> { "--hands" } }; else s.Remove("claudi");
    if (s.Count == 0 && command == null) j.Remove("mcpServers"); else j["mcpServers"] = s; return Lay(j, 0) + "\n";
  }
  static string Lay(object? v, int deep) {                   // people open this file by hand
    var pad = new string(' ', deep * 2 + 2); var end = "\n" + new string(' ', deep * 2);
    if (v is Dictionary<string, object?> { Count: > 0 } d) { var l = new List<string>(); foreach (var x in d) l.Add(pad + Json.Write(x.Key) + ": " + Lay(x.Value, deep + 1)); return "{\n" + string.Join(",\n", l) + end + "}"; }
    if (v is List<object?> { Count: > 0 } a) { var l = new List<string>(); foreach (var x in a) l.Add(pad + Lay(x, deep + 1)); return "[\n" + string.Join(",\n", l) + end + "]"; }
    return Json.Write(v);
  }
  public const int Most = 13_000;                            // characters a link into the Claude app can carry
  public static string Link(string said) {
    const string at = "claude://claude.ai/new"; var n = Math.Min(said.Length, 4000); if (n > 0 && n < said.Length && char.IsHighSurrogate(said[n - 1])) n--;
    var u = at + "?q=" + Uri.EscapeDataString(said.Substring(0, n) + "\n\n(לבצע במחשב שלי, עם הכלים של Claudi)"); return u.Length <= Most ? u : at;
  }
}
