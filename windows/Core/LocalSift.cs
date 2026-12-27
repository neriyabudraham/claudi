// What of a small model's answer the user should hear. Reasoning, and tool calls written as text, are held back.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace Claudi;

public sealed class Sift(ICollection<string> names) {
  public sealed class End { public string Show = ""; public List<LocalCall> Calls = []; public bool Leaked, Garbled, Foreign; }          // Foreign = a whole sentence, and not one Hebrew letter
  string pend = "", held = "", lead = "", said = ""; bool thinking, holding, open, leak, fresh = true;
  static bool Hebrew(char c) => c is >= '\u05D0' and <= '\u05EA';
  static (int he, int la) Share(string t) => (t.Count(Hebrew), t.Count(c => c is >= 'a' and <= 'z' or >= 'A' and <= 'Z'));
  static readonly string[] aloud = ["okay, ", "ok, ", "the user", "let me", "we need", "i need", "i should", "first, ", "so, ", "hmm", "alright"];
  static readonly string[] before = ["", "call:", "action:", "tool:", "function:", "tool_call:", "action: ", "tool: "];
  static readonly string[] marks = ["<|\"|>", "<think>", "</think>", "<tool_call", "<|tool", "<function=", "```", "[TOOL_CALLS]"];
  static bool Starts(string s, string p) => s.StartsWith(p, StringComparison.Ordinal);

  public string Feed(string t) {
    pend += t; var o = "";
    while (true) {
      if (thinking) { var e = pend.IndexOf("</think>", StringComparison.Ordinal); if (e >= 0) { pend = pend.Substring(e + 8); thinking = false; continue; } if (pend.Length > 7) pend = pend.Substring(pend.Length - 7); return o; }
      if (holding) { held += pend; pend = ""; return o; }
      var mid = -1; var m = ""; foreach (var x in marks) { var at = pend.IndexOf(x, StringComparison.Ordinal); if (at >= 0 && (mid < 0 || at < mid)) { mid = at; m = x; } }
      var (line, sure) = Start(); if (line >= 0 && sure && (mid < 0 || line <= mid)) { o += Gate(pend.Substring(0, line)); held = pend.Substring(line); pend = ""; holding = true; return o; }
      if (mid >= 0) {
        if (m == "</think>") { lead = said = ""; leak = false; pend = pend.Substring(mid + m.Length); continue; }          // the opening sign was in the server's own template: all of it was thinking
        o += Gate(pend.Substring(0, mid)); if (m == "<think>") { pend = pend.Substring(mid + m.Length); thinking = true; continue; }
        held = pend.Substring(mid); pend = ""; holding = true; return o;
      }
      var keep = line >= 0 ? line : pend.Length;
      foreach (var x in marks) for (var n = x.Length - 1; n > 0; n--) if (pend.EndsWith(x.Substring(0, n), StringComparison.Ordinal)) { keep = Math.Min(keep, pend.Length - n); break; }
      o += Gate(pend.Substring(0, keep)); pend = pend.Substring(keep); return o;
    }
  }
  /// The first line that begins like a tool call; sure = it is one, otherwise it may still become one.
  (int, bool) Start() {
    var i = 0; var at = fresh;
    while (true) {
      if (at) {
        var e = pend.IndexOf('\n', i); var last = e < 0; if (last) e = pend.Length; var w = pend.Substring(i, e - i).TrimStart(' '); if (Starts(w, "{") || Starts(w, "[{")) return (i, true); if (last && w == "[") return (i, false);
        foreach (var n in names) foreach (var b in before) { var x = b + n;
          if (Starts(w, x)) { var r = w.Substring(x.Length).TrimStart(' '); if (r.Length > 0 ? "{([:".IndexOf(r[0]) >= 0 : last) return (i, r.Length > 0); }
          else if (last && w.Length > 0 && Starts(x, w)) return (i, false); }
      }
      var next = pend.IndexOf('\n', i); if (next < 0) return (-1, false); i = next + 1; at = true;
    }
  }
  string Gate(string t) {                                   // nothing is said before the first Hebrew letter: until then it may be thinking aloud
    if (t.Length == 0) return ""; fresh = t[t.Length - 1] == '\n'; said += t; if (open) return t; if (leak) return ""; lead += t;
    var i = 0; while (i < lead.Length && !Hebrew(lead[i])) i++; if (i == lead.Length) return ""; var n = Share(lead.Substring(0, i)).la; var low = lead.TrimStart().ToLowerInvariant();
    if (n > 60 || n > 12 && aloud.Any(x => Starts(low, x))) { leak = true; return ""; } open = true; var o = lead.TrimStart(); lead = ""; return o;
  }
  public End Finish() {
    var e = new End(); if (thinking) pend = "";
    if (holding) {
      held += pend; e.Calls = Loose.Calls(held, names);
      if (e.Calls.Count == 0) { var body = held.Replace("```", "\n").Trim(); if (Starts(held, "```") && !body.Contains('{') && (open || Share(body).he > 0)) e.Show = body; else e.Garbled = true; }
    } else if (pend.Length > 0) { if (Loose.Lone(pend, names) is { } n && !open) e.Calls = Loose.Calls(n, names); else e.Show = Gate(pend); }
    pend = ""; if (open || e.Calls.Count > 0 || e.Show.Length > 0 || e.Garbled) return e; var t = said.Trim(); if (t.Length == 0) return e;
    if (Loose.Lone(t, names) is { } one) { e.Calls = Loose.Calls(one, names); return e; }
    if (!leak && t.Length <= 80) { e.Show = t; var (h, l) = Share(t); e.Foreign = h == 0 && l > 20; return e; }
    var p = t.Split('\n').LastOrDefault(x => { var (h, l) = Share(x); return h > 3 && h > l * 2; }); if (p != null) e.Show = p.Trim(); else e.Leaked = true; return e;
  }
}

/// Small models like to say that something was done, or is about to be, without doing it.
public static class Claim {
  static readonly HashSet<string> done = [.. "זכרתי רשמתי שמרתי פתחתי סגרתי מחקתי שלחתי הפעלתי כיביתי כתבתי הוספתי שיניתי העברתי יצרתי הדלקתי עצרתי ניגנתי בוצע הושלם נשמר נפתח נמחק נשלח".Split(' ')];
  static readonly HashSet<string> soon = [.. "אבדוק אחפש אפתח אעשה אכתוב אשמור אזכור ארשום אמחק אסגור אפעיל אנגן אשלח אריץ אנסה פותח מחפש בודק מפעיל מוחק שומר כותב מנגן רושם".Split(' ')];
  static readonly HashSet<string> before = [.. "רגע שנייה עכשיו אז אני טוב בסדר בטח סבבה הבנתי מיד כבר אוקיי".Split(' ')], not = [.. "לא עוד כבר אם טרם".Split(' ')];
  public static bool Empty(string t) {
    var w = Regex.Split(t, "[^\\p{L}\"']+").Where(x => x.Length > 0).ToList(); if (w.Count == 0 || w[0] is "כן" or "לא" || t.Contains('?')) return false;
    if (w.FirstOrDefault(x => !before.Contains(x)) is { } f && soon.Contains(f)) return true;
    return w.Where((x, i) => done.Contains(x) && (i == 0 || !not.Contains(w[i - 1]))).Any();
  }
  /// The tool did nothing: the user has to agree first, or it cannot be done.
  public static bool Waits(string t) => t.StartsWith("CONFIRM needed for ", StringComparison.Ordinal) || t.StartsWith("NOT DONE", StringComparison.Ordinal);
  /// What to say in our own words, when the model says it was done, or asks nothing. null = the model's words are right.
  public static string? Instead(string held, string words) {
    if (!held.StartsWith("CONFIRM", StringComparison.Ordinal)) return words.Length == 0 || Empty(words) ? "זה לא הסתדר, ולא נעשה כלום. לנסות בדרך אחרת?" : null; if (words.Contains('?')) return null;
    var w = held.Split(':')[0].ToLowerInvariant(); return (w.Contains("delete") ? "זו מחיקה" : w.Contains("pay") ? "זה תשלום" : w.Contains("send") ? "זו שליחה" : w.Contains("restart") ? "זו הפעלה מחדש או כיבוי" : "זה דורש אישור שלך") + ", ולכן עוד לא עשיתי את זה. לאשר?";
  }
}
