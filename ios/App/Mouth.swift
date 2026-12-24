// Mouth: starts with the first piece of a sentence, not when the whole answer is here.
// Two voices: the phone's own (at once, no network) and the natural one, made on the server and played while it arrives. What the natural voice cannot say, the phone says: he is never left with silence.
import AVFoundation
import UIKit

enum VoiceMode: String, CaseIterable, Identifiable {
  case always
  case private_ = "private"
  case off
  var id: String { rawValue }
  var title: String {
    switch self {
    case .always: "תמיד בקול"
    case .private_: "רק באוזניות וברכב"
    case .off: "רק בכתב"
    }
  }
  var word: String {
    switch self {
    case .always: "בקול"
    case .private_: "באוזניות"
    case .off: "בכתב"
    }
  }
  var icon: String {
    switch self {
    case .always: "speaker.wave.2.fill"
    case .private_: "headphones"
    case .off: "speaker.slash.fill"
    }
  }
}

final class Mouth: NSObject, AVSpeechSynthesizerDelegate {
  private let synth = AVSpeechSynthesizer()
  private var pending = "", first = true, waiting = 0, link: CADisplayLink?, beat = 0.0, level: CGFloat = 0
  private var gen = 0, order: [Task<Void, Never>] = [], sounds = 0, own = 0
  private var engine = AVAudioEngine() {
    didSet {
      let old = oldValue
      DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) { withExtendedLifetime(old) {} }
    }
  }
  private var player = AVAudioPlayerNode(), pace = AVAudioUnitTimePitch(), heardAt = 0.0, watches: [NSObjectProtocol] = []
  static let form = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false)!
  var speaking: Bool { waiting > 0 }
  var onState: ((Bool) -> Void)?  // he started, he finished
  static var rate: Float {
    get {
      let r = UserDefaults.standard.float(forKey: "rate")
      return r == 0 ? 0.55 : r
    }
    set { UserDefaults.standard.set(newValue, forKey: "rate") }
  }
  /// The natural voice costs money, so it is his choice and never the default.
  static var natural: Bool {
    get { UserDefaults.standard.bool(forKey: "natural") }
    set { UserDefaults.standard.set(newValue, forKey: "natural") }
  }
  static let voice: AVSpeechSynthesisVoice? =
    AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("he") }.max { $0.quality.rawValue < $1.quality.rawValue }
    ?? AVSpeechSynthesisVoice(language: "he-IL")

  #if DEBUG
  static let mute = CommandLine.arguments.contains("-mute")  // tests must not be heard in the room
  #else
  static let mute = false
  #endif

  override init() {
    super.init()
    synth.delegate = self
    synth.usesApplicationAudioSession = true
    DispatchQueue.global(qos: .utility).async { _ = Self.voice }
    let nc = NotificationCenter.default
    watches.append(
      nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] n in  // a call: he stops, and does not wait for the end of his sentence
        if n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue {
          DispatchQueue.main.async { self?.hush() }
        }
      })
    watches.append(
      nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) { [weak self] n in  // headphones in or out: he goes on from there. Never on the main queue: the engine waits for its listeners
        let e = (n.object as AnyObject?).map { ObjectIdentifier($0) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
          guard let self, self.sounds > 0, e == ObjectIdentifier(self.engine) else { return }
          _ = self.live()
        }
      })
  }
  /// No sound came out for a long while: better to go on without a voice than to wait for ever.
  var stuck: Bool { waiting > 0 && !synth.isSpeaking && CACurrentMediaTime() - heardAt > 9 }

  func feed(_ d: String) {  // cut at the end of a sentence; the first piece may already end at a comma
    pending += d
    while let end = edge() {
      let s = String(pending[..<end])
      pending = String(pending[end...])
      say(s)
    }
  }
  private func edge() -> String.Index? {
    var n = 0
    var i = pending.startIndex
    while i < pending.endIndex {
      let c = pending[i]
      let next = pending.index(after: i)
      n += 1
      if c == "\n" { return next }
      if ".!?:".contains(c) || (first && n >= 8 && c == ","), next < pending.endIndex, pending[next].isWhitespace { return next }
      i = next
    }
    return nil
  }
  func flush() {
    let s = pending
    pending = ""
    say(s)
    first = true
  }
  func say(_ s: String) {
    let t = Self.plain(s)
    guard !t.isEmpty else { return }
    first = false
    if waiting == 0 { heardAt = CACurrentMediaTime() }
    waiting += 1
    move()
    guard Self.natural, Vault.key != nil else { return phone(t) }
    let g = gen
    let before = order.last
    let sound = Task.detached(priority: .userInitiated) { try await Mind.voice(t) }  // asked for at once, heard in its turn
    order.append(
      Task { @MainActor in
        await before?.value
        await self.after(g) { self.own > 0 }
        guard g == self.gen else { return }
        var heard = false
        do {
          for try await d in try await sound.value {
            guard g == self.gen else { return }
            if let b = Self.pcm(d), self.play(b, g) { heard = true }
          }
        } catch { note("voice: \(error.localizedDescription)") }
        guard g == self.gen else { return }
        await self.after(g) { self.sounds > 0 }
        guard g == self.gen else { return }
        if heard { self.done() } else { self.phone(t) }
      })
    if order.count > 24 { order.removeFirst(12) }
  }
  /// What can be said: no marks of writing, no addresses.
  static func plain(_ s: String) -> String {
    let t = s.replacingOccurrences(of: "https?://\\S+", with: "", options: .regularExpression).replacingOccurrences(
      of: "[*_#`]", with: "", options: .regularExpression
    ).trimmingCharacters(in: .whitespacesAndNewlines)
    return t.contains(where: \.isLetter) || t.contains(where: \.isNumber) ? t : ""
  }
  func hush() {
    pending = ""
    first = true
    gen += 1
    order.forEach { $0.cancel() }
    order = []
    sounds = 0
    own = 0
    _ = caught { self.player.stop() }
    if waiting > 0 {
      waiting = 0
      synth.stopSpeaking(at: .immediate)
    }
    still()
  }
  private func after(_ g: Int, _ busy: () -> Bool) async { while g == gen, busy() { try? await Task.sleep(for: .milliseconds(15)) } }
  private func done() {
    waiting = max(0, waiting - 1)
    if waiting == 0 { still() }
  }

  // MARK: the phone's own voice
  private func phone(_ t: String) {
    let u = AVSpeechUtterance(string: t)
    u.voice = Self.voice
    u.rate = Self.rate
    u.preUtteranceDelay = 0
    u.postUtteranceDelay = 0.02
    if Self.mute { u.volume = 0 }
    own += 1
    synth.speak(u)
  }
  func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange, utterance: AVSpeechUtterance) {
    beat = 0.75 + 0.25 * min(1, Double(r.length) / 6)
  }
  func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
    beat = 1
    heardAt = CACurrentMediaTime()
  }
  func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
    DispatchQueue.main.async {
      self.heardAt = CACurrentMediaTime()
      guard self.own > 0 else { return }
      self.own -= 1
      self.done()
    }
  }

  // MARK: the natural voice
  private static func pcm(_ d: Data) -> AVAudioPCMBuffer? {
    let n = d.count / 2
    guard n > 0, let b = AVAudioPCMBuffer(pcmFormat: form, frameCapacity: AVAudioFrameCount(n)), let out = b.floatChannelData?[0] else { return nil }
    b.frameLength = AVAudioFrameCount(n)
    d.withUnsafeBytes { p in for i in 0..<n { out[i] = Float(Int16(littleEndian: p.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))) / 32768 } }
    return b
  }
  private func play(_ b: AVAudioPCMBuffer, _ g: Int) -> Bool {
    var s: Float = 0
    if let c = b.floatChannelData?[0] { for i in stride(from: 0, to: Int(b.frameLength), by: 4) { s += c[i] * c[i] } }
    let loud = CGFloat(min(1, sqrt(s / Float(max(1, b.frameLength / 4))) * 5))
    guard live() else { return false }
    sounds += 1
    if sounds == 1 { level = max(level, loud) }
    let bad = caught {
      self.player.scheduleBuffer(b, completionCallbackType: .dataPlayedBack) { _ in
        DispatchQueue.main.async {
          guard g == self.gen else { return }
          self.sounds = max(0, self.sounds - 1)
          self.level = loud
          self.heardAt = CACurrentMediaTime()
        }
      }
    }
    if bad != nil {
      sounds = max(0, sounds - 1)
      return false
    }
    return true
  }
  private func live() -> Bool {  // headphones in or out stop the engine: the next piece starts it again
    if let e = caught({
      if self.player.engine == nil {  // the speed is made here: the pitch stays his
        self.engine.attach(self.player)
        self.engine.attach(self.pace)
        self.engine.connect(self.player, to: self.pace, format: Self.form)
        self.engine.connect(self.pace, to: self.engine.mainMixerNode, format: Self.form)
        if Self.mute { self.player.volume = 0 }
      }
      self.pace.rate = Self.rate / 0.55 * 1.2
      if !self.engine.isRunning { try? self.engine.start() }
      if self.engine.isRunning, !self.player.isPlaying { self.player.play() }
    }) {
      note("voice: \(e.localizedDescription)")
      engine = AVAudioEngine()
      player = AVAudioPlayerNode()
      pace = AVAudioUnitTimePitch()
      return false
    }
    return engine.isRunning
  }

  // MARK: the mouth moves with the words
  private func move() {
    guard link == nil else { return }
    onState?(true)
    link = CADisplayLink(target: self, selector: #selector(flap))
    link?.add(to: .main, forMode: .common)
  }
  private func still() {
    if link != nil { onState?(false) }
    link?.invalidate()
    link = nil
    level = 0
    Pulse.shared.voice = 0
  }
  @objc private func flap() {
    beat *= 0.93
    level *= 0.95
    let t = CACurrentMediaTime()
    Pulse.shared.voice = own > 0 ? (synth.isSpeaking ? CGFloat(min(1, 0.18 + beat * (0.55 + 0.45 * abs(sin(t * 13))))) : 0) : level
  }
}
