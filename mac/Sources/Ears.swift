import AVFoundation
// Ears: microphone -> on-device Hebrew transcription. Nothing leaves the Mac. Only audio around speech is fed to the recognizer.
import AppKit
import IOKit.ps
import Speech

final class Ears {
  var onText: ((String) -> Void)?  // everything said since the last cut()
  var onLevel: ((Float) -> Void)?
  var onState: ((String?) -> Void)?  // nil = fine, otherwise what is wrong
  private(set) var quietFor: Double = 99  // seconds since the last voiced frame
  private var engine = AVAudioEngine() {
    didSet {
      let old = oldValue
      DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) { withExtendedLifetime(old) {} }
    }
  }  // closing an engine can wait for the sound system, so never on the main thread
  private var analyzer: SpeechAnalyzer?, feed: AsyncStream<AnalyzerInput>.Continuation?
  private var conv: AVAudioConverter?, fmt: AVAudioFormat?
  private let q = DispatchQueue(label: "ears")
  private var floorLevel: Float = 0.004, pre: [AVAudioPCMBuffer] = [], hang = 0.0
  private var fed: Double = 0, cutAt: Double = 0  // clock of the audio actually fed
  private var parts: [(Double, Double, String)] = [], live = ""
  private var watch: NSObjectProtocol?, beat: Timer?
  var running = false, heardAt = 0.0  // heardAt: when the last piece of sound arrived, silence included
  private var resting = false, broken = false, missed = false, retry = 0.0, pause = 2.0
  lazy var open: () throws -> Void = { [unowned self] in try openMic() }
  static var now: Double { ProcessInfo.processInfo.systemUptime }
  static var onBattery: Bool {
    (IOPSGetProvidingPowerSourceType(IOPSCopyPowerSourcesInfo()?.takeRetainedValue())?.takeUnretainedValue() as String?) == kIOPSBatteryPowerValue
  }

  /// Whether this Mac can hear Hebrew is asked of the Mac itself, with the very recognizer Claudi uses. macOS 26 can't, macOS 27 can, but not on every Mac. Without it Claudi reads instead of listening, and says so.
  static var deaf = false
  static var old = !ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
  static var why: String { old ? "קלודי שומע עברית מ-macOS 27. כאן כותבים לו." : "המק הזה לא מזהה דיבור בעברית. כאן כותבים לקלודי." }
  static func recognizer() -> DictationTranscriber {
    DictationTranscriber(
      locale: Locale(identifier: "he_IL"), contentHints: [], transcriptionOptions: [.punctuation],
      reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [.audioTimeRange])
  }
  private static var checked = false
  static func knows(_ all: [Locale]) -> Bool { all.isEmpty || all.contains { ["he", "iw"].contains($0.language.languageCode?.identifier ?? "") } }  // an empty list is no answer
  @MainActor @discardableResult static func check() async -> Bool {
    let was = deaf
    if old {
      if !checked {
        deaf = !knows(await DictationTranscriber.supportedLocales)
        checked = true
      }
    } else {
      var s = await AssetInventory.status(forModules: [recognizer()])
      for _ in 0..<2 where s == .unsupported {
        try? await Task.sleep(for: .seconds(1))
        s = await AssetInventory.status(forModules: [recognizer()])
      }  // right after login the answer can still be wrong
      deaf = s == .unsupported
    }
    if deaf != was { log(deaf ? "this Mac has no Hebrew dictation" : "this Mac has Hebrew dictation after all") }
    return !deaf
  }
  func start(_ n: Int = 1) async {
    while !(await Self.check()) {
      onState?(Self.why)
      if Self.old { return }
      running = true
      try? await Task.sleep(for: .seconds(60))
      if !running { return }
    }  // where macOS does know Hebrew, a no may pass: ask again every minute
    guard await AVCaptureDevice.requestAccess(for: .audio) else {
      onState?("אין הרשאת מיקרופון")
      return
    }
    running = true
    await MainActor.run { watchOver() }
    var hears = false
    do {
      try await openRecognizer()
      hears = true
      try await MainActor.run { try openMic() }
      broken = false
      onState?(nil)
      log("ears open")
    } catch {
      log("\(hears ? "microphone" : "recognizer"): \(error)")
      onState?(
        hears
          ? "המיקרופון לא נפתח: \(error.localizedDescription)"
          : "זיהוי הדיבור בעברית עוד לא מוכן. קלודי מנסה שוב, ובינתיים אפשר לכתוב לו. \(error.localizedDescription)")
      try? await Task.sleep(for: .seconds(min(60, 3 * n)))
      if running { await start(n + 1) }
    }
  }
  func stop() {
    running = false
    resting = false
    _ = caught {
      self.engine.inputNode.removeTap(onBus: 0)
      self.engine.stop()
    }
    onState?("ההאזנה כבויה")
  }

  // A microphone can fall silent without a word: headphones that take seconds to connect, a Mac that slept. Sound arrives tens of times a second, so when none does it is opened again until it works.
  // An engine tells of a change from its own queue, and waits until every listener is done. A listener that waits for the main thread, while the main thread is closing that engine, holds both forever. So the news is only passed on, and nobody waits.
  static func changed(_ e: AVAudioEngine? = nil, _ then: @escaping (ObjectIdentifier?) -> Void) -> NSObjectProtocol {
    NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: nil) { n in
      let id = (n.object as AnyObject?).map { ObjectIdentifier($0) }
      DispatchQueue.main.async { then(id) }
    }
  }
  private func watchOver() {
    guard watch == nil else { return }
    watch = Self.changed { [weak self] e in  // headphones in/out
      guard let self, self.running, e == ObjectIdentifier(self.engine) else { return }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.mend() }
    }
    _ = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        guard let self, self.running, !self.resting else { return }
        log("the Mac woke up")
        Task { await self.start() }
      }
    }
    beat = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
      guard let self else { return }
      self.tick(dark: self.dim ?? (CGDisplayIsAsleep(CGMainDisplayID()) != 0 && Self.onBattery))
    }
  }
  func tick(dark: Bool, at t: Double = Ears.now) {  // dark: the screen is off, on battery. An open microphone would keep the Mac from going to sleep, so the ears rest too
    guard running else { return }
    if dark != resting {
      resting = dark
      heardAt = t
      log(dark ? "screen off, on battery: not listening" : "screen on: listening again")
      if dark { engine.stop() } else { Task { await start() } }
      return
    }
    guard !resting, t - heardAt > 2.5, t >= retry else { return }
    retry = t + pause
    pause = min(30, pause * 2)
    mend(t)
  }
  private func mend(_ t: Double = Ears.now) {
    guard running, !resting else { return }
    do {
      try open()
      heardAt = t
      missed = false
      log("mic reopened")
      if broken {
        broken = false
        onState?(nil)
      }
    } catch {
      if !missed {
        missed = true
        log("mic: \(error.localizedDescription)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.mend() }
      }  // headphones take a moment to settle
      else if !broken {
        broken = true
        log("mic: still nothing, \(error.localizedDescription)")
        onState?("המיקרופון התנתק")
      }
    }
  }
  private var dim: Bool?
  func test(_ what: String) async {  // self-test with the real microphone: ears:on, cut (dies silently), dark, light, woke, see
    if what == "on" { await start() }
    if what == "cut" { engine.stop() }
    if what == "dark" { dim = true }
    if what == "light" { dim = false }
    if what == "woke" { await MainActor.run { NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil) } }
    print("EARS \(what): engine \(engine.isRunning), last sound \(String(format: "%.1f", Self.now - heardAt)) s ago")
    fflush(stdout)
  }

  private static let terms = [
    "היי קלודי", "קלודי", "תודה קלודי", "עצור", "תשתוק", "אני לא שומע אותך", "תחזיר את הקול", "תפתח", "כרום", "וואטסאפ", "ספארי", "ג׳ימייל", "טאב",
  ]
  // A recording from their phone becomes words here on the Mac, by the same ears and at no cost.
  static func words(_ wav: Data) async throws -> String {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("claudi-afar-\(UUID().uuidString).wav")
    try wav.write(to: u, options: .completeFileProtection)
    defer { try? FileManager.default.removeItem(at: u) }
    let f = try AVAudioFile(forReading: u)
    let t = DictationTranscriber(
      locale: Locale(identifier: "he_IL"), contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [], attributeOptions: [])
    guard f.length > 0, Double(f.length) / f.processingFormat.sampleRate < 130 else { return "" }
    let a = SpeechAnalyzer(modules: [t], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
    let c = AnalysisContext()
    c.contextualStrings[.general] = terms + Know.names
    try await a.setContext(c)
    let all = Task {
      var s = ""
      for try await r in t.results where r.isFinal { s += String(r.text.characters) }
      return s
    }
    if let end = try await a.analyzeSequence(from: f) { try await a.finalizeAndFinish(through: end) } else { await a.cancelAndFinishNow() }
    return try await all.value.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{200E}\u{200F}")))
  }

  private func openRecognizer() async throws {
    feed?.finish()
    let t = Self.recognizer()
    if let r = try await AssetInventory.assetInstallationRequest(supporting: [t]) {
      onState?("מוריד את מודל העברית…")
      try await r.downloadAndInstall()
    }
    let a = SpeechAnalyzer(modules: [t], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
    let c = AnalysisContext()
    c.contextualStrings[.general] = Self.terms + Know.names
    try await a.setContext(c)
    let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t])
    try await a.prepareToAnalyze(in: f)
    let (s, k) = AsyncStream<AnalyzerInput>.makeStream()
    q.sync {
      fmt = f
      feed = k
      analyzer = a
      fed = 0
      cutAt = 0
      parts = []
      live = ""
      conv = nil
    }
    Task { [weak self] in
      do {
        for try await r in t.results {
          guard let self, self.analyzer === a else { return }
          self.take(r.text, r.range.start.seconds, r.range.end.seconds, r.isFinal)
        }
      } catch {  // one that was replaced also ends with an error: only the one in use is opened again, otherwise the two keep replacing each other
        guard let self, self.running, self.analyzer === a else { return }
        log("recognizer: \(error)")
        try? await Task.sleep(for: .milliseconds(400))
        if self.running, self.analyzer === a { await self.start() }
      }
    }
    Task { try? await a.start(inputSequence: s) }
  }
  private func take(_ said: AttributedString, _ from: Double, _ to: Double, _ final: Bool) {
    q.async { [self] in
      if to <= cutAt + 0.05 { return }
      var raw = ""
      var timed = false  // a late result may reach past the cut: keep only words spoken after it
      for x in said.runs {
        if let w = x.audioTimeRange {
          timed = true
          if (w.start.seconds + w.end.seconds) / 2 <= cutAt { continue }
        } else if !timed, from < cutAt - 0.1 {
          continue
        }
        raw += String(said[x.range].characters)
      }
      let t = raw.replacingOccurrences(of: "\u{200F}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
      if t.isEmpty, !final { return }
      if final {
        parts.append((from, to, t))
        live = ""
      } else {
        live = t
      }
      let all = (parts.map { $0.2 } + [live]).filter { !$0.isEmpty }.joined(separator: " ")
      DispatchQueue.main.async { self.onText?(all) }
    }
  }
  func cut() {  // the sentence was taken; start a clean one
    q.async { [self] in
      cutAt = fed
      parts = []
      live = ""
      let at = CMTime(seconds: fed, preferredTimescale: 16000)
      let a = analyzer
      Task { try? await a?.finalize(through: at) }
    }
  }

  private func openMic() throws {
    var fault: Error?
    let raised = caught { do { try self.wire() } catch { fault = error } }
    if let e = raised ?? fault {
      engine = AVAudioEngine()
      throw e
    }
    heardAt = Self.now
  }
  private func wire() throws {
    engine.stop()
    engine = AVAudioEngine()
    let n = engine.inputNode
    let f = n.outputFormat(forBus: 0)
    guard f.sampleRate > 0, f.channelCount > 0 else {
      throw NSError(domain: "claudi", code: 9, userInfo: [NSLocalizedDescriptionKey: "אין מיקרופון"])
    }
    q.sync { conv = nil }
    n.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] b, _ in
      guard let c = b.copy() as? AVAudioPCMBuffer else { return }
      self?.q.async { self?.hear(c) }
    }
    engine.prepare()
    try engine.start()
  }
  private func hear(_ b: AVAudioPCMBuffer) {
    guard let ch = b.floatChannelData?[0], b.frameLength > 0 else { return }
    heardAt = Self.now
    retry = 0
    pause = 2
    var sum: Float = 0
    for i in 0..<Int(b.frameLength) { sum += ch[i] * ch[i] }
    let rms = sqrt(sum / Float(b.frameLength))
    let dt = Double(b.frameLength) / b.format.sampleRate
    floorLevel = rms < floorLevel ? floorLevel * 0.9 + rms * 0.1 : min(0.02, floorLevel * (1 + Float(dt) * 0.12))
    let voiced = rms > max(0.0035, floorLevel * 2.6)
    quietFor = voiced ? 0 : quietFor + dt
    let lv = min(1, rms * 9)
    DispatchQueue.main.async { self.onLevel?(lv) }
    if voiced { hang = 1.4 } else { hang -= dt }
    if hang > 0 {
      for p in pre { push(p) }
      pre = []
      push(b)
    } else {
      pre.append(b)
      if pre.count > 24 { pre.removeFirst() }
    }  // ~0.5 s of lead-in
  }
  private func push(_ b: AVAudioPCMBuffer) {
    guard let fmt, let feed else { return }
    if conv == nil || conv!.inputFormat != b.format {
      conv = AVAudioConverter(from: b.format, to: fmt)
      conv?.primeMethod = .none
    }
    guard let conv,
      let o = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * fmt.sampleRate / b.format.sampleRate) + 32)
    else { return }
    var given = false
    conv.convert(to: o, error: nil) { _, s in
      if given {
        s.pointee = .noDataNow
        return nil
      }
      given = true
      s.pointee = .haveData
      return b
    }
    if o.frameLength > 0 {
      fed += Double(o.frameLength) / fmt.sampleRate
      feed.yield(AnalyzerInput(buffer: o))
    }
  }

  func inject(_ url: URL) throws {  // self-test: a recorded sentence instead of the microphone, in real time
    let f = try AVAudioFile(forReading: url)
    let n: AVAudioFrameCount = 1024
    while f.framePosition < f.length {
      guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: n) else { return }
      try f.read(into: b, frameCount: n)
      if b.frameLength == 0 { break }
      q.async { self.hear(b) }
      usleep(UInt32(Double(b.frameLength) / f.processingFormat.sampleRate * 1e6))
    }
    for _ in 0..<75 {
      if let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: n) {
        b.frameLength = n
        if let c = b.floatChannelData?[0] { for i in 0..<Int(n) { c[i] = Float.random(in: -0.004...0.004) } }
        q.async { self.hear(b) }
        usleep(UInt32(Double(n) / f.processingFormat.sampleRate * 1e6))
      }
    }
  }
  func openForTest() async throws { try await openRecognizer() }
}
