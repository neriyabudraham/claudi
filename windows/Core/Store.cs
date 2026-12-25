// Store: the settings and the memory, in plain files the user can open. %APPDATA%\Claudi
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;

namespace Claudi;

public sealed class Store {
  public string Folder { get; }
  readonly object key = new();
  Dictionary<string, object?> settings = [];
  public Store(string folder) {
    Folder = folder; Directory.CreateDirectory(folder);
    if (File.Exists(At("settings.json")) && Json.TryParse(File.ReadAllText(At("settings.json"), Encoding.UTF8), out var j) && j.IsObject) settings = j.Fields;
  }
  public string At(string name) => Path.Combine(Folder, name);
  public string Text(string k, string or = "") { lock (key) return settings.TryGetValue(k, out var v) && v is string s ? s : or; }
  public double Number(string k, double or) { lock (key) return settings.TryGetValue(k, out var v) && v is double d ? d : or; }
  public bool Yes(string k, bool or = false) { lock (key) return settings.TryGetValue(k, out var v) && v is bool b ? b : or; }
  public void Set(string k, object? v) { lock (key) { settings[k] = v is int i ? (double)i : v; Put(At("settings.json"), Json.Write(settings)); } }

  /// <summary>Written whole or not at all: the old file stays until the new one is complete.</summary>
  public static void Put(string path, string text) {
    var next = path + ".new"; File.WriteAllText(next, text, new UTF8Encoding(false));
    if (File.Exists(path)) File.Replace(next, path, null); else File.Move(next, path);
  }

  // ---- what to hold to, and what is known about them: one line each
  static string Name(bool rule) => rule ? "rules.md" : "memory.md";
  public List<string> Lines(bool rule) { lock (key) return File.Exists(At(Name(rule))) ? File.ReadAllLines(At(Name(rule)), Encoding.UTF8).Select(x => x.TrimStart('-', ' ').Trim()).Where(x => x.Length > 0).ToList() : []; }
  void Keep(bool rule, List<string> l) => Put(At(Name(rule)), string.Concat(l.Select(x => "- " + x + "\n")));
  static bool Same(string line, string words) { var l = " " + Gate.Plain(line) + " "; var w = Gate.Plain(words); return w.Length > 1 && w.Split(' ').All(x => l.Contains(x)); }

  /// <summary>One line, exactly as it is shown.</summary>
  public bool Drop(bool rule, string line) { lock (key) { var l = Lines(rule); if (!l.Remove(line)) return false; Keep(rule, l); return true; } }

  public string Remember(string fact, bool rule, string instead, string forget) {
    fact = fact.Replace('\n', ' ').Replace('\r', ' ').Trim(); if (fact.Length > 400) fact = fact.Substring(0, 400);
    lock (key) {
      if (forget.Trim().Length > 0) {
        var gone = 0; foreach (var r in new[] { true, false }) { var l = Lines(r); var n = l.RemoveAll(x => Same(x, forget)); if (n > 0) { Keep(r, l); gone += n; } }
        if (fact.Length == 0) return gone > 0 ? $"forgotten: {gone}" : "nothing like that is kept";
      }
      if (fact.Length == 0) return "ERROR: nothing to remember";
      var all = Lines(rule); if (instead.Trim().Length > 0) all.RemoveAll(x => Same(x, instead));
      if (!all.Any(x => Gate.Plain(x) == Gate.Plain(fact))) all.Add(fact);
      if (all.Count > 200) all.RemoveAt(0);
      Keep(rule, all); return "kept";
    }
  }
}
