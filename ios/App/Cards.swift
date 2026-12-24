// Cards: the windows Claudi opens with an answer. Each kind of answer has its own.
import MapKit
import SwiftUI

struct Weather: Decodable {
  struct Now: Decodable { let t: Double, code: Int, sky: String, wind: Double, day: Bool }
  struct Hour: Decodable { let at: String, t: Double, code: Int, day: Bool }
  struct Day: Decodable { let date: String, lo: Double, hi: Double, code: Int, sky: String, rain: Double }
  let place: String, now: Now, hours: [Hour], days: [Day]
}
struct DayCard: Decodable {
  struct Rest: Decodable { let title: String, `in`: String?, inDate: String?, out: String?, outDate: String? }
  let place: String, date: String, title: String, parasha: String?, rests: [Rest], times: [[String]]
}
struct Source: Decodable { let title: String, url: String }
struct EventItem: Identifiable { let id: String, title: String, place: String, start: Date, end: Date, allDay: Bool, tint: Color }
struct ReminderItem: Identifiable {
  let id: String, title: String, at: Date?
  var done: Bool
}

struct Card: Identifiable {
  enum Kind {
    case weather(Weather)
    case day(DayCard)
    case sources([Source])
    case events([EventItem], title: String)
    case reminders([ReminderItem], title: String)
    case alarm(UUID, String, String)
    case timer(UUID, String, Date, Double)
    case note(String, String)
    case person(String, [String])
    case message(String, String, String, String)
    case place(String, String, CLLocationCoordinate2D?)
    case table(String, String, [[String]])
    case done(String, String)
    case choice(String, [String])
    case approve(String, String)
    case mac([String], Bool?)
    case kept(String, String)
  }
  let id = UUID()
  var kind: Kind
  init(_ k: Kind) { kind = k }
  static func from(_ any: Any?) -> Card? {
    guard let o = any as? [String: Any], let d = try? JSONSerialization.data(withJSONObject: o) else { return nil }
    switch o["kind"] as? String {
    case "weather": return (try? JSONDecoder().decode(Weather.self, from: d)).map { Card(.weather($0)) }
    case "day": return (try? JSONDecoder().decode(DayCard.self, from: d)).map { Card(.day($0)) }
    case "sources":
      struct S: Decodable { let of: [Source] }
      return (try? JSONDecoder().decode(S.self, from: d)).map { Card(.sources($0.of)) }
    default: return nil
    }
  }
  var brief: String? {
    switch kind {
    case .events(_, let t), .reminders(_, let t): t
    case .alarm(_, let t, _): "שעון מעורר ל-\(t)"
    case .timer(_, _, _, let s): "טיימר \(Quick.to(s))"
    case .note(let t, let x): "פתק: \(t.isEmpty ? String(x.prefix(60)) : t)"
    case .message(let a, let to, _, _): "\(a) אל \(to)"
    case .person(let n, _): n.isEmpty ? "שיחה" : "שיחה אל \(n)"
    case .done(_, let t): t
    case .kept(let id, let t): (id.hasPrefix("r") ? "הנחיה: " : "לזיכרון: ") + t
    default: nil
    }
  }
}

private struct Glass<C: View>: View {
  var pad: CGFloat = 16
  @ViewBuilder var inside: C
  var body: some View {
    inside.padding(pad).frame(maxWidth: .infinity, alignment: .leading).glassEffect(.regular.tint(.black.opacity(0.28)), in: .rect(cornerRadius: 18))
      .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Paint.line, lineWidth: 0.7))
  }
}
struct Pill: ButtonStyle {
  var strong = false
  func makeBody(configuration c: Configuration) -> some View {
    c.label.font(.plex(15.5, .semibold)).foregroundStyle(strong ? Color(red: 0.16, green: 0.05, blue: 0.03) : Paint.ink).padding(.horizontal, 16)
      .frame(minHeight: 44).background(strong ? AnyShapeStyle(Paint.coral) : AnyShapeStyle(.white.opacity(0.11)), in: .rect(cornerRadius: 12))
      .opacity(c.isPressed ? 0.65 : 1).contentShape(.rect)
  }
}

struct CardView: View {
  let card: Card
  @Environment(Talk.self) private var talk
  var body: some View {
    switch card.kind {
    case .weather(let w): Glass(pad: 18) { WeatherView(w: w) }
    case .day(let d): Glass(pad: 18) { DayView(d: d) }
    case .sources(let s): Glass(pad: 6) { SourcesView(of: s) }
    case .events(let e, let t): Glass { EventsView(of: e, title: t) }
    case .reminders(let r, let t): Glass { RemindersView(of: r, title: t) }
    case .alarm(let id, let time, let name): Glass { AlarmView(id: id, time: time, name: name) }
    case .timer(let id, let name, let end, let total): Glass { TimerCard(id: id, name: name, end: end, total: total) }
    case .note(let t, let x):
      Glass {
        VStack(alignment: .leading, spacing: 10) {
          if !t.isEmpty { Text(t).font(.plex(18, .semibold)).foregroundStyle(Paint.ink) }
          Text(x).font(.plex(16.5)).foregroundStyle(Paint.ink).lineSpacing(3).textSelection(.enabled)
          HStack {
            ShareLink(item: [t, x].filter { !$0.isEmpty }.joined(separator: "\n")) { Text("שמירה בפתקים או שיתוף") }.buttonStyle(Pill(strong: true))
            CopyButton(text: x)
          }
        }
      }
    case .person(let n, let p):
      Glass {
        HStack(spacing: 12) {
          Badge("phone.fill")
          VStack(alignment: .leading, spacing: 2) {
            Text(n.isEmpty ? "שיחה" : n).font(.plex(18, .semibold))
            Text(verbatim: p.first ?? "").font(.plex(15)).foregroundStyle(Paint.dim).environment(\.layoutDirection, .leftToRight)
          }
          Spacer(minLength: 0)
          Button("חיוג") { Task { await Acts.shared.go("tel:\(p.first ?? "")") } }.buttonStyle(Pill())
        }
      }
    case .message(let app, let to, let text, let url):
      Glass {
        VStack(alignment: .leading, spacing: 10) {
          HStack(spacing: 12) {
            Badge(app == "מייל" ? "envelope.fill" : "message.fill")
            VStack(alignment: .leading, spacing: 1) {
              Text(to.isEmpty ? app : to).font(.plex(17, .semibold))
              if !to.isEmpty { Text(app).font(.plex(14)).foregroundStyle(Paint.dim) }
            }
          }
          if !text.isEmpty { Text(text).font(.plex(16.5)).lineSpacing(3) }
          HStack {
            if !url.isEmpty { Button("פתיחה ושליחה") { Task { await Acts.shared.go(url) } }.buttonStyle(Pill(strong: true)) }
            CopyButton(text: text)
          }
        }
      }
    case .place(let n, let a, let at): PlaceView(name: n, address: a, at: at)
    case .table(let t, let x, let rows): Glass { TableView(title: t, text: x, rows: rows) }
    case .done(let i, let t):
      HStack(spacing: 9) {
        Image(systemName: i).font(.system(size: 15, weight: .semibold)).foregroundStyle(Paint.coral).accessibilityHidden(true)
        Text(t).font(.plex(15.5, .semibold)).foregroundStyle(Paint.ink)
      }.padding(.horizontal, 14).frame(minHeight: 40).glassEffect(.regular.tint(.black.opacity(0.28)), in: .rect(cornerRadius: 13)).frame(
        maxWidth: .infinity, alignment: .leading)
    case .choice(let q, let of):
      Glass {
        VStack(alignment: .leading, spacing: 10) {
          if !q.isEmpty { Text(q).font(.plex(17, .semibold)) }
          ForEach(of, id: \.self) { o in
            Button {
              talk.pick(o)
            } label: {
              Text(o).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(Pill())
          }
        }
      }
    case .kept(let id, let text): Glass { KeptView(id: id, text: text) }
    case .approve(let q, let yes):
      Glass {
        VStack(alignment: .leading, spacing: 12) {
          Text(q).font(.plex(17, .semibold))
          HStack {
            Button(yes) { talk.pick("כן") }.buttonStyle(Pill(strong: true))
            Button("ביטול") { talk.pick("לא") }.buttonStyle(Pill())
          }
        }
      }
    case .mac(let steps, let done):
      Glass {
        VStack(alignment: .leading, spacing: 9) {
          HStack(spacing: 10) {
            Badge("laptopcomputer")
            Text(done == nil ? "עובד במק" : done! ? "נעשה במק" : "לא הושלם במק").font(.plex(17, .semibold))
            Spacer()
            if done == nil {
              ProgressView().tint(Paint.coral)
            } else {
              Image(systemName: done! ? "checkmark.circle.fill" : "exclamationmark.circle.fill").foregroundStyle(done! ? Paint.peach : Paint.rose)
            }
          }
          ForEach(Array(steps.suffix(6).enumerated()), id: \.offset) { _, s in Text(s).font(.plex(15)).foregroundStyle(Paint.dim).lineLimit(2) }
        }
      }
    }
  }
}

struct Badge: View {
  let name: String
  init(_ n: String) { name = n }
  var body: some View {
    Image(systemName: name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Paint.coral).frame(width: 38, height: 38).background(
      Paint.coral.opacity(0.15), in: .rect(cornerRadius: 11)
    ).accessibilityHidden(true)
  }
}
/// An instruction or a thing to remember that was written down just now, with a way back.
private struct KeptView: View {
  let id: String, text: String
  @State private var off = false
  private var rule: Bool { id.hasPrefix("r") }
  private func undo() {
    withAnimation(Talk.move) { off = true }
    let path = (rule ? "rules/" : "notes/") + id
    Task {
      let done = await Me.shared.change("DELETE", path)
      if !done { withAnimation(Talk.move) { off = false } }
    }
  }
  var body: some View {
    HStack(spacing: 12) {
      Badge(rule ? "list.bullet" : "bookmark.fill")
      VStack(alignment: .leading, spacing: 2) {
        Text(off ? "בוטל" : rule ? "הנחיה חדשה" : "אני זוכר").font(.plex(14)).foregroundStyle(Paint.dim)
        Text(text).font(.plex(17, .semibold)).foregroundStyle(off ? Paint.dim : Paint.ink).strikethrough(off).lineSpacing(2)
      }.accessibilityElement(children: .combine)
      Spacer(minLength: 0)
      if !off { Button("ביטול", action: undo).buttonStyle(Pill()).accessibilityHint(rule ? "מוחק את ההנחיה" : "מוחק מהזיכרון") }
    }
  }
}
struct CopyButton: View {
  let text: String
  @State private var did = false
  var body: some View {
    Button(did ? "הועתק" : "העתקה") {
      UIPasteboard.general.string = text
      did = true
      Task {
        try? await Task.sleep(for: .seconds(2))
        did = false
      }
    }.buttonStyle(Pill())
  }
}

// MARK: weather
func sky(_ c: Int, _ day: Bool = true) -> String {
  switch c {
  case 0: day ? "sun.max.fill" : "moon.stars.fill"
  case 1, 2: day ? "cloud.sun.fill" : "cloud.moon.fill"
  case 3: "cloud.fill"
  case 45...48: "cloud.fog.fill"
  case 51...57: "cloud.drizzle.fill"
  case 65, 82: "cloud.heavyrain.fill"
  case 58...67, 80, 81: "cloud.rain.fill"
  case 71...77, 85, 86: "cloud.snow.fill"
  case 95...99: "cloud.bolt.rain.fill"
  default: "cloud.fill"
  }
}
private func weekday(_ s: String) -> String {
  guard let d = Acts.day.date(from: s) else { return s }
  if Calendar.current.isDateInToday(d) { return "היום" }
  if Calendar.current.isDateInTomorrow(d) { return "מחר" }
  let f = DateFormatter()
  f.locale = Locale(identifier: "he_IL")
  f.dateFormat = "EEEE"
  return f.string(from: d).replacingOccurrences(of: "יום ", with: "")
}
private struct WeatherView: View {
  let w: Weather
  var body: some View {
    let lo = w.days.map(\.lo).min() ?? 0
    let hi = w.days.map(\.hi).max() ?? 1
    VStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .center, spacing: 14) {
        Text("\(Int(w.now.t))°").font(.plex(62, .semibold, .largeTitle)).foregroundStyle(Paint.ink).monospacedDigit()
        VStack(alignment: .leading, spacing: 2) {
          Text(w.now.sky).font(.plex(18, .semibold))
          Text(w.place).font(.plex(15)).foregroundStyle(Paint.dim)
          Text("רוח \(Int(w.now.wind)) קמ״ש").font(.plex(15)).foregroundStyle(Paint.dim)
        }
        Spacer(minLength: 0)
        Image(systemName: sky(w.now.code, w.now.day)).symbolRenderingMode(.multicolor).font(.system(size: 46)).accessibilityHidden(true)
      }.accessibilityElement(children: .combine)
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 18) {
          ForEach(w.hours, id: \.at) { h in
            VStack(spacing: 7) {
              Text(verbatim: h.at).font(.plex(13)).foregroundStyle(Paint.dim)
              Image(systemName: sky(h.code, h.day)).symbolRenderingMode(.multicolor).font(.system(size: 19)).frame(height: 22)
              Text("\(Int(h.t))°").font(.plex(16, .semibold))
            }.accessibilityElement(children: .combine)
          }
        }
      }
      VStack(spacing: 0) {
        ForEach(w.days, id: \.date) { d in
          HStack(spacing: 10) {
            Text(weekday(d.date)).font(.plex(16, .semibold)).frame(width: 62, alignment: .leading)
            Image(systemName: sky(d.code)).symbolRenderingMode(.multicolor).font(.system(size: 17)).frame(width: 26)
            Text(d.rain >= 10 ? "\(Int(d.rain))%" : "").font(.plex(13)).foregroundStyle(Color(red: 0.62, green: 0.80, blue: 1)).frame(width: 34)
            Text("\(Int(d.lo))°").font(.plex(15)).foregroundStyle(Paint.dim).frame(width: 30)
            GeometryReader { g in
              let span = max(1, hi - lo)
              let a = (d.lo - lo) / span
              let b = (d.hi - lo) / span
              Capsule().fill(.white.opacity(0.10))
              Capsule().fill(LinearGradient(colors: [Paint.rose, Paint.coral, Paint.peach], startPoint: .leading, endPoint: .trailing)).frame(
                width: max(8, g.size.width * (b - a))
              ).offset(x: g.size.width * a)
            }.frame(height: 5)
            Text("\(Int(d.hi))°").font(.plex(15, .semibold)).frame(width: 30)
          }.frame(minHeight: 36).accessibilityElement(children: .ignore).accessibilityLabel(
            "\(weekday(d.date)), \(d.sky), \(Int(d.lo)) עד \(Int(d.hi)) מעלות\(d.rain >= 10 ? ", סיכוי לגשם \(Int(d.rain)) אחוז" : "")")
        }
      }
    }
  }
}

// MARK: Shabbat and the day's times
private struct DayView: View {
  let d: DayCard
  @State private var all = false
  private func short(_ s: String?) -> String {
    guard let s, let x = Acts.day.date(from: s) else { return "" }
    let f = DateFormatter()
    f.locale = Locale(identifier: "he_IL")
    f.dateFormat = "EEEE, d.M"
    return f.string(from: x)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text([d.title.components(separatedBy: " — ").first ?? d.title, d.place].filter { !$0.isEmpty }.joined(separator: " · ")).font(.plex(15))
        .foregroundStyle(Paint.dim)
      if let r = d.rests.first {
        Text(r.title).font(.plex(20, .semibold))
        HStack(spacing: 10) {
          big("כניסה", r.in, short(r.inDate), Paint.peach)
          big("יציאה", r.out, short(r.outDate), Paint.rose)
        }
      }
      ForEach(Array(d.rests.dropFirst().prefix(all ? 4 : 1).enumerated()), id: \.offset) { _, r in
        HStack {
          Text(r.title).font(.plex(15.5)).lineLimit(1)
          Spacer()
          Text(verbatim: "\(r.in ?? "") – \(r.out ?? "")").font(.plex(15.5, .semibold)).monospacedDigit().environment(\.layoutDirection, .leftToRight)
        }.foregroundStyle(Paint.dim)
      }
      if all {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible())], spacing: 10) {
          ForEach(d.times, id: \.self) { t in
            HStack {
              Text(t.first ?? "").font(.plex(15)).foregroundStyle(Paint.dim)
              Spacer(minLength: 4)
              Text(verbatim: t.count > 1 ? t[1] : "").font(.plex(15.5, .semibold)).monospacedDigit()
            }.accessibilityElement(children: .combine)
          }
        }
      }
      if !all, !d.times.isEmpty { Button("זמני היום") { withAnimation(.snappy) { all = true } }.buttonStyle(Pill()) }
    }
  }
  private func big(_ name: String, _ time: String?, _ day: String, _ c: Color) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(name).font(.plex(14)).foregroundStyle(Paint.dim)
      Text(verbatim: time ?? "").font(.plex(38, .semibold, .largeTitle)).foregroundStyle(c).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
      Text(day).font(.plex(14)).foregroundStyle(Paint.dim)
    }
    .frame(maxWidth: .infinity, alignment: .leading).padding(14).background(.white.opacity(0.055), in: .rect(cornerRadius: 14)).accessibilityElement(
      children: .combine)
  }
}

private struct SourcesView: View {
  let of: [Source]
  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(of.enumerated()), id: \.offset) { i, s in
        if i > 0 { Divider().overlay(Paint.line) }
        if let u = URL(string: s.url) {
          Link(destination: u) {
            HStack(spacing: 10) {
              VStack(alignment: .leading, spacing: 1) {
                Text(s.title).font(.plex(15.5, .semibold)).foregroundStyle(Paint.ink).lineLimit(1)
                Text(verbatim: (u.host() ?? "").replacingOccurrences(of: "www.", with: "")).font(.plex(13.5)).foregroundStyle(Paint.dim)
              }
              Spacer(minLength: 0)
              Image(systemName: "arrow.up.forward").font(.system(size: 13, weight: .semibold)).foregroundStyle(Paint.dim).accessibilityHidden(true)
            }.padding(.horizontal, 12).frame(minHeight: 54).contentShape(.rect)
          }.accessibilityHint("נפתח בדפדפן")
        }
      }
    }
  }
}

private struct EventsView: View {
  let of: [EventItem], title: String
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
  var body: some View {
    let groups = Dictionary(grouping: of) { Calendar.current.startOfDay(for: $0.start) }.sorted { $0.key < $1.key }
    VStack(alignment: .leading, spacing: 14) {
      if of.isEmpty {
        HStack(spacing: 12) {
          Badge("calendar")
          Text("אין אירועים בזמן הזה").font(.plex(17, .semibold))
        }
      }
      ForEach(groups, id: \.key) { day, list in
        VStack(alignment: .leading, spacing: 9) {
          Text([groups.count == 1 ? title : "", Self.dm.string(from: day)].filter { !$0.isEmpty }.joined(separator: " · ")).font(.plex(14.5))
            .foregroundStyle(Paint.dim)
          ForEach(list) { e in
            Button {
              Task { await Acts.shared.go("calshow:\(Int(e.start.timeIntervalSinceReferenceDate))") }
            } label: {
              HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2).fill(e.tint).frame(width: 4)
                VStack(alignment: .leading, spacing: 1) {
                  Text(e.title).font(.plex(17, .semibold)).foregroundStyle(Paint.ink).multilineTextAlignment(.leading)
                  if !e.place.isEmpty { Text(e.place).font(.plex(14)).foregroundStyle(Paint.dim).lineLimit(1) }
                }
                Spacer(minLength: 6)
                if e.allDay {
                  Text("כל היום").font(.plex(14.5)).foregroundStyle(Paint.dim)
                } else {
                  VStack(alignment: .trailing, spacing: 1) {
                    Text(verbatim: Self.hm.string(from: e.start)).font(.plex(17, .semibold)).foregroundStyle(Paint.ink)
                    Text(verbatim: Self.hm.string(from: e.end)).font(.plex(14)).foregroundStyle(Paint.dim)
                  }.monospacedDigit()
                }
              }.frame(minHeight: 44).fixedSize(horizontal: false, vertical: true).contentShape(.rect)
            }.buttonStyle(.plain).accessibilityHint("נפתח ביומן")
          }
        }
      }
    }
  }
}
private struct RemindersView: View {
  @State var of: [ReminderItem]
  let title: String
  private static let f: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "he_IL")
    f.doesRelativeDateFormatting = true
    f.dateStyle = .medium
    f.timeStyle = .short
    return f
  }()
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(of.isEmpty ? "אין תזכורות פתוחות" : title).font(.plex(14.5)).foregroundStyle(Paint.dim)
      ForEach($of) { $r in
        Button {
          r.done.toggle()
          Acts.shared.tick(r.id, r.done)
          UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
          HStack(spacing: 12) {
            Image(systemName: r.done ? "checkmark.circle.fill" : "circle").font(.system(size: 23)).foregroundStyle(r.done ? Paint.coral : Paint.dim)
            VStack(alignment: .leading, spacing: 1) {
              Text(r.title).font(.plex(17, .semibold)).strikethrough(r.done).foregroundStyle(r.done ? Paint.dim : Paint.ink).multilineTextAlignment(
                .leading)
              if let a = r.at { Text(Self.f.string(from: a)).font(.plex(14.5)).foregroundStyle(Paint.dim) }
            }
            Spacer(minLength: 0)
          }.frame(minHeight: 46).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityLabel("\(r.title)\(r.at.map { ", " + Self.f.string(from: $0) } ?? "")").accessibilityValue(
          r.done ? "בוצעה" : "פתוחה"
        ).accessibilityHint("נגיעה מסמנת כבוצעה")
      }
    }
  }
}
private struct AlarmView: View {
  let id: UUID, time: String, name: String
  @State private var on = true
  var body: some View {
    HStack {
      VStack(alignment: .leading, spacing: 0) {
        Text(verbatim: time).font(.plex(44, .semibold, .largeTitle)).monospacedDigit().foregroundStyle(on ? Paint.ink : Paint.dim)
        Text(on ? (name.isEmpty ? "שעון מעורר" : name) : "בוטל").font(.plex(15.5)).foregroundStyle(Paint.dim)
      }
      Spacer()
      if on {
        Button("ביטול") {
          Clock.off(id)
          on = false
        }.buttonStyle(Pill())
      }
    }
  }
}
private struct TimerCard: View {
  let id: UUID, name: String, end: Date, total: Double
  @State private var off = false
  var body: some View {
    TimelineView(.periodic(from: .now, by: 0.25)) { c in
      let left = max(0, end.timeIntervalSince(c.date))
      HStack(spacing: 16) {
        ZStack {
          Circle().stroke(.white.opacity(0.10), lineWidth: 5)
          Circle().trim(from: 0, to: off ? 0 : left / max(1, total)).stroke(Paint.coral, style: .init(lineWidth: 5, lineCap: .round)).rotationEffect(
            .degrees(-90))
          Image(systemName: "timer").font(.system(size: 18, weight: .semibold)).foregroundStyle(Paint.coral)
        }.frame(width: 54, height: 54).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 0) {
          Text(
            verbatim: off
              ? "בוטל"
              : left == 0
                ? "הזמן עבר"
                : left >= 3600
                  ? String(format: "%d:%02d:%02d", Int(left) / 3600, Int(left) / 60 % 60, Int(left) % 60)
                  : String(format: "%d:%02d", Int(left.rounded(.up)) / 60, Int(left.rounded(.up)) % 60)
          ).font(.plex(36, .semibold, .largeTitle)).monospacedDigit().contentTransition(.numericText())
          Text(name.isEmpty ? "טיימר \(Quick.to(total))" : name).font(.plex(15)).foregroundStyle(Paint.dim)
        }
        Spacer(minLength: 0)
        if !off, left > 0 {
          Button("ביטול") {
            Clock.off(id)
            off = true
          }.buttonStyle(Pill())
        }
      }
    }
  }
}
private struct PlaceView: View {
  let name: String, address: String, at: CLLocationCoordinate2D?
  private var q: String {
    (at.map { "\($0.latitude),\($0.longitude)" } ?? "\(name) \(address)").addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let at {
        Map(initialPosition: .region(.init(center: at, latitudinalMeters: 900, longitudinalMeters: 900)), interactionModes: []) {
          Marker(name, coordinate: at).tint(Paint.coral)
        }.frame(height: 170).environment(\.colorScheme, .dark).accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Text(name).font(.plex(18, .semibold))
          if !address.isEmpty { Text(address).font(.plex(15)).foregroundStyle(Paint.dim) }
        }
        HStack {
          Button("ווייז") {
            Task { await Acts.shared.go(at != nil ? "https://waze.com/ul?ll=\(q)&navigate=yes" : "https://waze.com/ul?q=\(q)&navigate=yes") }
          }.buttonStyle(Pill(strong: true))
          Button("מפות") { Task { await Acts.shared.go("http://maps.apple.com/?daddr=\(q)") } }.buttonStyle(Pill())
          CopyButton(text: address.isEmpty ? name : address)
        }
      }.padding(16)
    }.glassEffect(.regular.tint(.black.opacity(0.28)), in: .rect(cornerRadius: 18)).clipShape(.rect(cornerRadius: 18)).overlay(
      RoundedRectangle(cornerRadius: 18).strokeBorder(Paint.line, lineWidth: 0.7))
  }
}
private struct TableView: View {
  let title: String, text: String, rows: [[String]]
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if !title.isEmpty { Text(title).font(.plex(18, .semibold)) }
      if !text.isEmpty { Text(text).font(.plex(16.5)).lineSpacing(3).textSelection(.enabled) }
      if !rows.isEmpty {
        VStack(spacing: 0) {
          ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
            if i > 0 { Divider().overlay(Paint.line) }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
              ForEach(Array(r.enumerated()), id: \.offset) { j, c in
                Text(c).font(.plex(16, j == 0 ? .semibold : .regular)).foregroundStyle(j == 0 ? Paint.ink : Paint.dim).frame(
                  maxWidth: .infinity, alignment: j == 0 || r.count == 1 ? .leading : .trailing
                ).textSelection(.enabled)
              }
            }.padding(.vertical, 9).accessibilityElement(children: .combine)
          }
        }
      }
    }
  }
}
