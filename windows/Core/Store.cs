// Store: the settings, in a plain file the user can open. The instructions, the memory and the history are in Shared.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;

namespace Claudi;

public sealed class Store {
  public string Folder { get; }
  public readonly Shared Shared;
  readonly object key = new();
  Dictionary<string, object?> settings = [];
  public Store(string folder) {
    Folder = folder; Directory.CreateDirectory(folder); Shared = new(folder);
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
  static What Of(bool rule) => rule ? What.Rules : What.Notes;
  public List<string> Lines(bool rule) => Shared.Texts(Of(rule));
  /// <summary>One line, exactly as it is shown.</summary>
  public bool Drop(bool rule, string line) => Shared.All(Of(rule)).Find(x => x.Text == line) is { } k && Shared.Drop(Of(rule), k.Id);
}
