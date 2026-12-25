// Mine: the pages of what all devices share. Instructions, memory, the devices themselves, and a link that adds one more.
import CoreImage.CIFilterBuiltins
import LocalAuthentication
import SwiftUI

extension String { fileprivate var trim: String { trimmingCharacters(in: .whitespacesAndNewlines) } }
/// The sentence that opens a page.
private struct Lead: View {
  let text: String
  init(_ t: String) { text = t }
  var body: some View {
    Text(text).font(.plex(16)).foregroundStyle(Paint.dim).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
  }
}
/// Why the last thing did not happen.
private struct Trouble: View {
  var body: some View {
    let t = Me.shared.trouble
    if !t.isEmpty {
      HStack(spacing: 12) {
        Text(t).font(.plex(16, .semibold)).foregroundStyle(Paint.peach).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Button("רענון") { Task { await Me.shared.load() } }.buttonStyle(Pill())
      }.padding(.horizontal, 6)
    }
  }
}
private struct Entry: View {
  let hint: String, name: String, most: Int
  @Binding var text: String
  var body: some View {
    TextField("", text: $text, prompt: Text(hint).foregroundStyle(Paint.dim), axis: .vertical).font(.plex(17)).lineLimit(1...6).padding(
      .horizontal, 14
    ).padding(.vertical, 12).frame(minHeight: 48)
      .background(.white.opacity(0.07), in: .rect(cornerRadius: 14)).overlay(
        RoundedRectangle(cornerRadius: 14).strokeBorder(Paint.line, lineWidth: 1)
      ).accessibilityLabel(name)
      .onChange(of: text) { if text.count > most { text = String(text.prefix(most)) } }
  }
}

// MARK: instructions and memory
struct Lines: View {
  let rule: Bool
  @State private var new = ""
  @State private var busy = false
  @State private var open: String?
  @State private var text = ""
  @State private var gone: String?
  @State private var sure = false
  @FocusState private var writing: Bool
  private let ideas = ["לענות במשפט אחד", "לנווט תמיד עם ווייז", "לכתוב הודעות בלי סימני קריאה"]
  private var me: Me { .shared }
  private var path: String { rule ? "rules" : "notes" }
  private var most: Int { rule ? 500 : 300 }
  private var all: [Kept] { (rule ? me.rules : me.notes).reversed() }

  private func add(_ t: String) {
    let t = t.trim
    guard !t.isEmpty, !busy else { return }
    busy = true
    Task {
      if await me.change("POST", path, ["text": t]) {
        if new.trim == t { new = "" }
        writing = false
        withAnimation(Talk.move) { gone = nil }
      }
      busy = false
    }
  }
  private func fix(_ k: Kept) {
    let t = text.trim
    guard !t.isEmpty, !busy else { return }
    if t == k.text {
      withAnimation(Talk.move) { open = nil }
      return
    }
    busy = true
    Task {
      if await me.change("PUT", path + "/" + k.id, ["text": t]) { withAnimation(Talk.move) { open = nil } }
      busy = false
    }
  }
  private func drop(_ k: Kept) {
    guard !busy else { return }
    busy = true
    Task {
      if await me.change("DELETE", path + "/" + k.id) {
        withAnimation(Talk.move) {
          gone = k.text
          if open == k.id { open = nil }
        }
      }
      busy = false
    }
  }

  var body: some View {
    Leaf(title: rule ? "הנחיות" : "זיכרון") {
      Lead(
        rule
          ? "מה שכתוב כאן תקף בכל הטלפונים והדפדפנים המחוברים, עד שמבטלים. אפשר גם לומר לי את זה בקול."
          : "דברים שביקשת שאזכור. אפשר לתקן, להוסיף ולמחוק.")
      VStack(alignment: .leading, spacing: 10) {
        Entry(hint: rule ? "למשל: לענות בקצרה" : "למשל: הגן נסגר בארבע", name: rule ? "הנחיה חדשה" : "דבר חדש לזכור", most: most, text: $new).focused(
          $writing)
        Button {
          add(new)
        } label: {
          Text("הוספה").frame(maxWidth: .infinity)
        }.buttonStyle(Pill(strong: true)).disabled(busy || new.trim.isEmpty).opacity(new.trim.isEmpty ? 0.5 : 1)
      }
      Trouble()
      if let t = gone {
        HStack(spacing: 12) {
          Text("נמחק.").font(.plex(16)).foregroundStyle(Paint.dim)
          Spacer(minLength: 0)
          Button("להחזיר") { add(t) }.buttonStyle(Pill()).disabled(busy)
        }.padding(.horizontal, 6)
      }
      if all.isEmpty, me.known {
        if rule {
          VStack(alignment: .leading, spacing: 12) {
            Text("להתחיל מאחת מאלה").font(.plex(15, .semibold)).foregroundStyle(Paint.dim).accessibilityAddTraits(.isHeader)
            Flow { ForEach(ideas, id: \.self) { t in Button(t) { add(t) }.buttonStyle(Pill()).disabled(busy).accessibilityHint("מוסיף את ההנחיה") } }
          }.padding(.horizontal, 6)
        } else {
          Lead("עוד אין כאן כלום. כשאומרים לי ״תזכור״ ומה לזכור, זה נשמר כאן.")
        }
      } else if !all.isEmpty {
        Panel {
          ForEach(all) { k in
            if k.id != all.first?.id { Rule() }
            row(k)
          }
        }
        if !rule {
          Button("מחיקת הכול") { sure = true }.buttonStyle(Pill()).frame(maxWidth: .infinity).disabled(busy)
            .confirmationDialog("למחוק את כל מה שביקשת שאזכור?", isPresented: $sure, titleVisibility: .visible) {
              Button("מחיקה", role: .destructive) { Task { await me.change("DELETE", "notes") } }
              Button("ביטול", role: .cancel) {}
            }
        }
      }
    }.scrollDismissesKeyboard(.interactively).refreshable { await me.load() }.task { await me.load() }
  }
  @ViewBuilder private func row(_ k: Kept) -> some View {
    if open == k.id {
      VStack(alignment: .leading, spacing: 10) {
        Entry(hint: "", name: rule ? "תיקון ההנחיה" : "תיקון", most: most, text: $text)
        HStack(spacing: 8) {
          Button("שמירה") { fix(k) }.buttonStyle(Pill(strong: true)).disabled(busy || text.trim.isEmpty)
          Button("ביטול") { withAnimation(Talk.move) { open = nil } }.buttonStyle(Pill())
        }
      }.padding(.vertical, 14)
    } else {
      HStack(alignment: .center, spacing: 6) {
        Button {
          text = k.text
          withAnimation(Talk.move) { open = k.id }
        } label: {
          Text(k.text).font(.plex(17)).lineSpacing(3).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).padding(
            .vertical, 14
          ).contentShape(.rect)
        }.accessibilityHint("פותח לתיקון")
        Button {
          drop(k)
        } label: {
          Image(systemName: "trash").font(.system(size: 16)).foregroundStyle(Paint.dim).frame(width: 44, height: 44).contentShape(.rect)
        }.disabled(busy).accessibilityLabel("מחיקה: " + k.text)
      }.buttonStyle(.plain)
    }
  }
}

// MARK: devices
extension Device {
  static let kinds = ["ios": "אייפון", "android": "אנדרואיד", "windows": "ווינדוס", "mac": "מק", "web": "דפדפן", "shortcut": "הקיצור באייפון"]
  @MainActor var here: Bool { id == Me.shared.this }
  // The system's own wording gives "לפני יום אחד (1)" in Hebrew.
  static func ago(_ t: Date, now: Date = Date()) -> String {
    let m = Int(now.timeIntervalSince(t) / 60)
    let h = m / 60
    let c = Calendar.current
    let d = c.dateComponents([.day], from: c.startOfDay(for: t), to: c.startOfDay(for: now)).day ?? 0
    if h < 1 { return "לפני \(max(2, m)) דקות" }
    if d == 0 || h < 6 { return h == 1 ? "לפני שעה" : h == 2 ? "לפני שעתיים" : "לפני \(h) שעות" }
    if d < 3 { return d == 1 ? "אתמול" : "לפני יומיים" }
    if d < 14 { return "לפני \(d) ימים" }
    let f = DateFormatter()
    f.locale = Locale(identifier: "he_IL")
    f.dateFormat = "d בMMMM"
    return "ב-" + f.string(from: t)
  }
  @MainActor var line: String {
    var s = "עוד לא היה בשימוש"
    if here {
      s = "המכשיר הזה"
    } else if let t = seen {
      s = Date().timeIntervalSince(t) < 120 ? "בשימוש עכשיו" : "שימוש אחרון " + Self.ago(t)
    }
    return whose.isEmpty ? s : s + " · של " + whose
  }
}
struct Devices: View {
  private var me: Me { .shared }
  var body: some View {
    let others = me.devices.contains { !$0.whose.isEmpty }
    Leaf(title: "מכשירים") {
      Lead("אותן הנחיות, אותו זיכרון ואותה היסטוריה בכל המכשירים שלך." + (others ? " למכשיר של מישהו אחר יש הנחיות וזיכרון משלו." : ""))
      if !me.devices.isEmpty {
        Panel {
          ForEach(me.devices) { d in
            if d.id != me.devices.first?.id { Rule() }
            NavigationLink {
              One(id: d.id)
            } label: {
              row(d)
            }
          }
        }
      }
      Trouble()
      if me.owner {
        NavigationLink {
          Adding()
        } label: {
          Text("הוספת מכשיר").frame(maxWidth: .infinity)
        }.buttonStyle(Pill(strong: true))
      }
    }.refreshable { await me.load() }.task { await me.load() }
  }
  private func row(_ d: Device) -> some View {
    HStack(spacing: 12) {
      Badge(d.icon)
      VStack(alignment: .leading, spacing: 3) {
        Text(d.name).font(.plex(17)).foregroundStyle(Paint.ink)
        Text(d.line).font(.plex(15)).foregroundStyle(d.here ? Paint.coral : Paint.dim)
      }.multilineTextAlignment(.leading)
      Spacer(minLength: 0)
      Image(systemName: "chevron.forward").font(.system(size: 13, weight: .semibold)).foregroundStyle(Paint.dim).accessibilityHidden(true)
    }.padding(.vertical, 12).contentShape(.rect).accessibilityElement(children: .combine)
  }
}
/// One device: its name, whether it may use the Mac, and its way out.
private struct One: View {
  let id: String
  @State private var name = ""
  @State private var busy = false
  @State private var sure = false
  @Environment(\.dismiss) private var dismiss
  private var me: Me { .shared }
  private func save(_ body: [String: Any]) {
    guard !busy else { return }
    busy = true
    Task {
      await me.change("PUT", "devices/" + id, body)
      busy = false
    }
  }
  var body: some View {
    if let d = me.devices.first(where: { $0.id == id }) {
      let last = !d.whose.isEmpty && me.devices.filter { $0.whose == d.whose }.count < 2
      let alone = !me.owner && me.devices.count < 2
      Leaf(title: d.name) {
        HStack(spacing: 12) {
          Badge(d.icon)
          VStack(alignment: .leading, spacing: 3) {
            Text(Device.kinds[d.kind] ?? "מכשיר").font(.plex(17))
            Text(d.line).font(.plex(15)).foregroundStyle(Paint.dim)
          }
        }.padding(.horizontal, 6).accessibilityElement(children: .combine)
        VStack(alignment: .leading, spacing: 10) {
          Text("שם המכשיר").font(.plex(15, .semibold)).foregroundStyle(Paint.dim).padding(.horizontal, 6).accessibilityHidden(true)
          Entry(hint: d.name, name: "שם המכשיר", most: 40, text: $name)
          if !name.trim.isEmpty, name.trim != d.name {
            Button {
              save(["name": name.trim])
            } label: {
              Text("שמירת השם").frame(maxWidth: .infinity)
            }.buttonStyle(Pill(strong: true)).disabled(busy)
          }
        }
        if me.owner {
          Panel {
            Toggle(
              isOn: Binding {
                d.mac
              } set: {
                save(["mac": $0])
              }
            ) {
              VStack(alignment: .leading, spacing: 3) {
                Text("הפעלת המק").font(.plex(17))
                Text(d.whose.isEmpty ? "מהמכשיר הזה אפשר לראות את המק ולפעול בו." : "מי שמחזיק במכשיר יכול לראות את מה שפתוח במק ולפעול בו.").font(
                  .plex(15)
                ).foregroundStyle(Paint.dim).lineSpacing(2)
              }
            }
            .tint(Paint.coral).padding(.vertical, 13).disabled(busy)
          }
        }
        Trouble()
        Button(d.here ? "ניתוק המכשיר הזה" : "ניתוק המכשיר") { sure = true }.buttonStyle(Pill()).frame(maxWidth: .infinity).disabled(busy)
          .confirmationDialog(ask(d, last: last, alone: alone), isPresented: $sure, titleVisibility: .visible) {
            Button("ניתוק", role: .destructive) {
              busy = true
              Task {
                if d.here { await me.leave() } else if await me.change("DELETE", "devices/" + id) { dismiss() }
                busy = false
              }
            }
            Button("ביטול", role: .cancel) {}
          }
      }.onAppear { if name.isEmpty { name = d.name } }.onChange(of: d.name) { name = d.name }
    } else {
      Leaf(title: "מכשיר") { Lead("המכשיר הזה כבר לא מחובר.") }
    }
  }
  private func ask(_ d: Device, last: Bool, alone: Bool) -> String {
    if last { return "לנתק את \(d.name)? זה המכשיר היחיד של \(d.whose). הניתוק מוחק גם את ההנחיות והזיכרון של \(d.whose)." }
    if alone { return "לנתק את האייפון הזה? זה המכשיר היחיד בחיבור הזה, ולכן גם ההנחיות, הזיכרון וההיסטוריה יימחקו." }
    return d.here ? "לנתק את האייפון הזה? כדי לחזור צריך להתחבר שוב." : "לנתק את \(d.name)? כדי לחזור צריך לחבר אותו שוב."
  }
}

// MARK: one more device
struct Adding: View {
  enum End: Equatable {
    case joined(String)
    case over, off
  }
  @State private var other = false
  @State private var name = ""
  @State private var she = false
  @State private var mac = true
  @State private var lack = false
  @State private var busy = false
  @State private var link: Invite?
  @State private var end: End?
  @Environment(\.dismiss) private var dismiss
  private var me: Me { .shared }
  init(link: Invite? = nil, end: End? = nil, other: Bool = false) {
    _link = State(initialValue: link)
    _end = State(initialValue: end)
    _other = State(initialValue: other)
    _mac = State(initialValue: !other)
  }

  /// Whoever holds this phone open for a moment should not be able to give the account away.
  /// A person who says no is left alone; when the iPhone could not even ask, it is said in words. A failure never counts as a yes.
  private func himself() async -> Bool {
    let c = LAContext()
    var why: NSError?
    if !c.canEvaluatePolicy(.deviceOwnerAuthentication, error: &why) {
      if why?.code == LAError.passcodeNotSet.rawValue { return true }  // no code on this phone: nothing to ask for
      me.tell("האייפון לא הצליח לבקש את הקוד שלו. אפשר לנסות שוב.")
      return false
    }
    do {
      return try await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "כדי להוסיף מכשיר לחשבון")
    } catch let e as LAError where e.code == .userCancel {
      return false
    } catch {
      me.tell("האייפון לא הצליח לבקש את הקוד שלו. אפשר לנסות שוב.")
      return false
    }
  }
  private func make() {
    lack = other && name.trim.isEmpty
    guard !lack, !busy else { return }
    busy = true
    me.tell("")
    var b: [String: Any] = ["mac": mac]
    if other {
      b["other"] = true
      b["name"] = name.trim
      b["she"] = she
    }
    Task {
      if await himself(), let i = await me.invite(b) {
        withAnimation(Talk.move) {
          end = nil
          link = i
        }
      }
      busy = false
    }
  }
  private func again() {
    withAnimation(Talk.move) {
      link = nil
      end = nil
    }
  }
  private static func joined(_ o: [String: Any]?) -> End? {
    o?["state"] as? String == "joined" ? .joined((o?["device"] as? [String: Any])?["name"] as? String ?? "") : nil
  }
  /// "Cancelled" only once the server said so, and not when somebody was quicker.
  private func cancel() {
    guard let i = link, !busy else { return }
    busy = true
    Task {
      if await me.revoke(i) {
        let o = try? await Mind.call("GET", "me/invite/" + i.id)
        let was = Self.joined(o)
        withAnimation(Talk.move) { end = was ?? .off }
        if was != nil { await me.load() }
      }
      busy = false
    }
  }
  private func watch() async {
    guard let i = link else { return }
    while !Task.isCancelled, end == nil {
      try? await Task.sleep(for: .seconds(2))
      if Task.isCancelled { return }
      guard let o = try? await Mind.call("GET", "me/invite/" + i.id), end == nil, link == i else { continue }
      if let j = Self.joined(o) {
        withAnimation(Talk.move) { end = j }
        Task { await me.load() }
      } else if o["state"] as? String == "over", !busy {
        withAnimation(Talk.move) { end = .over }
      }
    }
  }

  var body: some View {
    Leaf(title: "הוספת מכשיר") { if let e = end { closing(e) } else if let i = link { waiting(i) } else { form } }
      .scrollDismissesKeyboard(.interactively).task(id: link?.id) { await watch() }.sensoryFeedback(.success, trigger: end) { _, n in
        if case .joined = n { true } else { false }
      }
  }
  @ViewBuilder private var form: some View {
    Lead("יוצרים קישור, פותחים אותו במכשיר החדש, והוא מחובר. בלי סיסמה ובלי הרשמה.")
    Panel(title: "למי המכשיר") {
      Choice(name: "שלי", more: "אותן הנחיות, אותו זיכרון ואותה היסטוריה.", on: !other, hint: "") {
        withAnimation(Talk.move) {
          other = false
          mac = true
          lack = false
        }
      }
      Rule()
      Choice(name: "של מישהו אחר", more: "הנחיות וזיכרון נפרדים. השימוש הוא דרך חשבון Claude שלך.", on: other, hint: "") {
        withAnimation(Talk.move) {
          other = true
          mac = false
        }
      }
    }
    if other {
      VStack(alignment: .leading, spacing: 10) {
        Text("של מי המכשיר").font(.plex(15, .semibold)).foregroundStyle(Paint.dim).padding(.horizontal, 6).accessibilityHidden(true)
        Entry(hint: "שם פרטי", name: "של מי המכשיר", most: 30, text: $name)
        if lack { Text("כדי לדעת למי לפנות, צריך שם.").font(.plex(16, .semibold)).foregroundStyle(Paint.peach).padding(.horizontal, 6) }
        Picker("לשון הפנייה", selection: $she) {
          Text("לפנות בלשון זכר").tag(false)
          Text("לפנות בלשון נקבה").tag(true)
        }.pickerStyle(.segmented)
      }
    }
    Panel {
      Toggle(isOn: $mac) {
        VStack(alignment: .leading, spacing: 3) {
          Text("הפעלת המק").font(.plex(17))
          Text(other && mac ? "מי שיקבל את הקישור יוכל לראות את מה שפתוח במק ולפעול בו." : "מהמכשיר החדש יהיה אפשר לראות את המק ולפעול בו.").font(
            .plex(15)
          ).foregroundStyle(other && mac ? Paint.peach : Paint.dim).lineSpacing(2)
        }
      }.tint(Paint.coral).padding(.vertical, 13)
    }
    Trouble()
    Button(action: make) {
      ZStack {
        Text("יצירת קישור").opacity(busy ? 0 : 1)
        if busy { ProgressView().tint(.black) }
      }.frame(maxWidth: .infinity)
    }.buttonStyle(Pill(strong: true)).disabled(busy)
  }
  @ViewBuilder private func waiting(_ i: Invite) -> some View {
    VStack(spacing: 18) {
      Square(text: i.url.absoluteString)
      TimelineView(.periodic(from: .now, by: 1)) { c in
        let s = max(0, Int(i.until.timeIntervalSince(c.date).rounded(.up)))
        Text(verbatim: "מחכה למכשיר. הקישור תקף עוד " + String(format: "\u{2066}%d:%02d\u{2069}.", s / 60, s % 60)).font(.plex(17, .semibold))
          .monospacedDigit().accessibilityLabel("מחכה למכשיר. הקישור תקף לעשר דקות ולחיבור אחד.")
      }
      Text(
        "סורקים את הקוד במצלמה של המכשיר החדש, או שולחים אליו את הקישור. אני נפתח שם בדפדפן, בלי התקנה. הקישור טוב לחיבור אחד, גם אם סוגרים את הדף הזה."
      ).font(.plex(16)).foregroundStyle(Paint.dim).lineSpacing(3)
    }.multilineTextAlignment(.center).frame(maxWidth: .infinity)
    ShareLink(item: i.url) { Label("שליחת הקישור", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }.buttonStyle(Pill(strong: true))
    HStack(spacing: 8) {
      CopyButton(text: i.url.absoluteString)
      Button("ביטול הקישור", action: cancel).buttonStyle(Pill()).disabled(busy)
    }.frame(maxWidth: .infinity)
    Trouble()
  }
  @ViewBuilder private func closing(_ e: End) -> some View {
    VStack(spacing: 14) {
      switch e {
      case .joined(let n):
        Image(systemName: "checkmark.circle.fill").font(.system(size: 52)).foregroundStyle(Paint.coral).accessibilityHidden(true)
        Text("המכשיר נוסף").font(.plex(24, .semibold))
        if !n.isEmpty { Text(n).font(.plex(17)).foregroundStyle(Paint.dim) }
      case .over:
        Text("הקישור פג").font(.plex(24, .semibold))
        Text("קישור תקף לעשר דקות. אפשר ליצור חדש.").font(.plex(17)).foregroundStyle(Paint.dim)
      case .off:
        Text("הקישור בוטל").font(.plex(24, .semibold))
        Text("אי אפשר להתחבר דרכו יותר.").font(.plex(17)).foregroundStyle(Paint.dim)
      }
    }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 40).padding(.bottom, 10).accessibilityElement(children: .combine)
    if case .joined = e {
      Button {
        dismiss()
      } label: {
        Text("סיום").frame(maxWidth: .infinity)
      }.buttonStyle(Pill(strong: true))
      Button(action: again) { Text("עוד מכשיר").frame(maxWidth: .infinity) }.buttonStyle(Pill())
    } else {
      Button(action: again) { Text("קישור חדש").frame(maxWidth: .infinity) }.buttonStyle(Pill(strong: true))
    }
  }
}
/// The link as a square code, black on white with a wide margin: that is what cameras read best.
private struct Square: View {
  let text: String
  @State private var image: UIImage?
  var body: some View {
    ZStack { if let image { Image(uiImage: image).interpolation(.none).resizable().scaledToFit() } }.frame(width: 216, height: 216).padding(20)
      .background(.white, in: .rect(cornerRadius: 16))
      .accessibilityElement().accessibilityLabel("קוד לסריקה במכשיר החדש").accessibilityAddTraits(.isImage)
      .task(id: text) {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        if let o = f.outputImage, let g = CIContext().createCGImage(o, from: o.extent) { image = UIImage(cgImage: g) }
      }
  }
}

#if DEBUG
/// One page alone, with made-up lines, for pictures.
struct Gallery: View {
  let page: String
  static func fill(_ p: String) {
    Me.shared.pretend(guest: p.hasPrefix("guest"), empty: p.hasSuffix("empty"))
    if p == "history" {
      func t(_ m: Double, _ a: String, _ w: String, _ d: [String] = [], _ by: String = "a", _ from: String = "") -> Turn {
        var x = Turn(asked: a)
        x.at = Date().addingTimeInterval(-m * 60)
        x.answer = w
        x.done = d
        x.by = by
        x.from = from
        return x
      }
      Talk.shared.shelf.pretend([
        t(4, "טיימר ל-10 דקות", "הטיימר פועל.", ["טיימר ל-10 דקות"]),
        t(50, "מה מזג האוויר מחר בירושלים", "מחר בירושלים 14 מעלות, מעונן חלקית.", [], "b", "דפדפן במחשב"),
        t(1500, "תזכיר לי מחר בתשע להתקשר למוסך", "אזכיר מחר בתשע.", ["תזכורת: להתקשר למוסך"]),
      ])
    }
    if p == "join" { Talk.shared.joining = "made-up-code-0000" }
  }
  var body: some View {
    Group {
      if page == "join" {
        Root()
      } else {
        NavigationStack {
          switch page {
          case "rules", "rules-empty", "guest-rules": Lines(rule: true)
          case "notes", "notes-empty": Lines(rule: false)
          case "devices", "guest-devices": Devices()
          case "device": One(id: "d")
          case "add": Adding()
          case "other": Adding(other: true)
          case "code":
            Adding(
              link: Invite([
                "id": "x", "url": Mind.base.appendingPathComponent("join/made-up-code-000000000000000").absoluteString,
                "until": (Date().timeIntervalSince1970 + 581) * 1000,
              ]))
          case "joined": Adding(end: .joined("דפדפן במחשב"))
          case "over": Adding(end: .over)
          case "history": History()
          default: Settings()
          }
        }
      }
    }.environment(\.layoutDirection, .rightToLeft).environment(\.locale, Locale(identifier: "he_IL")).foregroundStyle(Paint.ink).tint(Paint.coral)
      .preferredColorScheme(.dark)
  }
}
#endif
