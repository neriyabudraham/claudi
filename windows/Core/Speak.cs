// Speak: cuts an answer that is still being written into sentences that can be said, and leaves out what only the eye can use.
using System;
using System.Collections.Generic;
using System.Text.RegularExpressions;

namespace Claudi;

sealed class Speech {
  string all = ""; int done;
  static readonly Regex End = new(@"[.!?…](?=[""״”)\]]*\s)|[:;](?=\s*\n)|\n", RegexOptions.CultureInvariant);

  /// `soFar` is everything written until now. Gives the sentences that were completed since the last time.
  public List<string> Add(string soFar) {
    // The text is trimmed while it grows: only a different beginning means a new answer.
    if (!soFar.StartsWith(all.Substring(0, Math.Min(done, all.Length)), StringComparison.Ordinal)) done = 0;
    all = soFar; var list = new List<string>(); if (done > all.Length) done = all.Length;
    while (true) {
      // A block of code is never read aloud: wait until it closes.
      var rest = all.Substring(done); var fence = rest.IndexOf("```", StringComparison.Ordinal); var m = End.Match(rest);
      if (fence >= 0 && (!m.Success || m.Index > fence)) { Put(list, rest.Substring(0, fence)); var close = rest.IndexOf("```", fence + 3, StringComparison.Ordinal); if (close < 0) { done += fence; return list; } done += close + 3; continue; }
      if (!m.Success) return list; Put(list, rest.Substring(0, m.Index + m.Length)); done += m.Index + m.Length;
    }
  }
  /// The answer is over: what is left is a sentence too.
  public List<string> Rest() { var list = new List<string>(); var rest = all.Substring(Math.Min(done, all.Length)); if (!rest.StartsWith("```", StringComparison.Ordinal)) Put(list, rest); done = 0; all = ""; return list; }
  /// Something else starts now, a tool for example: what was written so far is said, and the answer may go on after it.
  public List<string> Flush() { var keep = all; var list = Rest(); all = keep; done = keep.Length; return list; }
  static void Put(List<string> list, string s) { s = Clean(s); if (Regex.IsMatch(s, @"[\p{L}\p{N}]")) list.Add(s); }

  public static string Clean(string s) {
    s = Regex.Replace(s, @"!?\[([^\]]*)\]\([^)]*\)", "$1"); s = Regex.Replace(s, @"https?://(?:www\.)?([\w.-]+)\S*", "$1"); s = Regex.Replace(s, @"^\s*(?:[-*•]|#{1,6}|>)\s+", ""); s = Regex.Replace(s, @"[*_`~|]+", " ");
    // Pictures, and the marks that only turn the direction of the writing.
    s = Regex.Replace(s, "[\\p{So}\\p{Cs}\\p{Cf}\ufe0f]", ""); return Regex.Replace(s, @"\s+", " ").Trim();
  }
}
