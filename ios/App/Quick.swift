// Quick: what needs no thinking happens at once, without the network. Anything that is not completely clear goes to the mind.
import Foundation

enum Quick {
  enum Do: Equatable { case stop, bye, voiceOff, voiceOn, torch(Bool), timer(Double), brighter, darker }
  private static let lead: Set<String> = [
    "היי", "הי", "הלו", "קלודי", "קלאודי", "אוקיי", "אוקי", "טוב", "יאללה", "בסדר", "אז", "עכשיו", "רגע", "סליחה", "תקשיב", "אה", "אממ", "נו", "אחי",
    "בבקשה", "מעולה", "סבבה",
  ]
  private static let trail: Set<String> = ["בבקשה", "קלודי", "קלאודי", "תודה", "עכשיו", "רגע", "כבר", "נו", "שנייה", "שניה", "אחי", "טוב", "אוקיי"]

  static func norm(_ s: String) -> String {
    var out = ""
    for u in s.lowercased().unicodeScalars {
      if "׳״'\"`’‘“”".unicodeScalars.contains(u) || (0x0591...0x05C7).contains(u.value) && u.value != 0x05BE { continue }
      if CharacterSet.letters.contains(u) || CharacterSet.decimalDigits.contains(u) || u == "%" { out.unicodeScalars.append(u) } else { out += " " }
    }
    var w = out.split(separator: " ").map(String.init)
    while w.count > 1, lead.contains(w[0]) { w.removeFirst() }
    while w.count > 1, trail.contains(w[w.count - 1]) { w.removeLast() }
    return w.joined(separator: " ")
  }
  private static func hit(_ s: String, _ p: String) -> Bool { s.range(of: "^(?:\(p))$", options: .regularExpression) != nil }

  static func match(_ said: String) -> Do? {
    let s = norm(said)
    if s.isEmpty { return nil }
    if hit(s, "תפסיק|די|מספיק|עצור|תעצור|תפסיק לדבר|עצור עצור|ביטול|בטל|תבטל|לא משנה|עזוב|תעזוב") { return .stop }
    if hit(s, "תודה( רבה)?( לך)?|ביי|להתראות|זהו( תודה)?|סיימנו|זה הכל( תודה)?|לילה טוב|לך לישון") { return .bye }
    if hit(s, "תשתוק|שתוק|שקט|תהיה בשקט|רק תכתוב|תכתוב בלי לדבר|בלי קול|תכבה את הקול( שלך)?|אל תדבר") { return .voiceOff }
    if hit(s, "אני לא שומע אותך|לא שומע אותך|תחזיר את הקול( שלך)?|תדבר|תדבר איתי|תדליק את הקול( שלך)?|עם קול") { return .voiceOn }
    if hit(s, "(תדליק|הדלק|תפעיל|הפעל|תאיר)( לי)?( את)?( ה)?ה?פנס|פנס( דלוק)?|תאיר( לי)?") { return .torch(true) }
    if hit(s, "(תכבה|כבה|תסגור|סגור)( לי)?( את)?( ה)?ה?פנס") { return .torch(false) }
    if hit(s, "(תגביר|תעלה|הגבר)( את)?( ה)?ה?בהירות|(תבהיר|יותר בהיר)( את המסך)?") { return .brighter }
    if hit(s, "(תנמיך|תוריד|הנמך)( את)?( ה)?ה?בהירות|(תחשיך|פחות בהיר)( את המסך)?") { return .darker }
    if let r = s.range(
      of: "^(?:(?:תפעיל|תשים|שים|תעשה|תכוון|תגדיר|הפעל|אני רוצה|תן|תתחיל|תוסיף) )?(?:לי )?טיימר (?:חדש )?(?:של |על |ל)?", options: .regularExpression),
      let n = seconds(String(s[r.upperBound...])), n >= 1, n <= 86_400
    {
      return .timer(n)
    }
    return nil
  }

  private static let ones: [String: Double] = [
    "אחת": 1, "אחד": 1, "שתי": 2, "שתיים": 2, "שני": 2, "שניים": 2, "שלוש": 3, "שלושה": 3, "ארבע": 4, "ארבעה": 4, "חמש": 5, "חמישה": 5, "שש": 6,
    "שישה": 6, "שבע": 7, "שבעה": 7, "שמונה": 8, "תשע": 9, "תשעה": 9,
  ]
  private static let tens: [String: Double] = [
    "עשר": 10, "עשרה": 10, "עשרים": 20, "שלושים": 30, "ארבעים": 40, "חמישים": 50, "שישים": 60, "שבעים": 70, "שמונים": 80, "תשעים": 90,
  ]
  static func number(_ w: [String]) -> Double? {  // "עשרים וחמש", "שתים עשרה", "15"
    if w.isEmpty { return nil }
    if w.count == 1 { return Double(w[0]) ?? ones[w[0]] ?? tens[w[0]] }
    guard w.count == 2 else { return nil }
    if w[1] == "עשרה" || w[1] == "עשר", let a = ones[w[0]] ?? ["שתים": 2, "שנים": 2][w[0]] { return 10 + a }
    if let a = tens[w[0]], w[1].hasPrefix("ו"), let b = ones[String(w[1].dropFirst())] { return a + b }
    return nil
  }
  /// "עשר דקות", "שעה וחצי", "חצי דקה", "רבע שעה", "דקה וחצי", "שעתיים", "5 דקות ו 30 שניות"
  static func seconds(_ s: String) -> Double? {
    let unit: [String: Double] = ["שנייה": 1, "שניה": 1, "שניות": 1, "דקה": 60, "דקות": 60, "שעה": 3600, "שעות": 3600]
    var w = s.split(separator: " ").map(String.init)
    var total = 0.0
    var some = false
    while let l = w.last, ["בבקשה", "לי"].contains(l) { w.removeLast() }
    while !w.isEmpty {
      if some, w[0] == "ו" {
        w.removeFirst()
        continue
      }
      if some, w[0].hasPrefix("ו"), w[0] != "וחצי", w[0] != "ורבע" { w[0].removeFirst() }
      if w[0] == "שעתיים" {
        total += 7200
        w.removeFirst()
        some = true
        if w.first == "וחצי" {
          total += 1800
          w.removeFirst()
        }
        continue
      }
      if w[0] == "דקותיים" {
        total += 120
        w.removeFirst()
        some = true
        continue
      }
      if w[0] == "חצי" || w[0] == "רבע", w.count > 1, let u = unit[w[1]] {
        total += u * (w[0] == "חצי" ? 0.5 : 0.25)
        w.removeFirst(2)
        some = true
        continue
      }
      guard let i = w.firstIndex(where: { unit[$0] != nil }), let u = unit[w[i]] else { return nil }
      var head = Array(w[..<i])
      var extra = 0.0
      if head.last == "וחצי" {
        extra = 0.5
        head.removeLast()
      }
      if head.last == "ורבע" {
        extra = 0.25
        head.removeLast()
      }
      guard let n = head.isEmpty ? 1 : number(head) else { return nil }
      total += (n + extra) * u
      w.removeFirst(i + 1)
      some = true
      if w.first == "וחצי" {
        total += u / 2
        w.removeFirst()
      } else if w.first == "ורבע" {
        total += u / 4
        w.removeFirst()
      }
    }
    return some ? total : nil
  }

  /// How much silence ends this sentence. A word that asks for more waits longer.
  static func pause(_ s: String) -> Double {
    let w = norm(s).split(separator: " ").map(String.init)
    guard let l = w.last else { return 1 }
    if [
      "ו", "או", "של", "את", "עם", "על", "אל", "ל", "ב", "ש", "כי", "אם", "אז", "גם", "אבל", "וגם", "כמו", "לפני", "אחרי", "בתוך", "אה", "אמ", "אממ",
      "ואז", "בשביל", "כדי", "שלי", "הזה", "איזה", "תפתח", "תחפש", "תשלח", "תכתוב", "לי", "לו", "לה", "and", "the", "to",
    ].contains(l) {
      return w.count < 3 ? 1.0 : 1.25
    }
    if s.hasSuffix(",") { return 1.1 }
    return w.count == 1 ? 0.75 : s.hasSuffix("?") || s.hasSuffix(".") ? 0.5 : 0.62
  }
  static func span(_ n: Double) -> String {  // 600 -> "10 דקות"
    let s = Int(n.rounded())
    let h = s / 3600
    let m = s % 3600 / 60
    let x = s % 60
    let p = [
      h == 0 ? "" : h == 1 ? "שעה" : h == 2 ? "שעתיים" : "\(h) שעות", m == 0 ? "" : m == 1 ? "דקה" : "\(m) דקות",
      x == 0 ? "" : x == 1 ? "שנייה" : "\(x) שניות",
    ].filter { !$0.isEmpty }
    return p.count < 2 ? p.first ?? "0" : p.dropLast().joined(separator: ", ") + " ו" + (p.last!.first!.isNumber ? "-" : "") + p.last!
  }
  static func to(_ n: Double) -> String {
    let s = span(n)
    return "ל" + (s.first!.isNumber ? "-" : "") + s
  }  // 600 -> "ל-10 דקות", 3600 -> "לשעה"
}
