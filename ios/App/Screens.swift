// Screens: one full screen that belongs to Claudi. He is large when he listens, and moves down to make room when windows open.
import SwiftUI

struct Root: View {
  @Environment(Talk.self) private var talk
  @AppStorage("taught") private var taught = false
  @State private var mic = Ears.asked
  var body: some View {
    ZStack {
      Paint.night.ignoresSafeArea()
      Stage().ignoresSafeArea()
      if let code = talk.joining {
        Joining(code: code).id(code)
      } else if !talk.linked {
        Step(title: "היי, אני קלודי", text: "מתחברים פעם אחת לחשבון, ומכאן מספיק לדבר איתי.", button: "התחברות") {
          try await Pairing.shared.connect()
          talk.entered()
        }
      } else if !mic {
        Step(title: "עכשיו האוזניים", text: "האייפון ישאל אם מותר לי להשתמש במיקרופון. אני מקשיב רק כשאני ער, ורואים את זה עליי.", button: "המשך") {
          _ = await Ears.allowed()
          withAnimation(Talk.move) { mic = true }
        }
      } else if !taught {
        ScrollView {
          Teach {
            withAnimation(Talk.move) { taught = true }
            if Ears.may { talk.wake() }
          }
        }.scrollBounceBehavior(.basedOnSize).transition(.opacity)
      } else {
        Conversation().transition(.opacity)
      }
    }
    .foregroundStyle(Paint.ink).tint(Paint.coral).environment(\.layoutDirection, .rightToLeft).environment(\.locale, Locale(identifier: "he_IL"))
    .preferredColorScheme(.dark)
  }
}

/// The ball's place on the screen. The ball itself is drawn by the stage, which springs to wherever this is.
struct Ball: View {
  let r: CGFloat
  var press: (() -> Void)?
  @Environment(Talk.self) private var talk
  private var state: String {
    switch talk.mood {
    case .asleep: "ישן"
    case .listening: "מקשיב"
    case .thinking: "חושב"
    case .acting: "עובד"
    case .speaking: "עונה"
    case .trouble: "יש תקלה"
    }
  }
  var body: some View {
    Button {
      if let press { press() } else { talk.tap() }
    } label: {
      Color.clear.contentShape(.circle)
    }.buttonStyle(.plain).frame(width: max(60, r * 2), height: max(60, r * 2))
      .onGeometryChange(for: CGPoint.self) {
        let f = $0.frame(in: .global)
        return CGPoint(x: f.midX, y: f.midY)
      } action: {
        Pulse.shared.center = $0
      }
      .onChange(of: r, initial: true) { Pulse.shared.radius = r }
      .accessibilityLabel("קלודי").accessibilityValue(state).accessibilityHint(
        talk.mood == .asleep || talk.mood == .trouble ? "נגיעה מעירה אותי" : talk.mood == .listening ? "נגיעה שולחת או מפסיקה" : "נגיעה עוצרת")
  }
}

struct Round: View {
  let icon: String, name: String
  var on = false
  let go: () -> Void
  var body: some View { Button(action: go) { RoundFace(icon: icon, on: on) }.buttonStyle(.plain).accessibilityLabel(name) }
}
struct RoundFace: View {
  let icon: String
  var on = false
  var body: some View {
    Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(on ? Paint.coral : Paint.ink).frame(width: 48, height: 48)
      .glassEffect(.regular.interactive(), in: .circle).contentShape(.circle)
  }
}

// MARK: the conversation
struct Conversation: View {
  @Environment(Talk.self) private var talk
  @State private var sheet: Page?
  enum Page: String, Identifiable {
    case history, settings
    var id: String { rawValue }
  }
  enum Shape { case idle, open, docked }
  private var shape: Shape {
    if !talk.cards.isEmpty || talk.answer.count > 170 { return .docked }
    return talk.mood == .asleep && !talk.answered && talk.asked.isEmpty ? .idle : .open
  }
  var body: some View {
    GeometryReader { g in
      let h = g.size.height
      let w = g.size.width
      let s = shape
      let small = h < 520
      let r: CGFloat = s == .docked ? 38 : s == .idle ? min(116, h * 0.15) : min(104, h * 0.135)
      let y: CGFloat = s == .docked ? h - (talk.typing ? 104 : 44) : s == .idle ? h * (small ? 0.40 : 0.45) : h * (small ? 0.66 : 0.70)
      ZStack(alignment: .top) {
        switch s {
        case .idle: Idle(top: y - r, bottom: h - y - r).transition(.opacity)
        case .open: Words(room: y - r - 26, bottom: h - y - r).transition(.opacity)
        case .docked: Answer(bottom: h - y + r + 14).transition(.opacity)
        }
        Ball(r: r).position(x: w / 2, y: y)
        VStack(spacing: 0) {
          HStack {
            Round(icon: "clock.arrow.circlepath", name: "מה ביקשתי עד עכשיו") { sheet = .history }
            Spacer()
            Round(icon: "gearshape.fill", name: "הגדרות") { sheet = .settings }
          }
          .opacity(s == .open && talk.mood != .asleep && talk.mood != .trouble ? 0 : 1).disabled(
            s == .open && talk.mood != .asleep && talk.mood != .trouble
          ).animation(.easeOut(duration: 0.2), value: s)
          Spacer(minLength: 0)
          if s == .docked { Caption().padding(.bottom, talk.typing ? 96 : 40) }
          Bar()
        }.padding(.horizontal, 18).padding(.top, 6)
      }
    }
    .animation(Talk.move, value: shape)
    .sheet(item: $sheet) { p in
      Group { if p == .history { History() } else { Settings() } }.environment(talk).environment(\.layoutDirection, .rightToLeft).environment(
        \.locale, Locale(identifier: "he_IL")
      ).foregroundStyle(Paint.ink).tint(Paint.coral).presentationBackground(Color(red: 0.085, green: 0.066, blue: 0.070)).presentationDragIndicator(
        .visible
      ).preferredColorScheme(.dark)
    }
    .onChange(of: sheet) { if sheet != nil, talk.mood == .listening { talk.rest() } }
  }
}

/// Asleep: a greeting, him, and a few things worth asking.
private struct Idle: View {
  let top: CGFloat, bottom: CGFloat
  @Environment(Talk.self) private var talk
  private var hello: String {
    switch Calendar.current.component(.hour, from: .now) {
    case 5..<12: "בוקר טוב"
    case 12..<17: "צהריים טובים"
    case 17..<22: "ערב טוב"
    default: "לילה טוב"
    }
  }
  private var ideas: [String] {
    let c = Calendar.current
    let late = c.component(.hour, from: .now) >= 15
    return [
      c.component(.weekday, from: .now) >= 5 ? "מתי נכנסת שבת" : "מזג האוויר מחר", late ? "מה ביומן מחר" : "מה ביומן היום", "טיימר ל-10 דקות",
      "אילו תזכורות פתוחות",
    ]
  }
  var body: some View {
    VStack(spacing: 0) {
      VStack(spacing: 6) {
        Text(hello).font(.plex(34, .semibold, .largeTitle))
        Text("נוגעים בי ומדברים").font(.plex(17)).foregroundStyle(Paint.dim)
      }.frame(height: max(0, top - 34), alignment: .bottom).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
      if !talk.typing {
        Flow(gap: 9) { ForEach(ideas, id: \.self) { i in Button(i) { talk.send(i, typed: false) }.buttonStyle(Pill()) } }.padding(.horizontal, 22)
          .frame(height: max(0, bottom - 100), alignment: .center).padding(.bottom, 78)
      }
    }.frame(maxWidth: .infinity)
  }
}
/// Buttons that wrap, centred.
struct Flow: Layout {
  var gap: CGFloat = 8
  private func rows(_ w: CGFloat, _ v: Subviews) -> [[(Int, CGSize)]] {
    var out: [[(Int, CGSize)]] = [[]]
    var x: CGFloat = 0
    for (i, s) in v.enumerated() {
      let z = s.sizeThatFits(.init(width: w, height: nil))
      if x > 0, x + z.width > w {
        out.append([])
        x = 0
      }
      out[out.count - 1].append((i, z))
      x += z.width + gap
    }
    return out
  }
  func sizeThatFits(proposal p: ProposedViewSize, subviews v: Subviews, cache: inout ()) -> CGSize {
    let w = p.width ?? 320
    let r = rows(w, v)
    return CGSize(width: w, height: r.map { $0.map(\.1.height).max() ?? 0 }.reduce(0, +) + gap * CGFloat(max(0, r.count - 1)))
  }
  func placeSubviews(in b: CGRect, proposal p: ProposedViewSize, subviews v: Subviews, cache: inout ()) {
    var y = b.minY
    for r in rows(b.width, v) {
      let w = r.map(\.1.width).reduce(0, +) + gap * CGFloat(r.count - 1)
      let h = r.map(\.1.height).max() ?? 0
      var x = b.midX - w / 2
      for (i, z) in r {
        v[i].place(at: CGPoint(x: x, y: y), proposal: .init(z))
        x += z.width + gap
      }
      y += h + gap
    }
  }
}

/// Large words above him: what is being said, then a short answer.
private struct Words: View {
  let room: CGFloat, bottom: CGFloat
  @Environment(Talk.self) private var talk
  @Environment(\.openURL) private var openURL
  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(spacing: 12) {
          if talk.mood == .listening, !talk.answered || !talk.live.isEmpty {
            Text(talk.live.isEmpty ? "מקשיב" : talk.live).font(.plex(30, .semibold, .title)).foregroundStyle(
              talk.live.isEmpty ? Paint.dim : Paint.ink
            ).contentTransition(.opacity).animation(.easeOut(duration: 0.16), value: talk.live)
          } else if talk.answered {
            if !talk.asked.isEmpty { Text(talk.asked).font(.plex(16)).foregroundStyle(Paint.dim).accessibilityLabel("ביקשת: " + talk.asked) }
            if !talk.answer.isEmpty {
              Text(talk.answer).font(.plex(talk.answer.count > 90 ? 22 : 27, .semibold, .title2)).textSelection(.enabled).contentTransition(.opacity)
                .animation(.easeOut(duration: 0.16), value: talk.answer)
            }
            Aloud()
            Trouble()
          } else {
            Text(talk.asked).font(.plex(30, .semibold, .title)).foregroundStyle(Paint.ink.opacity(0.72))
          }
        }.multilineTextAlignment(.center).lineSpacing(4).frame(maxWidth: .infinity).padding(.horizontal, 26).padding(.vertical, 10).frame(
          minHeight: max(0, room), alignment: .bottom)
      }.frame(height: max(0, room)).defaultScrollAnchor(.bottom).scrollBounceBehavior(.basedOnSize).mask(
        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12)], startPoint: .top, endPoint: .bottom))
      Spacer(minLength: 0)
      Text(talk.status).font(.plex(16)).foregroundStyle(Paint.dim).lineLimit(2).multilineTextAlignment(.center).padding(.horizontal, 30).frame(
        height: max(0, bottom - 84), alignment: .top
      ).padding(.bottom, 62).contentTransition(.opacity)
    }
  }
}
/// Speaks or writes: always there in a word, not only in a picture.
private struct VoiceFace: View {
  let mode: VoiceMode
  var body: some View {
    HStack(spacing: 7) {
      Image(systemName: mode.icon).font(.system(size: 17, weight: .semibold)).contentTransition(.symbolEffect(.replace))
      Text(mode.word).font(.plex(15.5, .semibold))
    }
    .foregroundStyle(mode == .off ? Paint.ink : Paint.coral).padding(.horizontal, 16).frame(minHeight: 48).glassEffect(
      .regular.interactive(), in: .capsule
    ).contentShape(.capsule)
  }
}
/// To hear an answer (again), or to stop him.
private struct Aloud: View {
  @Environment(Talk.self) private var talk
  var body: some View {
    if !talk.answer.isEmpty, talk.saying || talk.mood == .asleep || talk.mood == .listening || talk.mood == .trouble {
      Button {
        talk.replay(talk.answer)
      } label: {
        Label(talk.saying ? "לעצור" : "להשמיע", systemImage: talk.saying ? "stop.fill" : "speaker.wave.2.fill").contentTransition(
          .symbolEffect(.replace))
      }.buttonStyle(Pill())
    }
  }
}
private struct Trouble: View {
  @Environment(Talk.self) private var talk
  var body: some View {
    if let t = talk.trouble {
      VStack(spacing: 12) {
        Text(t).font(.plex(18, .semibold)).foregroundStyle(Paint.peach)
        if t.contains("הגדרות") { Button("פתיחת ההגדרות") { Task { await Acts.shared.go(UIApplication.openSettingsURLString) } }.buttonStyle(Pill()) }
      }
    }
  }
}

/// The answer with its windows.
private struct Answer: View {
  let bottom: CGFloat
  @Environment(Talk.self) private var talk
  var body: some View {
    ScrollViewReader { to in
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          Text(talk.asked).font(.plex(16)).foregroundStyle(Paint.dim).padding(.horizontal, 4).accessibilityLabel("ביקשת: " + talk.asked)
          if !talk.answer.isEmpty {
            Text(talk.answer).font(.plex(talk.answer.count > 170 ? 18 : 22, talk.answer.count > 170 ? .regular : .semibold, .title3)).lineSpacing(4)
              .textSelection(.enabled).padding(.horizontal, 4).padding(.bottom, 4).contentTransition(.opacity).animation(
                .easeOut(duration: 0.16), value: talk.answer)
          }
          Aloud().padding(.horizontal, 4)
          Trouble().padding(.horizontal, 4)
          ForEach(talk.cards) { c in
            CardView(card: c).id(c.id).transition(
              Calm.on ? .opacity : .asymmetric(insertion: .modifier(active: Rise(on: true), identity: Rise(on: false)), removal: .opacity))
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, 66).padding(.bottom, bottom + 26)
      }.scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
        .mask(
          VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 62)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 46)
            Color.clear.frame(height: max(0, bottom - 20))
          }
        )
        .onChange(of: talk.cards.count) {
          if let c = talk.cards.last {
            switch c.kind {
            case .approve, .choice: withAnimation(Talk.move) { to.scrollTo(c.id, anchor: .bottom) }
            default: break
            }
          }
        }
    }
  }
}
/// A window rises out of him.
private struct Rise: ViewModifier {
  let on: Bool
  func body(content c: Content) -> some View {
    c.scaleEffect(on ? 0.62 : 1, anchor: .bottom).offset(y: on ? 190 : 0).opacity(on ? 0 : 1).blur(radius: on ? 7 : 0)
  }
}
/// Above the small ball: what he says now, or what is being done.
private struct Caption: View {
  @Environment(Talk.self) private var talk
  var body: some View {
    let t = talk.live.isEmpty ? talk.status : talk.live
    Text(t).font(.plex(18, .semibold)).foregroundStyle(talk.live.isEmpty ? Paint.dim : Paint.ink).multilineTextAlignment(.center).lineLimit(3)
      .truncationMode(.head).padding(.horizontal, 16).padding(.vertical, 9).background {
        if !t.isEmpty { RoundedRectangle(cornerRadius: 14).fill(Paint.night.opacity(0.86)) }
      }.contentTransition(.opacity).animation(.easeOut(duration: 0.16), value: t).allowsHitTesting(false)
  }
}

private struct Bar: View {
  @Environment(Talk.self) private var talk
  @State private var text = ""
  @FocusState private var focus: Bool
  private func send() {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return }
    text = ""
    talk.send(t)
    focus = true
  }
  var body: some View {
    @Bindable var talk = talk
    if talk.typing {
      HStack(spacing: 10) {
        Round(icon: "mic.fill", name: "חזרה לדיבור") {
          talk.typing = false
          focus = false
          talk.wake()
        }
        TextField("", text: $text, prompt: Text("מה לעשות?").foregroundStyle(Paint.dim)).font(.plex(17)).submitLabel(.send).focused($focus).onSubmit(
          send
        ).padding(.horizontal, 16).frame(minHeight: 48).glassEffect(.regular, in: .rect(cornerRadius: 15)).accessibilityLabel("כתיבה לקלודי")
        Round(icon: "arrow.up", name: "שליחה", on: true, go: send).opacity(text.isEmpty ? 0.45 : 1).disabled(text.isEmpty)
      }.padding(.bottom, 10).onAppear { focus = true }.onChange(of: focus) {
        if !focus, text.isEmpty {
          Task {
            try? await Task.sleep(for: .milliseconds(200))
            if !focus, text.isEmpty { withAnimation(Talk.move) { talk.typing = false } }
          }
        }
      }
    } else {
      HStack {
        Round(icon: "keyboard", name: "לכתוב במקום לדבר") {
          if talk.mood == .listening { talk.rest() }
          withAnimation(Talk.move) { talk.typing = true }
        }
        Spacer()
        Menu {
          Picker("מתי לדבר", selection: $talk.voice) { ForEach(VoiceMode.allCases) { Label($0.title, systemImage: $0.icon).tag($0) } }
        } label: {
          VoiceFace(mode: talk.voice)
        } primaryAction: {
          talk.flip()
        }
        .accessibilityLabel("הקול של קלודי").accessibilityValue(talk.voice.title).accessibilityHint(
          "נגיעה מחליפה בין דיבור לכתב, לחיצה ארוכה פותחת אפשרויות")
      }.padding(.bottom, 14)
    }
  }
}

// MARK: first time
/// A link that connects this phone. Whose account it leads to is not known here, so it never happens by itself.
private struct Joining: View {
  let code: String
  @Environment(Talk.self) private var talk
  var body: some View {
    let on = talk.linked
    let last = on && Me.shared.known && !Me.shared.owner && Me.shared.devices.count < 2
    let first = "הקישור שקיבלת מחבר אותי לכאן, בלי סיסמה ובלי הרשמה. מה שאומרים לי עובר דרך השרת והחשבון של מי ששלח אותו."
    let again =
      "האייפון כבר מחובר. החיבור מהקישור יבוא במקומו, ומה שנשמר כאן עד עכשיו יימחק מהאייפון."
      + (last ? " זה המכשיר היחיד בחיבור הקודם, ולכן גם ההנחיות והזיכרון שלו יימחקו." : "")
    Step(
      title: on ? "להחליף את החיבור?" : "לחבר את האייפון הזה?", text: on ? again : first, button: on ? "להחליף" : "לחבר ולהתחיל",
      go: { try await talk.join(code) }, other: on ? "להשאיר כמו שזה" : "לא עכשיו", no: { withAnimation(Talk.move) { talk.joining = nil } })
  }
}

private struct Step: View {
  let title: String, text: String, button: String, go: () async throws -> Void
  var other = "", no: () -> Void = {}
  @Environment(\.dynamicTypeSize) private var size
  @State private var busy = false
  @State private var trouble: String?
  private func press() {
    guard !busy else { return }
    busy = true
    trouble = nil
    Task {
      do { try await go() } catch is CancellationError {} catch { withAnimation(Talk.move) { trouble = error.localizedDescription } }
      busy = false
    }
  }
  private var words: some View {
    VStack(spacing: 14) {
      Text(title).font(.plex(34, .semibold, .largeTitle)).accessibilityAddTraits(.isHeader)
      Text(text).font(.plex(18)).foregroundStyle(Paint.dim).lineSpacing(4)
      if let trouble { Text(trouble).font(.plex(16.5, .semibold)).foregroundStyle(Paint.peach) }
      Button(action: press) {
        ZStack {
          Text(button).opacity(busy ? 0 : 1)
          if busy { ProgressView().tint(Paint.night) }
        }.frame(maxWidth: .infinity)
      }.buttonStyle(Pill(strong: true)).padding(.top, 14).disabled(busy)
      if !other.isEmpty { Button(action: no) { Text(other).frame(maxWidth: .infinity) }.buttonStyle(Pill()).disabled(busy) }
    }
  }
  var body: some View {
    GeometryReader { g in
      if size.isAccessibilitySize {
        // Very large letters: the character stands above the words, and the page scrolls.
        ScrollView {
          VStack(spacing: 18) {
            Ball(r: 58, press: press).padding(.top, 24)
            words.multilineTextAlignment(.center)
          }.frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.bottom, 28)
        }
      } else {
        ZStack(alignment: .bottom) {
          Ball(r: min(120, g.size.height * 0.155), press: press).position(x: g.size.width / 2, y: g.size.height * 0.34)
          words.multilineTextAlignment(.center).padding(.horizontal, 30).padding(.bottom, 28).background(alignment: .bottom) {
            LinearGradient(colors: [.clear, Paint.night.opacity(0.9)], startPoint: .top, endPoint: .center).padding(.top, -50).ignoresSafeArea(
              edges: .bottom
            ).allowsHitTesting(false)
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }.onAppear {
      Pulse.shared.mood = .speaking
      Pulse.shared.wakes += 1
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { if Talk.shared.mood == .asleep { Pulse.shared.mood = .listening } }
    }.onDisappear { Pulse.shared.mood = Talk.shared.mood }
  }
}

/// How to teach the iPhone the words that wake him.
struct Teach: View {
  var first = true
  let done: () -> Void
  init(first: Bool = true, done: @escaping () -> Void) {
    self.first = first
    self.done = done
  }
  private let steps = [
    "מוסיפים את «היי קלודי» לאפליקציית הקיצורים. נפתח חלון של אפל, ומאשרים בו.",
    "בהגדרות האייפון נכנסים אל נגישות, ואז אל קיצורים קוליים. ברשימת הפעולות, תחת קיצורים, בוחרים את «היי קלודי».",
    "כותבים את המשפט היי קלודי, ואומרים אותו שלוש פעמים.",
  ]
  @AppStorage("hey") private var has = false
  @State private var adding = false
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      if first { Ball(r: 58, press: {}).frame(maxWidth: .infinity).padding(.top, 24).padding(.bottom, 10).accessibilityHidden(true) }
      VStack(alignment: .leading, spacing: 8) {
        Text("שאתעורר כשאומרים היי קלודי").font(.plex(28, .semibold, .title)).accessibilityAddTraits(.isHeader)
        Text("מלמדים את האייפון פעם אחת, וזה עובד מכל מסך כשהוא פתוח. כשהוא נעול, הוא יבקש קודם לפתוח אותו.").font(.plex(17)).foregroundStyle(
          Paint.dim
        ).lineSpacing(3)
      }
      VStack(alignment: .leading, spacing: 0) {
        ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
          if i > 0 { Divider().overlay(Paint.line) }
          HStack(alignment: .top, spacing: 14) {
            Group { if i == 0, has { Image(systemName: "checkmark").fontWeight(.bold).accessibilityLabel("בוצע") } else { Text("\(i + 1)") } }.font(
              .plex(17, .semibold)
            ).foregroundStyle(Paint.coral).frame(width: 34, height: 34).background(Paint.coral.opacity(0.15), in: .rect(cornerRadius: 10))
            Text(s).font(.plex(17)).lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
          }.padding(.vertical, 13).accessibilityElement(children: .combine)
        }
      }.padding(.horizontal, 16).background(.white.opacity(0.055), in: .rect(cornerRadius: 18)).overlay(
        RoundedRectangle(cornerRadius: 18).strokeBorder(Paint.line, lineWidth: 0.7))
      VStack(spacing: 10) {
        Button {
          if has { Task { await Acts.shared.go("App-prefs:ACCESSIBILITY") } } else { adding = true }
        } label: {
          Text(has ? "פתיחת ההגדרות" : "הוספת «היי קלודי»").frame(maxWidth: .infinity)
        }.buttonStyle(Pill(strong: true))
        if !has {
          Button {
            Task { await Acts.shared.go("App-prefs:ACCESSIBILITY") }
          } label: {
            Text("כבר הוספתי, לפתיחת ההגדרות").frame(maxWidth: .infinity)
          }.buttonStyle(Pill())
          Link(destination: Hey.page) {
            Text("החלון לא נפתח? מורידים את הקיצור מהאתר").font(.plex(15.5, .semibold)).foregroundStyle(Paint.coral).frame(
              maxWidth: .infinity, minHeight: 44)
          }
        }
        Button(action: done) { Text(first ? "המשך" : "סגירה").frame(maxWidth: .infinity) }.buttonStyle(Pill())
      }
      Text("אפשר גם בלי מילים: כפתור במסך הנעילה או במרכז הבקרה, ווידג׳ט במסך הבית, או נגיעה כפולה בגב האייפון (נגישות, מגע, נגיעה בגב).").font(
        .plex(15.5)
      ).foregroundStyle(Paint.dim).lineSpacing(3)
    }.padding(.horizontal, 20).padding(.bottom, 30)
      .sheet(isPresented: $adding) {
        Hey.Sheet { ok in
          adding = false
          if ok { withAnimation(Talk.move) { has = true } }
        }.ignoresSafeArea()
      }
      .task { if let a = await Hey.added() { has = a } }
      .onAppear { if first { Pulse.shared.mood = .listening } }.onDisappear { if first { Pulse.shared.mood = Talk.shared.mood } }
  }
}
