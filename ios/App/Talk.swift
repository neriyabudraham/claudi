// Talk: one conversation, from "hey" to sleep. It listens, sends, acts and answers; the screens only show what is written here.
import AVFoundation
import SwiftUI

@MainActor @Observable final class Talk {
  static let shared = Talk()
  static var move: Animation { Calm.on ? .easeInOut(duration: 0.18) : .spring(response: 0.44, dampingFraction: 0.80) }

  private(set) var mood: Mood = .asleep {
    didSet {
      Pulse.shared.mood = mood
      UIApplication.shared.isIdleTimerDisabled = mood != .asleep
    }
  }
  private(set) var live = ""  // what he is saying right now
  private(set) var asked = ""
  private(set) var answer = ""
  private(set) var status = ""
  var trouble: String?
  var cards: [Card] = []
  var typing = false
  var linked = Vault.key != nil
  var joining: String?  // a link that connects this phone to an account, waiting for a yes
  var turns: [Turn] { shelf.turns }
  /// He answers aloud unless told not to. (A new key: the old default was silence, and nobody chose it.)
  var voice =
    VoiceMode(rawValue: UserDefaults.standard.string(forKey: "speaks") ?? "")
    ?? (UserDefaults.standard.string(forKey: "voice") == "off" ? .off : .always)
  {
    didSet {
      UserDefaults.standard.set(voice.rawValue, forKey: "speaks")
      if voice == .off { mouth.hush() }
    }
  }
  private(set) var saying = false
  var answered: Bool { !answer.isEmpty || !cards.isEmpty || trouble != nil }

  @ObservationIgnored var keepQuiet = false  // he asked for the music to stay off
  @ObservationIgnored var hadMusic = false
  @ObservationIgnored let shelf = Shelf()
  @ObservationIgnored let ears = Ears()
  @ObservationIgnored let mouth = Mouth()
  @ObservationIgnored private var tick: Task<Void, Never>?
  @ObservationIgnored private var work: Task<Void, Never>?
  @ObservationIgnored private var changedAt = 0.0
  @ObservationIgnored private var leftAt = 0.0
  @ObservationIgnored private var waiting: ((String?) -> Void)?
  @ObservationIgnored private var options: [String] = []
  @ObservationIgnored private var cut = false  // he stopped this answer; the next one is heard again
  @ObservationIgnored private var volume: NSKeyValueObservation?
  @ObservationIgnored private let door = DispatchQueue(label: "mic door", qos: .userInteractive)  // opening the microphone takes a moment, and the ball must not freeze meanwhile
  #if DEBUG
  @ObservationIgnored var pretend = false  // the simulator: no microphone
  #else
  @ObservationIgnored let pretend = false
  #endif

  init() {
    Acts.shared.talk = self
    ears.onText = { [weak self] t in MainActor.assumeIsolated { self?.heard(t) } }
    ears.onTrouble = { [weak self] t in MainActor.assumeIsolated { if let t { self?.fail(t) } } }
    mouth.onState = { [weak self] on in MainActor.assumeIsolated { self?.saying = on } }
  }

  // MARK: waking and sleeping
  func wake() {
    guard linked else { return }
    halt()
    typing = false
    Pulse.shared.wakes += 1
    UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.9)
    withAnimation(Self.move) {
      asked = ""
      answer = ""
      cards = []
      trouble = nil
      status = ""
    }
    Mind.warm()
    Place.refresh()
    Task { await listen(8) }
  }
  func tap() {
    switch mood {
    case .asleep, .trouble: wake()
    case .listening: if live.isEmpty { rest() } else { commit(live) }
    case .speaking:
      mouth.hush()
      if work == nil {
        Task { await listen(8) }
      } else {
        halt()
        Task { await listen(8) }
      }
    case .thinking, .acting:
      halt()
      rest()
    }
  }
  /// Stop whatever is under way.
  private func halt() {
    tick?.cancel()
    tick = nil
    work?.cancel()
    work = nil
    mouth.hush()
    if waiting != nil { pick(nil) }
    live = ""
  }
  func rest() {
    tick?.cancel()
    tick = nil
    if waiting != nil { pick(nil) }
    let quiet = keepQuiet
    let e = ears
    keepQuiet = false
    door.async { e.stop(resume: !quiet) }
    withAnimation(Self.move) {
      mood = .asleep
      live = ""
      status = ""
    }
  }
  func open(_ u: URL) {
    let own = u.scheme == "claudi"
    if own, u.host() == "hey" {
      Bell.press()
      return
    }
    var code: String?
    if own, u.host() == "join" {
      code = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "code" }?.value
    } else if !own, u.path().hasPrefix("/join/") {
      code = u.lastPathComponent
    }
    guard let code, code.range(of: "^[A-Za-z0-9_-]{16,64}$", options: .regularExpression) != nil else { return }
    halt()
    if mood != .asleep { rest() }
    withAnimation(Self.move) {
      typing = false
      joining = code
    }
  }
  func phase(_ p: ScenePhase) {
    switch p {
    case .background:
      leftAt = Ears.now
      tick?.cancel()
      tick = nil
      let e = ears
      let busy = work != nil
      door.async { e.rest(speaking: busy) }
      if work == nil { mouth.hush() }
      if mood == .listening || work == nil {
        mood = .asleep
        live = ""
      }
    case .active:
      if Bell.waiting {
        Bell.waiting = false
        wake()
      } else if leftAt == 0 || Ears.now - leftAt > 60, UserDefaults.standard.object(forKey: "auto") as? Bool ?? true, linked, joining == nil,
        Ears.may, mood == .asleep
      {
        wake()
      }
      leftAt = Ears.now
      meet()
    default: break
    }
  }
  func unlinked() {
    Vault.key = nil
    halt()
    rest()
    shelf.reset()
    Me.shared.clear()
    withAnimation(Self.move) { linked = false }
  }
  /// Signed in on his own page: what was asked here before joins the list of the account.
  func entered() {
    withAnimation(Self.move) { linked = Vault.key != nil }
    meet()
  }
  /// Through a link from another device. It may lead to somebody else's account, so nothing that was here goes along.
  func join(_ code: String) async throws {
    let old = Vault.key
    let key = try await Mind.join(code)
    halt()
    rest()
    shelf.reset()
    Me.shared.clear()
    Vault.key = key
    if let old { Task { _ = try? await Mind.call("DELETE", "me/devices/this", key: old, patience: 8) } }
    withAnimation(Self.move) { joining = nil }
    entered()
  }
  /// Instructions, devices and history: a moment after opening, so that the first question goes first.
  private func meet() {
    guard linked, !pretend else { return }
    Task {
      try? await Task.sleep(for: .milliseconds(900))
      await Me.shared.load(now: !Me.shared.known)
      shelf.sync()
    }
  }
  private func fail(_ s: String) {
    UINotificationFeedbackGenerator().notificationOccurred(.warning)
    withAnimation(Self.move) {
      mood = .trouble
      trouble = s
      status = ""
    }
  }

  // MARK: listening
  private func opened() async throws {
    #if DEBUG
    if pretend { return }
    #endif
    if !ears.running { hadMusic = AVAudioSession.sharedInstance().isOtherAudioPlaying }
    let e = ears
    try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
      door.async {
        do {
          try e.start()
          k.resume()
        } catch { k.resume(throwing: error) }
      }
    }
  }
  private func listen(_ patience: Double) async {
    tick?.cancel()
    live = ""
    status = ""
    mood = .listening
    let me = Ears.now
    changedAt = me
    #if DEBUG
    let ok = pretend ? true : await Ears.allowed()
    #else
    let ok = await Ears.allowed()
    #endif
    guard ok else { return fail("אין לי גישה למיקרופון. מאשרים אותה בהגדרות האייפון, תחת קלודי, ובינתיים אפשר לכתוב.") }
    do { try await opened() } catch {
      note("open: \(error)")
      return fail("המיקרופון תפוס כרגע. אולי יש שיחה פעילה.")
    }
    guard mood == .listening, changedAt == me || !live.isEmpty else { return }
    tick = Task { [weak self] in
      let from = Ears.now
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(50))
        guard let self, !Task.isCancelled, self.mood == .listening else { return }
        let now = Ears.now
        let still = now - self.changedAt
        #if DEBUG
        let quiet = self.pretend ? still : self.ears.quietFor
        #else
        let quiet = self.ears.quietFor
        #endif
        if self.live.isEmpty {
          if now - from > patience, quiet > 1.2 || now - from > patience + 6 {
            if self.waiting != nil { self.pick(nil) } else { self.rest() }
            return
          }
          continue
        }
        let p = Quick.pause(self.live)
        if (quiet >= 0.3 && still >= 0.15 && Quick.match(self.live) != nil) || (quiet >= p && still >= min(0.35, p)) || still >= 2.4 {
          self.commit(self.live)
          return
        }
      }
    }
  }
  func heard(_ t: String) {
    guard mood == .listening, t != live else { return }
    live = t
    changedAt = Ears.now
  }

  // MARK: a request
  func send(_ t: String, typed: Bool = true) {
    halt()
    commit(t, typed: typed)
  }
  private func commit(_ said: String, typed: Bool = false) {
    let t = said.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return }
    tick?.cancel()
    tick = nil
    if ears.running {
      ears.cut()
      ears.deaf = true
    }
    if waiting != nil {
      reply(t)
      return
    }
    UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.7)
    withAnimation(Self.move) {
      asked = t
      live = ""
      answer = ""
      cards = []
      trouble = nil
      status = ""
      mood = .thinking
    }
    work?.cancel()
    work = Task { await run(t, typed) }
  }

  // MARK: aloud
  private var aloud: Bool { voice == .always || voice == .private_ && Sound.private_ }
  private func speaks(_ typed: Bool) -> Bool { aloud && (!typed || voice == .always) }
  /// The way out for sound is open before the first word, also when the microphone is not.
  private func voiced() async {
    let e = ears
    await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in
      door.async {
        if !e.running { Sound.out() }
        k.resume()
      }
    }
  }
  private func spoken() async {
    while mouth.speaking, !mouth.stuck, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(40)) }
    if mouth.stuck {
      note("voice: no sound")
      mouth.hush()
    }
  }
  /// What went wrong, in words and aloud. The sound closes only after he has finished saying it.
  private func failed(_ s: String, _ loud: Bool) async {
    let e = ears
    ears.deaf = true
    door.async { e.shut() }
    fail(s)
    if loud {
      await voiced()
      mouth.say(s)
      await spoken()
      if Task.isCancelled { return }
    }
    work = nil
    door.async { e.stop() }
  }
  private func say(_ s: String, then: @escaping () async -> Void) {
    halt()
    if ears.running {
      ears.cut()
      ears.deaf = true
    }
    work = Task {
      withAnimation(Self.move) { mood = .speaking }
      await voiced()
      guard !Task.isCancelled else { return }
      mouth.feed(s)
      mouth.flush()
      lowVolume()
      await spoken()
      if Task.isCancelled { return }
      work = nil
      await then()
    }
  }
  /// Says an answer, also when he answers in writing. While he speaks: stops him.
  func replay(_ s: String) {
    if saying {
      cut = true
      mouth.hush()
    } else {
      say(s) { self.rest() }
    }
  }
  /// The button with the word: he speaks, or only writes.
  func flip() {
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
    if voice != .off {
      voice = .off
      return
    }
    voice = .always
    guard work == nil else { return }
    let again = mood == .listening
    say("אני כאן.") { if again { await self.listen(8) } else { self.rest() } }
  }
  private static let low = "עוצמת הקול באייפון על אפס. מגבירים בכפתורים שבצד."
  /// He speaks and nothing can be heard: it is written until the volume goes up.
  private func lowVolume() {
    let a = AVAudioSession.sharedInstance()
    guard a.outputVolume < 0.06 else { return }
    withAnimation(Self.move) { trouble = Self.low }
    volume = a.observe(\.outputVolume, options: [.new]) { [weak self] x, _ in
      let v = x.outputVolume
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard let self, v >= 0.06 else { return }
          self.volume = nil
          if self.trouble == Self.low { withAnimation(Self.move) { self.trouble = nil } }
        }
      }
    }
  }

  private func run(_ text: String, _ typed: Bool) async {
    let app = UIApplication.shared
    var bg = UIBackgroundTaskIdentifier.invalid
    bg = app.beginBackgroundTask {
      app.endBackgroundTask(bg)
      bg = .invalid
    }
    defer { if bg != .invalid { app.endBackgroundTask(bg) } }
    var turn = Turn(asked: text)
    var next = "more"
    var left = false
    var on = speaks(typed)
    cut = false
    var loud: Bool { on && !cut && voice != .off }  // switched off or stopped in the middle: quiet to the end
    if let q = Quick.match(text) {
      do {
        guard let line = try await quick(q) else {
          work = nil
          withAnimation(Self.move) { asked = "" }
          rest()
          return
        }
        turn.done = cards.compactMap(\.brief)
        on = speaks(typed)
        if !line.isEmpty, loud {
          await voiced()
          mood = .speaking
          mouth.say(line)
        }
        next = "end"
      } catch {
        keep(turn)
        await failed(error.localizedDescription, speaks(typed))
        return
      }
    } else {
      if loud { Task { await voiced() } }
      let people = await Acts.shared.guess(text)
      let here = await Place.cached()
      var ask: String? = text
      var got: [String] = []
      var round = 0
      do {
        while next == "more", round < 6 {
          round += 1
          next = "end"
          var steps: [[String: Any]] = []
          var began = false
          var ended = false
          for try await e in Mind.ask(ask, got: got.isEmpty ? nil : got.joined(separator: "\n"), here: here, people: people.isEmpty ? nil : people) {
            try Task.checkCancellation()
            switch e.t {
            case "say":
              if !began {
                began = true
                if round > 1 { answer = "" }
                withAnimation(Self.move) {
                  status = ""
                  mood = .speaking
                }
              }
              answer += e.s("d")
              if loud { mouth.feed(e.s("d")) } else { nod() }
            case "fresh":
              answer = ""
              mouth.hush()
              began = false
            case "search":
              withAnimation(Self.move) {
                status = "מחפש: \(e.s("q"))"
                mood = .acting
              }
            case "card": if let c = Card.from(e.o["card"]) { withAnimation(Self.move) { cards.append(c) } }
            case "mac":
              withAnimation(Self.move) {
                mood = .acting
                mac(e)
              }
            case "error": throw MindError.other(e.s("message"))
            case "end":
              ended = true
              steps = e.o["steps"] as? [[String: Any]] ?? []
              next = e.s("next")
              if answer.isEmpty, next != "more" {
                answer = e.s("say")
                if loud { mouth.feed(answer) }
              }
              if let v = e.o["voice"] as? Bool { voice = v ? .always : .off }
              let new = (e.o["kept"] as? [[String: Any]] ?? []).compactMap(Kept.init)
              if !new.isEmpty { withAnimation(Self.move) { cards += new.map { Card(.kept($0.id, $0.text)) } } }
              if let r = e.o["rev"] as? Int, r != Me.shared.rev { Task { await Me.shared.load() } }
            default: break
            }
          }
          try Task.checkCancellation()
          if !ended { throw MindError.offline }
          if loud { mouth.flush() }
          if !steps.isEmpty {
            if answer.isEmpty { withAnimation(Self.move) { mood = .acting } }
            let o = await Acts.shared.run(steps)
            try Task.checkCancellation()
            left = left || o.left
            withAnimation(Self.move) {
              cards += o.cards
              if let t = o.trouble, next != "more" { trouble = t }
            }
            if loud, next != "more", let t = o.trouble { mouth.say(t) }
            got += o.got
            if next == "more", got.isEmpty { got = ["בוצע"] }
          }
          ask = nil
        }
      } catch is CancellationError { return } catch {
        if Task.isCancelled { return }
        turn.answer = answer
        if case MindError.badKey = error {
          unlinked()
          return
        }
        keep(turn)
        closeMac()
        await failed(error.localizedDescription, loud)
        return
      }
      turn.answer = answer
      turn.done = cards.compactMap(\.brief)
    }
    keep(turn)
    if UIAccessibility.isVoiceOverRunning, !loud { AccessibilityNotification.Announcement([answer, trouble ?? ""].joined(separator: " ")).post() }
    if !on, !cut, voice == .always, !answer.isEmpty {
      on = true
      await voiced()
      mouth.feed(answer)
      mouth.flush()
    }  // the voice was switched on while he was writing
    if loud { lowVolume() }
    await spoken()
    if Task.isCancelled { return }
    work = nil
    if left || typed || app.applicationState == .background {
      rest()
    } else {
      if loud { try? await Task.sleep(for: .milliseconds(180)) }
      if mood != .listening, work == nil { await listen(next == "listen" ? 9 : 6) }
    }
  }
  /// Without a voice the mouth still moves a little with the words.
  private func nod() {
    Pulse.shared.voice = 0.55
    Task {
      try? await Task.sleep(for: .milliseconds(140))
      if !mouth.speaking { Pulse.shared.voice = 0 }
    }
  }

  /// Things the phone does by itself, at once. nil: go to sleep.
  private func quick(_ q: Quick.Do) async throws -> String? {
    func done(_ i: String, _ t: String) { withAnimation(Self.move) { cards.append(Card(.done(i, t))) } }
    switch q {
    case .stop, .bye: return nil
    case .voiceOff:
      voice = .off
      done("speaker.slash.fill", "עונה רק בכתב")
      return ""
    case .voiceOn:
      voice = .always
      done("speaker.wave.2.fill", "הקול חזר")
      return "אני כאן."
    case .torch(let on):
      try Acts.shared.torch(on)
      done(on ? "flashlight.on.fill" : "flashlight.off.fill", on ? "הפנס דולק" : "הפנס כבוי")
      return on ? "דולק." : "כבוי."
    case .brighter:
      done("sun.max.fill", "בהירות \(Acts.shared.brighter(0.2))%")
      return ""
    case .darker:
      done("sun.min.fill", "בהירות \(Acts.shared.brighter(-0.2))%")
      return ""
    case .timer(let s):
      let id = try await Clock.timer(s, "")
      withAnimation(Self.move) { cards.append(Card(.timer(id, "", Date().addingTimeInterval(s), s))) }
      return "טיימר \(Quick.to(s))."
    }
  }
  private func mac(_ e: Event) {
    var i = cards.lastIndex { if case .mac(_, .none) = $0.kind { true } else { false } }
    if i == nil {
      cards.append(Card(.mac([], nil)))
      i = cards.count - 1
    }
    guard let i, case .mac(var s, _) = cards[i].kind else { return }
    for k in ["text", "step", "note"] {
      let x = e.s(k)
      if !x.isEmpty, s.last != x { s.append(x) }
    }
    cards[i].kind = .mac(s, e.o["done"] as? Bool)
  }
  private func closeMac() { for i in cards.indices { if case .mac(let s, .none) = cards[i].kind { cards[i].kind = .mac(s, false) } } }

  // MARK: a question back to him, answered by a tap or by voice
  func approve(_ q: String, yes: String) async -> Bool { await put(Card(.approve(q, yes)), ["כן", "לא"], q) == "כן" }
  func choose(_ q: String, _ of: [String]) async -> String? { await put(Card(.choice(q, of)), of, q) }
  private func put(_ c: Card, _ of: [String], _ q: String) async -> String? {
    if aloud {
      await voiced()
      mouth.flush()
      mouth.say(q)
    }
    await spoken()
    withAnimation(Self.move) {
      status = ""
      cards.append(c)
    }
    let got: String? = await withTaskCancellationHandler {
      await withCheckedContinuation { (k: CheckedContinuation<String?, Never>) in
        if Task.isCancelled {
          k.resume(returning: nil)
          return
        }
        waiting = { k.resume(returning: $0) }
        options = of
        Task { await self.listen(25) }
      }
    } onCancel: {
      Task { @MainActor in self.pick(nil) }
    }
    tick?.cancel()
    tick = nil
    if ears.running {
      ears.cut()
      ears.deaf = true
    }
    withAnimation(Self.move) {
      cards.removeAll { $0.id == c.id }
      if !Task.isCancelled {
        mood = .thinking
        live = ""
      }
    }
    return got
  }
  func pick(_ s: String?) {
    let w = waiting
    waiting = nil
    options = []
    w?(s)
  }
  private func reply(_ t: String) {
    let s = Quick.norm(t)
    func has(_ p: String) -> Bool { s.range(of: "(^| )(\(p))( |$)", options: .regularExpression) != nil }
    if options == ["כן", "לא"] {
      if has("לא|אל|בטל|תבטל|ביטול|עזוב|עצור|תעצור") { return pick("לא") }
      if has("כן|בטח|ברור|יאללה|מאשר|אישור|תמחק|למחוק|מחק|קדימה|סבבה|אוקיי|אוקי") { return pick("כן") }
      live = ""
      Task {
        await listen(25)
        status = "אפשר לענות כן או לא"
      }
      return
    }
    if let i = [
      ["ראשון", "הראשון", "ראשונה", "הראשונה"], ["שני", "השני", "שנייה", "השנייה"], ["שלישי", "השלישי", "שלישית", "השלישית"],
      ["רביעי", "הרביעי", "רביעית", "הרביעית"],
    ].firstIndex(where: { $0.contains(s) }), i < options.count {
      return pick(options[i])
    }
    pick(options.first { Quick.norm($0) == s } ?? options.first { Quick.norm($0).contains(s) || s.contains(Quick.norm($0)) } ?? t)
  }

  // MARK: what was said
  private func keep(_ t: Turn) { withAnimation(Self.move) { shelf.add(t) } }
  func forget(_ id: String? = nil) { withAnimation(Self.move) { shelf.forget(id) } }

  #if DEBUG
  /// The simulator has no microphone of its own: the words come in the way the recognizer brings them.
  func rehearse(_ said: String) {
    pretend = true
    wake()
    Task {
      try? await Task.sleep(for: .milliseconds(700))
      var s = ""
      for w in said.split(separator: " ") {
        s += (s.isEmpty ? "" : " ") + w
        heard(s)
        try? await Task.sleep(for: .milliseconds(170))
      }
    }
  }
  func pose(_ m: Mood, live l: String = "", asked a: String = "", answer w: String = "", cards c: [Card] = [], status s: String = "") {
    pretend = true
    Pulse.shared.wakes += 1
    mood = m
    live = l
    asked = a
    answer = w
    cards = c
    status = s
  }
  #endif
}
