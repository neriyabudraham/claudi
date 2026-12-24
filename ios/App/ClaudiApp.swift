// The app, and what the system can ask of it without opening it.
import AppIntents
import SwiftUI

@main struct ClaudiApp: App {
  @Environment(\.scenePhase) private var phase
  init() {
    Calm.watch()
    MainActor.assumeIsolated { Bell.ring = { Talk.shared.wake() } }
    #if DEBUG
    MainActor.assumeIsolated { Rehearsal.start() }
    #endif
  }
  @ViewBuilder private var start: some View {
    #if DEBUG
    if let p = Rehearsal.page { Gallery(page: p) } else { Root() }
    #else
    Root()
    #endif
  }
  var body: some Scene {
    WindowGroup { start.environment(Talk.shared).onOpenURL { Talk.shared.open($0) }.onContinueUserActivity(Hey.kind) { _ in Bell.press() } }
      .onChange(of: phase) { Talk.shared.phase(phase) }
  }
}

/// A question typed or passed on by the system: answered in a small window, without opening the app.
struct AskIntent: AppIntent {
  static let title: LocalizedStringResource = "לשאול את קלודי"
  static let description = IntentDescription("שולח לקלודי משפט ומציג את התשובה בחלון קטן.")
  static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }
  @Parameter(title: "מה לשאול", requestValueDialog: "מה לשאול?") var text: String
  static var parameterSummary: some ParameterSummary { Summary("לשאול את קלודי \(\.$text)") }
  @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog & ShowsSnippetView {
    let r = try await Mind.brief(text)
    if !r.steps.isEmpty {
      try await continueInForeground(alwaysConfirm: false)
      Talk.shared.send(text, typed: false)
      return .result(value: r.say, dialog: "\(r.say)", view: Snippet(say: "", cards: []))
    }
    return .result(value: r.say, dialog: "\(r.say)", view: Snippet(say: r.say, cards: r.cards))
  }
}
struct Snippet: View {
  let say: String, cards: [Card]
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if !say.isEmpty { Text(say).font(.plex(19, .semibold)).foregroundStyle(Paint.ink) }
      ForEach(cards.prefix(1)) { CardView(card: $0) }
    }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Paint.night).environment(Talk.shared).environment(
      \.layoutDirection, .rightToLeft
    ).environment(\.colorScheme, .dark)
  }
}

struct Shortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: TalkIntent(), phrases: ["היי \(.applicationName)", "לדבר עם \(.applicationName)", "Talk to \(.applicationName)"],
      shortTitle: "לדבר עם קלודי", systemImageName: "waveform.circle.fill")
    AppShortcut(
      intent: AskIntent(), phrases: ["לשאול את \(.applicationName)", "Ask \(.applicationName)"], shortTitle: "לשאול את קלודי",
      systemImageName: "text.bubble.fill")
  }
  static let shortcutTileColor: ShortcutTileColor = .tangerine
}

#if DEBUG
/// For the simulator, which has no microphone: `-say "…"` speaks a sentence, `-demo <screen>` holds a screen still for a picture, `-page <page>` shows one page with made-up lines.
/// `-fresh` starts like on the first day, `-still` moves from page to page without animations.
@MainActor enum Rehearsal {
  static var page: String?
  static func start() {
    let a = ProcessInfo.processInfo.arguments
    func v(_ k: String) -> String? { a.firstIndex(of: k).flatMap { a.indices.contains($0 + 1) ? a[$0 + 1] : nil } }
    if a.contains("-taught") { UserDefaults.standard.set(true, forKey: "taught") }
    if a.contains("-still") { UIView.setAnimationsEnabled(false) }
    if a.contains("-fresh") {
      for k in ["taught", "auto", "hey"] { UserDefaults.standard.removeObject(forKey: k) }
      Talk.shared.unlinked()
    }
    page = v("-page")
    if let page { Gallery.fill(page) }
    let t = Talk.shared
    if v("-say") != nil || v("-demo") != nil || page != nil {
      UserDefaults.standard.set(false, forKey: "auto")
      t.pretend = true
    }
    if let s = v("-say") { DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { t.rehearse(s) } }
    if let d = v("-demo") { DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { show(d, t) } }
  }
  static func show(_ d: String, _ t: Talk) {
    func json(_ s: String) -> Card? { (try? JSONSerialization.jsonObject(with: Data(s.utf8))).flatMap { Card.from($0) } }
    let now = Date()
    let cal = Calendar.current
    switch d {
    case "listen": t.pose(.listening, live: "תזכיר לי מחר בשמונה בבוקר לקחת את המטען")
    case "think": t.pose(.thinking, asked: "מה מזג האוויר בשבת בצפת")
    case "short": t.pose(.speaking, asked: "מה בירת אוסטרליה", answer: "קנברה.")
    case "events":
      t.pose(
        .asleep, asked: "מה ביומן מחר", answer: "מחר יש שני דברים.",
        cards: [
          Card(
            .events(
              [
                EventItem(
                  id: "1", title: "פגישת צוות", place: "זום",
                  start: cal.date(bySettingHour: 10, minute: 0, second: 0, of: now.addingTimeInterval(86_400))!,
                  end: cal.date(bySettingHour: 10, minute: 45, second: 0, of: now.addingTimeInterval(86_400))!, allDay: false, tint: Paint.coral),
                EventItem(
                  id: "2", title: "איסוף מהגן", place: "",
                  start: cal.date(bySettingHour: 16, minute: 15, second: 0, of: now.addingTimeInterval(86_400))!,
                  end: cal.date(bySettingHour: 16, minute: 30, second: 0, of: now.addingTimeInterval(86_400))!, allDay: false, tint: .green),
              ], title: "היומן")),
          Card(.reminders([ReminderItem(id: "a", title: "להחזיר ספר לספרייה", at: now.addingTimeInterval(9_000), done: false)], title: "תזכורות")),
        ])
    case "timer":
      t.pose(
        .listening, asked: "טיימר לעשר דקות ותעיר אותי בשבע", answer: "החל. וגם שעון לשבע.",
        cards: [
          Card(.timer(UUID(), "", now.addingTimeInterval(570), 600)), Card(.alarm(UUID(), "07:00", "")),
          Card(.done("flashlight.on.fill", "הפנס דולק")),
        ])
    case "message":
      t.pose(
        .asleep, asked: "תכתוב לאבא שאני מאחר בעשר דקות", answer: "ההודעה מוכנה.",
        cards: [
          Card(.message("וואטסאפ", "אבא", "אני מאחר בעשר דקות, כבר בדרך.", "https://botomat.co.il")),
          Card(.approve("למחוק מהיומן את «פגישת צוות»?", "למחוק")),
        ])
    case "mac":
      t.pose(
        .acting, asked: "תפתח במק את ההורדות",
        cards: [
          Card(.mac(["פותח את תיקיית ההורדות", "מסדר לפי תאריך"], nil)), Card(.choice("איזו תיקייה?", ["הורדות", "הורדות ישנות"])),
          Card(.place("הכותל המערבי", "ירושלים", .init(latitude: 31.7767, longitude: 35.2345))),
        ], status: "עובד במק")
    case "table":
      t.pose(
        .asleep, asked: "כמה זה 340 דולר בשקלים", answer: "בערך 1,020 שקלים.",
        cards: [
          Card(.table("המרה", "", [["340 דולר", "1,020 ₪"], ["שער", "3.00"]])), Card(.note("קניות", "חלב\nלחם\nביצים")),
          Card(.sources([Source(title: "שערי חליפין יציגים", url: "https://www.boi.org.il/roles/markets/exchangerates/")])),
        ])
    case "trouble":
      t.pose(.trouble, asked: "תדליק פנס")
      t.trouble = "אין לי גישה למיקרופון. מאשרים אותה בהגדרות האייפון, תחת קלודי, ובינתיים אפשר לכתוב."
    case "typing": withAnimation { t.typing = true }
    case "kept":
      t.pose(
        .asleep, asked: "מעכשיו לענות לי בקצרה, ותזכור שהגן נסגר בארבע", answer: "רשמתי.",
        cards: [Card(.kept("r9", "לענות בקצרה")), Card(.kept("n9", "הגן נסגר בארבע"))])
    default: if let c = json(d) { t.pose(.asleep, asked: "", answer: "", cards: [c]) }
    }
  }
}
#endif
