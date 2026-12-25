// Why: the reason Claude gave no answer, in words a person can act on. What is not known here is shown the way it was said, so nobody is left with silence.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace Claudi;

public enum Reason { Out, Hold, Org, Access, Credit, Quota, Slow, Busy, Server, Model, Old, Net, Tls, Long, Refused, Cut, Other }

public static class Why {
  // its sentences, in small letters; the first that fits counts, so the exact ones come first
  static readonly (Reason, string[])[] signs = [
    (Reason.Old, ["or newer is required"]), (Reason.Hold, ["on hold"]),
    (Reason.Org, ["organization has been disabled", "disabled claude subscription access", "requires an api key"]),
    (Reason.Access, ["does not have access to claude"]), (Reason.Credit, ["credit balance", "usage credits", "spend limit"]),
    (Reason.Quota, ["hit your", "limit reached", "out of extra usage"]), (Reason.Tls, ["certificate", "blocked before it reached"]),
    (Reason.Long, ["prompt is too long", "context limit"]), (Reason.Refused, ["usage policy", "content filtering"]),
    (Reason.Model, ["issue with the selected model", "not available with the", "restricted by your organization"]),
    (Reason.Out, ["/login", "not logged in", "login expired", "invalid api key", "invalid x-api-key", "oauth token", "authenticate"]),
    (Reason.Busy, ["overloaded", "high load"]), (Reason.Slow, ["temporarily limiting requests"]),
    (Reason.Net, ["unable to connect", "connection", "timed out", "no response from", "fetch failed"]),
  ];
  // its codes, and those of the API
  static readonly Dictionary<string, Reason> kinds = new() {
    ["authentication_failed"] = Reason.Out, ["authentication_error"] = Reason.Out, ["oauth_org_not_allowed"] = Reason.Org, ["account_on_hold"] = Reason.Hold, ["billing_error"] = Reason.Credit, ["permission_error"] = Reason.Access,
    ["rate_limit"] = Reason.Slow, ["rate_limit_error"] = Reason.Slow, ["overloaded"] = Reason.Busy, ["overloaded_error"] = Reason.Busy, ["server_error"] = Reason.Server, ["api_error"] = Reason.Server,
    ["model_not_found"] = Reason.Model, ["not_found_error"] = Reason.Model, ["max_output_tokens"] = Reason.Cut,
  };

  public static Reason Find(string said, string kind = "", int status = 0, bool until = false) {
    var s = said.ToLowerInvariant();
    foreach (var (r, words) in signs) if (words.Any(s.Contains)) return r;
    if (kinds.TryGetValue(kind, out var k)) return k == Reason.Slow && until ? Reason.Quota : k;
    return status switch { 401 => Reason.Out, 402 => Reason.Credit, 403 => Reason.Access, 404 => Reason.Model, 413 => Reason.Long, 429 => until ? Reason.Quota : Reason.Slow, 529 => Reason.Busy, >= 500 => Reason.Server, _ => Reason.Other };
  }

  /// <param name="until">when a used-up quota comes back, on the clock of this computer</param>
  public static string Of(string said, string kind = "", int status = 0, DateTime? until = null, DateTime? now = null) {
    var t = now ?? DateTime.Now; var back = until > t ? until : null; const string soon = "אפשר לנסות שוב בעוד דקה.";
    switch (Find(said, kind, status, back != null)) {
      case Reason.Out: return "קלוד לא מחובר לחשבון. אפשר להתחבר בתפריט שליד השעון.";
      case Reason.Hold: return "החשבון של קלוד מושהה אצל Anthropic. הפירוט בכתובת claude.ai/restricted";
      case Reason.Org: return "הארגון של החשבון הזה לא מאפשר להשתמש בקלוד קוד.";
      case Reason.Access: return "לחשבון הזה אין גישה לקלוד קוד. צריך מינוי בתשלום של קלוד, או מפתח API.";
      case Reason.Credit: return "נגמר הקרדיט בחשבון של קלוד. אפשר להוסיף באתר של Anthropic.";
      case Reason.Quota: return "נגמרה המכסה בחשבון של קלוד." + (back is { } b ? $" היא מתחדשת {Day(b, t)}." : "");
      case Reason.Slow: return "יותר מדי בקשות לקלוד בבת אחת. " + soon;
      case Reason.Busy: return "השרתים של קלוד עמוסים כרגע. " + soon;
      case Reason.Server: return "יש תקלה זמנית בשרתים של קלוד. " + soon;
      case Reason.Model: return "המודל שנבחר לא זמין בחשבון הזה. אפשר לבחור מודל אחר בתפריט שליד השעון.";
      case Reason.Old: return "קלוד קוד במחשב הזה ישן מדי למודל שנבחר. אפשר לעדכן אותו בתפריט שליד השעון.";
      case Reason.Net: return "אין חיבור לשרתים של קלוד. כדאי לבדוק את האינטרנט.";
      case Reason.Tls: return "החיבור המאובטח לקלוד נחסם ברשת הזאת. זה קורה ברשת מסוננת או ארגונית.";
      case Reason.Long: return "השיחה הזאת ארוכה מדי לקלוד. ״שיחה חדשה״ בתפריט שליד השעון פותחת אחת חדשה.";
      case Reason.Refused: return "קלוד סירב לבקשה הזאת.";
      case Reason.Cut: return "התשובה יצאה ארוכה מדי ונקטעה באמצע.";
      default:
        var line = string.Join(" ", said.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries)); if (line.Length > 120) line = line.Substring(0, 120);
        return line.Length == 0 ? "קלוד החזיר שגיאה." : $"קלוד החזיר שגיאה: \u2066{line}\u2069";
    }
  }
  static string Day(DateTime d, DateTime now) {
    var h = d.ToString("HH:mm", CultureInfo.InvariantCulture); var n = (d.Date - now.Date).Days;
    return n == 0 ? "היום ב-" + h : n == 1 ? "מחר ב-" + h : $"ב-{d.Day}.{d.Month} בשעה {h}";
  }
}
