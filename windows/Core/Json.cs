// Json: just enough of it, so that the app needs no other library.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.Text;

namespace Claudi;

/// <summary>A value out of JSON. Asking for something that is not there gives an empty value, never an exception.</summary>
public readonly struct J {
  readonly object? v;
  public J(object? value) => v = value;
  public object? Raw => v;
  public J this[string key] => v is Dictionary<string, object?> d && d.TryGetValue(key, out var x) ? new J(x) : default;
  public J this[int i] => v is List<object?> l && i >= 0 && i < l.Count ? new J(l[i]) : default;
  public bool Has(string key) => v is Dictionary<string, object?> d && d.ContainsKey(key);
  public bool Empty => v is null;
  public string Text => v as string ?? "";
  public string? TextOrNull => v as string;
  public bool Yes => v is true;
  public double Number => Try(out var n) ? n : 0;
  public int Int => (int)Math.Max(int.MinValue, Math.Min(int.MaxValue, Number));
  public bool Try(out double n) { n = v is double x ? x : 0; return v is double; }
  public IEnumerable<J> Items { get { if (v is List<object?> l) foreach (var x in l) yield return new J(x); } }
  public Dictionary<string, object?> Fields => v as Dictionary<string, object?> ?? [];
  public bool IsList => v is List<object?>;
  public bool IsObject => v is Dictionary<string, object?>;
  public override string ToString() => Json.Write(v);
}

public static class Json {
  public static J Parse(string s) { var r = new Reader(s); var v = r.Value(0); r.End(); return new J(v); }
  public static bool TryParse(string s, out J j) { try { j = Parse(s); return true; } catch (FormatException) { j = default; return false; } }

  sealed class Reader(string s) {
    int i;
    FormatException Bad() => new("bad JSON at " + i);
    void Space() { while (i < s.Length && (s[i] == ' ' || s[i] == '\n' || s[i] == '\r' || s[i] == '\t' || s[i] == '\uFEFF')) i++; }
    public void End() { Space(); if (i != s.Length) throw Bad(); }
    bool Word(string w) { if (string.CompareOrdinal(s, i, w, 0, w.Length) != 0) return false; i += w.Length; return true; }
    public object? Value(int deep) {
      if (deep > 100) throw Bad();
      Space(); if (i >= s.Length) throw Bad();
      switch (s[i]) {
        case '{': {
          i++; var d = new Dictionary<string, object?>(); Space(); if (i < s.Length && s[i] == '}') { i++; return d; }
          while (true) {
            Space(); if (i >= s.Length || s[i] != '"') throw Bad();
            var k = Str(); Space(); if (i >= s.Length || s[i++] != ':') throw Bad();
            d[k] = Value(deep + 1); Space(); if (i >= s.Length) throw Bad();
            var c = s[i++]; if (c == '}') return d; if (c != ',') throw Bad();
          }
        }
        case '[': {
          i++; var l = new List<object?>(); Space(); if (i < s.Length && s[i] == ']') { i++; return l; }
          while (true) { l.Add(Value(deep + 1)); Space(); if (i >= s.Length) throw Bad(); var c = s[i++]; if (c == ']') return l; if (c != ',') throw Bad(); }
        }
        case '"': return Str();
        case 't': if (Word("true")) return true; throw Bad();
        case 'f': if (Word("false")) return false; throw Bad();
        case 'n': if (Word("null")) return null; throw Bad();
        default: {
          var a = i; while (i < s.Length && (char.IsDigit(s[i]) || s[i] is '-' or '+' or '.' or 'e' or 'E')) i++;
          if (a == i || !double.TryParse(s.Substring(a, i - a), NumberStyles.Float, CultureInfo.InvariantCulture, out var n)) throw Bad();
          return n;
        }
      }
    }
    string Str() {
      i++; var b = new StringBuilder();
      while (true) {
        if (i >= s.Length) throw Bad();
        var c = s[i++]; if (c == '"') return b.ToString();
        if (c != '\\') { b.Append(c); continue; }
        if (i >= s.Length) throw Bad();
        c = s[i++];
        switch (c) {
          case 'n': b.Append('\n'); break;
          case 't': b.Append('\t'); break;
          case 'r': b.Append('\r'); break;
          case 'b': b.Append('\b'); break;
          case 'f': b.Append('\f'); break;
          case 'u':
            if (i + 4 > s.Length || !ushort.TryParse(s.Substring(i, 4), NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out var u)) throw Bad();
            b.Append((char)u); i += 4; break;
          case '"' or '\\' or '/': b.Append(c); break;
          default: throw Bad();
        }
      }
    }
  }

  public static string Write(object? o) { var b = new StringBuilder(); Put(b, o); return b.ToString(); }
  static void Put(StringBuilder b, object? o) {
    switch (o) {
      case null: b.Append("null"); break;
      case J j: Put(b, j.Raw); break;
      case string s: Put(b, s); break;
      case bool x: b.Append(x ? "true" : "false"); break;
      case double d: b.Append(double.IsNaN(d) || double.IsInfinity(d) ? "null" : d == Math.Floor(d) && Math.Abs(d) < 1e15 ? ((long)d).ToString(CultureInfo.InvariantCulture) : d.ToString("R", CultureInfo.InvariantCulture)); break;
      case IDictionary m: {
        b.Append('{'); var first = true;
        foreach (DictionaryEntry e in m) { if (!first) b.Append(','); first = false; Put(b, (string)e.Key); b.Append(':'); Put(b, e.Value); }
        b.Append('}'); break;
      }
      case IEnumerable l: {
        b.Append('['); var first = true;
        foreach (var x in l) { if (!first) b.Append(','); first = false; Put(b, x); }
        b.Append(']'); break;
      }
      case IFormattable f: b.Append(f.ToString(null, CultureInfo.InvariantCulture)); break;
      default: Put(b, o.ToString() ?? ""); break;
    }
  }
  static void Put(StringBuilder b, string s) {
    b.Append('"');
    foreach (var c in s)
      switch (c) {
        case '"': b.Append("\\\""); break;
        case '\\': b.Append("\\\\"); break;
        case '\n': b.Append("\\n"); break;
        case '\r': b.Append("\\r"); break;
        case '\t': b.Append("\\t"); break;
        default: if (c < ' ' || c == '\u2028' || c == '\u2029' || char.IsSurrogate(c)) b.Append("\\u").Append(((int)c).ToString("x4")); else b.Append(c); break;
      }
    b.Append('"');
  }
}
