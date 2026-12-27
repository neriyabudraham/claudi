// Small models make small mistakes: a tool call written as plain text, "7" for 7, a brace too few. Everything that forgives them is here and in LocalSift.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace Claudi;

/// JSON as small models write it: no quotes around names, single quotes, a comma too many, a brace too few.
public sealed class Loose {
  const char Mark = '\uE000';                               // gemma's own quote sign, <|"|>
  readonly string s; int i;
  Loose(string t) => s = t.Replace("<|\"|>", Mark.ToString());
  public static object? Value(string t) => new Loose(t).One(')');

  void Blank() { while (i < s.Length && char.IsWhiteSpace(s[i])) i++; }
  object? One(char end) {
    Blank(); if (i >= s.Length) return null;
    switch (s[i]) {
      case '{': i++; return Object('}');
      case '[': i++; return Array();
      case '"': case '\'': case Mark: return Quoted();
    }
    var a = i; while (i < s.Length && ",}]\n".IndexOf(s[i]) < 0 && s[i] != end) i++; var w = s.Substring(a, i - a).Trim();
    return w switch { "true" or "True" => true, "false" or "False" => false, "null" or "None" or "" => null, _ => double.TryParse(w, NumberStyles.Float, CultureInfo.InvariantCulture, out var n) ? n : w };
  }
  string Quoted() {
    var q = s[i++]; var o = new StringBuilder();
    for (; i < s.Length && s[i] != q; i++) {
      if (s[i] != '\\' || q == Mark || i + 1 >= s.Length) { o.Append(s[i]); continue; }
      switch (s[++i]) {
        case 'n': o.Append('\n'); break; case 't': o.Append('\t'); break; case 'r': break;
        case 'u' when i + 4 < s.Length && int.TryParse(s.Substring(i + 1, 4), NumberStyles.HexNumber, CultureInfo.InvariantCulture, out var n): o.Append((char)n); i += 4; break;
        default: o.Append(s[i]); break;
      }
    }
    i++; return o.ToString();
  }
  void Skip() { while (i < s.Length && (char.IsWhiteSpace(s[i]) || s[i] == ',')) i++; }
  Dictionary<string, object?> Object(char end) {
    var o = new Dictionary<string, object?>();
    while (true) {
      Skip(); if (i >= s.Length) return o; if (s[i] == end) { i++; return o; } if ("]})".IndexOf(s[i]) >= 0) return o;
      var k = ""; if (s[i] is '"' or '\'' or Mark) { k = Quoted(); Blank(); } else { var a = i; while (i < s.Length && ":=,}])\n".IndexOf(s[i]) < 0) i++; k = s.Substring(a, i - a); }
      if (i >= s.Length || s[i] is not (':' or '=')) { if (k.Length == 0) i++; continue; }
      i++; Blank(); if (i < s.Length) o[k.Trim()] = One(end);
    }
  }
  List<object?> Array() {
    var a = new List<object?>();
    while (true) { Skip(); if (i >= s.Length) return a; if (s[i] == ']') { i++; return a; } if (s[i] is '}' or ')') return a; var was = i; a.Add(One(']')); if (i == was) i++; }
  }

  static LocalCall New(string name, Dictionary<string, object?> args) => new("c" + Guid.NewGuid().ToString("N").Substring(0, 8), name, args);
  static string[] Cut(string t, string by) => t.Split([by], StringSplitOptions.None);
  static readonly string[] titles = ["name", "tool", "function", "tool_name"];
  static void Take(object? v, List<LocalCall> got) {
    if (v is List<object?> l) { foreach (var x in l) Take(x, got); return; } if (v is not Dictionary<string, object?> o) return; if (o.TryGetValue("function", out var f) && f is Dictionary<string, object?> of) o = of;
    object? Of(params string[] ks) => ks.Select(k => o.TryGetValue(k, out var x) ? x : null).FirstOrDefault(x => x != null);
    if (Of(titles) is string n) {
      var inner = Of("arguments", "parameters", "args", "input"); var a = inner as Dictionary<string, object?> ?? (inner is string t ? Value(t) as Dictionary<string, object?> : null);
      got.Add(New(n, a ?? (inner == null ? o.Where(x => !titles.Contains(x.Key)).ToDictionary(x => x.Key, x => x.Value) : [])));
    } else if (o.ContainsKey("steps") || o.ContainsKey("do")) got.Add(New("act", o)); else if (Of("command") is string) got.Add(New("shell", o));
  }
  /// Tool calls written as text, in any of the ways models do it.
  public static List<LocalCall> Calls(string text, ICollection<string> names) {
    var got = new List<LocalCall>();
    if (text.Contains("<function=")) {
      foreach (var f in Cut(text, "<function=").Skip(1)) {
        var e = f.IndexOf('>'); if (e < 0) continue; var a = new Dictionary<string, object?>();
        foreach (var p in Cut(Cut(f.Substring(e + 1), "</function>")[0], "<parameter=").Skip(1)) { var g = p.IndexOf('>'); if (g < 0) continue; var v = Cut(p.Substring(g + 1), "</parameter>")[0].Trim(); a[p.Substring(0, g)] = v.StartsWith("[", StringComparison.Ordinal) || v.StartsWith("{", StringComparison.Ordinal) ? Value(v) ?? v : v; }
        got.Add(New(f.Substring(0, e), a));
      }
      return got;
    }
    var q = new Loose(text); var s = q.s; var word = "";
    while (q.i < s.Length) {
      var c = s[q.i]; if (char.IsLetterOrDigit(c) || c == '_') { word += c; q.i++; continue; }
      var n = names.Contains(word) ? word : "";
      if (n.Length > 0 && (char.IsWhiteSpace(c) || c == ':')) {
        int k = q.i, dots = 0; for (; k < s.Length && (char.IsWhiteSpace(s[k]) || s[k] == ':'); k++) if (s[k] == ':') dots++;
        if (k < s.Length && s[k] is '{' or '(' or '[') { q.i = k; continue; }
        var e = k; while (e < s.Length && (char.IsLetter(s[e]) || s[e] == '_')) e++;          // `act:` and under it `steps:[…]`, with no braces at all
        if (dots == 1 && e > k && e < s.Length && s[e] is ':' or '=') { q.i = k; word = ""; got.Add(New(n, q.Object('}'))); continue; }
      }
      word = ""; q.i++;
      if (c == '{') { var o = q.Object('}'); if (n.Length == 0) Take(o, got); else got.Add(New(n, o)); }
      else if (c == '[') { if (n.Length == 0 && q.i < s.Length && char.IsLetter(s[q.i])) continue; var a = q.Array(); if (n.Length == 0) Take(a, got); else got.Add(New(n, new() { ["steps"] = a })); }
      else if (c == '(' && n.Length > 0) { q.Blank(); if (q.i < s.Length && s[q.i] == '{') { q.i++; got.Add(New(n, q.Object('}'))); } else got.Add(New(n, q.Object(')'))); }
    }
    if (got.Count == 0 && Lone(text, names) is { } one) got.Add(New(one, []));
    return got;
  }
  /// `release` and nothing else: the tools that need no details.
  public static string? Lone(string t, ICollection<string> names) { var w = Regex.Replace(t, @"^[^\p{L}_]+|[^\p{L}_]+$", ""); return w is "release" or "look" && names.Contains(w) ? w : null; }
}

/// Arguments that are almost right, made right by the tool's own schema.
public static class Mend {
  static readonly Dictionary<string, string> alike = new() { ["goto"] = "open", ["navigate"] = "open", ["launch"] = "open", ["select"] = "click", ["tap"] = "click", ["press"] = "key", ["hotkey"] = "key", ["write"] = "type", ["input"] = "type", ["enter_text"] = "type", ["find"] = "search", ["sleep"] = "wait" };
  public static Dictionary<string, object?> Args(Dictionary<string, object?> a, J schema) {
    var props = schema["properties"]; var one = props["steps"]["items"]["properties"];
    if (one.IsObject && !a.ContainsKey("steps")) { var mine = a.Where(x => one.Has(x.Key) && !props.Has(x.Key) || x.Key == "action").ToDictionary(x => x.Key, x => x.Value);
      if (mine.Count > 0) { a = a.Where(x => !mine.ContainsKey(x.Key)).ToDictionary(x => x.Key, x => x.Value); a["steps"] = new List<object?> { mine }; } }
    return Fields(a, props);
  }
  /// A command put among the steps of `act` is a call to `shell`.
  public static LocalCall Call(LocalCall c, ICollection<string> names) {
    if (c.Name != "act" || !names.Contains("shell") || !c.Args.TryGetValue("steps", out var v) || v is not List<object?> { Count: > 0 } l || !l.All(x => new J(x)["command"].TextOrNull != null)) return c;
    return new(c.Id, "shell", new() { ["command"] = string.Join(" ; ", l.Select(x => new J(x)["command"].Text)) });
  }
  static Dictionary<string, object?> Fields(Dictionary<string, object?> a, J props) {
    var o = new Dictionary<string, object?>();
    foreach (var x in a) { if (x.Value == null) continue; if (!props[x.Key].IsObject) o[x.Key] = x.Value; else if (Fit(x.Value, props[x.Key], x.Key) is { } v) o[x.Key] = v; }
    if (!props["do"]["enum"].IsList) return o; var all = props["do"]["enum"].Items.Select(x => x.Text).ToList(); bool Has(string k) => o.ContainsKey(k);
    if (!Has("do") && a.TryGetValue("action", out var act) && act is string s) { o["do"] = s; o.Remove("action"); }
    if (Has("do") && o["do"] is string d) {
      var w = d.ToLowerInvariant().Replace('-', '_').Replace(' ', '_'); if (all.Contains(w)) o["do"] = w; else if (alike.TryGetValue(w, out var y) && all.Contains(y)) o["do"] = y;
      if (o["do"] is "search" && !Has("text") && Has("url") && all.Contains("open")) o["do"] = "open";
    } else if (Has("app") || Has("url")) o["do"] = all.Contains("open") ? "open" : "goto"; else if (Has("id") && !Has("text")) o["do"] = "click"; else if (Has("keys")) o["do"] = "key";
    return o;
  }
  /// "\\n" written out where a new line was meant. A path like C:\new stays as it is.
  public static string Lines(string t) => t.Contains("\\n") && !Regex.IsMatch(t, @"[A-Za-z]:\\|\\\\") ? t.Replace("\\n", "\n") : t;
  static object? Whole(string s) => double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out var n) && Math.Abs(n) < 1e15 ? Math.Round(n) : null;
  static object? Fit(object v, J p, string k) {
    var t = p["type"].TextOrNull ?? p["type"][0].Text; var raw = v as string; var s = raw?.Trim(); var n = v is double x ? x : v is bool q ? (q ? 1 : 0) : (double?)null; var l = v as List<object?>;
    switch (t) {
      case "integer": if (s != null) return Whole(s.Trim('#', '[', ']', '(', ')')); if (l is { Count: 1 } && l[0] != null) return Fit(l[0]!, p, k); return n != null ? Math.Truncate(n.Value) : v;
      case "number": return s != null ? (double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out var d) ? d : null) : v;
      case "boolean": if (s != null) return s.ToLowerInvariant() is "true" or "yes" or "1" ? true : s.ToLowerInvariant() is "false" or "no" or "0" or "" ? false : null; return n != null ? n != 0 : v;
      case "string":
        if (raw != null) return k is "text" or "value" ? Lines(raw) : s!.Length == 0 ? null : raw;
        if (l != null) return string.Join(k == "keys" ? "+" : " ", l.Select(y => y as string ?? Json.Write(y))); return v is bool ? n == 1 ? "true" : "false" : Json.Write(v);
      case "array":
        if (s != null) { var y = s.StartsWith("[", StringComparison.Ordinal) || s.StartsWith("{", StringComparison.Ordinal) ? Loose.Value(s) : null; l = y as List<object?> ?? (y != null ? [y] : s.Length == 0 || s[0] is '[' or '{' ? [] : [s]); }
        return (l ?? [v]).Where(y => y != null).Select(y => Fit(y!, p["items"], "")).Where(y => y != null).ToList();
      case "object": var o = v as Dictionary<string, object?> ?? (s != null ? Loose.Value(s) as Dictionary<string, object?> : null); return o == null ? null : p["properties"].IsObject ? Fields(o, p["properties"]) : o;
      default: return v;
    }
  }
}
