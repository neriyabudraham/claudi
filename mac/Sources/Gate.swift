// Gate: what cannot be taken back needs the user's own word, and what they have asked for needs no second one. Enforced here, not only in the prompt.
// Free, always: reading, checks, runs, work in the background, their own files, whatever can be undone.
// With their word: sending to people, a live system, payment, deleting for good. "Send it" is the word; "wait for me" takes it back until they say so.
import Foundation

struct Gate: Equatable {
  let word: String, asked: String
  static let send = Gate(
    word: "send",
    asked:
      #"שלח|לשלוח|תגיב|להגיב|תענה|לענות|תשיב|להשיב|פרסם|תעלה|להעלות|תודיע|להודיע|תשתף|לשתף|תזמן|(תגיד|להגיד|תכתוב|לכתוב|כתוב|תעביר|להעביר|תספר|לספר|תזכיר|להזכיר)\s+ל(?!י(\s|$|[,.?!])|נו(\s|$|[,.?!]))\S|(תעדכן|לעדכן|תשאל|לשאול|תזמין|להזמין)\s+את\s|\b(send|post|publish|reply|answer (him|her|them)|share|tell (?!me)|write to|let \S+ know)\b"#
  )
  static let delete = Gate(
    word: "delete",
    asked:
      "מחק|למחוק|תרוקן|לרוקן|תסיר|הסר|להסיר|תזרוק|לזרוק|תנקה|לנקות|נקה|תבטל|לבטל|בטל את|תאפס|לאפס|תפנה מקום|לפנות מקום|\\b(delete|remove|erase|clean|clear|cancel|reset|discard)\\b"
  )
  static let pay = Gate(
    word: "pay", asked: "שלם|לשלם|קנה|תקנ|לקנות|תזמין|להזמין|תרכוש|לרכוש|תירשם|להירשם|לחייב|תחייב|\\b(buy|pay|order|purchase|subscribe|charge)\\b")
  static let live = Gate(
    word: "change a live system",
    asked:
      "\\b(push|deploy|production|publish|release|merge|restart|fix|update|run)\\b|פוש|תדחוף|לדחוף|דיפלוי|תעלה|להעלות|פרסם|לאוויר|פרודקשן|שחרר|תמזג|למזג|תפעיל|להפעיל|תאתחל|ריסטרט|תריץ|להריץ|תעדכן|לעדכן|תתקן|לתקן|תבצע|לבצע|עדכן|תקן"
  )
  static let system = Gate(
    word: "change the Mac's system",
    asked: "תתקין|להתקין|התקן|תגדיר|להגדיר|תזמן|לתזמן|כל יום|כל בוקר|כל שעה|תפעיל|להפעיל|install|set ?up|schedule|every (day|hour|morning)")
  static let restart = Gate(
    word: "restart or shut down", asked: "תפעיל מחדש|להפעיל מחדש|הפעלה מחדש|תאתחל|לאתחל|ריסטרט|תכבה|לכבות|כבה את|restart|reboot|shut ?down|turn off")
  static let wide = Gate(word: "wide or system change", asked: "(?!)")  // always waits for a spoken yes
  static let change = Gate(
    word: "change",
    asked:
      "תוסיף|להוסיף|תוסיפי|הוסף|תיצור|ליצור|צור|תפתח|לפתוח|פתח|תעדכן|לעדכן|עדכן|תשנה|לשנות|שנה את|תתקן|לתקן|תקן|תרשום|לרשום|רשום|תקבע|לקבוע|קבע|תזיז|להזיז|תדחה|לדחות|תקדים|להקדים|תסמן|לסמן|סמן|תגדיר|להגדיר|תכניס|להכניס|תעביר|להעביר|תסגור|לסגור|סגור|תפעיל|להפעיל|תריץ|להריץ|תתחיל|להתחיל|תעצור|לעצור|תשמור|לשמור|שמור|תכתוב|לכתוב|כתוב|תזכיר|להזכיר|תעשה|לעשות|תבצע|לבצע|תסדר|לסדר|תשלים|להשלים|תשייך|לשייך|תחבר|לחבר|תנתק|לנתק|תכין|להכין|\\b(add|create|update|edit|set|change|fix|schedule|move|mark|open|close|start|stop|run|save|write|book|remind|assign|make|do it)\\b"
  )  // in a connected service: something that can be put back
  static let kinds = [send, delete, pay, wide, live, system, restart, change]

  static func has(_ s: String, _ p: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }

  // MARK: what is it
  static func risk(step s: [String: Any], label: String) -> Gate? {
    guard ["click", "double_click"].contains(s["do"] as? String ?? "") else { return nil }
    let l = label.lowercased().trimmingCharacters(in: .whitespaces)
    if l.isEmpty || l.count > 45 { return nil }
    func m(_ p: String) -> Bool { l.range(of: p, options: .regularExpression) != nil }
    if m("^(send|post|publish|tweet|reply all|שלח|שליחה|שליחת|לשלוח|שלחי|פרסם|פרסום|לפרסם|שיתוף עכשיו)( |$)") { return send }
    if m("^(delete|remove|erase|empty trash|discard|מחק|מחיקה|מחיקת|למחוק|הסר|הסרה|הסרת|להסיר|רוקן|ריקון|לרוקן)( |$)") {
      return m("filter|search|סינון|מסנן|פילטר|חיפוש") ? nil : delete
    }
    if m(
      "^(buy|pay|purchase|place order|checkout|subscribe|confirm payment|קנה|קנייה|לקנות|רכישה|רכישת|לרכוש|שלם|לשלם|תשלום|לתשלום|בצע הזמנה|אישור תשלום)( |$)"
    ) {
      return pay
    }
    return nil
  }
  static func risk(words s: String) -> Gate? {  // a question the site asks before it does something
    if has(s, "delete|remove|erase|discard|מחק|מחוק|מחיק|להסיר|הסר|לצמיתות") { return delete }
    if has(s, "\\b(pay|charge|purchase)|לשלם|תשלום|לחייב|חיוב|רכישה") { return pay }
    if has(s, "\\b(send|publish|post)\\b|לשלוח|שליחה|לפרסם") { return send }
    return has(s, "\\bcancel\\b|לבטל|ביטול") ? delete : nil
  }
  private static let at = #"(^|[\s;&|(`'"/])"#
  static func risk(shell c: String) -> Gate? {
    if has(
      c,
      at + #"(sudo|mkfs\S*|srm|security)(\s|$)|"# + at + #"dd\s[^;|]*of=/dev/|"# + at
        + #"diskutil\s+(?!list|info|activity)|>\s*/dev/(?!null|stdout|stderr|tty|fd)"#)
    {
      return wide
    }
    let r = removal(c)
    if r == wide { return wide }
    if has(c, at + #"(shutdown|reboot|halt)(\s|$)|to\s+(restart|shut down)\b"#) { return restart }
    if has(
      c,
      at
        + #"(git\s+(-C\s+\S+\s+)?push|(npm|pnpm|yarn|cargo)\s+publish|twine\s+upload|gh\s+(release|pr)\s+(create|merge|delete|edit)|kubectl\s+(apply|delete|rollout|scale)|(vercel|firebase|netlify|fly|wrangler)\s[^;|]*(deploy|--prod)|terraform\s+(apply|destroy)|systemctl\s+(restart|stop|disable|start)|pm2\s+(restart|stop|delete)|nginx\s+-s|docker\s+(compose\s+)?[^;|]*\b(up|down|restart|stop|rm|kill|prune)\b)|(^|[;&|(`'"]\s*|(^|\s)((ba|z|da)?sh|env|nohup|time|host|run|make)\s+|(^|\s)ssh\s+(\S+\s+){1,6}?)(\S*/)?\.?deploy[\w-]*(\.(sh|py|m?js|rb))?(\s|$|['";])|\b(drop\s+(table|database)|truncate\s+table|delete\s+from|update\s+\S+\s+set|alter\s+table)\b"#
    ) {
      return live
    }
    if has(c, "osascript") && has(c, #"\bsend\b"#) || has(c, at + #"(sendmail|mail|mutt)\s"#) { return send }
    if r != nil
      || has(
        c,
        #"-delete\b|--delete\b|-X\s*["']?DELETE|empty\s+(the\s+)?trash|delete\s+(every|file|folder|note|event|message)|git\s+(-C\s+\S+\s+)?(reset\s+[^;|]*--hard|clean\s+-\w*f)"#
      )
    {
      return delete
    }
    if has(c, #"\|\s*(sudo\s+)?(sh|bash|zsh|python3?|node|perl|ruby)\b(?!\s+-?\S*\.)"#) && has(c, #"\b(curl|wget|base64)\b"#)
      || has(c, at + #"(chown|crontab\s+(?!-l)|launchctl\s+(load|bootstrap|enable|submit|unload|bootout|disable))(\s|\S|$)"#)
    {
      return system
    }
    return nil
  }
  /// What `rm` is about to take: nothing that matters, things of theirs, or a whole folder of their life.
  private static func removal(_ c: String) -> Gate? {
    guard let r = try? NSRegularExpression(pattern: at + #"(rm|rmdir|trash)\s+([^;&|\n)`]*)"#) else { return delete }
    var worst: Gate?
    for m in r.matches(in: c, range: NSRange(c.startIndex..., in: c)) {
      guard let v = Range(m.range(at: 2), in: c), let a = Range(m.range(at: 3), in: c) else { continue }
      let undone = c[v] == "trash"
      let things = c[a].components(separatedBy: .whitespaces).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'\"\\")) }.filter {
        !$0.isEmpty && !$0.hasPrefix("-") && !$0.contains(">")
      }
      if things.contains(where: {
        has(
          $0,
          #"^(/|/\*|\.|\./\*|\*|(~|\$HOME|\$\{HOME\}|/[U]sers/[^/]+)(/|/\*|/(Documents|Desktop|Downloads|Library|Pictures|Movies|Music|Applications|\.ssh)(/|/\*)?)?|/(Users|System|Applications|Library|Volumes|bin|etc|usr|var|opt)(/|/\*)?|/Volumes/[^/]+(/|/\*)?)$"#
        )
      }) {
        if undone {
          worst = delete
          continue
        }
        return wide
      }
      if undone || !things.isEmpty && things.allSatisfy(passing) { continue }
      worst = delete
    }
    return worst
  }
  private static func passing(_ p: String) -> Bool {  // made by a run, and made again by the next one
    !p.contains("..") && !p.contains("$(")
      && has(
        p,
        #"^((/private)?/tmp/|/private/var/folders/|/var/folders/|\$\{?TMPDIR\}?/?|(~|\$HOME)/(Library/Caches|\.cache)/)[^\s*]|(^|/)(node_modules|dist|build|\.build|\.next|\.turbo|DerivedData|__pycache__|\.pytest_cache|coverage|\.DS_Store)/?$|\.(tmp|log|pyc)$"#
      )
  }

  // MARK: did they ask for it
  static let hold =
    #"(?<!אל )(?<!בלי )(?<!לא )(?<!\S)ו?(תחכה|תחכי|תמתין|חכה|המתן|לחכות|להמתין)\s*(לי|לאישור|לאישורי|רגע|עם ה|לפני|שאני|שאאשר|עד שא|$|[,.!])|באישור שלי|אחרי שאאשר|(תראה|תקריא|תגיד|תשלח|להראות) לי (קודם|לפני)|קודם (תראה|תקריא|תגיד|תשאל|תכין)|(תשאל|תתייעץ)( אותי| איתי)? (לפני|קודם)|לפני ש?(אתה )?(שולח|מפרסם|מוחק|משלם|מעלה|תשלח|תפרסם|תמחק)|רק (תכין|להכין|תכתוב|תנסח|תמלא)|טיוטה|wait for (me|my)|(?<!don't )wait$|draft|show me (first|before)|before (you )?(send|post|publish|delete|pay|push|deploy)|(ask|check with) me (first|before)|only prepare"#
  static let ahead =
    #"עד הסוף|בלי לשאול|אל תשאל|בלי לחכות|אל תחכה|לא צריך (לחכות|אישור|לשאול)|בלי אישור|יש לך אישור|אני מאשר|without asking|don't (ask|wait)|go ahead|all the way|no need to (ask|wait)"#
  /// Words that tell what happened and ask for nothing: "מי שלח לי", "נשלח", "מחקתי".
  private static let told =
    #"\S*(נשלח|נמחק)\S*|(?<!\S)(ש|ה|וש)?(שלח|מחק)(ת|תם|ה|ו|תי|נו)(?=[\s,.?!]|$)|(?<!\S)(מי|מה|איזה|איזו|מתי|כמה|איפה|האם)\s([^,.?!]*\s)?ש?(שלח|מחק|קנה)(?=[\s,.?!]|$)"#
  enum Stand { case asks, waits, silent }
  /// One sentence of theirs, about one kind of action.
  static func stand(_ g: Gate, _ said: String) -> Stand {
    let s = said.replacingOccurrences(of: told, with: " ", options: .regularExpression)
    let go = has(s, ahead) && ([live, system, restart, change].contains(g) || g != wide && has(s, g.asked))
    if has(s, #"(^|[\s,.])ו?(אל|בלי|don't|do not|without|never)\s+(\S+\s+)?\S*("# + g.asked + #")|(^|[\s,.])ו?לא\s+ל\S*("# + g.asked + ")") {
      return go && !has(s, #"(^|\s)ו?(אל\s+ת|בלי\s+ל|לא\s+ל)\S*("# + g.asked + ")") ? .asks : .waits
    }
    if has(s.replacingOccurrences(of: ahead, with: " ", options: .regularExpression), hold) { return .waits }
    return go || has(s, g.asked) ? .asks : .silent
  }
  /// Several sentences: the last one that says anything about it decides.
  static func stand(_ g: Gate, _ all: [String]) -> Stand { all.reversed().lazy.map { stand(g, $0) }.first { $0 != .silent } ?? .silent }
  static func askedFor(_ g: Gate, in s: String) -> Bool { stand(g, s) == .asks }
  static func yes(_ s: String) -> Bool {  // their own "yes", and no "no" or "wait" next to it
    s.range(of: "(^|\\s)(כן|אוקיי|אוקי|בטח|מאשר|מאשרת|מאושר|אישור|יאללה|סבבה|תעשה|קדימה|yes|ok)", options: .regularExpression) != nil
      && s.range(of: "(^|\\s)(לא|אל|רגע|עצור)(\\s|$|[,.])", options: .regularExpression) == nil
  }
  static func plain(_ s: String) -> String {
    String(s.lowercased().unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }).split(separator: " ").joined(
      separator: " ")
  }
  /// turn = their sentences since they turned to him; question = what he asked them just before, if they answered; quote = the words Claude says ask for this; lately = what they said themselves in the last half hour.
  static func agreed(_ g: Gate, turn: [String], question: String?, quote: String, lately: [String]) -> Stand {
    if g == wide { return .silent }
    let now = stand(g, turn)
    if now != .silent { return now }
    if g != pay, turn.contains(where: { has($0, ahead) }), stand(g, lately) == .asks { return .asks }  // "עד הסוף", about what they asked for a moment ago
    if g == change, stand(g, Array(lately.suffix(3))) == .asks { return .asks }  // the detail they add belongs to what they asked for a sentence ago
    if let question, let last = turn.last, yes(last), has(question, g.asked) { return .asks }
    let q = plain(quote)
    guard q.count >= 4, let i = lately.lastIndex(where: { (" " + plain($0) + " ").contains(" " + q + " ") }), stand(g, lately[i]) != .waits,
      stand(g, quote) == .asks
    else { return stand(g, lately) == .waits ? .waits : .silent }
    return lately[(i + 1)...].contains { stand(g, $0) == .waits } ? .waits : .asks
  }
  // A yes belongs to what waited for it: the very same action goes through at once, another wording of it only when Claude says that this is the one they approved. It is good for one action, for a quarter of an hour.
  static func answered(_ what: String, confirmed: Bool, said: String, at: Date?, held: (what: String, at: Date)?) -> Bool {
    guard let held, let at, at > held.at, at.timeIntervalSince(held.at) < 900, yes(said) else { return false }
    return confirmed || !what.isEmpty && what == held.what
  }
  static func text(_ s: [String: Any]) -> String { s.keys.sorted().map { "\($0)=\(s[$0]!)" }.joined(separator: " ") }

  // MARK: the rule itself
  @MainActor static func allowed(_ g: Gate, _ what: String = "", confirmed: Bool, asked: String = "", lane: String = "main") -> Bool {
    let c = Conductor.shared
    if !Config.shared.askBeforeRisky { return true }
    if lane != "main" { return agreed(g, turn: Crew.words(lane), question: nil, quote: asked, lately: c.lately()) == .asks }  // nobody can say yes to a helper: only what they asked for themselves
    if agreed(g, turn: c.turn, question: c.replied, quote: asked, lately: c.lately()) == .asks { return true }
    if answered(what, confirmed: confirmed, said: c.lastSaid, at: c.lastSaidAt, held: c.held) {
      c.held = nil
      return true
    }
    c.held = (what, Date())
    return false
  }
  /// The same rule for every conversation; the one in the Claude app is asked about in a window.
  static func permitted(_ g: Gate, _ what: String = "", confirmed: Bool, asked: String = "", lane: String = "main") async -> Bool {
    if lane == "app" { return Config.shared.askBeforeRisky ? await Consent.ask(g.word, what) : true }
    return await allowed(g, what, confirmed: confirmed, asked: asked, lane: lane)
  }
  static func no(_ word: String, _ what: String, _ lane: String) async -> String {
    lane == "main"
      ? await ask(word, what)
      : lane == "app"
        ? "NOT DONE: \(word) was put before the user in a window on this Mac and they did not approve it. Do not try it again or in another way; say in one sentence what was not done"
        : helper(word)
  }
  static func helper(_ word: String) -> String {
    "NOT DONE: \(word) needs the user's own yes, which a helper cannot get, unless they asked for exactly this: then retry with asked=<their sentence, copied exactly>. Otherwise finish the rest and say in your answer what waits for their yes"
  }
  @MainActor static func ask(_ word: String, _ what: String) -> String {
    let c = Conductor.shared
    if c.keyed {
      return
        "NOT DONE: \(word) needs the user's own yes. This request came with a key, and a key cannot approve: say that it waits for them, at the Mac or on their own page of Claudi"
    }
    let g = kinds.first { $0.word == word }
    let waits = g.map { agreed($0, turn: c.turn, question: nil, quote: "", lately: c.lately()) == .waits } ?? false
    return "CONFIRM needed for \(word): " + (waits ? "they said to wait for them here. Finish everything around it, then ask" : "ask the user")
      + " in one short question that says exactly what will happen, then retry \(what)with confirmed=true"
      + (waits || g == wide ? "" : ". If they have already asked for it, do not ask again: retry with asked=<their own sentence, copied exactly>")
  }
}

// How a turn ended: with a question, or with a promise.
enum Talk {
  /// The last word of a turn is a question: their "yes" will belong to it.
  static func asks(_ s: String) -> String? {
    let all = s.replacingOccurrences(of: "([.!?\\n])\\s*", with: "$1\u{1}", options: .regularExpression).components(separatedBy: "\u{1}").filter {
      !$0.trimmingCharacters(in: .whitespaces).isEmpty
    }
    return all.suffix(2).contains { $0.contains("?") } ? all.suffix(2).joined(separator: " ") : nil
  }
  /// "I am checking…" as the last word, with nothing being checked: something was announced and never done.
  static func promises(_ s: String) -> Bool {
    let last =
      s.components(separatedBy: CharacterSet(charactersIn: ".!?\n")).map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty } ?? ""
    return !s.hasSuffix("?") && last.count < 60
      && last.range(
        of:
          "^(רגע,? |שנייה,? |עכשיו |אז )?(אני )?(בודקת?|ממשיך|ממשיכה|מחפשת?|פותחת?|מריצה?|מתחילה?|עוברת?|מנסה|מתקנת?|מכינה?|אבדוק|אמשיך|אנסה|אריץ)( |$|…)",
        options: .regularExpression) != nil
  }
}
