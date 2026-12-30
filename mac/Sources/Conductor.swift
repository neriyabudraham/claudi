// Conductor: who has the floor. Wakes on the name, decides when a sentence ended, lets go when the talk is over.
import AppKit

final class Conductor: ObservableObject {
  static let shared = Conductor()
  private(set) static var live = false  // live = the app itself, not a command line check
  static func note(_ s: String) { DispatchQueue.main.async { if live, shared.busy { shared.progress(s) } } }
  let ears = Ears(), mouth = Mouth()
  var stage: Stage?
  static let waits: Set<String> = ["מתחבר…", Local.waits]  // not a trouble: soon
  @Published private(set) var trouble: String? = "מתחבר…"
  @Published private(set) var hearing: String?
  @Published private(set) var hoarse: String?  // why the natural voice does not answer
  @Published private(set) var awake = false
  @Published var listening = true
  private var brain: Brain?
  private(set) var busy = false, acting = false, released = false
  private(set) var saidThisTurn = "", own = "", lastSaid = "", lastSaidAt: Date?
  var held: (what: String, at: Date)?
  // What they have asked for, sentence by sentence: this is what the gate (Gate.swift) goes by.
  private(set) var turn: [String] = [], replied: String?  // since they turned to him; and what he had asked them, when this is their answer
  private var question: (text: String, at: Date)?, spoken: [(text: String, at: Date)] = [], used = false, followed = false, alone = false
  func lately() -> [String] { spoken.filter { $0.at.timeIntervalSinceNow > -1800 }.map(\.text) }
  var consent: [String] { (turn.last.map(Gate.yes) == true ? replied.map { [$0] } ?? [] : []) + turn }
  var away: Bool { afar }
  private var text = "", changed = Date.distantPast, active = Date.distantPast, hushed = Date.distantPast, reply = "", timer: Timer?, t0 = Date(),
    first = true, mute = false
  private var piece = "", fresh = true, readUntil = Date.distantPast, talkAt = Date.distantPast, talking = false  // the bubble: what it holds, until when it stays, when text last arrived
  private var sign = Date(), late = false  // last sign of life from Claude or from a tool
  private var link = Date(), nudges = 0  // the same, not counting their own new sentences
  var onDone: ((String) -> Void)?  // self-test

  static let name = "(קלודי|קלאודי|קלאודיה|קלודיה|קלוודי|claudi|claudie|cloudy|claudy)"
  static let wake = try! NSRegularExpression(
    pattern: "(^|[\\s,.!?])((היי|הי|אי|הלו|hey|hi|אהלן|שמע|שמעי|תגיד|תגידי|בוקר טוב|ערב טוב),?\\s+)\(name)|(^|[.!?]\\s*)\(name)(?=[\\s,.!?]|$)",
    options: .caseInsensitive)
  static func afterWake(_ s: String) -> String? {
    let n = s as NSString
    guard let m = wake.matches(in: s, range: NSRange(location: 0, length: n.length)).last else { return nil }
    return n.substring(from: m.range.location + m.range.length).trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?־-\n"))
  }
  static func words(_ s: String) -> [String] { s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty } }
  static func isStop(_ s: String) -> Bool {
    let w = words(s).filter { !["קלודי", "קלאודי", "היי"].contains($0) }
    return !w.isEmpty && w.count <= 3 && ["עצור", "תעצור", "עצרי", "סטופ", "stop", "די", "מספיק", "רגע", "שקט", "תפסיק"].contains(w[0])
      && w.allSatisfy { ["עצור", "תעצור", "עצרי", "סטופ", "stop", "די", "מספיק", "רגע", "שקט", "תפסיק", "אחד", "עם", "זה"].contains($0) }
  }
  static func isBye(_ s: String) -> Bool {
    s.range(
      of:
        "^\\s*(אוקיי|אוקי|טוב|מעולה|סבבה|יופי|אחלה)?[,.]?\\s*(תודה( רבה)?( לך)?( קלודי| קלאודי)?|תודה,? זהו|זהו( זה)?|ביי( ביי)?( קלודי| קלאודי)?|להתראות|אתה משוחרר|משוחרר|לך לישון|לילה טוב( קלודי| קלאודי)?|זה הכל|לא צריך כלום)[.! ]*$",
      options: .regularExpression) != nil
  }
  static func pause(_ s: String) -> Double {  // how much silence ends this sentence
    let w = words(s)
    guard let l = w.last else { return 1 }
    if [
      "ו", "או", "של", "את", "עם", "על", "אל", "ל", "ב", "ש", "כי", "אם", "אז", "גם", "אבל", "וגם", "כמו", "לפני", "אחרי", "בתוך", "אה", "אמ", "אממ",
      "ואז", "בשביל", "כדי", "שלי", "הזה", "איזה", "תפתח", "תחפש", "תשלח", "תכתוב", "לי", "לו", "לה", "and", "the", "to",
    ].contains(l) {
      return w.count < 3 ? 1.0 : 1.25
    }
    if s.hasSuffix(",") { return 1.1 }
    return w.count == 1 ? 0.75 : s.hasSuffix("?") || s.hasSuffix(".") ? 0.5 : 0.62
  }

  func start(mute: Bool = false, mic: Bool = true) {
    Self.live = true
    self.mute = mute
    ears.onText = { [weak self] in self?.heard($0) }
    ears.onLevel = { [weak self] in self?.stage?.char.mic = CGFloat($0) }
    ears.onState = { [weak self] s in
      DispatchQueue.main.async {
        self?.hearing = s
        self?.refresh()
      }
    }
    mouth.onSad = { [weak self] in if self?.hoarse != $0 { self?.hoarse = $0 } }
    mouth.onFirst = { [weak self] in
      guard let self else { return }
      log("voice out \(Int(Date().timeIntervalSince(self.t0) * 1000)) ms")
    }
    mouth.onLevel = { [weak self] in self?.stage?.char.voice = CGFloat($0) }
    mouth.onSpeaking = { [weak self] s in
      guard let self else { return }
      if !s {
        self.hushed = Date()
        self.active = Date()
        self.readUntil = max(self.readUntil, Date().addingTimeInterval(3))
      }
      self.refresh()
    }
    Server.shared.onBridge = { [weak self] in if Config.shared.brain == .bridge { self?.connect() } }
    Server.shared.start()
    connect()
    if !mute { mouth.warm() }
    if mic { Task { await ears.start() } }
    timer = Timer(timeInterval: 0.033, repeats: true) { [weak self] _ in self?.tick() }
    RunLoop.main.add(timer!, forMode: .common)
  }
  func connect() {
    brain?.close()
    busy = false
    Know.fresh()
    Crew.shared.rest()
    if Config.shared.brain != .cli { Cli.shared.leave() }
    if Config.shared.brain != .app { ClaudeApp.shared.leave() }
    let ev = BrainEvents(
      text: { [weak self] in self?.speak($0) }, tool: { [weak self] in self?.tool($0) }, done: { [weak self] in self?.done() },
      alive: { [weak self] in self?.alive() },
      state: { [weak self] s in
        self?.trouble = s
        self?.refresh()
        if let s { log("brain: \(s)") }
      })
    let b = Seat.main.brain(ev)
    brain = b
    trouble = "מתחבר…"
    knows = Prompt.kept()
    linked = Links.shared.card()
    mice = Pointer.now
    b.open()
  }

  // hearing
  private func echo(_ s: String) -> Bool {  // our own voice coming back through the microphone
    guard mouth.speaking || Date().timeIntervalSince(hushed) < 1.2 else { return false }
    let w = Self.words(s)
    let own = Set(mouth.recent.flatMap(Self.words))
    guard !w.isEmpty else { return true }
    return Double(
      w.filter { x in own.contains(x) || own.contains { $0.count > 3 && x.count > 3 && ($0.hasPrefix(x.prefix(4)) || $0.hasSuffix(x.suffix(4))) } }
        .count) / Double(w.count) >= 0.6
  }
  private func heard(_ all: String) {
    guard listening else { return }
    var s = all
    if let a = Self.afterWake(s) {
      if !awake { wake(call: a.isEmpty) }
      s = a
      if a.isEmpty {
        text = ""
        changed = Date()
        active = Date()
        return
      }
    }
    guard awake else {
      text = s
      changed = Date()
      return
    }
    if echo(s) { if text.isEmpty { return } }
    let q = known(s)
    let hush = q?.name.hasPrefix("his voice is off") == true
    if hush, mouth.speaking { mouth.hush() }  // "תשתוק" works while the word is still being said
    if Self.isStop(s), !hush, busy || mouth.speaking || Crew.shared.active || Runs.shared.active {
      if Config.shared.quiet || !Self.half.contains(Quick.norm(s)) {
        stop()
        return
      }  // with the voice on, "תפסיק" may still become "תפסיק לדבר"
      mouth.hush()
    }
    if s != text {
      text = s
      changed = Date()
      active = Date()
      stage?.me.text = Config.shared.captions ? s : ""
    }
    if mouth.speaking, !echo(s), Self.words(s).count >= 2 {
      mouth.hush()
      overlap = true
    }  // they are talking: be quiet, keep working
    refresh()
  }
  private func tick() {
    stage?.follow()
    let now = Date()
    let talk = Config.shared.quiet && now.timeIntervalSince(talkAt) < 0.35
    if talk { stage?.char.voice = 0.3 + 0.4 * abs(sin(now.timeIntervalSinceReferenceDate * 13)) } else if talking { stage?.char.voice = 0 }
    if talk != talking {
      talking = talk
      refresh()
    }  // the face talks while the text arrives
    if !busy, !mouth.speaking, now > readUntil, stage?.him.text.isEmpty == false { stage?.him.text = "" }
    if !news.isEmpty, !busy, text.isEmpty, !mouth.speaking, now > readUntil, here {
      let n = news.removeFirst()
      say(n, Self.reading(n) + 3)
    }
    if !busy || Tools.running > 0 { link = now }
    if nudges < 2, now.timeIntervalSince(link) > 20 {
      link = now
      if brain?.again() == true {
        nudges += 1
        fresh = true
        log("nothing from Claude for 20 s: asked again")
      }
    }  // natural pauses end by themselves within 14 s
    if busy, !late, Tools.running == 0, now.timeIntervalSince(sign) > 9 {
      late = true
      log("no sign of Claude for 9 s")
      show(
        brain?.packing == true
          ? "רגע, מסדר לעצמי את כל מה שעשינו. עוד מעט ממשיך." : Config.shared.brain == .local ? "רגע, המודל במחשב עוד חושב…" : "רגע, קלוד מתעכב…", 60)
    }
    if !awake {
      if !text.isEmpty, ears.quietFor > 1.4 || text.count > 300, now.timeIntervalSince(changed) > 0.8 || text.count > 300 {
        text = ""
        ears.cut()
      }
      return
    }
    if !text.isEmpty {
      let still = now.timeIntervalSince(changed)
      let p = Self.pause(text)
      if busy || Crew.shared.active || Runs.shared.active, still >= 0.4, Self.half.contains(Quick.norm(text)) {
        stop()
        return
      }
      if known(text) != nil, ears.quietFor >= 0.3, still >= 0.15 {
        commit()
        return
      }  // nothing to think about: no reason to wait for the end of a longer sentence
      if (ears.quietFor >= p && still >= min(0.35, p)) || still >= 2.4 { commit() }  // 2.4: a noisy room where silence never comes
      return
    }
    if !busy, !mouth.speaking, now.timeIntervalSince(active) > (first ? max(6, Config.shared.linger) : Config.shared.linger) { release() }
  }
  private func commit() {
    let s = text.trimmingCharacters(in: .whitespaces)
    text = ""
    ears.cut()
    active = Date()
    guard !s.isEmpty, !echo(s), !(s == lastSaid && Date().timeIntervalSince(lastSaidAt ?? .distantPast) < 1.2) else {
      stage?.me.text = ""
      return
    }
    log("heard \(s.count) chars, \(Int(min(9, ears.quietFor) * 1000)) ms after the last sound")
    lastSaid = s
    lastSaidAt = Date()
    first = false
    afar = false
    if Self.isBye(s) {
      if busy {
        brain?.interrupt()
        Hands.shared.stop()
      }
      stage?.me.text = s
      say("סגור.")
      release()
      return
    }
    if let q = known(s) {
      quickly(q, s)
      return
    }
    ask(s)
  }
  // Instant commands (Quick.swift). What was done goes along with the next sentence, so Claude is never surprised by the screen.
  private static let half: Set<String> = ["תפסיק", "די", "מספיק"]
  private var seen: (String, Bool, Quick?) = ("", false, nil), aside: [String] = []
  private var linked = ""  // and the connected tools
  var knows = ""  // the instructions and the memory as Claude last saw them
  private func known(_ s: String) -> Quick? {
    if seen.0 != s || seen.1 != Config.shared.quiet { seen = (s, Config.shared.quiet, Quick.match(s)) }
    return seen.2.flatMap { !busy || $0.always ? $0 : nil }
  }
  private func quickly(_ q: Quick, _ s: String, far: Bool = false) {
    Diary.shared.add("you", s)
    let mine = !far && !busy && !Self.isStop(s)
    if mine { Shared.shared.said(s, more: false) }  // in the middle of a request it is not a request of its own
    stage?.me.text = Config.shared.captions ? s : ""
    if !busy {
      Hands.shared.arm()
      released = false
      acting = true
      refresh()
    }
    let t = Date()
    let was = busy
    Task.detached(priority: .userInitiated) {
      do {
        let r = try await q.run()
        await MainActor.run {
          log("quick \(q.name.prefix(40)) \(Int(Date().timeIntervalSince(t) * 1000)) ms")
          self.aside = self.aside.suffix(5) + [q.name]
          if !was { self.acting = false }
          self.active = Date()
          if !r.isEmpty { self.say(r, aloud: !far) }
          Diary.shared.add("done", r.isEmpty ? "בוצע." : r)
          if mine { Shared.shared.answered(r.isEmpty ? "בוצע." : r) }
          self.refresh()
          self.fade(s)
        }
      } catch {
        await MainActor.run {
          log("quick \(q.name.prefix(40)) failed: \(error.localizedDescription.prefix(80))")
          if !was { self.acting = false }
          if far { self.afar = true }
          self.ask(s)
        }
      }
    }
  }
  private func fade(_ shown: String) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { if self.text.isEmpty, self.stage?.me.text == shown { self.stage?.me.text = "" } }
  }
  private func begin(_ said: [String]) {
    turn = said
    saidThisTurn = said.joined(separator: " ")
    own = ""
    replied = nil
    reply = ""
    piece = ""
    fresh = true
    used = false
    followed = false
  }
  private func ask(_ s: String) {
    if busy {
      replied = nil
    } else {
      begin([])
      replied = keyed ? nil : question.flatMap { $0.at.timeIntervalSinceNow > -900 ? $0.text : nil }
      stage?.him.text = ""
    }
    question = nil
    alone = false
    followed = false
    Diary.shared.add("you", s)
    if !afar { Shared.shared.said(s, more: busy) }
    saidThisTurn += " " + s
    turn.append(s)
    if !keyed {
      own += " " + s
      spoken = spoken.suffix(14) + [(s, Date())]
    }
    released = false
    t0 = Date()
    alive(false)
    nudges = 0
    Hands.shared.arm()
    if let t = trouble, brain == nil || !Self.waits.contains(t) && t != told, !busy { show(t, 6) }
    told = ""
    let kept = Prompt.kept()
    let new = kept == knows ? "" : "[what the user asked to keep has changed. From now on this is all of it:\n\(kept.isEmpty ? "nothing" : kept)]\n"
    knows = kept
    let card = Links.shared.card()
    let tools = card == linked ? "" : "[the connected tools have changed. Now they are:\n\(card.isEmpty ? "none" : card)]\n"
    linked = card
    let rule = Pointer.now == mice ? "" : "[the user changed the setting of the mouse. From now on: \(Pointer.now.rule)]\n"
    mice = Pointer.now
    let steering = busy
    let cut = overlap
    let did = aside.isEmpty ? "" : "[done for the user since your last message, without you: \(aside.joined(separator: "; "))]\n"
    overlap = false
    aside = []
    busy = true
    refresh()
    let crew = [Crew.shared.note, Runs.shared.note].filter { !$0.isEmpty }.joined(separator: ". ")
    let how =
      afar
      ? "He wrote this from his phone and does not see the Mac\(Remote.locked ? ", which is locked: the mouse and the screen are out of reach" : ""). Work in the background (page, shell, helpers) and touch the screen only when he asks for something on it; write the answer itself, whole, because the text is all he gets"
      : "Your voice is \(Config.shared.quiet ? "off" : "ON: this will be heard, so say it in one short spoken sentence")"
    DispatchQueue.global(qos: .userInitiated).async {
      let c = Hands.shared.context()
      DispatchQueue.main.async {
        if self.brain?.bare == true {
          self.brain?.say(s)
          return
        }
        self.brain?.say(
          "\(new)\(tools)\(rule)\(did)\(steering ? "[said while you are working]\n" : "")\(cut ? "[the user talked over your last answer and did not hear all of it; if it still matters, fold it into this answer]\n" : "")\(s)\n\n[\(c). \(crew.isEmpty ? "" : crew + ". ")\(how)]"
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { Hands.shared.told() }
      }
    }
    fade(s)
  }

  // answering
  private func speak(_ d: String) {
    if Hands.shared.stopped { return }
    let ink = !d.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    if reply.isEmpty, ink { log("first word \(Int(Date().timeIntervalSince(t0) * 1000)) ms") }
    reply += d
    if !mute, !afar { mouth.feed(d) }
    if ink {
      busy = true
      talkAt = Date()
      if fresh {
        fresh = false
        piece = ""
      }
    }  // a new piece replaces the previous one; text after the end = a sentence that waited in line
    piece += d
    if ink {
      let t = Self.plain(piece)
      show(t)
      Diary.shared.add("text", t, grow: true)
    }
    refresh()
  }
  static func plain(_ s: String) -> String {
    s.replacingOccurrences(of: "\\*\\*|`|(?m)^#+ ", with: "", options: .regularExpression).replacingOccurrences(
      of: "\n{2,}", with: "\n", options: .regularExpression
    ).trimmingCharacters(in: .whitespacesAndNewlines)
  }
  static func reading(_ s: String) -> Double { min(30, max(4, 1.5 + 0.35 * Double(words(s).count))) }  // how long a text stays up after its last word
  private func show(_ s: String, _ seconds: Double? = nil) {
    readUntil = Date().addingTimeInterval(seconds ?? Self.reading(s))
    if Config.shared.captions || Config.shared.quiet, stage?.him.text != s { stage?.him.text = s }
  }
  func back() {
    show("נפלתי לרגע, וחזרתי.", 5)
    refresh()
  }
  func hello() {
    say(
      hears
        ? "הכול מוכן. אומרים ״היי קלודי״ ומבקשים, למשל: תפתח לי את היומן. כדי שאענה גם בקול, אומרים ״תדבר״."
        : "הכול מוכן. לוחצים עליי, או ⌃⌥רווח, וכותבים מה לעשות.", 14)
    refresh()
  }  // the first steps are done
  private func readOut(_ s: String) {  // VoiceOver users hear the text even with the voice off
    if Config.shared.quiet, NSWorkspace.shared.isVoiceOverEnabled, let p = stage?.panel, !s.isEmpty {
      NSAccessibility.post(
        element: p, notification: .announcementRequested, userInfo: [.announcement: s, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
  }
  func alive(_ his: Bool = true) {
    sign = Date()
    if his { link = sign }
    if late {
      late = false
      stage?.him.text = ""
    }
  }
  func progress(_ s: String) {
    fresh = true
    show(s, 8)
    refresh()
  }  // a long step says what it is doing right now
  private func tool(_ n: String) {
    Diary.shared.add("step", n)
    if n == "WebSearch" {
      sign = Date().addingTimeInterval(12)
      link = sign
    }
    if !["release", "voice", "remember"].contains(n) { used = true }
    if !mute { mouth.flush() }
    if !fresh { readOut(Self.plain(piece)) }
    fresh = true
    busy = true
    if ["act", "page", "shell", "look"].contains(n) { acting = true }
    refresh()
  }
  // A task never just stops. If the turn ended without a word about it, or with a promise nobody keeps, Claude is asked once to finish and say what came of it.
  private func unfinished(_ last: String) -> Bool {
    if released || Hands.shared.stopped || trouble != nil || brain == nil { return false }
    return used && fresh || !last.isEmpty && Talk.promises(last) && !Crew.shared.active && !Runs.shared.active
  }
  private func done() {
    if !mute { mouth.flush() }
    log("turn \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
    let last = Self.plain(piece)
    let open = unfinished(last)
    if open, !followed {
      followed = true
      log("ended without a word: asked to finish")
      fresh = true
      piece = ""
      sign = Date()
      link = sign
      nudges = 0
      brain?.say(
        "[You stopped without telling the user anything. If what they asked for is not finished, go on with it now, to the end, without asking them whether to. If it is finished, say in one short sentence what came of it. If something stops you, say exactly what.]"
      )
      return
    }
    busy = false
    acting = false
    if !fresh { readOut(Self.plain(piece)) }
    fresh = true
    active = Config.shared.quiet ? min(max(Date(), readUntil.addingTimeInterval(-2.5)), Date().addingTimeInterval(12)) : Date()  // they read first, then their time to go on starts
    Diary.shared.add("done", fresh && piece.isEmpty ? "" : Self.plain(piece))
    if !afar { Shared.shared.answered(Self.plain(piece), asked: saidThisTurn) }
    if released {
      sleep()
    } else if !awake {
      naps += 1
      settle()
    }
    question = Talk.asks(last).map { ($0, Date()) }
    if open, used, piece.isEmpty {
      let t = "עצרתי באמצע, וקלוד לא אמר למה. אם אומרים ״תמשיך״, אני חוזר לזה."
      Diary.shared.add("done", t)
      say(t, 9)
    }
    if alone, !here, !last.isEmpty { news.append(last) }
    alone = false  // it went on without them, and they were not here to see how it ended
    if let t = trouble, !Self.waits.contains(t) {
      told = t
      say(t, 8, aloud: !t.contains("\u{2066}"))
    }  // no answer: the reason, never silence
    refresh()
    onDone?(reply)
  }
  private var told = ""  // the reason they have just been given
  /// A quiet line of his own, when nothing else is going on.
  func notice(_ s: String) {
    if busy || mouth.speaking || !text.isEmpty {
      DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.notice(s) }
    } else {
      say(s, Self.reading(s) + 5, aloud: false)
    }
  }
  private func say(_ s: String, _ seconds: Double = 2.5, aloud: Bool = true) {
    fresh = true
    show(s, seconds)
    readOut(s)
    if !mute, !afar, aloud { mouth.say(s) }
  }

  // From their phone, or from another system: the same request, but nobody is in the room. So the microphone is not opened to it, and nothing is said aloud.
  private var afar = false
  var keyed: Bool { afar && lastSaid.isEmpty }  // asked for with a key, from another system
  static func voice(_ s: String, _ himself: Bool) -> String { himself ? s : "" }
  func remote(_ s: String, himself: Bool) {  // themselves: from their own page. A key of another system can ask for things, but never answer "yes" in their place
    lastSaid = Self.voice(s, himself)
    lastSaidAt = Date()
    log("from afar \(s.count) chars\(himself ? "" : ", by a key")")
    if Self.isStop(s) {
      Diary.shared.add("you", s)
      stop()
      Diary.shared.add("done", "עצרתי.")
      return
    }
    if let q = known(s) {
      quickly(q, s, far: true)
      return
    }
    afar = true
    ask(s)
  }
  // A helper finished: its answer waits until they can read it, or goes back to Claude who asked for it.
  private var news: [String] = []
  private var here: Bool {
    mute || Date().timeIntervalSince(lastSaidAt ?? .distantPast) < 90
      || CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < 60
  }
  func helped(_ title: String, _ out: String, tell: Bool, said: [String]) {
    Diary.shared.add("helper", "\(title): \(out)")
    if tell { Shared.shared.helped("\(title): \(out)", asked: said.joined(separator: " ")) }
    if tell {
      news.append("\(title): \(out)")
      aside = aside.suffix(5) + ["your helper «\(title)» finished and he was shown its answer: \(out.prefix(1500))"]
      return
    }
    resume(said)
    brain?.say("[your helper «\(title)» finished. Its answer, which he has not seen: \(out.prefix(6000))]")
  }
  private func resume(_ said: [String]) {  // back to work without a new word from them; what they asked for then still holds
    if busy { return }
    begin(said)
    alone = true
    released = false
    t0 = Date()
    nudges = 0
    Hands.shared.arm()
    alive(false)
    busy = true
    refresh()
  }
  // A command that went on in the background is over: Claude goes on from there by itself.
  func ran(_ r: Runs.Run, ok: Bool, _ end: String, _ out: String) {
    Diary.shared.add("helper", "\(r.title): \(ok ? "הסתיים" : "הסתיים בשגיאה")")
    guard let brain else {
      news.append("\(r.title): \(ok ? "הסתיים." : "הסתיים בשגיאה.")")
      return
    }
    if !busy { afar = r.far }
    resume(r.said)
    brain.say(
      "[the command you left running is over: run \(r.id) «\(r.title)», \(end), after \(Int(-r.at.timeIntervalSinceNow)) s. The command: \(r.command.prefix(600))\nIts output:\n\(out)\nGo on from here with what the user asked for, to the end and without asking whether to; then tell them in one short sentence what came of it.]"
    )
  }
  func wake(call: Bool) {
    if awake { return }
    awake = true
    brain?.near()
    released = false
    first = true
    active = Date()
    reply = ""
    fresh = true
    stage?.him.text = ""
    log("awake")
    if call { say("כן?", max(6, Config.shared.linger)) }
    refresh()
    DispatchQueue.global(qos: .userInitiated).async { if let f = Hands.shared.front() { _ = Hands.shared.app(f.processIdentifier) } }  // the front app's accessibility is awake by the time the sentence ends
    warmUp()
    mouth.ready()
    Shared.shared.sync()
  }
  private var mice = Pointer.now  // the setting of the mouse this conversation knows of
  private var overlap = false, tried = Date.distantPast
  private func warmUp() {  // their Chrome and one helper are at hand before they are needed
    Crew.shared.ready()
    if Chrome.shared.on || Date().timeIntervalSince(tried) < 600 { return }
    tried = Date()
    Task.detached(priority: .userInitiated) { do { try await Chrome.shared.open() } catch { log("chrome: \(error)") } }
  }
  func release() {
    released = true
    if !busy { sleep() }
  }
  private var naps = 0
  private func settle(_ after: Double = 900) {
    let n = naps  // nobody talks to them now
    if after == 900 {
      DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
        if !self.awake, !self.busy, self.naps == n {
          self.brain?.pack()
          Chrome.shared.rest(300)
        }
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + after) {
      if self.awake || self.busy || self.naps != n { return }
      if Crew.shared.active || Runs.shared.active {
        self.settle(60)
      } else {
        Chrome.shared.forget()
        self.connect()
      }
    }  // a quarter hour later: a fresh, warm conversation (lasting facts are in memory)
  }
  private func sleep() {
    guard awake else { return }
    awake = false
    naps += 1
    settle()
    text = ""
    ears.cut()
    log("released")
    refresh()
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { if !self.awake { self.stage?.me.text = "" } }
  }
  func stop() {
    if !busy, !mouth.speaking, !Crew.shared.active { Runs.shared.stopAll() }  // first what is in front of them; said again, or with nothing else going on, also what runs behind
    turn = []
    spoken = []
    question = nil
    replied = nil
    held = nil
    Hands.shared.stop()
    brain?.interrupt()
    Crew.shared.stop(nil)
    Calls.shared.end(lane: "main")
    news = []
    mouth.hush()
    text = ""
    ears.cut()
    stage?.me.text = ""
    active = Date()
    log("stopped")
    if awake { say("עצרתי.") }
    refresh()
  }
  var hears: Bool { listening && !Ears.deaf && Perms.mic }
  func tap() { if busy || mouth.speaking { stop() } else if !hears { Pen.shared.toggle() } else if awake { release() } else { wake(call: true) } }  // whoever cannot be heard can write
  func setListening(_ on: Bool) {
    listening = on
    if on {
      Task { await ears.start() }
    } else {
      release()
      ears.stop()
    }
    refresh()
  }
  func typed(_ s: String) {
    if !awake { wake(call: false) }
    text = s
    commit()
  }
  var mood: Mood {
    if !awake && !busy && !mouth.speaking { return .asleep }
    if (mouth.speaking || talking) && !acting { return .speaking }
    if !text.isEmpty { return .listening }
    if acting { return .acting }
    if busy { return .thinking }
    return trouble != nil && !Self.waits.contains(trouble!) ? .trouble : .listening
  }
  private func refresh() {
    stage?.mood(mood)
    App.shared?.menuIcon(mood)
  }
}
