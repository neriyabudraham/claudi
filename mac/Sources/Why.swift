// Why: the reason Claude gave no answer, in words a person can act on. Claude Code says it in English, sometimes with a short code
// and always with a sentence. What is not known here is shown the way it was said, so nobody is left with silence.
import Foundation

enum Why {
  case out, hold, org, access, credit, quota, slow, busy, server, model, old, net, tls, long, refused, cut, other

  static let signedOut = "קלוד לא מחובר לחשבון", outdated = "קלוד קוד במחשב הזה ישן מדי למודל שנבחר"

  // its sentences, in small letters; the first that fits counts, so the exact ones come first
  private static let signs: [(Why, [String])] = [
    (.old, ["or newer is required"]),
    (.hold, ["on hold"]),
    (.org, ["organization has been disabled", "disabled claude subscription access", "requires an api key"]),
    (.access, ["does not have access to claude"]),
    (.credit, ["credit balance", "usage credits", "spend limit"]),
    (.quota, ["hit your", "limit reached", "out of extra usage"]),
    (.tls, ["certificate", "blocked before it reached"]),
    (.long, ["prompt is too long", "context limit"]),
    (.refused, ["usage policy", "content filtering"]),
    (.model, ["issue with the selected model", "not available with the", "restricted by your organization"]),
    (.out, ["/login", "not logged in", "login expired", "invalid api key", "invalid x-api-key", "oauth token", "authenticate"]),
    (.busy, ["overloaded", "high load"]),
    (.slow, ["temporarily limiting requests"]),
    (.net, ["unable to connect", "connection", "timed out", "no response from", "fetch failed"]),
  ]
  // its codes, and those of the API
  private static let kinds: [String: Why] = [
    "authentication_failed": .out, "authentication_error": .out, "oauth_org_not_allowed": .org, "account_on_hold": .hold, "billing_error": .credit,
    "permission_error": .access,
    "rate_limit": .slow, "rate_limit_error": .slow, "overloaded": .busy, "overloaded_error": .busy, "server_error": .server, "api_error": .server,
    "model_not_found": .model, "not_found_error": .model, "max_output_tokens": .cut,
  ]

  static func find(_ said: String, _ kind: String, _ status: Int, _ until: Date? = nil) -> Why {
    let s = said.lowercased()
    if let w = signs.first(where: { sign in sign.1.contains { s.contains($0) } })?.0 { return w }
    if let w = kinds[kind] { return w == .slow && until != nil ? .quota : w }
    switch status {
    case 401: return .out
    case 402: return .credit
    case 403: return .access
    case 404: return .model
    case 413: return .long
    case 429: return until == nil ? .slow : .quota
    case 529: return .busy
    case 500...: return .server
    default: return .other
    }
  }

  /// `kind` and `status` are what came with the failure, `until` is when a used-up quota comes back.
  static func of(_ said: String, kind: String = "", status: Int = 0, until: Date? = nil, now: Date = Date(), brain: BrainKind = Config.shared.brain)
    -> String
  {
    let t = (until ?? reset(said, now)).flatMap { $0 > now ? $0 : nil }
    let soon = "אפשר לנסות שוב בעוד דקה."
    switch find(said, kind, status, t) {
    case .out:
      return brain == .cli
        ? signedOut + ". אפשר להתחבר בהגדרות." : brain == .api ? "המפתח של Anthropic לא התקבל. אפשר להחליף אותו בהגדרות." : signedOut
    case .hold: return "החשבון של קלוד מושהה אצל Anthropic. הפירוט בכתובת claude.ai/restricted"
    case .org: return "הארגון של החשבון הזה לא מאפשר להשתמש בקלוד קוד."
    case .access: return "לחשבון הזה אין גישה לקלוד קוד. צריך מינוי בתשלום של קלוד, או מפתח API."
    case .credit: return "נגמר הקרדיט בחשבון של קלוד. אפשר להוסיף באתר של Anthropic."
    case .quota: return "נגמרה המכסה בחשבון של קלוד." + (t.map { " היא מתחדשת \(day($0, now))." } ?? "")
    case .slow: return "יותר מדי בקשות לקלוד בבת אחת. \(soon)"
    case .busy: return "השרתים של קלוד עמוסים כרגע. \(soon)"
    case .server: return "יש תקלה זמנית בשרתים של קלוד. \(soon)"
    case .model: return "המודל שנבחר לא זמין בחשבון הזה. אפשר לבחור מודל אחר בהגדרות."
    case .old: return outdated + ". אפשר לעדכן אותו בהגדרות."
    case .net: return "אין חיבור לשרתים של קלוד. כדאי לבדוק את האינטרנט."
    case .tls: return "החיבור המאובטח לקלוד נחסם ברשת הזאת. זה קורה ברשת מסוננת או ארגונית."
    case .long: return "השיחה הזאת ארוכה מדי לקלוד. ״חיבור מחדש״ בהגדרות פותח שיחה חדשה."
    case .refused: return "קלוד סירב לבקשה הזאת."
    case .cut: return "התשובה יצאה ארוכה מדי ונקטעה באמצע."
    case .other:
      let line = String(said.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(120))
      return line.isEmpty ? "קלוד החזיר שגיאה." : "קלוד החזיר שגיאה: \u{2066}\(line)\u{2069}"
    }
  }
  /// While Claude Code goes on trying by itself.
  static func again(_ kind: String, _ status: Int) -> String {
    let s: String
    switch find("", kind, status) {
    case .busy: s = "השרתים של קלוד עמוסים כרגע"
    case .slow, .quota: s = "יותר מדי בקשות לקלוד בבת אחת"
    case .server: s = "יש תקלה זמנית בשרתים של קלוד"
    default: s = "אין תשובה מהשרתים של קלוד"
    }
    return s + ". מנסה שוב…"
  }
  /// The first sentence alone, for the menu.
  static func short(_ t: String) -> String { String(t.prefix { $0 != "." && $0 != ":" }) }

  static func day(_ d: Date, _ now: Date) -> String {
    let c = Calendar.current
    let days = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: d)).day ?? 0
    let p = c.dateComponents([.hour, .minute, .weekday, .day, .month], from: d)
    let names = ["ביום ראשון", "ביום שני", "ביום שלישי", "ביום רביעי", "ביום חמישי", "ביום שישי", "בשבת"]
    let on = days < 1 ? "היום" : days == 1 ? "מחר" : days < 7 ? names[(p.weekday ?? 1) - 1] : "ב-\(p.day ?? 1).\(p.month ?? 1)"
    return on + " בשעה " + String(format: "%02d:%02d", p.hour ?? 0, p.minute ?? 0)
  }
  /// "resets 7:20pm", in the time of this Mac: for a Claude Code that gives the hour only in its sentence.
  static func reset(_ said: String, _ now: Date) -> Date? {
    guard let r = said.range(of: #"resets (at )?\d{1,2}(:\d\d)? ?(am|pm)"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
    let s = said[r].lowercased()
    let n = s.split { !$0.isNumber }.compactMap { Int($0) }
    guard let h = n.first, (1...12).contains(h) else { return nil }
    return Calendar.current.nextDate(
      after: now, matching: DateComponents(hour: h % 12 + (s.hasSuffix("pm") ? 12 : 0), minute: n.count > 1 ? n[1] : 0), matchingPolicy: .nextTime)
  }
  /// What a failed call of the API says. The number is its HTTP status, or the code of the network error.
  static func of(_ e: Error) -> String {
    if let u = e as? URLError {
      return of(
        [
          .serverCertificateUntrusted, .secureConnectionFailed, .serverCertificateHasUnknownRoot, .serverCertificateHasBadDate,
          .serverCertificateNotYetValid,
        ].contains(u.code) ? "certificate" : "unable to connect")
    }
    let n = e as NSError
    let body = (try? JSONSerialization.jsonObject(with: Data(n.localizedDescription.utf8))) as? [String: Any]
    let inner = body?["error"] as? [String: Any]
    return of(inner?["message"] as? String ?? n.localizedDescription, kind: inner?["type"] as? String ?? "", status: n.code, brain: .api)
  }
}
