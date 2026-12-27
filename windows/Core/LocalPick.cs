// Which model on this computer, which one to suggest, and what to say when it does not answer.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace Claudi;

public sealed class LocalPick(LocalServer server, LocalModel model) {
  public readonly LocalServer Server = server; public readonly LocalModel Model = model; public string Id => Server.Base + "|" + Model.Name;
  /// What the user chose, or else: one that is already in memory, then the largest that leaves the computer room to work, then the smallest.
  public static LocalPick? Choice(IReadOnlyList<LocalPick> all, string chosen, ulong memory) {
    if (all.FirstOrDefault(p => p.Id == chosen) is { } x) return x; var fit = all.Where(p => p.Model.Tools && !p.Model.Away && p.Server.Here).OrderBy(p => p.Model.Size).ToList();
    return fit.LastOrDefault(p => p.Model.Loaded > 0 && !p.Heavy(memory)) ?? fit.LastOrDefault(p => !p.Heavy(memory)) ?? fit.FirstOrDefault();
  }
  /// More than this computer can hold together with everything else that is open.
  public bool Heavy(ulong memory) => Server.Own && Model.Size > 0 && Model.Size > memory * 0.6;
}

/// The model to fetch for whoever has none. Tried with the tools and with Hebrew, against qwen3.5:9b, which mixed up Hebrew words and often did not act.
public static class LocalAdvice { public const string Name = "gemma4:e4b"; public const double Gb = 6.6; public static bool Fits(ulong memory) => memory / 1073741824.0 >= 15.5; }

public static class LocalWhy {
  public static string Told(Exception e) {
    if (e is not LocalFault f) return "המודל המקומי הפסיק באמצע. אפשר לנסות שוב."; var s = f.Message.ToLowerInvariant(); bool Has(params string[] w) => w.Any(s.Contains);
    if (f.Code == 0) return "השרת של המודל המקומי לא עונה. כדאי לוודא ש-Ollama או LM Studio פתוחים.";
    if (f.Code == LocalFault.None) return "אין במחשב מודל שיודע להפעיל כלים. אפשר להוריד אחד מההגדרות.";
    if (Has("signal: killed", "out of memory", "more system memory", "insufficient memory", "unexpected eof", "terminated", "failed to load", "not enough memory", "insufficient system resources")) return "אין מספיק זיכרון פנוי למודל הזה. אפשר לסגור תוכנות כבדות, או לבחור בהגדרות מודל קטן יותר.";
    if (Has("does not support tools")) return "המודל הזה לא יודע להפעיל כלים. אפשר לבחור אחר בהגדרות.";
    if (Has("context length", "context size", "too long", "exceeds the available context")) return "השיחה הזאת ארוכה מדי למודל. ״שיחה חדשה״ פותחת אחת נקייה.";
    if (f.Code is 401 or 403) return "השרת של המודל לא קיבל את המפתח. אפשר להחליף אותו בהגדרות.";
    if (f.Code == 404 || Has("not found", "no models loaded")) return "המודל שנבחר כבר לא נמצא בשרת. אפשר לבחור אחר בהגדרות.";
    var l = Regex.Replace(f.Message, "\\s+", " ").Trim(); if (l.Length > 120) l = l.Substring(0, 120); return l.Length == 0 ? "המודל המקומי החזיר שגיאה." : "המודל המקומי החזיר שגיאה: \u2066" + l + "\u2069";
  }
}
