// Pointer: whether Claudi moves the mouse. One choice of the user, made in the settings or by saying it.
import ApplicationServices
import SwiftUI

enum Pointer: String, CaseIterable {
  case smart, show, never
  static var now: Pointer { Config.shared.pointer }

  // MARK: what the user reads and hears
  var title: String {
    switch self {
    case .smart: return "עם העכבר, כשצריך"
    case .show: return "תמיד עם העכבר, מול העיניים"
    case .never: return "בלי להזיז את העכבר"
    }
  }
  var why: String {
    switch self {
    case .smart: return "מה שאפשר לעשות ישירות נעשה ישירות, וזה הכי מהיר. כשאין דרך כזאת, או כשמבקשים לראות, קלודי מזיז את העכבר, לוחץ ומקליד."
    case .show: return "כל מה שאפשר לעשות על המסך נעשה שם, ורואים כל צעד. קצת יותר איטי."
    case .never: return "העכבר נשאר במקום. קלודי לוחץ על כפתורים ישירות ומקליד, ואומר אם משהו דורש עכבר."
    }
  }
  var said: String {
    switch self {
    case .smart: return "מעכשיו אשתמש בעכבר רק כשאין דרך ישירה."
    case .show: return "מעכשיו אני עובד עם העכבר והמקלדת, ורואים כל צעד."
    case .never: return "מעכשיו העכבר נשאר במקום. לחיצות אעשה בלי להזיז אותו."
    }
  }

  // MARK: what Claude reads
  var rule: String {
    switch self {
    case .smart:
      return
        "The user lets you use the mouse and the keyboard whenever they are needed; you never ask permission for it, and never say that you cannot. When they ask for it (\"עם העכבר\", \"תלחץ בעצמך\", \"תראה לי\") do that whole task visibly with `act`, also when there is a quicker way."
    case .show:
      return
        "The user chose to see the work (setting \"עכבר ומקלדת\": תמיד עם העכבר). Whatever can be done on the screen is done there with `act`, with the mouse and the keyboard in front of them, also when a hidden way is quicker. `page` is then for reading the page in front and for your own background tabs, and `shell` only for what has no screen."
    case .never:
      return
        "The user chose to work without moving the mouse (setting \"עכבר ומקלדת\": בלי להזיז את העכבר). `act` presses controls directly and the pointer stays in its place; `move` and `drag` do not work, and neither does pressing a place that is not a control. Then use `page`, `key` or `shell`; when nothing but the mouse can do it, say so in one sentence and that saying \"תשתמש בעכבר\" allows it."
    }
  }
  /// Steps inside the page in front that are done on the screen instead, because they want to see the work.
  func hides(_ op: String, front: Bool, lane: String) -> Bool {
    self == .show && front && Tools.front(lane) && ["click", "fill", "type", "select", "check", "press"].contains(op)
  }
  static func needed(_ what: String) -> NSError {
    NSError(
      domain: "claudi", code: 4,
      userInfo: [
        NSLocalizedDescriptionKey:
          "\(what) needs the mouse, and the user chose to work without moving it. Do it another way (page, key, shell); when there is none, say so in one sentence, and that saying \"תשתמש בעכבר\" allows it"
      ])
  }

  // MARK: a sentence that is only about this. Anything longer is a task, and goes to Claude.
  private static let lead =
    "(?:(?:טוב|אוקיי|אוקי|אז|בבקשה|מעכשיו|מהיום|עכשיו|תמיד|קלודי|please|from now on|always) )*(?:אני (?:רוצה|מבקש|מבקשת|מעדיף|מעדיפה) )?"
  private static let trail = "(?: (?:בבקשה|מעכשיו|מהיום|עכשיו|תמיד|קלודי|תודה|please|from now on|always))*"
  private static let use = "(?:ש?תשתמש|ש?תעבוד|ש?תפעיל|תשתלט|ש?תשתלט|השתמש|תעבדי|תשתמשי|ש?תעשה (?:את )?(?:הכל|הכול))(?: (?:אתה|בעצמך|לבד|לי))*"
  private static let mouse = "(?:בעכבר|עם (?:ה)?עכבר|את העכבר|על העכבר)(?: (?:שלי|בעצמך|לבד|והמקלדת|ובמקלדת|ומקלדת))*"
  private static let need =
    "(?:(?:רק|only) )?(?:כשצריך|כשצריכים|אם צריך|כשאין ברירה|אם אין ברירה|כשחייבים|כשחייב|לפי הצורך|when needed|if needed|when you need it|when you need to)"
  private static let asSmart = "(?:(?:" + use + " )?" + mouse + "|עכבר|use the mouse|(?:the )?mouse) " + need
  private static let asShow = "(?:" + use + " " + mouse + "|use the mouse(?: yourself)?|work with the mouse)"
  private static let asNever: String = {
    let a = "(?:ש?לא|אל) (?:תיגע|תגע|תזיז|תשתמש|תעבוד|תפעיל)(?: לי)? " + mouse
    let b = "(?:" + use + " )?בלי (?:ה)?עכבר"
    let c = "(?:" + use + " )?בלי (?:לגעת|להזיז|להשתמש) " + mouse
    let d = "תפסיק (?:לגעת|להזיז|להשתמש)(?: לי)? " + mouse
    let e = "תעזוב(?: לי)? את העכבר(?: שלי)?"
    let f = "(?:do not|dont|don t|never|stop) (?:touch|touching|move|moving|use|using) (?:the|my) mouse"
    let g = "(?:work )?without the mouse"
    return "(?:" + [a, b, c, d, e, f, g].joined(separator: "|") + ")"
  }()
  /// `s` as Quick.norm leaves it.
  static func asked(_ s: String) -> Pointer? {
    func whole(_ p: String) -> Bool { s.range(of: "^" + lead + p + trail + "$", options: .regularExpression) != nil }
    return whole(asSmart) ? .smart : whole(asNever) ? .never : whole(asShow) ? .show : nil
  }

  // MARK: the Mac's own permission
  static func allow() { _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }
  static let missing = "כדי שאזיז את העכבר ואקליד צריך להדליק אותי פעם אחת במסך ״נגישות״ של המק. ביקשתי ממנו לפתוח אותו."
  /// What the demonstration says.
  static func demo() -> String {
    if !Perms.hands {
      DispatchQueue.main.async { allow() }
      return missing
    }
    return Hands.shared.wave() ? "הנה, ככה אני מזיז את העכבר." : "המק לא נתן לי להזיז את העכבר. במסך ״נגישות״ מכבים אותי ומדליקים שוב."
  }
}

// MARK: The card in the settings
struct MouseCard: View {
  @ObservedObject private var c = Config.shared
  let hands: Bool
  @State private var told = ""
  var body: some View {
    Card(title: "עכבר ומקלדת") {
      state
      VStack(alignment: .leading, spacing: 10) { ForEach(Pointer.allCases, id: \.self) { p in row(p) } }.accessibilityElement(children: .contain)
        .accessibilityLabel("מתי להזיז את העכבר")
      HStack(spacing: 12) {
        Button("הדגמה") { show() }.disabled(!hands).accessibilityLabel("הדגמה: להזיז עכשיו את העכבר")
        if !told.isEmpty { Text(verbatim: told).font(.callout).foregroundStyle(.secondary) }
      }
      Hint("אפשר גם להגיד: ״תשתמש בעכבר״, ״תשתמש בעכבר רק כשצריך״ או ״בלי העכבר״. לעצירה באמצע לוחצים Esc או אומרים ״עצור״.")
    }
  }
  private var state: some View {
    HStack {
      Image(systemName: hands ? "checkmark.circle.fill" : "exclamationmark.circle").foregroundStyle(hands ? .green : .orange).accessibilityHidden(
        true)
      VStack(alignment: .leading) {
        Text(hands ? "קלודי יכול להזיז את העכבר, ללחוץ ולהקליד." : "המק עוד לא מרשה לקלודי להזיז את העכבר ולהקליד.")
        if !hands { Hint("לוחצים על ״אישור״, ובמסך ״נגישות״ של המק מדליקים את \(Place.name). כבר דלוק שם? מכבים ומדליקים שוב.") }
      }
      Spacer()
      if !hands { Button("אישור") { Pointer.allow() }.accessibilityLabel("אישור שימוש בעכבר ובמקלדת") }
    }
  }
  private func row(_ p: Pointer) -> some View {
    let on = c.pointer == p
    return Button {
      c.pointer = p
    } label: {
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundStyle(on ? Color.accentColor : Color.secondary).accessibilityHidden(
          true)
        VStack(alignment: .leading, spacing: 2) {
          Text(p.title)
          Hint(p.why)
        }
        Spacer(minLength: 0)
      }.contentShape(Rectangle())
    }
    .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
  }
  private func show() {
    told = ""
    DispatchQueue.global(qos: .userInitiated).async {
      let s = Pointer.demo()
      DispatchQueue.main.async { told = s }
    }
  }
}
