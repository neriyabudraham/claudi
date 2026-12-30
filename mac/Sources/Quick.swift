// Quick.swift: what needs no thinking. A whole sentence that means exactly one thing is done on the spot, before Claude is even asked:
// the voice on and off, opening an app, a known site or one of their systems, tabs, scrolling, volume, music. One word more than that, and it is Claude's.
import AppKit

struct Quick {
  let name: String  // English: for the log, and Claude hears it with the next sentence
  var always = false  // also in the middle of a task
  let run: () async throws -> String  // off the main thread; returns what the bubble says

  static func match(_ raw: String, quiet: Bool = Config.shared.quiet) -> Quick? {
    let s = norm(raw)
    guard !s.isEmpty, s.count < 60 else { return nil }
    return voice(s, quiet) ?? keys(s) ?? sound(s) ?? mouse(s, raw) ?? answers(s) ?? version(s) ?? disk(s) ?? open(s)
  }

  // Only the words that matter: no punctuation, no vowel marks, no "קלודי", no politeness.
  private static let lead: Set<String> = [
    "היי", "הי", "הלו", "קלודי", "קלאודי", "אוקיי", "אוקי", "טוב", "יאללה", "בסדר", "אז", "עכשיו", "רגע", "סליחה", "תקשיב", "אה", "אממ", "נו", "אחי",
    "בבקשה", "מעולה", "סבבה",
  ]
  private static let trail: Set<String> = ["בבקשה", "קלודי", "קלאודי", "תודה", "עכשיו", "רגע", "כבר", "נו", "שנייה", "שניה", "אחי", "טוב", "אוקיי"]
  static func norm(_ raw: String) -> String {
    var t = String.UnicodeScalarView()
    for u in raw.lowercased().unicodeScalars {
      if "׳״'\"`’‘“”".unicodeScalars.contains(u) || (0x0591...0x05C7).contains(u.value) && u.value != 0x05BE { continue }
      t.append(CharacterSet.alphanumerics.contains(u) || u == "%" ? u : " ")
    }
    var w = String(t).split(separator: " ").map(String.init)
    while w.count > 1, lead.contains(w[0]) { w.removeFirst() }
    while w.count > 1, trail.contains(w[w.count - 1]), !(w[w.count - 1].hasPrefix("קל") && ["את", "של"].contains(w[w.count - 2])) { w.removeLast() }  // "update Claudi" is about him, "open Chrome, Claudi" is to him
    return w.joined(separator: " ")
  }
  private static func m(_ s: String, _ p: String) -> Bool { s.range(of: "^(?:\(p))$", options: .regularExpression) != nil }

  // The voice. Off = Claudi keeps writing in the bubble and keeps working.
  private static let off = [
    "תשתוק|שתוק|תשתקי?|שתקי|תסתום(?: את הפה)?|סתום|ש{2,}|ב?שקט|תהיה? (?:ב)?שקט|תהיי (?:ב)?שקט|היה (?:ב)?שקט|תשתוק ו?(?:רק )?(?:תכתוב|תתמלל)(?: לי)?",
    "בלי (?:קול|דיבורים|לדבר)|(?:תעבור|עבור|תחזור|חזור) ל(?:טקסט|כתב|תמלול)(?: בלבד)?|רק (?:תכתוב|תמלול|טקסט|כתב|כתוב|בכתב|תתמלל|לכתוב|לתמלל)(?: לי)?|(?:תענה|תכתוב|תתמלל|תגיב)(?: לי)? רק (?:בכתב|בטקסט|בכתיבה)|(?:תענה|תגיב)(?: לי)? (?:בכתב|בטקסט)(?: בלבד)?",
    "(?:תפסיק|די|מספיק|תחדל)(?: כבר)? (?:לדבר|עם הקול|עם הדיבורים|לדבר איתי)|אל תדברי?(?: איתי)?|לא לדבר|(?:תכבה|כבה|תסגור|תבטל|תשתיק|תעצור)(?: לי)? את (?:הקול|הדיבור|הדיבורים|עצמך)(?: שלך)?|תשתיק עצמך|(?:אני )?לא רוצה (?:לשמוע אותך|שתדבר|קול)|mute|be quiet|shut up|stop talking",
  ].joined(separator: "|")
  private static let on = [
    "(?:אני |כבר |עדיין )*לא שומע(?:ת|ים)?(?: (?:אותך|כלום|שום דבר|אותך בכלל|אותך טוב|את הקול|את הקול שלך))?|לא שומעים (?:אותך|כלום)(?: בכלל)?|למה (?:אתה )?(?:לא מדבר|שותק|בשקט|לא עונה בקול)(?: איתי| אליי| אלי)?|איפה הקול(?: שלך)?",
    "(?:תחזיר|תדליק|תפעיל|הפעל|החזר|תפתח)(?: לי)? את הקול(?: שלך)?(?: חזרה| בחזרה)?|(?:תדבר|דבר|תמשיך לדבר|תחזור לדבר|תתחיל לדבר)(?: איתי| אתי| אליי| אלי| בקול| שוב| רגיל| בקול רם)+|תדבר|תחזור לדבר|(?:עם|תחזור עם|תענה עם) קול|בקול(?: רם)?",
    "(?:תענה|תגיב|תקריא|תגיד)(?: לי)? בקול(?: רם)?|(?:אני )?(?:רוצה|יכול) לשמוע אותך|תן לשמוע אותך|תשמיע קול|unmute|speak|talk to me|i cant hear you",
  ].joined(separator: "|")
  private static func voice(_ s: String, _ quiet: Bool) -> Quick? {
    let c = Config.shared
    if m(s, off) {
      if quiet, m(s, "ב?שקט") { return nil }  // nothing to hush: "quiet" then means "stop"
      return Quick(name: "his voice is off: text only", always: true) {
        await MainActor.run {
          c.speak(false)
          Conductor.shared.mouth.hush()
        }
        return "שותק, מעכשיו רק בכתב."
      }
    }
    if m(s, on) {
      return Quick(name: "his voice is on", always: true) {
        let was = !c.quiet
        await MainActor.run { c.speak(true) }
        _ = try? await script(
          "set v to get volume settings\nif output muted of v or output volume of v < 35 then set volume output volume 50 without output muted")  // a muted Mac would keep Claudi silent
        return was ? "עכשיו שומעים אותי?" : "חזרתי, עכשיו שומעים אותי."
      }
    }
    guard !quiet else { return nil }
    for (p, d, say) in [
      ("(?:תדבר |דבר )?(?:קצת |עוד )*(?:יותר )?מהר(?: יותר)?", 0.2, "ככה?"),
      ("(?:תדבר |דבר )?(?:קצת |עוד )*(?:יותר )?לאט(?: יותר)?", -0.2, "ככה יותר טוב?"),
    ] where m(s, p) {
      return Quick(name: "speaks \(d > 0 ? "faster" : "slower")", always: true) {
        await MainActor.run { c.speed = min(2, max(0.8, c.speed + d)) }
        return say
      }
    }
    return nil
  }

  // Keys. `web`: only when a browser is in front.
  private static let table: [(String, String, String, Bool)] = [
    ("(?:תסגור|סגור)(?: לי)?(?: את)? ?ה?(?:טאב|לשונית|כרטיסייה)(?: הזה| הזאת| הזו| הנוכחית?)?", "cmd+w", "נסגר.", true),
    ("(?:תפתח|פתח)(?: לי)? (?:טאב|לשונית|כרטיסייה) חדשה?|(?:טאב|לשונית) חדשה?", "cmd+t", "הנה.", true),
    ("(?:תחזיר|תפתח|תפתח שוב|תפתח מחדש)(?: לי)? את ה?(?:טאב|לשונית) (?:שסגרתי|שנסגרה?|האחרונה?|הסגורה?)", "cmd+shift+t", "החזרתי.", true),
    ("(?:תעבור |עבור )?ל?(?:טאב|לשונית) הבאה?|(?:ה)?(?:טאב|לשונית) הבאה?", "ctrl+tab", "הנה.", true),
    ("(?:תעבור |עבור |תחזור |חזור )?ל?(?:טאב|לשונית) הקודמת?|(?:ה)?(?:טאב|לשונית) הקודמת?", "ctrl+shift+tab", "הנה.", true),
    ("(?:תחזור|חזור|תלך|לך)(?: דף| עמוד| צעד| רגע)? אחורה|(?:דף |עמוד |צעד )?אחורה|תחזור לדף הקודם|חזור לדף הקודם", "cmd+[", "חזרתי אחורה.", true),
    (
      "(?:תרענן|רענן)(?: לי)?(?: את)?(?: ?ה?(?:דף|עמוד|אתר|מסך|טאב))?|ריפרש|רפרש|(?:תעשה|עשה) (?:ריפרש|רפרש|רענון)|תטען מחדש", "cmd+r", "רעננתי.",
      true
    ),
    ("(?:תעתיק|העתק)(?: לי)?(?: את זה)?", "cmd+c", "הועתק.", false),
    ("(?:תדביק|הדבק)(?: לי)?(?: את זה)?(?: כאן| פה)?", "cmd+v", "הודבק.", false),
    ("(?:תסמן|סמן|תבחר|בחר)(?: לי)?(?: את)? הכל", "cmd+a", "סימנתי הכול.", false),
    ("(?:תעשה )?(?:אנדו|undo)|תבטל (?:את )?הפעולה האחרונה", "cmd+z", "ביטלתי את הפעולה האחרונה.", false),
    ("(?:תלחץ |לחץ )?(?:על )?(?:אנטר|enter)", "return", "לחצתי.", false),
    ("(?:תלחץ |לחץ )?(?:על )?(?:אסקייפ|escape|esc)", "escape", "לחצתי.", false),
    ("(?:תמזער|מזער)(?: לי)?(?: את)?(?: זה| ה?חלון| ה?חלון הזה)?", "cmd+m", "מוזער.", false),
    ("(?:תעשה |עשה |תעבור ל|תצא מ)?(?:מסך|מ?מסך) מלא|תצא ממסך מלא", "ctrl+cmd+f", "הנה.", false),
    ("(?:תצלם|צלם)(?: לי)?(?: את)? ה?מסך|צילום מסך|תעשה צילום מסך", "cmd+shift+3", "צילמתי, התמונה על שולחן העבודה.", false),
    ("(?:תנעל|נעל)(?: לי)?(?: את)? ה?(?:מחשב|מסך|מק)", "ctrl+cmd+q", "נועל.", false),
  ]
  private static func keys(_ s: String) -> Quick? {
    if let (_, k, say, web) = table.first(where: { m(s, $0.0) }) {
      if web, !Hands.shared.isBrowser(NSWorkspace.shared.frontmostApplication) { return nil }
      return Quick(name: "pressed \(k)") {
        try await hands {
          try Hands.shared.key(k)
          return say
        }
      }
    }
    let far = "(?:עד |ל)?(?:ה)?(?:סוף|תחתית|סוף הדף|סוף העמוד|תחתית הדף|תחתית העמוד)|(?:עד )?הכי למטה"
    let top = "(?:עד |ל)?(?:ה)?(?:התחלה|ראש הדף|ראש העמוד|תחילת הדף|תחילת העמוד)|(?:עד )?הכי למעלה"
    let go = "(?:(?:תגלול|גלול|תרד|רד|תעלה|עלה|לך|תלך)(?: לי)? )"
    if m(s, "\(go)(?:\(far))|עד הסוף") {
      return Quick(name: "went to the end of the page") {
        try await hands {
          try Hands.shared.key("cmd+down")
          return ""
        }
      }
    }
    if m(s, "\(go)(?:\(top))") {
      return Quick(name: "went to the top of the page") {
        try await hands {
          try Hands.shared.key("cmd+up")
          return ""
        }
      }
    }
    let bit = "(?: קצת| עוד| עוד קצת)?"
    if m(s, "(?:תגלול|גלול|תרד|רד)(?: לי)?\(bit)(?: למטה)?\(bit)|(?:עוד |קצת |עוד קצת )?למטה\(bit)") { return scroll("down") }
    if m(s, "(?:תגלול|גלול|תעלה|עלה)(?: לי)?\(bit) למעלה\(bit)|(?:עוד |קצת |עוד קצת )?למעלה\(bit)") { return scroll("up") }
    return nil
  }
  private static func scroll(_ d: String) -> Quick {
    Quick(name: "scrolled \(d)") {
      try await hands {
        _ = try await Hands.shared.step(["do": "scroll", "direction": d, "amount": 9])
        return ""
      }
    }
  }

  // The Mac's sound, and whatever is playing.
  private static func sound(_ s: String) -> Quick? {
    let what = "(?: את)?(?: ?ה?(?:קול|ווליום|וליום|סאונד|מוזיקה|עוצמה|שמע|עוצמת הקול))"
    let bit = "(?: קצת| עוד| עוד קצת)?"
    if m(s, "(?:תגביר|הגבר|תגדיל|תעלה|תרים)(?: לי)?\(bit)\(what)\(bit)|(?:תגביר|הגבר)\(bit)|(?:עוד |קצת )?(?:יותר חזק|חזק יותר)") {
      return volume("louder", "+ 15")
    }
    if m(s, "(?:תנמיך|הנמך|תחליש|החלש|תוריד|תקטין)(?: לי)?\(bit)\(what)\(bit)|(?:תנמיך|הנמך|תחליש|החלש)\(bit)|(?:עוד |קצת )?(?:יותר חלש|חלש יותר)") {
      return volume("softer", "- 15")
    }
    if let r = s.range(
      of: "^(?:תשים |שים |תעשה )?(?:את )?ה?(?:ווליום|וליום|עוצמה|עוצמת הקול)(?: על| ל)? ?(\\d{1,3})(?: ?%| אחוז(?:ים)?)?$",
      options: .regularExpression), let n = Int(s[r].filter(\.isNumber)), n <= 100
    {
      return Quick(name: "volume \(n)") {
        _ = try await script("set volume output volume \(n) without output muted")
        return "על \(n)."
      }
    }
    if m(s, "(?:תשתיק|השתק|תכבה|כבה)(?: לי)?(?: את)? ה?(?:מחשב|מק|סאונד|צלילים|רמקולים?|שמע|ווליום)") {
      return Quick(name: "the Mac is muted") {
        _ = try await script("set volume with output muted")
        return "המחשב מושתק."
      }
    }
    if m(s, "(?:תחזיר|תדליק|תפעיל)(?: לי)?(?: את)? ה?(?:סאונד|צלילים|רמקולים?|שמע|ווליום)|תבטל (?:את )?ה?השתקה") {
      return Quick(name: "the Mac's sound is on") {
        _ = try await script("set volume without output muted")
        return "יש סאונד."
      }
    }
    let song = "(?: את)? ?ה?(?:מוזיקה|שיר|סרטון|וידאו|נגן|פלייליסט|פודקאסט)"
    if m(s, "(?:תנגן|נגן|תמשיך|תפעיל|הפעל|תעצור|עצור|תשהה|השהה|תפסיק|תעשה פאוז ל|תעשה פליי ל)(?: לי)?\(song)|פליי|פאוז|play|pause|תעשה (?:פאוז|פליי)")
    {
      return media(16, "play or pause", "")
    }
    if m(s, "(?:תעביר |עבור |תעבור )?(?:ל)?ה?שיר הבא|תעביר(?: את)? ה?שיר|(?:סרטון|הסרטון) הבא|next") { return media(17, "next track", "הבא.") }
    if m(s, "(?:תחזור |חזור |תעבור )?(?:ל)?ה?שיר הקודם|(?:סרטון|הסרטון) הקודם") { return media(18, "previous track", "הקודם.") }
    return nil
  }
  private static func volume(_ n: String, _ d: String) -> Quick {
    Quick(name: "volume \(n)") {
      _ = try await script("set volume output volume ((output volume of (get volume settings)) \(d)) without output muted")
      return ""
    }
  }
  private static func media(_ key: Int, _ n: String, _ say: String) -> Quick {
    Quick(name: n) {
      for down in [true, false] {
        NSEvent.otherEvent(
          with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: down ? 0xA00 : 0xB00), timestamp: 0, windowNumber: 0, context: nil,
          subtype: 8, data1: key << 16 | (down ? 0xA : 0xB) << 8, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
      }
      return say
    }
  }

  // Small questions the Mac answers by itself.
  // Himself: which version, is there a newer one, take it.
  private static func version(_ s: String) -> Quick? {
    let new = "(?:ה?גרסה|ה?גירסה|ה?גרסא|ה?גירסא)(?: (?:ה?חדשה|ה?אחרונה|שלך|של קלודי|של עצמך))?"
    if m(s, "איז[והי] \(new)(?: (?:אתה|את|יש לך|מותקנת|זאת|זו))?|מה (?:מספר )?\(new)|באיז[והי] \(new) (?:אתה|את)|what version(?: are you)?") {
      return Quick(name: "told his version") { "גרסה \(Update.version)." }
    }
    if m(
      s,
      "(?:תתעדכ(?:ן|ני)(?: לבד)?|(?:תעדכ(?:ן|ני)|עדכ(?:ן|ני)|תשדרגי?|שדרג)(?: לי)? (?:את )?(?:עצמך|קלודי|\(new)|לגרסה (?:ה?חדשה|ה?אחרונה)|את עצמך לגרסה (?:ה?חדשה|ה?אחרונה))|(?:תתקין|תוריד|תוריד ותתקין)(?: לי)? (?:את )?(?:העדכון(?: שלך)?|\(new))|update yourself|update claudi)"
    ) {
      return Quick(name: "updating himself") { await Update.shared.asked(go: true) }
    }
    if m(
      s,
      "(?:תבדוק|תבדקי|בדוק)(?: לי)?(?: אם)?(?: יש)?(?: לך)? (?:עדכונים|עדכון|\(new))(?: שלך| לך| לקלודי)?|(?:האם )?יש(?: לך)? (?:עדכון(?: (?:חדש|לקלודי|לך))?|\(new))|אתה (?:מעודכן|בגרסה האחרונה)|check for updates"
    ) {
      return Quick(name: "looked for a newer version of himself") { await Update.shared.asked(go: false) }
    }
    return nil
  }
  private static func mouse(_ s: String, _ raw: String) -> Quick? {
    if raw.contains("?") { return nil }
    if m(s, "(?:תזיז|תזיזי|תניע)(?: לי)?(?: רגע| קצת)* את העכבר(?: רגע| קצת)*|תראה לי (?:שאתה יכול להזיז|איך אתה מזיז) את העכבר|move the mouse") {
      return Quick(name: "moved the mouse to show it works") { Pointer.demo() }
    }
    guard let p = Pointer.asked(s) else { return nil }
    return Quick(name: "set the mouse to \(p.rawValue)") {
      await MainActor.run { Config.shared.pointer = p }
      if Perms.hands { return p.said }
      await MainActor.run { Pointer.allow() }
      return Pointer.missing
    }
  }
  private static func disk(_ s: String) -> Quick? {
    guard
      m(
        s,
        "(?:(?:תפתח|תבקש|תן לי לתת לך|אני רוצה לתת לך|איך (?:אני )?(?:נותן|נותנים|לתת) לך|תקבל)(?: לי)? )?(?:את )?(?:ה)?גישה (?:ה)?מלאה (?:לכונן|לדיסק|לקבצים|למחשב)(?: שלי)?"
      )
    else { return nil }
    return Quick(name: "opened the list of full disk access") {
      if Perms.disk { return "כבר יש לי גישה מלאה לכונן." }
      await MainActor.run { Perms.askDisk() }
      return "פתחתי את הרשימה. מדליקים שם את \(Place.name), ואם המק מציע להפעיל אותי מחדש, מאשרים."
    }
  }
  private static func answers(_ s: String) -> Quick? {
    let he = Locale(identifier: "he_IL")
    let now = Date()
    if m(s, "מה השעה|כמה השעה|איזה שעה|מה השעה היום") {
      return Quick(name: "told the time") {
        let f = DateFormatter()
        f.locale = he
        f.dateFormat = "H:mm"
        return "השעה \(f.string(from: now))."
      }
    }
    if m(s, "מה התאריך(?: היום)?|איזה (?:יום|תאריך) היום|איזה יום(?: זה)? היום") {
      return Quick(name: "told the date") {
        let f = DateFormatter()
        f.locale = he
        f.dateFormat = "EEEE, d בMMMM yyyy"
        return "היום \(f.string(from: now))."
      }
    }
    if m(s, "מה התאריך העברי(?: היום)?|איזה תאריך עברי(?: היום)?") {
      return Quick(name: "told the Hebrew date") {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .hebrew)
        f.locale = Locale(identifier: "he_IL@numbers=hebr")
        f.dateFormat = "d בMMMM y"
        return "\(f.string(from: now))."
      }
    }
    return nil
  }

  // "Open X": only when X is, letter for letter, a system of theirs, an app they have or a well-known site.
  private static let apps: [(String, String)] = [
    ("com.google.Chrome", "כרום|גוגל כרום|דפדפן|chrome"), ("com.apple.Safari", "ספארי|סאפרי"),
    ("net.whatsapp.WhatsApp", "וואטסאפ|ווטסאפ|וואטס אפ|ווטס אפ|ואטסאפ|וואצאפ|ווצאפ|וצאפ"), ("com.apple.finder", "פיינדר|פינדר"),
    ("com.apple.systempreferences", "הגדרות מערכת|הגדרות המערכת|הגדרות המחשב|הגדרות המק|הגדרות של המחשב|הגדרות של המק"),
    ("com.apple.calculator", "מחשבון"), ("com.apple.Notes", "פתקים"), ("com.apple.reminders", "תזכורות"), ("com.apple.Terminal", "טרמינל|מסוף"),
    ("com.spotify.client", "ספוטיפיי|ספוטיפי"),
    ("ru.keepcoder.Telegram", "טלגרם"), ("us.zoom.xos", "זום"), ("com.openai.chat", "צאט גי פי טי|צאטגיפיטי|צאט gpt|גיפיטי|gpt"),
    ("com.anthropic.claudefordesktop", "קלוד"), ("com.apple.dt.Xcode", "אקסקוד|אקס קוד"), ("com.apple.TestFlight", "טסטפלייט|טסט פלייט"),
    ("com.apple.AppStore", "אפ סטור|חנות האפליקציות"),
    ("com.apple.ActivityMonitor", "ניטור פעילות|מוניטור הפעילות|צג הפעילות"), ("com.apple.Music", "אפל מיוזיק"), ("com.apple.iCal", "לוח שנה"),
    ("com.apple.FaceTime", "פייסטיים|פייס טיים"), ("com.philandro.anydesk", "אנידסק|אני דסק|אנידסקים"), ("com.termius-dmg.mac", "טרמיוס"),
    ("com.figma.Desktop", "פיגמה"), ("com.tinyspeck.slackmacgap", "סלאק"), ("com.microsoft.VSCode", "ויזואל סטודיו|ויזואל סטודיו קוד|וי אס קוד"),
  ]
  private static let sites: [(String, String)] = [
    ("https://www.youtube.com", "יוטיוב|youtube"), ("https://mail.google.com", "גימייל|gmail|מייל שלי|מיילים|תיבת מייל|תיבת המייל|תיבת הדואר"),
    ("https://www.google.com", "גוגל|google"), ("https://www.facebook.com", "פייסבוק|facebook"),
    ("https://www.instagram.com", "אינסטגרם|אינסטה|instagram"),
    ("https://www.linkedin.com", "לינקדאין|לינקדין|linkedin"), ("https://github.com", "גיטהאב|גיט האב|github"),
    ("https://dash.cloudflare.com", "קלאודפלייר|קלאוד פלייר|cloudflare"), ("https://drive.google.com", "דרייב|גוגל דרייב"),
    ("https://calendar.google.com", "יומן|יומן גוגל|גוגל קלנדר|יומן שלי"), ("https://contacts.google.com", "אנשי קשר|אנשי הקשר|אנשי קשר שלי"),
    ("https://www.google.com/maps", "מפות|גוגל מפות"), ("https://translate.google.com", "גוגל תרגום|תרגום|גוגל טרנסלייט"),
    ("https://claude.ai", "קלוד איי איי"), ("https://web.whatsapp.com", "וואטסאפ ווב|וואטסאפ בדפדפן|וואטסאפ web"),
    ("https://www.ynet.co.il", "וואינט|וויינט|ynet"), ("https://www.canva.com", "קנבה"),
    ("https://docs.google.com/spreadsheets", "גוגל שיטס|גיליונות"),
  ]
  private static var found: [String: URL] = [:], at = Date.distantPast
  private static let lock = NSLock()
  static func scan() {  // installed apps under their file and localised names; `find` works from memory only
    var o: [String: URL] = [:]
    let f = FileManager.default
    for d in [
      "/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications",
      NSHomeDirectory() + "/Applications/Chrome Apps.localized",
    ] {
      for n in (try? f.contentsOfDirectory(atPath: d)) ?? [] where n.hasSuffix(".app") {
        let u = URL(fileURLWithPath: d + "/" + n)
        for k in [String(n.dropLast(4)), f.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: "")] where norm(k).count > 2 {
          o[norm(k)] = o[norm(k)] ?? u
        }
      }
    }
    for (id, names) in apps {
      if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { for n in names.split(separator: "|") { o[String(n)] = u } }
    }
    lock.withLock {
      found = o
      at = Date()
    }
  }
  private static func open(_ s: String) -> Quick? {
    guard
      let r = s.range(
        of:
          "^(?:(?:תפתח|פתח|תכנס|תיכנס|כנס|היכנס|תעבור|עבור|לך|תחזור|חזור|תקפיץ|תריץ|תפעיל|תעלה|open|go to|launch)(?: לי| אותי| רגע| שוב)* )(?:את |אל |על )?",
        options: .regularExpression)
    else { return nil }
    let x = String(s[r.upperBound...])
    guard x.count > 1, x.split(separator: " ").count <= 5 else { return nil }
    let old = lock.withLock { at }
    if -old.timeIntervalSinceNow > 900 {
      lock.withLock { at = Date() }
      DispatchQueue.global(qos: .utility).async { scan() }
    }
    var names = [x]
    for p in ["לה", "ל", "ה", "ב"] where x.hasPrefix(p) && x.count > p.count + 1 { names.append(String(x.dropFirst(p.count))) }
    names += names.compactMap { n in
      n.range(of: "^ה?(?:אתר|מערכת|אפליקציה|אפליקציית|תוכנה|תוכנת)(?: של)? (?=.)", options: .regularExpression).map { String(n[$0.upperBound...]) }
    }
    for n in names { if let y = Know.system(n) { return go(y.url, y.name) } }
    for n in names {
      if let u = lock.withLock({ found[n] }) {
        return Quick(name: "opened \(u.deletingPathExtension().lastPathComponent)") {
          let c = NSWorkspace.OpenConfiguration()
          c.activates = true
          _ = try await NSWorkspace.shared.openApplication(at: u, configuration: c)
          return "הנה."
        }
      }
    }
    for n in names { if let y = sites.first(where: { $0.1.split(separator: "|").contains { $0 == n } }) { return go(y.0, y.0) } }
    return nil
  }
  private static func go(_ url: String, _ n: String) -> Quick {
    Quick(name: "opened \(n) (\(url))") {
      try await hands {
        _ = try await Hands.shared.step(["do": "open", "url": url])
        return "הנה."
      }
    }
  }

  static func hands(_ f: () async throws -> String) async throws -> String {
    let t = Act.floor.ticket()
    await Act.floor.wait(t)
    defer { Act.floor.give() }
    return try await f()
  }
  static func script(_ s: String) async throws -> String {  // only the Mac's own volume: nothing here talks to another app
    let p = Process()
    let o = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-e", s]
    p.standardOutput = o
    p.standardError = Pipe()
    try p.run()
    p.waitUntilExit()
    return String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
