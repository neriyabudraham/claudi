// Ears: microphone -> Hebrew text, on the phone itself. Only the finished sentence is sent on.
// The microphone opens first and the recognizer catches up, so words said right after "hey Claudi" are not lost.
import AVFoundation
import Speech
import UIKit

enum Sound {  // always from the same queue (Talk.door)
  private static var on = false
  static func open() throws {
    let s = AVAudioSession.sharedInstance()
    try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP, .allowBluetoothA2DP])
    try? s.setAllowHapticsAndSystemSoundsDuringRecording(true)
    try? s.setPreferredIOBufferDuration(0.02)
    try s.setActive(true)
    on = true
  }
  /// Only his voice, without the microphone: also when the phone is on silent, and music goes down for a moment and comes back.
  static func out() {
    guard !on else { return }
    let s = AVAudioSession.sharedInstance()
    do {
      try s.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
      try s.setActive(true)
      on = true
    } catch { note("sound: \(error.localizedDescription)") }
  }
  static func close(resume: Bool = true) {
    guard on else { return }
    on = false
    try? AVAudioSession.sharedInstance().setActive(false, options: resume ? .notifyOthersOnDeactivation : [])
  }
  /// Headphones or a car: a voice there bothers nobody.
  static var private_: Bool {
    AVAudioSession.sharedInstance().currentRoute.outputs.contains {
      [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .carAudio, .usbAudio].contains($0.portType)
    }
  }
}

final class Ears {
  var onText: ((String) -> Void)?, onTrouble: ((String?) -> Void)?
  private(set) var quietFor = 99.0, heardAt = 0.0, running = false
  var deaf = false { didSet { if deaf { Pulse.shared.mic = 0 } } }  // while he himself is talking
  private var engine = AVAudioEngine() {
    didSet {
      let old = oldValue
      DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) { withExtendedLifetime(old) {} }
    }
  }  // closing an engine can wait for the sound system, so never on the main thread
  private var analyzer: SpeechAnalyzer?, feed: AsyncStream<AnalyzerInput>.Continuation?, conv: AVAudioConverter?, fmt: AVAudioFormat?
  private var plain: SFSpeechAudioBufferRecognitionRequest?, plainTask: SFSpeechRecognitionTask?, usesPlain = false
  private let q = DispatchQueue(label: "ears", qos: .userInteractive)
  private var floorLevel: Float = 0.004, pre: [AVAudioPCMBuffer] = [], waiting: [AVAudioPCMBuffer] = [], hang = 0.0, fed = 0.0, cutAt = 0.0
  private var parts: [(Double, Double, String)] = [], live = "", opening: Task<Void, Error>?, watches: [NSObjectProtocol] = []
  static var now: Double { ProcessInfo.processInfo.systemUptime }
  static let terms = ["היי קלודי", "קלודי", "תודה קלודי", "וואטסאפ", "ווייז", "טיימר", "שעון מעורר", "תזכורת", "יומן", "פנס"]
  var names: [String] = []

  static func allowed() async -> Bool { await AVAudioApplication.requestRecordPermission() }
  static var asked: Bool { AVAudioApplication.shared.recordPermission != .undetermined }
  static var may: Bool { AVAudioApplication.shared.recordPermission == .granted }

  func start() throws {
    q.async { [self] in
      cutAt = fed
      parts = []
      live = ""
      waiting = []
      pre = []
      hang = 0
      quietFor = 0
    }
    if running {
      deaf = false
      return
    }
    try Sound.open()
    try openMic()
    running = true
    deaf = false
    watchOver()
    Task {
      do { try await ready() } catch {
        note("recognizer: \(error)")
        await MainActor.run { self.onTrouble?("התמלול לא נפתח. אפשר לכתוב, או לנסות שוב.") }
      }
    }
  }
  func stop(resume: Bool = true) {
    shut()
    Sound.close(resume: resume)
  }
  /// Only the microphone: what he is saying goes on to its end.
  func shut() {
    guard running else { return }
    running = false
    Pulse.shared.mic = 0
    _ = caught {
      self.engine.inputNode.removeTap(onBus: 0)
      self.engine.stop()
    }
    q.async { [self] in
      waiting = []
      pre = []
      plain?.endAudio()
      plainTask?.cancel()
      plain = nil
      plainTask = nil
    }
  }
  /// Going to the background: let go of the recognizer too.
  func rest(speaking: Bool = false) {
    if speaking { shut() } else { stop() }
    let a = analyzer
    q.async { [self] in
      feed?.finish()
      feed = nil
      analyzer = nil
      opening = nil
    }
    Task { await a?.cancelAndFinishNow() }
  }

  private func watchOver() {
    guard watches.isEmpty else { return }
    let nc = NotificationCenter.default
    watches.append(
      nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) { [weak self] n in  // headphones in or out. The engine waits for its listeners, so nobody here waits for the main thread: together they would hold each other forever
        let e = (n.object as AnyObject?).map { ObjectIdentifier($0) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
          guard let self, self.running, e == ObjectIdentifier(self.engine) else { return }
          self.mend()
        }
      })
    watches.append(
      nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in self?.mend() })
  }
  func mend(_ tries: Int = 0) {
    guard running else { return }
    do {
      try Sound.open()
      try openMic()
    } catch {
      note("mic: \(error.localizedDescription)")
      if tries < 3 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.mend(tries + 1) } } else { onTrouble?("המיקרופון התנתק") }
    }
  }

  // MARK: the recognizer
  func ready() async throws {
    if analyzer != nil || usesPlain && plain != nil { return }
    if let o = opening { return try await o.value }
    let t = Task { try await self.openRecognizer() }
    opening = t
    do { try await t.value } catch {
      opening = nil
      throw error
    }
    opening = nil
  }
  private func openRecognizer() async throws {
    let he = Locale(identifier: "he_IL")
    if !usesPlain {
      let t = DictationTranscriber(
        locale: he, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults, .frequentFinalization],
        attributeOptions: [.audioTimeRange])
      do {
        if let r = try await AssetInventory.assetInstallationRequest(supporting: [t]) {
          await MainActor.run { self.onTrouble?("מוריד עברית לטלפון, פעם אחת בלבד…") }
          try await r.downloadAndInstall()
          await MainActor.run { self.onTrouble?(nil) }
        }
        let a = SpeechAnalyzer(modules: [t], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
        let c = AnalysisContext()
        c.contextualStrings[.general] = Self.terms + names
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
          let w = waiting
          waiting = []
          for b in w { push(b) }
        }
        Task { [weak self] in
          do {
            for try await r in t.results {
              guard let self, self.analyzer === a else { return }
              self.take(r.text, r.range.start.seconds, r.range.end.seconds, r.isFinal)
            }
          } catch {
            guard let self, self.analyzer === a else { return }
            note("recognizer ended: \(error)")
            self.q.sync {
              self.analyzer = nil
              self.feed = nil
            }
            if self.running { try? await self.ready() }
          }
        }
        Task { try? await a.start(inputSequence: s) }
        return
      } catch {
        note("on-device Hebrew is not available: \(error)")
        usesPlain = true
      }
    }
    // The older recognizer, for a phone without the Hebrew model.
    guard await withCheckedContinuation({ k in SFSpeechRecognizer.requestAuthorization { k.resume(returning: $0 == .authorized) } }),
      let r = SFSpeechRecognizer(locale: he), r.isAvailable
    else { throw Oops("אין זיהוי דיבור בעברית בטלפון הזה") }
    openPlain(r)
  }
  private func openPlain(_ r: SFSpeechRecognizer) {
    let req = SFSpeechAudioBufferRecognitionRequest()
    req.shouldReportPartialResults = true
    req.addsPunctuation = true
    req.contextualStrings = Self.terms + names
    if r.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
    q.sync {
      plain = req
      let w = waiting
      waiting = []
      for b in w { req.append(b) }
    }
    plainTask = r.recognitionTask(with: req) { [weak self] res, err in
      guard let self, self.plain === req else { return }
      if let s = res?.bestTranscription.formattedString, !s.isEmpty { DispatchQueue.main.async { self.onText?(s) } }
      if err != nil || res?.isFinal == true {
        self.q.async { self.plain = nil }
        if self.running { self.openPlain(r) }
      }
    }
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
    if usesPlain {
      q.async { [self] in
        plain?.endAudio()
        plainTask?.cancel()
        plain = nil
      }
      if running, let r = SFSpeechRecognizer(locale: Locale(identifier: "he_IL")) { openPlain(r) }
      return
    }
    q.async { [self] in
      cutAt = fed
      parts = []
      live = ""
      let at = CMTime(seconds: fed, preferredTimescale: 16000)
      let a = analyzer
      Task { try? await a?.finalize(through: at) }
    }
  }

  // MARK: the microphone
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
    guard f.sampleRate > 0, f.channelCount > 0 else { throw Oops("אין מיקרופון") }
    q.sync { conv = nil }
    n.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] b, _ in
      guard let c = b.copy() as? AVAudioPCMBuffer else { return }
      self?.q.async { self?.hear(c) }
    }
    engine.prepare()
    try engine.start()
  }
  private func hear(_ b: AVAudioPCMBuffer) {
    guard !deaf, let ch = b.floatChannelData?[0], b.frameLength > 0 else { return }
    heardAt = Self.now
    var sum: Float = 0
    for i in 0..<Int(b.frameLength) { sum += ch[i] * ch[i] }
    let rms = sqrt(sum / Float(b.frameLength))
    let dt = Double(b.frameLength) / b.format.sampleRate
    floorLevel = rms < floorLevel ? floorLevel * 0.9 + rms * 0.1 : min(0.02, floorLevel * (1 + Float(dt) * 0.12))
    let voiced = rms > max(0.0035, floorLevel * 2.6)
    quietFor = voiced ? 0 : quietFor + dt
    Pulse.shared.mic = CGFloat(min(1, rms * 9))
    if voiced { hang = 1.4 } else { hang -= dt }
    if hang > 0 {
      for p in pre { push(p) }
      pre = []
      push(b)
    } else {
      pre.append(b)
      if pre.count > 24 { pre.removeFirst() }
    }
  }
  private func push(_ b: AVAudioPCMBuffer) {
    if usesPlain {
      if let plain { plain.append(b) } else { hold(b) }
      return
    }
    guard let fmt, let feed else { return hold(b) }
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
  private func hold(_ b: AVAudioPCMBuffer) {
    waiting.append(b)
    if waiting.count > 500 { waiting.removeFirst() }
  }  // about ten seconds, until the recognizer is ready
}

struct Oops: LocalizedError {
  let errorDescription: String?
  init(_ s: String) { errorDescription = s }
}
func note(_ s: String) { NSLog("claudi: %@", s) }
