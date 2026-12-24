// Pages: what was asked so far, the settings, and the pages behind them.
import AlarmKit
import Contacts
import CoreLocation
import EventKit
import SwiftUI

struct Panel<C: View>: View {
  var title = ""
  @ViewBuilder var inside: C
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      if !title.isEmpty {
        Text(title).font(.plex(15, .semibold)).foregroundStyle(Paint.dim).padding(.horizontal, 6).accessibilityAddTraits(.isHeader)
      }
      VStack(alignment: .leading, spacing: 0) { inside }.padding(.horizontal, 16).background(.white.opacity(0.055), in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Paint.line, lineWidth: 0.7))
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
struct Line: View {
  let name: String
  var value = "", icon = "chevron.forward", tone = Paint.ink
  var body: some View {
    HStack(spacing: 10) {
      Text(name).font(.plex(17)).foregroundStyle(tone).multilineTextAlignment(.leading)
      Spacer(minLength: 8)
      if !value.isEmpty { Text(value).font(.plex(15.5)).foregroundStyle(Paint.dim).multilineTextAlignment(.trailing) }
      if !icon.isEmpty { Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(Paint.dim).accessibilityHidden(true) }
    }.frame(minHeight: 52).contentShape(.rect).accessibilityElement(children: .combine)
  }
}
struct Choice: View {
  let name: String, more: String, on: Bool
  var hint = "בוחר את הקול ומשמיע דוגמה"
  let go: () -> Void
  var body: some View {
    Button(action: go) {
      HStack(spacing: 14) {
        VStack(alignment: .leading, spacing: 3) {
          Text(name).font(.plex(17))
          Text(more).font(.plex(15)).foregroundStyle(Paint.dim).lineSpacing(2).multilineTextAlignment(.leading)
        }
        Spacer(minLength: 0)
        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 21)).foregroundStyle(on ? Paint.coral : Paint.dim)
          .contentTransition(.symbolEffect(.replace)).accessibilityHidden(true)
      }.padding(.vertical, 13).contentShape(.rect)
    }.accessibilityAddTraits(on ? .isSelected : []).accessibilityHint(hint)
  }
}
struct Rule: View { var body: some View { Divider().overlay(Paint.line) } }
struct Leaf<C: View>: View {
  let title: String
  @ViewBuilder var inside: C
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    ScrollView { VStack(alignment: .leading, spacing: 22) { inside }.padding(.horizontal, 18).padding(.vertical, 14) }.background(
      Color(red: 0.085, green: 0.066, blue: 0.070)
    ).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
  }
}
struct Closing: ToolbarContent {
  let dismiss: DismissAction
  var body: some ToolbarContent {
    ToolbarItem(placement: .topBarTrailing) {
      Button {
        dismiss()
      } label: {
        Image(systemName: "xmark").foregroundStyle(Paint.ink)
      }.accessibilityLabel("סגירה")
    }
  }
}

// MARK: what was asked
struct History: View {
  @Environment(Talk.self) private var talk
  @Environment(\.dismiss) private var dismiss
  @State private var search = ""
  @State private var sure = false
  private static let hm: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm"
    return f
  }()
  private static let dm: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "he_IL")
    f.dateFormat = "EEEE, d בMMMM"
    return f
  }()
  private func name(_ d: Date) -> String {
    Calendar.current.isDateInToday(d) ? "היום" : Calendar.current.isDateInYesterday(d) ? "אתמול" : Self.dm.string(from: d)
  }
  var body: some View {
    let list = talk.turns.filter {
      search.isEmpty || $0.asked.localizedCaseInsensitiveContains(search) || $0.answer.localizedCaseInsensitiveContains(search)
    }
    let days = Dictionary(grouping: list) { Calendar.current.startOfDay(for: $0.at) }.sorted { $0.key > $1.key }
    NavigationStack {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 12) {
          if talk.turns.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
              Text("עוד אין כאן כלום").font(.plex(20, .semibold))
              Text("כל מה שמבקשים ממני נשמר כאן, עם התשובה ומה שנעשה. הרשימה משותפת לכל הטלפונים והדפדפנים המחוברים.").font(.plex(16.5))
                .foregroundStyle(Paint.dim).lineSpacing(3)
            }.padding(.top, 30)
          } else if list.isEmpty {
            Text("לא מצאתי «\(search)»").font(.plex(17)).foregroundStyle(Paint.dim).padding(.top, 30)
          }
          ForEach(days, id: \.key) { d, all in
            Text(name(d)).font(.plex(15, .semibold)).foregroundStyle(Paint.dim).padding(.top, 10).padding(.horizontal, 6).accessibilityAddTraits(
              .isHeader)
            ForEach(all) { t in
              VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline) {
                  Text(t.asked).font(.plex(17, .semibold))
                  Spacer(minLength: 10)
                  Text(verbatim: Self.hm.string(from: t.at)).font(.plex(14)).foregroundStyle(Paint.dim).monospacedDigit()
                }
                if let from = t.from, !from.isEmpty, let by = t.by, by != Me.shared.this { Text(from).font(.plex(14)).foregroundStyle(Paint.dim) }
                if !t.answer.isEmpty { Text(t.answer).font(.plex(16)).foregroundStyle(Paint.ink.opacity(0.86)).lineSpacing(3) }
                ForEach(t.done, id: \.self) { x in
                  HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Paint.coral).accessibilityHidden(true)
                    Text(x).font(.plex(15)).foregroundStyle(Paint.dim)
                  }
                }
              }.padding(15).frame(maxWidth: .infinity, alignment: .leading).background(.white.opacity(0.055), in: .rect(cornerRadius: 16)).overlay(
                RoundedRectangle(cornerRadius: 16).strokeBorder(Paint.line, lineWidth: 0.7)
              ).contentShape(.rect(cornerRadius: 16))
                .contextMenu {
                  Button {
                    dismiss()
                    talk.send(t.asked, typed: false)
                  } label: {
                    Label("לבקש שוב", systemImage: "arrow.clockwise")
                  }
                  Button {
                    UIPasteboard.general.string = t.answer.isEmpty ? t.asked : t.answer
                  } label: {
                    Label("העתקה", systemImage: "doc.on.doc")
                  }
                  if !t.answer.isEmpty {
                    Button {
                      talk.mouth.hush()
                      talk.replay(t.answer)
                    } label: {
                      Label("להשמיע", systemImage: "speaker.wave.2")
                    }
                  }
                  Button(role: .destructive) {
                    talk.forget(t.id)
                  } label: {
                    Label("מחיקה", systemImage: "trash")
                  }
                }
                .accessibilityElement(children: .combine).accessibilityAction(named: "לבקש שוב") {
                  dismiss()
                  talk.send(t.asked, typed: false)
                }.accessibilityAction(named: "להשמיע") {
                  talk.mouth.hush()
                  talk.replay(t.answer)
                }.accessibilityAction(named: "מחיקה") { talk.forget(t.id) }
            }
          }
          if !talk.turns.isEmpty, search.isEmpty { Button("מחיקת הכול") { sure = true }.buttonStyle(Pill()).padding(.top, 16) }
        }.padding(.horizontal, 18).padding(.bottom, 30)
      }.background(Color(red: 0.085, green: 0.066, blue: 0.070)).navigationTitle("מה ביקשתי").navigationBarTitleDisplayMode(.inline).toolbar {
        Closing(dismiss: dismiss)
      }.searchable(text: $search, prompt: "חיפוש")
        .confirmationDialog("למחוק את ההיסטוריה מכל המכשירים?", isPresented: $sure, titleVisibility: .visible) {
          Button("מחיקה", role: .destructive) { talk.forget() }
          Button("ביטול", role: .cancel) {}
        }
    }.onAppear { talk.shelf.sync() }
  }
}

// MARK: settings
struct Settings: View {
  @Environment(Talk.self) private var talk
  @Environment(\.dismiss) private var dismiss
  @AppStorage("auto") private var auto = true
  @AppStorage("natural") private var natural = false
  @State private var rate = Double(Mouth.rate)
  @State private var sure = false
  private struct May: Identifiable { let id: String, state: String }
  private var may: [May] {
    func s(_ yes: Bool, _ open: Bool) -> String { yes ? "מאושר" : open ? "אבקש כשיהיה צורך" : "לא מאושר" }
    let c = CNContactStore.authorizationStatus(for: .contacts)
    let e = EKEventStore.authorizationStatus(for: .event)
    let r = EKEventStore.authorizationStatus(for: .reminder)
    let l = CLLocationManager().authorizationStatus
    let a = AlarmManager.shared.authorizationState
    return [
      .init(id: "מיקרופון", state: s(Ears.may, !Ears.asked)), .init(id: "אנשי קשר", state: s(c == .authorized || c == .limited, c == .notDetermined)),
      .init(id: "יומן", state: s(e == .fullAccess, e == .notDetermined)), .init(id: "תזכורות", state: s(r == .fullAccess, r == .notDetermined)),
      .init(id: "מיקום", state: s(l == .authorizedWhenInUse || l == .authorizedAlways, l == .notDetermined)),
      .init(id: "שעון וטיימרים", state: s(a == .authorized, a == .notDetermined)),
    ]
  }
  private var spent: String {
    let s = me.month
    return s < 1 ? "" : " החודש דיברתי \(s < 90 ? "\(Int(s)) שניות" : "\(Int((s / 60).rounded())) דקות")."
  }
  private var me: Me { .shared }
  private func count(_ n: Int) -> String { n == 0 ? "" : String(n) }
  private var farewell: String {
    me.known && !me.owner && me.devices.count < 2
      ? "לנתק את האייפון הזה? זה המכשיר היחיד בחיבור הזה, ולכן גם ההנחיות, הזיכרון וההיסטוריה יימחקו."
      : "לנתק את האייפון הזה? כדי לחזור צריך להתחבר שוב."
  }
  var body: some View {
    @Bindable var talk = talk
    NavigationStack {
      Leaf(title: "הגדרות") {
        Panel(title: "הקול שלי") {
          VStack(alignment: .leading, spacing: 14) {
            Picker("מתי לענות בקול", selection: $talk.voice) { ForEach(VoiceMode.allCases) { Text($0.word).tag($0) } }.pickerStyle(.segmented)
            Text(
              talk.voice == .off
                ? "עונה רק בכתב." : talk.voice == .always ? "עונה בקול ובכתב, גם מהרמקול." : "עונה בקול רק כשיש אוזניות או רכב. בלעדיהם, בכתב."
            ).font(.plex(15.5)).foregroundStyle(Paint.dim)
            HStack(spacing: 12) {
              Text("מהירות").font(.plex(17))
              Slider(value: $rate, in: 0.42...0.66) {
                if !$0 {
                  Mouth.rate = Float(rate)
                  Me.shared.prefer()
                  talk.mouth.hush()
                  talk.replay("זה הקצב שלי.")
                }
              }.accessibilityLabel("מהירות הדיבור")
            }
          }.padding(.vertical, 15)
          if me.owner {
            Rule()
            Choice(name: "הקול של האייפון", more: "חינם, נוצר באייפון עצמו.", on: !natural) {
              natural = false
              Me.shared.prefer()
              talk.mouth.hush()
              talk.replay("ככה אני נשמע.")
            }
            Rule()
            Choice(
              name: "קול טבעי, כמו במק", more: "קול שנוצר בבינה מלאכותית של OpenAI. משלמים לפי שימוש, בערך שניים וחצי סנט לדקת דיבור." + spent,
              on: natural
            ) {
              natural = true
              Me.shared.prefer()
              talk.mouth.hush()
              talk.replay("ככה אני נשמע.")
            }
          }
        }
        Panel(title: "בכל המכשירים") {
          NavigationLink {
            Lines(rule: true)
          } label: {
            Line(name: "הנחיות", value: count(me.rules.count))
          }
          Rule()
          NavigationLink {
            Lines(rule: false)
          } label: {
            Line(name: "זיכרון", value: count(me.notes.count))
          }
          Rule()
          NavigationLink {
            Devices()
          } label: {
            Line(name: me.owner ? "מכשירים והוספת מכשיר" : "מכשירים", value: count(me.devices.count))
          }
        }
        Panel(title: "איך מעירים אותי") {
          NavigationLink {
            ScrollView { Teach(first: false) { dismiss() }.padding(.top, 16) }.background(Color(red: 0.085, green: 0.066, blue: 0.070))
          } label: {
            Line(name: "היי קלודי")
          }
          Rule()
          Toggle(isOn: $auto) { Text("להקשיב מיד כשפותחים אותי").font(.plex(17)) }.tint(Paint.coral).frame(minHeight: 54)
        }
        Panel {
          NavigationLink {
            Examples()
          } label: {
            Line(name: "מה אפשר לבקש")
          }
        }
        Panel(title: "הרשאות") {
          ForEach(Array(may.enumerated()), id: \.element.id) { i, m in
            if i > 0 { Rule() }
            Button {
              Task { await Acts.shared.go(UIApplication.openSettingsURLString) }
            } label: {
              Line(name: m.id, value: m.state)
            }.accessibilityHint("נפתח בהגדרות האייפון")
          }
        }
        Panel(title: "החיבור") {
          Line(name: "מחובר לחשבון", icon: "checkmark")
          Rule()
          Button {
            sure = true
          } label: {
            Line(name: "ניתוק האייפון הזה", icon: "", tone: Paint.rose)
          }
        }
        Panel {
          NavigationLink {
            Statement()
          } label: {
            Line(name: "הצהרת נגישות")
          }
          Rule()
          NavigationLink {
            Licence()
          } label: {
            Line(name: "רישיון הגופן")
          }
          Rule()
          Line(
            name: "גרסה",
            value:
              "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))",
            icon: "")
        }
      }.buttonStyle(.plain).toolbar { Closing(dismiss: dismiss) }.task {
        await Me.shared.load()
        rate = Double(Mouth.rate)
      }.onChange(of: me.rev) { rate = Double(Mouth.rate) }
        .confirmationDialog(farewell, isPresented: $sure, titleVisibility: .visible) {
          Button("ניתוק", role: .destructive) {
            dismiss()
            Task { await Me.shared.leave() }
          }
          Button("ביטול", role: .cancel) {}
        }
    }
  }
}

private struct Examples: View {
  @Environment(Talk.self) private var talk
  private let all: [(String, [String])] = [
    ("זמן", ["טיימר ל-10 דקות", "תעיר אותי מחר בשש וחצי", "כמה זמן נשאר עד שבת"]),
    ("יומן ותזכורות", ["מה ביומן מחר", "תקבע פגישה ביום ראשון בעשר", "תזכיר לי בערב להוציא את הכביסה", "אילו תזכורות פתוחות"]),
    ("אנשים", ["תתקשר לאמא", "תכתוב הודעה לאבא שאני מאחר", "מה המספר של הגן"]),
    ("מידע", ["מזג האוויר לשבוע הקרוב", "מתי נכנסת שבת", "כמה זה 340 דולר בשקלים"]),
    ("בדרך", ["תנווט לכותל", "איפה אני עכשיו"]),
    ("האייפון", ["תדליק פנס", "תגביר את הבהירות", "תרשום פתק"]),
    ("הנחיות וזיכרון", ["מעכשיו לענות לי במשפט אחד", "תזכור שהגן נסגר בארבע"]),
    ("המק", ["מה פתוח עכשיו במק", "תפתח במק את התיקייה הורדות"]),
  ]
  var body: some View {
    Leaf(title: "מה אפשר לבקש") {
      Text("מדברים רגיל, בלי נוסח קבוע. הנה כמה דוגמאות.").font(.plex(17)).foregroundStyle(Paint.dim)
      ForEach(all.filter { $0.0 != "המק" || Me.shared.mac }, id: \.0) { g in
        Panel(title: g.0) {
          ForEach(Array(g.1.enumerated()), id: \.offset) { i, s in
            if i > 0 { Rule() }
            Text(s).font(.plex(17)).frame(minHeight: 48)
          }
        }
      }
      Text("סגירת אפליקציות אחרות, מצב טיסה, ‏Wi-Fi ונעילת המכשיר: אפל לא מאפשרת את זה לאפליקציות.").font(.plex(15.5)).foregroundStyle(Paint.dim)
        .lineSpacing(3)
    }
  }
}

/// Who answers about accessibility: the name and phone in Config.xcconfig, or the project's page when they are empty.
private enum Contact {
  static let name = Setup.value("ClaudiContactName"), phone = Setup.value("ClaudiContactPhone"),
    project = "https://github.com/neriyabudraham/claudi/issues"
  static var digits: String { phone.filter(\.isNumber) }
  static var abroad: String { digits.hasPrefix("0") ? "972" + digits.dropFirst() : digits }
}
private struct Statement: View {
  private func part(_ t: String, _ l: [String]) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(t).font(.plex(19, .semibold)).accessibilityAddTraits(.isHeader)
      ForEach(l, id: \.self) { Text($0).font(.plex(16.5)).foregroundStyle(Paint.ink.opacity(0.9)).lineSpacing(4) }
    }
  }
  var body: some View {
    Leaf(title: "הצהרת נגישות") {
      part("רמת הנגישות", ["קלודי לאייפון נבנה לפי הנחיות WCAG 2.1 ברמה AA ולפי התקן הישראלי ת״י 5568. ההצהרה עודכנה ב-24 בדצמבר 2026."])
      part(
        "מה נעשה",
        [
          "כל מה שאומרים בקול אפשר גם לכתוב, וכל תשובה מופיעה גם בטקסט.",
          "לכל כפתור יש שם שהקראת המסך (VoiceOver) קוראת, והתשובות מוקראות כשהיא פעילה.", "גודל הטקסט משתנה לפי ההגדרה באייפון.",
          "כשהפחתת תנועה פעילה, אין סיבוב ואין קפיצות.", "צבעי הטקסט עומדים ביחס הניגודיות הנדרש, ושום מצב לא מסומן בצבע בלבד.",
          "לחיבור מכשיר חדש יש גם קישור, לא רק קוד לסריקה.",
        ])
      part(
        "מה עוד לא מלא",
        [
          "מפה שמופיעה בכרטיס של מקום אינה מתוארת במילים. שם המקום והכתובת כתובים לידה.",
          "התמלול בעברית מתאים פחות לדיבור לא ברור. במקרה כזה אפשר לכתוב.",
        ])
      part(
        "פניות בנושא נגישות",
        [Contact.name.isEmpty ? "נתקלת בקושי? אפשר לכתוב בעמוד הפרויקט, ונשמח לתקן." : "נתקלת בקושי? רכז הנגישות הוא \(Contact.name), ונשמח לתקן."])
      if Contact.phone.isEmpty {
        Button("עמוד הפרויקט") { Task { await Acts.shared.go(Contact.project) } }.buttonStyle(Pill(strong: true))
      } else {
        HStack {
          Button("טלפון") { Task { await Acts.shared.go("tel:" + Contact.digits) } }.buttonStyle(Pill(strong: true))
          Button("וואטסאפ") { Task { await Acts.shared.go("https://wa.me/" + Contact.abroad) } }.buttonStyle(Pill())
        }
        Text(verbatim: Contact.phone).font(.plex(16.5)).foregroundStyle(Paint.dim).textSelection(.enabled)
      }
    }
  }
}
private struct Licence: View {
  private let text = Bundle.main.url(forResource: "OFL", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
  var body: some View {
    Leaf(title: "רישיון הגופן") {
      Text("הגופן הוא IBM Plex Sans Hebrew של IBM, ברישיון SIL Open Font License.").font(.plex(16.5))
      Text(verbatim: text).font(.system(size: 13)).foregroundStyle(Paint.dim).environment(\.layoutDirection, .leftToRight)
    }
  }
}
