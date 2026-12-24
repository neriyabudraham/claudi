import AVFoundation
// Acts: what Claudi does on the phone itself, and what he can look up in it. A permission is asked for only when it is first needed.
import AlarmKit
import Contacts
import CoreLocation
import EventKit
import MapKit
import MediaPlayer
import MessageUI
import SwiftUI

struct Outcome { var cards: [Card] = [], got: [String] = [], trouble: String?, left = false }  // left: another app was opened

@MainActor final class Acts: NSObject {
  static let shared = Acts()
  private let store = EKEventStore(), people = CNContactStore()
  private var ids: [String: String] = [:], counter = 0
  weak var talk: Talk?

  func run(_ steps: [[String: Any]]) async -> Outcome {
    var o = Outcome()
    for s in steps {
      if Task.isCancelled { break }
      do { try await one(s, &o) } catch is CancellationError { break } catch {
        o.trouble = error.localizedDescription
        o.got.append("\(s["a"] as? String ?? ""): לא הצליח, \(error.localizedDescription)")
      }
    }
    return o
  }
  private func one(_ s: [String: Any], _ o: inout Outcome) async throws {
    func t(_ k: String) -> String { (s[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    func n(_ k: String) -> Double? { (s[k] as? NSNumber)?.doubleValue ?? Double(t(k)) }
    func done(_ icon: String, _ text: String) { o.cards.append(Card(.done(icon, text))) }
    switch t("a") {
    case "reminder":
      try await may(.reminder)
      let r = EKReminder(eventStore: store)
      r.title = t("title")
      r.calendar = store.defaultCalendarForNewReminders()
      if !t("notes").isEmpty { r.notes = t("notes") }
      if let d = when(t("at")) {
        r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: d)
        r.addAlarm(EKAlarm(absoluteDate: d))
      }
      guard r.calendar != nil else { throw Oops("אין רשימת תזכורות בטלפון") }
      try store.save(r, commit: true)
      o.cards.append(Card(.reminders([item(r)], title: "תזכורת נשמרה")))
    case "event":
      try await may(.event)
      guard let from = when(t("start")) else { throw Oops("חסרה שעה לאירוע") }
      let e = EKEvent(eventStore: store)
      e.title = t("title")
      e.startDate = from
      e.endDate = when(t("end")) ?? from.addingTimeInterval(3600)
      if !t("place").isEmpty { e.location = t("place") }
      if !t("notes").isEmpty { e.notes = t("notes") }
      e.calendar = store.defaultCalendarForNewEvents
      guard e.calendar != nil else { throw Oops("אין יומן שאפשר לכתוב בו") }
      e.addAlarm(EKAlarm(relativeOffset: -900))
      try store.save(e, span: .thisEvent, commit: true)
      o.cards.append(Card(.events([item(e)], title: "נקבע ביומן")))
    case "alarm":
      let p = t("time").split(separator: ":").compactMap { Int($0) }
      guard p.count == 2 else { throw Oops("חסרה שעה") }
      let id = try await Clock.alarm(p[0], p[1], t("name"))
      o.cards.append(Card(.alarm(id, t("time"), t("name"))))
    case "timer":
      guard let sec = n("seconds"), sec > 0 else { throw Oops("חסר זמן לטיימר") }
      let id = try await Clock.timer(sec, t("name"))
      o.cards.append(Card(.timer(id, t("name"), Date().addingTimeInterval(sec), sec)))
    case "write": o.cards.append(Card(.note(t("title"), t("text"))))
    case "call":
      let num = t("number").filter { $0.isNumber || $0 == "+" || $0 == "*" || $0 == "#" }
      guard !num.isEmpty else { throw Oops("אין מספר לחיוג") }
      o.cards.append(Card(.person(t("name"), [num])))
      o.left = await go("tel:\(num)")
      if !o.left { throw Oops("אי אפשר לחייג מהמכשיר הזה") }
    case "sms":
      o.cards.append(Card(.message("הודעה", t("name"), t("text"), "sms:\(digits(t("number")))")))
      if MFMessageComposeViewController.canSendText() {
        compose(sms: digits(t("number")), t("text"))
      } else {
        throw Oops("אי אפשר לשלוח הודעות מהמכשיר הזה")
      }
    case "whatsapp":
      let u = "whatsapp://send?" + query([("phone", digits(t("number")).replacingOccurrences(of: "+", with: "")), ("text", t("text"))])
      o.cards.append(Card(.message("וואטסאפ", t("name"), t("text"), u)))
      o.left = await go(u)
      if !o.left { throw Oops("וואטסאפ לא מותקן בטלפון") }
    case "mail":
      o.cards.append(Card(.message("מייל", t("to"), [t("subject"), t("text")].filter { !$0.isEmpty }.joined(separator: "\n"), t("url"))))
      if MFMailComposeViewController.canSendMail() {
        compose(mail: t("to"), t("subject"), t("text"))
      } else {
        o.left = await go(t("url"))
        if !o.left { throw Oops("אין בטלפון חשבון מייל מוגדר") }
      }
    case "navigate":
      o.left = await go(t("url"))
      if !o.left {
        let u = "http://maps.apple.com/?" + query([("daddr", t("to"))])
        o.left = await go(u)
      }
      if !o.left { throw Oops("לא נפתחה אפליקציית ניווט") }
      done("location.fill", "ניווט: \(t("to"))")
    case "search", "open", "run", "app":
      let name = t("name").isEmpty ? t("q").isEmpty ? URL(string: t("url"))?.host() ?? "" : t("q") : t("name")
      guard !t("url").isEmpty else { throw Oops("אין לי דרך לפתוח את \(name)") }
      o.left = await go(t("url"))
      if !o.left { throw Oops("\(name.isEmpty ? "זה" : name) לא נפתח. ייתכן שהאפליקציה לא מותקנת") }
      done(t("a") == "search" ? "magnifyingglass" : "arrow.up.forward.app", name)
    case "music":
      try await music(t("do"))
      done(
        ["pause": "pause.fill", "next": "forward.end.fill", "previous": "backward.end.fill"][t("do")] ?? "play.fill",
        ["pause": "המוזיקה נעצרה", "next": "השיר הבא", "previous": "השיר הקודם"][t("do")] ?? "המוזיקה פועלת")
    case "light":
      let on = (s["on"] as? Bool) ?? true
      try torch(on)
      done(on ? "flashlight.on.fill" : "flashlight.off.fill", on ? "הפנס דולק" : "הפנס כבוי")
    case "volume":
      let v = min(1, max(0, n("n") ?? 0.5))
      Loud.set(Float(v))
      done("speaker.wave.2.fill", "עוצמה \(Int(v * 100))%")
    case "brightness":
      let v = min(1, max(0, n("n") ?? 0.5))
      bright(CGFloat(v))
      done("sun.max.fill", "בהירות \(Int(v * 100))%")
    case "copy":
      UIPasteboard.general.string = t("text")
      done("doc.on.doc", "הועתק")
    case "card": o.cards.append(Card(.table(t("title"), t("text"), (s["rows"] as? [[Any]] ?? []).map { $0.map { "\($0)" } })))
    case "place":
      var at: CLLocationCoordinate2D?
      if let a = n("lat"), let b = n("lon") {
        at = .init(latitude: a, longitude: b)
      } else {
        let q = MKLocalSearch.Request()
        q.naturalLanguageQuery = t("name") + " " + t("address")
        at = try? await MKLocalSearch(request: q).start().mapItems.first?.location.coordinate
      }
      o.cards.append(Card(.place(t("name"), t("address"), at)))
    case "event_move":
      let e = try event(t("id"))
      guard let from = when(t("start")) else { throw Oops("חסרה שעה") }
      let len = e.endDate.timeIntervalSince(e.startDate)
      e.startDate = from
      e.endDate = when(t("end")) ?? from.addingTimeInterval(len)
      try store.save(e, span: .thisEvent, commit: true)
      o.cards.append(Card(.events([item(e)], title: "האירוע עבר")))
    case "event_delete":
      let e = try event(t("id"))
      let title = e.title ?? "האירוע"
      guard await talk?.approve("למחוק מהיומן את «\(title)»?", yes: "למחוק") == true else {
        done("xmark", "לא נמחק")
        o.got.append("event_delete: הוא ביקש לא למחוק")
        return
      }
      try store.remove(e, span: .thisEvent, commit: true)
      done("trash", "«\(title)» נמחק מהיומן")
    case "reminder_done":
      let r = try reminder(t("id"))
      r.isCompleted = true
      try store.save(r, commit: true)
      done("checkmark.circle.fill", "«\(r.title ?? "")» סומנה כבוצעה")
    case "reminder_move":
      let r = try reminder(t("id"))
      guard let d = when(t("at")) else { throw Oops("חסרה שעה") }
      r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: d)
      (r.alarms ?? []).forEach(r.removeAlarm)
      r.addAlarm(EKAlarm(absoluteDate: d))
      try store.save(r, commit: true)
      o.cards.append(Card(.reminders([item(r)], title: "התזכורת עברה")))
    case "reminder_delete":
      let r = try reminder(t("id"))
      let title = r.title ?? ""
      try store.remove(r, commit: true)
      done("trash", "«\(title)» נמחקה")
    case "alarm_off":
      guard let u = UUID(uuidString: ids[t("id")] ?? t("id")) else { throw Oops("השעון לא נמצא") }
      Clock.off(u)
      done("alarm", "השעון בוטל")

    // looks: what the mind needs to know before it can answer
    case "contact":
      try await mayPeople()
      let f = Book.shared.find(t("name"))
      if f.isEmpty {
        o.got.append("contact \(t("name")): לא נמצא באנשי הקשר")
      } else {
        o.got.append("contact \(t("name")): " + f.prefix(12).map { "\($0.name) \($0.phones.joined(separator: " / "))" }.joined(separator: "; "))
      }
    case "events":
      try await may(.event)
      let a = when(t("from")) ?? Calendar.current.startOfDay(for: Date())
      let b = when(t("to")) ?? a.addingTimeInterval(86_400)
      let all = store.events(matching: store.predicateForEvents(withStart: a, end: max(b, a.addingTimeInterval(60)), calendars: nil)).sorted {
        $0.startDate < $1.startDate
      }.prefix(40).map(item)
      o.cards.append(Card(.events(Array(all), title: "היומן")))
      o.got.append(
        "events: "
          + (all.isEmpty
            ? "אין אירועים בטווח הזה"
            : all.map {
              "id \($0.id), \($0.allDay ? "כל היום " + Self.day.string(from: $0.start) : Self.stamp.string(from: $0.start) + " עד " + Self.stamp.string(from: $0.end)), \($0.title)\($0.place.isEmpty ? "" : ", ב" + $0.place)"
            }.joined(separator: "; ")))
    case "reminders":
      try await may(.reminder)
      let all = await openReminders()
      o.cards.append(Card(.reminders(Array(all.prefix(20)), title: "תזכורות")))
      o.got.append(
        "reminders: "
          + (all.isEmpty
            ? "אין תזכורות פתוחות"
            : all.prefix(40).map { "id \($0.id), \($0.title)\($0.at.map { ", " + Self.stamp.string(from: $0) } ?? "")" }.joined(separator: "; ")))
    case "where":
      if let h = try await Place.shared.now() {
        o.got.append("where: \(h["place"] ?? ""), \(h["lat"] ?? ""),\(h["lon"] ?? "")")
      } else {
        o.got.append("where: אין הרשאת מיקום")
      }
    case "clipboard": o.got.append("clipboard: " + String((UIPasteboard.general.string ?? "ריק").prefix(6000)))
    case "battery":
      UIDevice.current.isBatteryMonitoringEnabled = true
      let l = UIDevice.current.batteryLevel
      o.got.append("battery: " + (l < 0 ? "לא ידוע" : "\(Int((l * 100).rounded()))%\(UIDevice.current.batteryState == .charging ? ", בטעינה" : "")"))
    case "alarms":
      let all = Clock.all()
      o.got.append(
        "alarms: "
          + (all.isEmpty
            ? "אין שעונים או טיימרים שקלודי הפעיל" : all.map { a in "id \(short("a", a.id.uuidString)), \(a.text)" }.joined(separator: "; ")))
    case "choose":
      let of = s["of"] as? [String] ?? []
      o.got.append("choose \(t("q")): " + (await talk?.choose(t("q"), of) ?? "לא בחר"))
    default: throw Oops("את זה אני עוד לא יודע לעשות באייפון")
    }
  }

  // MARK: calendar and reminders
  static let stamp: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HH:mm"
    return f
  }()
  static let day: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return f
  }()
  private func when(_ s: String) -> Date? {
    s.isEmpty
      ? nil : Self.stamp.date(from: String(s.replacingOccurrences(of: "T", with: " ").prefix(16))) ?? Self.day.date(from: String(s.prefix(10)))
  }
  private func short(_ kind: String, _ long: String) -> String {
    if let k = ids.first(where: { $0.value == long })?.key { return k }
    counter += 1
    ids["\(kind)\(counter)"] = long
    return "\(kind)\(counter)"
  }
  private func may(_ t: EKEntityType) async throws {
    let ok =
      EKEventStore.authorizationStatus(for: t) == .fullAccess
      ? true : try await t == .event ? store.requestFullAccessToEvents() : store.requestFullAccessToReminders()
    if !ok { throw Oops(t == .event ? "אין לי גישה ליומן. מאשרים בהגדרות, תחת קלודי" : "אין לי גישה לתזכורות. מאשרים בהגדרות, תחת קלודי") }
  }
  private func event(_ id: String) throws -> EKEvent {
    guard let e = store.event(withIdentifier: ids[id] ?? id) else { throw Oops("האירוע לא נמצא") }
    return e
  }
  private func reminder(_ id: String) throws -> EKReminder {
    guard let r = store.calendarItem(withIdentifier: ids[id] ?? id) as? EKReminder else { throw Oops("התזכורת לא נמצאה") }
    return r
  }
  private func item(_ e: EKEvent) -> EventItem {
    EventItem(
      id: short("e", e.eventIdentifier ?? UUID().uuidString), title: e.title ?? "", place: e.location ?? "", start: e.startDate, end: e.endDate,
      allDay: e.isAllDay, tint: e.calendar?.cgColor.map { Color(cgColor: $0) } ?? Paint.coral)
  }
  private func item(_ r: EKReminder) -> ReminderItem {
    ReminderItem(
      id: short("r", r.calendarItemIdentifier), title: r.title ?? "", at: r.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
      done: r.isCompleted)
  }
  private func openReminders() async -> [ReminderItem] {
    let all: [EKReminder] = await withCheckedContinuation { k in
      store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)) {
        k.resume(returning: $0 ?? [])
      }
    }
    return all.map(item).sorted { ($0.at ?? .distantFuture) < ($1.at ?? .distantFuture) }
  }
  func tick(_ id: String, _ on: Bool) {
    guard let r = try? reminder(id) else { return }
    r.isCompleted = on
    try? store.save(r, commit: true)
  }

  // MARK: people
  func mayPeople() async throws {
    let s = CNContactStore.authorizationStatus(for: .contacts)
    let ok = s == .authorized || s == .limited ? true : (try? await people.requestAccess(for: .contacts)) == true
    if !ok { throw Oops("אין לי גישה לאנשי הקשר. מאשרים בהגדרות, תחת קלודי") }
    await Book.shared.load(people)
  }
  /// Who the sentence may be about, sent along with it so that no second question is needed. Only when he asks to reach someone.
  func guess(_ s: String) async -> String {
    let st = CNContactStore.authorizationStatus(for: .contacts)
    guard st == .authorized || st == .limited,
      s.range(of: "תקשר|חייג|טלפן|שלח|כתוב|הודעה|וואטסאפ|ווטסאפ|סמס|מייל|מספר|טלפון|קשר|תגיד ל|תודיע", options: .regularExpression) != nil
    else { return "" }
    await Book.shared.load(people)
    return Book.shared.about(s).prefix(12).map { "\($0.name) \($0.phones.prefix(2).joined(separator: " "))" }.joined(separator: "; ")
  }

  // MARK: the phone itself
  private func digits(_ s: String) -> String { s.filter { $0.isNumber || $0 == "+" } }
  private func query(_ q: [(String, String)]) -> String {
    var c = URLComponents()
    c.queryItems = q.filter { !$0.1.isEmpty }.map { .init(name: $0.0, value: $0.1) }
    return (c.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
  }
  func go(_ s: String) async -> Bool {
    guard let u = URL(string: s) ?? URL(string: s.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? "") else { return false }
    return await UIApplication.shared.open(u)
  }
  func torch(_ on: Bool) throws {
    guard let d = AVCaptureDevice.default(for: .video), d.hasTorch else { throw Oops("אין פנס במכשיר הזה") }
    try d.lockForConfiguration()
    d.torchMode = on ? .on : .off
    d.unlockForConfiguration()
  }
  private var screen: UIScreen? { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first }
  func bright(_ v: CGFloat) { screen?.brightness = v }
  func brighter(_ by: CGFloat) -> Int {
    let v = min(1, max(0.05, (screen?.brightness ?? 0.5) + by))
    bright(v)
    return Int(v * 100)
  }
  private func music(_ what: String) async throws {
    if what == "pause" {
      Talk.shared.keepQuiet = true
      if MPMediaLibrary.authorizationStatus() == .authorized { MPMusicPlayerController.systemMusicPlayer.pause() }
      return
    }  // everything stopped when he began to listen; it simply stays that way
    if what == "play", Talk.shared.hadMusic { return }  // what played before goes on by itself
    guard await MPMediaLibrary.requestAuthorization() == .authorized else { throw Oops("אין לי גישה לאפליקציית המוזיקה") }
    let p = MPMusicPlayerController.systemMusicPlayer
    switch what {
    case "next": p.skipToNextItem()
    case "previous": p.skipToPreviousItem()
    default: p.play()
    }
  }
  private func compose(sms to: String, _ text: String) {
    let c = MFMessageComposeViewController()
    c.recipients = [to]
    c.body = text
    c.messageComposeDelegate = self
    UIApplication.shared.front?.present(c, animated: true)
  }
  private func compose(mail to: String, _ subject: String, _ text: String) {
    let c = MFMailComposeViewController()
    c.setToRecipients(to.isEmpty ? [] : [to])
    c.setSubject(subject)
    c.setMessageBody(text, isHTML: false)
    c.mailComposeDelegate = self
    UIApplication.shared.front?.present(c, animated: true)
  }
}
extension Acts: @preconcurrency MFMessageComposeViewControllerDelegate, @preconcurrency MFMailComposeViewControllerDelegate {
  func messageComposeViewController(_ c: MFMessageComposeViewController, didFinishWith r: MessageComposeResult) { c.dismiss(animated: true) }
  func mailComposeController(_ c: MFMailComposeViewController, didFinishWith r: MFMailComposeResult, error: Error?) { c.dismiss(animated: true) }
}

/// His contacts, read once and matched the way names are spoken.
@MainActor final class Book {
  static let shared = Book()
  struct Person { let name: String, words: Set<String>, phones: [String] }
  private var all: [Person] = [], at = Date.distantPast
  func load(_ s: CNContactStore) async {
    guard Date().timeIntervalSince(at) > 600 else { return }
    at = Date()
    all = await Task.detached(priority: .userInitiated) {
      var out: [Person] = []
      let r = CNContactFetchRequest(
        keysToFetch: [
          CNContactGivenNameKey, CNContactFamilyNameKey, CNContactMiddleNameKey, CNContactNicknameKey, CNContactOrganizationNameKey,
          CNContactPhoneNumbersKey,
        ] as [CNKeyDescriptor])
      try? s.enumerateContacts(with: r) { c, _ in
        let n = [c.givenName, c.middleName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
        let name = n.isEmpty ? c.organizationName : n
        guard !name.isEmpty, !c.phoneNumbers.isEmpty else { return }
        out.append(
          Person(
            name: name,
            words: Set(
              Quick.norm([name, c.nickname, c.organizationName].joined(separator: " ")).split(separator: " ").map(String.init).filter { $0.count > 1 }
            ), phones: c.phoneNumbers.map { $0.value.stringValue.filter { $0.isNumber || $0 == "+" } }))
      }
      return out
    }.value
  }
  var names: [String] {
    var s = Set<String>()
    for p in all { for w in p.words where w.count > 2 { s.insert(w) } }
    return Array(s.sorted().prefix(90))
  }
  func find(_ q: String) -> [Person] {
    let w = Quick.norm(q).split(separator: " ").map(String.init)
    guard !w.isEmpty else { return [] }
    var full: [Person] = []
    var part: [Person] = []
    var some: [Person] = []
    for p in all {
      if w.allSatisfy({ p.words.contains($0) }) {
        full.append(p)
      } else if w.allSatisfy({ Self.near($0, p) }) {
        part.append(p)
      } else if w.count > 1, w.contains(where: { p.words.contains($0) }) {
        some.append(p)
      }
    }
    if !full.isEmpty { return full.sorted { $0.words.count < $1.words.count } }
    return part.isEmpty ? some : part
  }
  private static func near(_ x: String, _ p: Person) -> Bool {
    for y in p.words {
      if y.hasPrefix(x) { return true }
      if x.count > 3, y.count > 2, x.hasPrefix(y) { return true }
    }
    return false
  }
  func about(_ s: String) -> [Person] {
    var w = Set<String>()
    for x in Quick.norm(s).split(separator: " ").map(String.init) {
      w.insert(x)
      if x.count > 3, "לבשוהמכ".contains(x.first!) { w.insert(String(x.dropFirst())) }
    }
    var hits: [(p: Person, n: Int)] = []
    for p in all {
      let n = p.words.intersection(w).count
      if n > 0 { hits.append((p, n)) }
    }
    hits.sort { a, b in a.n == b.n ? a.p.words.count < b.p.words.count : a.n > b.n }
    return hits.map { $0.p }
  }
}

/// Alarms and timers, the system's own: they ring through silent mode and show on the lock screen.
@MainActor enum Clock {
  private static var names: [String: String] {
    get { UserDefaults.standard.dictionary(forKey: "clock") as? [String: String] ?? [:] }
    set { UserDefaults.standard.set(newValue, forKey: "clock") }
  }
  private static func may() async throws {
    let m = AlarmManager.shared
    let s = m.authorizationState == .notDetermined ? try await m.requestAuthorization() : m.authorizationState
    if s != .authorized { throw Oops("אין לי הרשאה לשעון. מאשרים בהגדרות, תחת קלודי") }
  }
  private static let stop = AlarmButton(text: "עצירה", textColor: .white, systemImageName: "stop.fill")
  private static func say(_ s: String) -> LocalizedStringResource { LocalizedStringResource(stringLiteral: s) }
  static func timer(_ seconds: Double, _ name: String) async throws -> UUID {
    try await may()
    let id = UUID()
    let title = name.isEmpty ? "טיימר" : name
    let look = AlarmPresentation(
      alert: .init(
        title: say(name.isEmpty ? "הזמן עבר" : name), stopButton: stop,
        secondaryButton: .init(text: "שוב", textColor: .white, systemImageName: "repeat"), secondaryButtonBehavior: .countdown),
      countdown: .init(title: say(title), pauseButton: .init(text: "השהיה", textColor: .white, systemImageName: "pause.fill")),
      paused: .init(title: say(title), resumeButton: .init(text: "המשך", textColor: .white, systemImageName: "play.fill")))
    _ = try await AlarmManager.shared.schedule(
      id: id,
      configuration: .timer(
        duration: seconds, attributes: AlarmAttributes(presentation: look, metadata: ClaudiAlarm(name: title, timer: true), tintColor: Paint.coral)))
    names[id.uuidString] = "טיימר \(name) עד \(Acts.stamp.string(from: Date().addingTimeInterval(seconds)))"
    return id
  }
  static func alarm(_ h: Int, _ m: Int, _ name: String) async throws -> UUID {
    try await may()
    let id = UUID()
    let title = name.isEmpty ? "שעון מעורר" : name
    let look = AlarmPresentation(
      alert: .init(
        title: say(title), stopButton: stop, secondaryButton: .init(text: "נודניק", textColor: .white, systemImageName: "zzz"),
        secondaryButtonBehavior: .countdown), countdown: .init(title: say(title)), paused: nil)
    _ = try await AlarmManager.shared.schedule(
      id: id,
      configuration: .init(
        countdownDuration: .init(preAlert: nil, postAlert: 540), schedule: .relative(.init(time: .init(hour: h, minute: m), repeats: .never)),
        attributes: AlarmAttributes(presentation: look, metadata: ClaudiAlarm(name: title, timer: false), tintColor: Paint.coral)))
    names[id.uuidString] = "שעון מעורר \(name) ל-\(String(format: "%02d:%02d", h, m))"
    return id
  }
  static func off(_ id: UUID) {
    try? AlarmManager.shared.cancel(id: id)
    try? AlarmManager.shared.stop(id: id)
    names[id.uuidString] = nil
  }
  static func all() -> [(id: UUID, text: String)] {
    let live = (try? AlarmManager.shared.alarms) ?? []
    return live.map { ($0.id, names[$0.id.uuidString] ?? "שעון") }
  }
}

/// Where he is, kept for a few minutes so that a question about the weather does not wait for the satellites.
@MainActor final class Place: NSObject, CLLocationManagerDelegate {
  static let shared = Place()
  private let m = CLLocationManager()
  private var last: (Date, [String: Any])?, waits: [CheckedContinuation<CLLocation?, Never>] = []
  override init() {
    super.init()
    m.delegate = self
    m.desiredAccuracy = kCLLocationAccuracyHundredMeters
  }
  static func cached() async -> [String: Any]? {
    let p = shared
    if let l = p.last, Date().timeIntervalSince(l.0) < 1800 { return l.1 }
    return nil
  }
  static func refresh() {
    let p = shared
    guard p.ok, p.last.map({ Date().timeIntervalSince($0.0) > 300 }) ?? true else { return }
    Task { _ = try? await p.now() }
  }
  private var ok: Bool { m.authorizationStatus == .authorizedWhenInUse || m.authorizationStatus == .authorizedAlways }
  func now() async throws -> [String: Any]? {
    if m.authorizationStatus == .denied || m.authorizationStatus == .restricted { return nil }
    let l: CLLocation? = await withCheckedContinuation { k in
      waits.append(k)
      if waits.count == 1 { if ok { m.requestLocation() } else { m.requestWhenInUseAuthorization() } }
    }
    guard let l else { return last?.1 }
    let p = try? await CLGeocoder().reverseGeocodeLocation(l, preferredLocale: Locale(identifier: "he_IL")).first
    let h: [String: Any] = [
      "place": String([p?.thoroughfare, p?.locality ?? p?.administrativeArea].compactMap { $0 }.joined(separator: ", ").prefix(60)),
      "lat": (l.coordinate.latitude * 10000).rounded() / 10000, "lon": (l.coordinate.longitude * 10000).rounded() / 10000,
      "tz": TimeZone.current.identifier,
    ]
    last = (Date(), h)
    return h
  }
  private func give(_ l: CLLocation?) {
    let w = waits
    waits = []
    w.forEach { $0.resume(returning: l) }
  }
  nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
    Task { @MainActor in
      guard !waits.isEmpty else { return }
      if ok { self.m.requestLocation() } else if self.m.authorizationStatus != .notDetermined { give(nil) }
    }
  }
  nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) { Task { @MainActor in give(l.last) } }
  nonisolated func locationManager(_ m: CLLocationManager, didFailWithError e: Error) { Task { @MainActor in give(nil) } }
}

/// The volume can only be moved through the system's own slider.
@MainActor enum Loud {
  private static let v = MPVolumeView(frame: CGRect(x: -300, y: -300, width: 10, height: 10))
  static func set(_ n: Float) {
    if v.superview == nil { UIApplication.shared.front?.view.window?.addSubview(v) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
      (v.subviews.first { $0 is UISlider } as? UISlider)?.setValue(n, animated: false)
      (v.subviews.first { $0 is UISlider } as? UISlider)?.sendActions(for: .touchUpInside)
    }
  }
}
