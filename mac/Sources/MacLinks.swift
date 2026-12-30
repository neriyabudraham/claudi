// MacLinks: the calendar, the reminders and the contacts of this Mac as connected services of their own, each switched on by the user, and what else on it can already do things (shortcuts, signed-in command line tools).
import AppKit
import Contacts
import EventKit

actor MacLinks {
  static let shared = MacLinks()
  static let ids = ["calendar", "reminders", "contacts"]
  static func link(_ id: String) -> Link { Link(id: id, name: id == "calendar" ? "היומן" : id == "reminders" ? "התזכורות" : "אנשי הקשר", kind: .mac) }

  // MARK: the start of the whole hub
  static func start() {  // main thread
    let k = Links.shared
    UserDefaults.standard.register(defaults: ["already": ""])
    k.visit = { u in DispatchQueue.main.async { NSWorkspace.shared.open(u) } }
    k.changed = { DispatchQueue.main.async { Toolbox.now.beat += 1 } }
    k.mac = { try await MacLinks.shared.run($0 + "." + $1, $2) }
    k.macTools = { Self.tools[$0] ?? [] }
    k.extras = { UserDefaults.standard.string(forKey: "already") ?? "" }
    k.load()
    k.warm()
    Task.detached(priority: .utility) {
      let t = already()
      if t != UserDefaults.standard.string(forKey: "already") { UserDefaults.standard.set(t, forKey: "already") }
    }
  }
  /// What this Mac can do without the screen anyway: the names only.
  static func already() -> String {
    let p = Process()
    let o = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
    p.arguments = ["list"]
    p.standardOutput = o
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    var out = ""
    if (try? p.run()) != nil {
      let kill = DispatchWorkItem { p.terminate() }
      DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: kill)
      out = String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      kill.cancel()
    }
    return said(out.split(separator: "\n").map(String.init), Links.hands())
  }
  static func said(_ shortcuts: [String], _ hands: [String]) -> String {
    let s = shortcuts.map { String($0.filter { !$0.isNewline && $0 != "\"" }.prefix(50)).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    var t: [String] = []
    if !s.isEmpty {
      t.append(
        "Their shortcuts on this Mac, run with `shell` as shortcuts run \"<name>\": " + s.prefix(40).joined(separator: ", ")
          + (s.count > 40 ? ", and \(s.count - 40) more in `shortcuts list`" : ""))
    }
    if !hands.isEmpty { t.append("Command line tools here that have a sign-in of theirs, for `shell`: " + hands.joined(separator: ", ")) }
    return t.joined(separator: "\n")
  }

  // MARK: the permission of macOS
  static func allowed(_ id: String) -> Bool {
    switch id {
    case "calendar": EKEventStore.authorizationStatus(for: .event) == .fullAccess
    case "reminders": EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    default: CNContactStore.authorizationStatus(for: .contacts) == .authorized
    }
  }
  static func pane(_ id: String) -> String { id == "calendar" ? "Calendars" : id == "reminders" ? "Reminders" : "Contacts" }
  func ask(_ id: String) async -> Bool {
    if Self.allowed(id) { return true }
    switch id {
    case "calendar": _ = try? await store.requestFullAccessToEvents()
    case "reminders": _ = try? await store.requestFullAccessToReminders()
    default: _ = try? await people.requestAccess(for: .contacts)
    }
    if Self.allowed(id), id != "contacts" { store = EKEventStore() }  // the one from before the permission stays empty
    return Self.allowed(id)
  }
  private var store = EKEventStore()
  private let people = CNContactStore()

  // MARK: what each can do
  private static func tool(
    _ n: String, _ about: String, _ p: [(String, String, String)], need: [String] = [], read: Bool = false, harsh: Bool = false
  ) -> LinkTool {
    var o: [String: Any] = [:]
    for (k, t, d) in p { o[k] = d.isEmpty ? ["type": t] : ["type": t, "description": d] }
    return LinkTool(
      name: n, about: about, schema: json(["type": "object", "properties": o, "required": need] as [String: Any]), read: read, harsh: harsh)
  }
  static let when = "local time, YYYY-MM-DD HH:MM, or only the date"
  static let tools: [String: [LinkTool]] = [
    "calendar": [
      tool(
        "events", "events between two times, from today and a week ahead when nothing is given; find = words of the title, the place or a person",
        [("from", "string", when), ("to", "string", when), ("find", "string", ""), ("calendar", "string", "")], read: true),
      tool(
        "add",
        "a new event of an hour unless end or minutes says otherwise; only a date = the whole day. It is their own calendar, nobody is invited",
        [
          ("title", "string", ""), ("start", "string", when), ("end", "string", when), ("minutes", "integer", ""),
          ("calendar", "string", "the name of the calendar"), ("place", "string", ""), ("notes", "string", ""),
          ("alert", "integer", "minutes before"),
        ], need: ["title", "start"]),
      tool(
        "change",
        "change an event by the id that events gives. A new start alone keeps the length; later=true changes also the ones that repeat after it",
        [
          ("id", "string", ""), ("title", "string", ""), ("start", "string", when), ("end", "string", when), ("place", "string", ""),
          ("notes", "string", ""), ("later", "boolean", ""),
        ], need: ["id"]),
      tool(
        "delete", "delete an event by its id; later=true deletes also the ones that repeat after it",
        [("id", "string", ""), ("later", "boolean", "")], need: ["id"], harsh: true),
    ],
    "reminders": [
      tool(
        "list", "the open reminders; done=true gives the finished ones of the last month",
        [("find", "string", ""), ("list", "string", "the name of the list"), ("done", "boolean", "")], read: true),
      tool(
        "add", "a new reminder; with a time in due the Mac and the iPhone remind then",
        [("title", "string", ""), ("due", "string", when), ("list", "string", ""), ("notes", "string", "")], need: ["title"]),
      tool("done", "mark a reminder as finished by its id; undo=true opens it again", [("id", "string", ""), ("undo", "boolean", "")], need: ["id"]),
    ],
    "contacts": [
      tool(
        "find", "a person by name, nickname, company, phone or e-mail; a part of a name is enough", [("words", "string", "")], need: ["words"],
        read: true)
    ],
  ]

  func run(_ name: String, _ a: [String: Any]) async throws -> LinkOut {
    let id = String(name.prefix { $0 != "." })
    guard Self.allowed(id) else { throw LinkTrouble(.refused, "macOS has not allowed it: the user switches it on in Claudi's settings, Tools") }
    func s(_ k: String) -> String { ((a[k] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    let sure = (a["claudi/confirmed"] as? Bool) == true
    let later = (a["later"] as? Bool) == true
    switch name {
    case "calendar.events": return LinkOut(text: try events(s("from"), s("to"), s("find"), s("calendar")))
    case "calendar.add": return LinkOut(text: try add(a, s))
    case "calendar.change", "calendar.delete":
      let e = try event(s("id"))
      let others = (e.attendees ?? []).filter { !$0.isCurrentUser }.count
      let mine = e.organizer?.isCurrentUser ?? true
      guard e.calendar.allowsContentModifications else { throw LinkTrouble(.no, "this calendar can only be read") }
      if name == "calendar.change", !mine { throw LinkTrouble(.no, "somebody else made this event, only they can change it") }
      if others > 0, !sure {
        return LinkOut(
          text: "",
          ask: (
            "send",
            (name == "calendar.delete" ? "delete " : "change ") + Self.line(e) + ". \(others) more people are in it and their calendars tell them"
          ))
      }
      let span: EKSpan = later ? .futureEvents : .thisEvent
      let was = Self.line(e)
      if name == "calendar.delete" {
        try save { try store.remove(e, span: span, commit: true) }
        return LinkOut(text: "deleted: " + was)
      }
      let long = e.endDate.timeIntervalSince(e.startDate)
      if !s("title").isEmpty { e.title = s("title") }
      if a["place"] != nil { e.location = s("place") }
      if a["notes"] != nil { e.notes = s("notes") }
      if !s("start").isEmpty {
        let t = try Self.time(s("start"))
        e.isAllDay = !t.clock
        e.startDate = t.date
        e.endDate = s("end").isEmpty ? t.date.addingTimeInterval(t.clock ? max(long, 60) : 0) : try Self.time(s("end")).date
      } else if !s("end").isEmpty {
        e.endDate = try Self.time(s("end")).date
      }
      guard e.endDate >= e.startDate else { throw LinkTrouble(.no, "it would end before it starts") }
      try save { try store.save(e, span: span, commit: true) }
      return LinkOut(text: "changed: " + Self.line(e))
    case "reminders.list": return LinkOut(text: await reminders(s("find"), s("list"), (a["done"] as? Bool) == true))
    case "reminders.add":
      let r = EKReminder(eventStore: store)
      r.title = s("title")
      if !s("notes").isEmpty { r.notes = s("notes") }
      guard let c = try pick(.reminder, s("list")) else { throw LinkTrouble(.no, "there is no list to add to") }
      r.calendar = c
      if !s("due").isEmpty {
        let t = try Self.time(s("due"))
        r.dueDateComponents = Calendar.current.dateComponents(t.clock ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: t.date)
        if t.clock { r.addAlarm(EKAlarm(absoluteDate: t.date)) }
      }
      try save { try store.save(r, commit: true) }
      return LinkOut(text: "added: " + Self.line(r))
    case "reminders.done":
      guard let r = store.calendarItem(withIdentifier: s("id")) as? EKReminder else { throw LinkTrouble(.no, "no reminder with this id") }
      r.isCompleted = (a["undo"] as? Bool) != true
      try save { try store.save(r, commit: true) }
      return LinkOut(text: (r.isCompleted ? "finished: " : "open again: ") + Self.line(r))
    case "contacts.find": return LinkOut(text: try find(s("words")))
    default: throw LinkTrouble(.missing)
    }
  }
  private func save(_ f: () throws -> Void) throws {
    do { try f() } catch {
      store.reset()
      throw LinkTrouble(.no, String(error.localizedDescription.prefix(160)))
    }
  }
  /// The calendar or list they named, or the usual one.
  private func pick(_ t: EKEntityType, _ name: String) throws -> EKCalendar? {
    let all = store.calendars(for: t)
    if name.isEmpty { return t == .event ? store.defaultCalendarForNewEvents : store.defaultCalendarForNewReminders() }
    let w = Self.plain(name)
    if let c = all.first(where: { Self.plain($0.title) == w }) ?? all.first(where: { Self.plain($0.title).contains(w) }) { return c }
    throw LinkTrouble(.no, "no such name here. There are: " + all.map(\.title).joined(separator: ", ").prefix(400))
  }

  // MARK: the calendar
  private func events(_ from: String, _ to: String, _ find: String, _ cal: String) throws -> String {
    let c = Calendar.current
    let a = from.isEmpty ? c.startOfDay(for: Date()) : try Self.time(from).date
    var b = c.date(byAdding: .day, value: find.isEmpty ? 7 : 90, to: a)!
    if !to.isEmpty {
      let t = try Self.time(to)
      b = t.clock ? t.date : c.date(byAdding: .day, value: 1, to: t.date)!
    }
    guard b > a else { throw LinkTrouble(.no, "to is before from") }
    let w = Self.plain(find).split(separator: " ").map(String.init)
    let only = cal.isEmpty ? nil : try pick(.event, cal).map { [$0] }
    let all = store.events(matching: store.predicateForEvents(withStart: a, end: min(b, a.addingTimeInterval(4 * 366 * 86400)), calendars: only))
      .filter { e in
        let t = Self.plain([e.title ?? "", e.location ?? "", (e.attendees ?? []).compactMap(\.name).joined(separator: " ")].joined(separator: " "))
        return w.allSatisfy(t.contains)
      }.sorted { $0.startDate < $1.startDate }
    let span = Self.day(a) + " to " + Self.day(b.addingTimeInterval(-1))
    if all.isEmpty { return "no events from \(span)" + (find.isEmpty ? "" : " with these words") }
    return "\(span), \(all.count) events\n" + all.prefix(120).map(Self.line).joined(separator: "\n")
      + (all.count > 120 ? "\nand \(all.count - 120) more: ask for less time" : "")
  }
  private func add(_ a: [String: Any], _ s: (String) -> String) throws -> String {
    let e = EKEvent(eventStore: store)
    let t = try Self.time(s("start"))
    e.title = s("title")
    e.startDate = t.date
    e.isAllDay = !t.clock
    if !s("end").isEmpty {
      let n = try Self.time(s("end"))
      e.endDate = n.date
      if t.clock, !n.clock { throw LinkTrouble(.no, "the end needs an hour too") }
    } else {
      e.endDate = t.clock ? t.date.addingTimeInterval(Double(max(1, min(a["minutes"] as? Int ?? 60, 60 * 24 * 30))) * 60) : t.date
    }
    guard e.endDate >= e.startDate else { throw LinkTrouble(.no, "it would end before it starts") }
    if !s("place").isEmpty { e.location = s("place") }
    if !s("notes").isEmpty { e.notes = s("notes") }
    guard let c = try pick(.event, s("calendar")) else { throw LinkTrouble(.no, "there is no calendar to add to") }
    guard c.allowsContentModifications else { throw LinkTrouble(.no, "this calendar can only be read") }
    e.calendar = c
    if let m = a["alert"] as? Int { e.addAlarm(EKAlarm(relativeOffset: -Double(max(0, min(m, 40320))) * 60)) }
    try save { try store.save(e, span: .thisEvent, commit: true) }
    let same = store.events(
      matching: store.predicateForEvents(withStart: e.startDate, end: max(e.endDate, e.startDate.addingTimeInterval(60)), calendars: nil)
    ).filter { $0.eventIdentifier != e.eventIdentifier && !$0.isAllDay && $0.startDate < e.endDate && $0.endDate > e.startDate }
    return "added: " + Self.line(e)
      + (same.isEmpty || e.isAllDay ? "" : "\nat the same time there is also: " + same.prefix(4).map { $0.title ?? "" }.joined(separator: ", "))
  }
  /// Every repeat of an event has the same identifier, so its start is a part of the id.
  private func event(_ id: String) throws -> EKEvent {
    let p = id.components(separatedBy: "@@")
    if p.count == 2, let at = Double(p[1]) {
      let d = Date(timeIntervalSince1970: at)
      if let e = store.events(
        matching: store.predicateForEvents(withStart: d.addingTimeInterval(-1), end: d.addingTimeInterval(86400), calendars: nil)
      ).first(where: { $0.eventIdentifier == p[0] && abs($0.startDate.timeIntervalSince(d)) < 1 }) {
        return e
      }
    }
    throw LinkTrouble(.no, "no event with this id at that time any more. Ask events again")
  }
  static func line(_ e: EKEvent) -> String {
    let c = Calendar.current
    let last = e.isAllDay ? e.endDate.addingTimeInterval(-1) : e.endDate!
    let one = c.isDate(e.startDate, inSameDayAs: max(last, e.startDate))
    let t =
      e.isAllDay
      ? day(e.startDate) + (one ? "" : " to " + day(last)) + " all day" : stamp(e.startDate) + " to " + (one ? clock(e.endDate) : stamp(e.endDate))
    let who = (e.attendees ?? []).filter { !$0.isCurrentUser }.compactMap(\.name).prefix(6).joined(separator: ", ")
    return [
      t, short(e.title, 120), short(e.location, 100), who.isEmpty ? "" : "with " + who, short(e.notes, 160), e.hasRecurrenceRules ? "repeats" : "",
      "calendar " + e.calendar.title, "id=\(e.eventIdentifier ?? "")@@\(Int(e.startDate.timeIntervalSince1970))",
    ].filter { !$0.isEmpty }.joined(separator: " | ")
  }

  // MARK: the reminders
  private func reminders(_ find: String, _ list: String, _ done: Bool) async -> String {
    let only: [EKCalendar]?
    do { only = list.isEmpty ? nil : try pick(.reminder, list).map { [$0] } } catch { return (error as? LinkTrouble)?.text ?? "no such list" }
    let p =
      done
      ? store.predicateForCompletedReminders(withCompletionDateStarting: Date().addingTimeInterval(-31 * 86400), ending: nil, calendars: only)
      : store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: only)
    let w = Self.plain(find).split(separator: " ").map(String.init)
    let rows: [(Double, String)] = await withCheckedContinuation { k in
      store.fetchReminders(matching: p) { rs in
        k.resume(
          returning: (rs ?? []).filter { r in
            let t = Self.plain((r.title ?? "") + " " + (r.notes ?? ""))
            return w.allSatisfy(t.contains)
          }.map { r in (r.dueDateComponents.flatMap { Calendar.current.date(from: $0)?.timeIntervalSince1970 } ?? .infinity, Self.line(r)) })
      }
    }
    let s = rows.sorted { $0.0 < $1.0 }.map(\.1)
    return s.isEmpty
      ? "no reminders" + (find.isEmpty ? "" : " with these words")
      : "now it is \(Self.stamp(Date()))\n" + s.prefix(100).joined(separator: "\n") + (s.count > 100 ? "\nand \(s.count - 100) more" : "")
  }
  static func line(_ r: EKReminder) -> String {
    var due = ""
    if let c = r.dueDateComponents, let d = Calendar.current.date(from: c) { due = "due " + (c.hour == nil ? day(d) : stamp(d)) }
    return [
      short(r.title, 160), due, short(r.notes, 160), r.hasRecurrenceRules ? "repeats" : "", "list " + r.calendar.title,
      "id=" + r.calendarItemIdentifier,
    ].filter { !$0.isEmpty }.joined(separator: " | ")
  }

  // MARK: the contacts
  private func find(_ words: String) throws -> String {
    let w = Self.plain(words).split(separator: " ").map(String.init)
    let digits = words.filter(\.isNumber)
    let mail = words.contains("@") ? words.trimmingCharacters(in: .whitespaces).lowercased() : ""
    guard !w.isEmpty else { throw LinkTrouble(.no, "whom to look for?") }
    let keys = [
      CNContactGivenNameKey, CNContactMiddleNameKey, CNContactFamilyNameKey, CNContactNicknameKey, CNContactOrganizationNameKey, CNContactJobTitleKey,
      CNContactPhoneNumbersKey, CNContactEmailAddressesKey,
    ].map { $0 as CNKeyDescriptor }
    var hits: [(Int, String)] = []
    let q = CNContactFetchRequest(keysToFetch: keys)
    q.unifyResults = true
    do {
      try people.enumerateContacts(with: q) { c, _ in
        let phones = c.phoneNumbers.map(\.value.stringValue)
        let mails = c.emailAddresses.map { $0.value as String }
        let name = [c.givenName, c.middleName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
        let score = Self.score(w, digits, mail, [name, c.nickname, c.organizationName], phones, mails)
        guard score > 0 else { return }
        hits.append(
          (
            score,
            [
              Self.short(name.isEmpty ? c.organizationName : name, 80), c.nickname.isEmpty ? "" : "called " + c.nickname,
              name.isEmpty ? "" : c.organizationName, c.jobTitle, phones.prefix(4).joined(separator: ", "), mails.prefix(3).joined(separator: ", "),
            ].filter { !$0.isEmpty }.joined(separator: " | ")
          ))
      }
    } catch { throw LinkTrouble(.no, String(error.localizedDescription.prefix(160))) }
    let best = hits.map(\.0).max() ?? 0
    let whole = best >= 100
    let s = hits.filter { whole ? $0.0 >= 100 : true }.sorted { $0.0 > $1.0 }
    if s.isEmpty { return "nobody by these words. Try another spelling, a nickname, or only one of the names" }
    return (whole ? "" : "nobody has all of these words. The nearest:\n") + s.prefix(12).map(\.1).joined(separator: "\n")
      + (s.count > 12 ? "\nand \(s.count - 12) more" : "")
  }
  /// 100 and more: everything they said is there. Below it: a part of it.
  static func score(_ w: [String], _ digits: String, _ mail: String, _ names: [String], _ phones: [String], _ mails: [String]) -> Int {
    if digits.count >= 6 {
      let tail = String(digits.suffix(9))
      return phones.contains { $0.filter(\.isNumber).hasSuffix(tail) || ($0.filter(\.isNumber).contains(digits)) } ? 200 : 0
    }
    if !mail.isEmpty { return mails.contains { $0.lowercased().contains(mail) } ? 200 : 0 }
    let parts = plain(names.joined(separator: " ")).split(separator: " ").map(String.init)
    let exact = w.filter(parts.contains).count
    let near = w.filter { x in parts.contains { $0.hasPrefix(x) } }.count
    return near == w.count ? 100 + exact * 10 + (parts.count == w.count ? 5 : 0) : near * 10 + exact
  }

  // MARK: words and times
  /// For comparing: no points, no quotes, a hyphen is a space.
  static func plain(_ s: String) -> String {
    var o = String.UnicodeScalarView()
    for u in s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).unicodeScalars {
      switch u.value {
      case 0x05BE, 0x2D, 0x22, 0x27, 0x60, 0x05F3, 0x05F4, 0x2019, 0x201D: o.append(" ")
      case 0x0591...0x05C7, 0x200B...0x200F, 0x202A...0x202E, 0x2066...0x2069: continue
      default: o.append(u)
      }
    }
    return String(o).split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
  static func short(_ s: String?, _ n: Int) -> String {
    Links.short((s ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ").replacingOccurrences(of: "|", with: "/"), n)
  }
  private static func form(_ f: String) -> DateFormatter {
    let d = DateFormatter()
    d.locale = Locale(identifier: "en_US_POSIX")
    d.calendar = Calendar(identifier: .gregorian)
    d.timeZone = .current
    d.isLenient = false
    d.dateFormat = f
    return d
  }
  static func day(_ d: Date) -> String { form("yyyy-MM-dd EEE").string(from: d) }
  static func clock(_ d: Date) -> String { form("HH:mm").string(from: d) }
  static func stamp(_ d: Date) -> String { form("yyyy-MM-dd EEE HH:mm").string(from: d) }
  static func time(_ s: String) throws -> (date: Date, clock: Bool) {
    let t = s.trimmingCharacters(in: .whitespaces)
    let i = ISO8601DateFormatter()
    if let d = i.date(from: t) { return (d, true) }
    i.formatOptions.insert(.withFractionalSeconds)
    if let d = i.date(from: t) { return (d, true) }
    let flat = t.replacingOccurrences(of: "T", with: " ")
    for f in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd H:mm"] { if let d = form(f).date(from: flat) { return (d, true) } }
    if let d = form("yyyy-MM-dd").date(from: flat) { return (d, false) }
    throw LinkTrouble(.no, "a time looks like 2027-01-31 14:30, not \"\(t.prefix(40))\"")
  }
}
