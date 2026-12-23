// Mouth: optional (voice "off" is the default). Speaks sentence by sentence while Claude is still writing; the next sentence is fetched while the current one plays.
import AVFoundation
import CryptoKit

final class Mouth: NSObject, AVSpeechSynthesizerDelegate {
  var onFirst: (() -> Void)?
  var volume: Float = 1 { didSet { engine.mainMixerNode.outputVolume = volume } }
  var onSpeaking: ((Bool) -> Void)?, onLevel: ((Float) -> Void)?
  private(set) var recent: [String] = []  // what was said lately, to recognise our own echo
  private(set) var speaking = false { didSet { if speaking != oldValue { onSpeaking?(speaking) } } }
  private let engine = AVAudioEngine(), player = AVAudioPlayerNode()
  private let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false)!
  private let apple = AVSpeechSynthesizer()
  private var fresh = false, opening = true
  private var gen = 0, order: [Task<Void, Never>] = [], pending = 0, buf = "", muted = false
  private let cache = Config.dir.appendingPathComponent("voice")

  override init() {
    super.init()
    apple.delegate = self
    try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
    _ = caught { self.engine.attach(self.player) }
    NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in  // headphones in/out: go on from where it was
      guard let self, self.pending > 0 || !Config.shared.quiet else { return }
      if !self.live() { _ = caught { self.player.stop() } }
    }
  }

  func feed(_ delta: String) {  // cut at sentence ends; the first piece may be short so speech starts early
    if Config.shared.quiet { return }
    buf += delta
    if opening, let c = buf.firstIndex(of: ","), buf.distance(from: buf.startIndex, to: c) >= 8, buf.index(after: c) < buf.endIndex,
      buf[buf.index(after: c)].isWhitespace, buf[..<c].rangeOfCharacter(from: CharacterSet(charactersIn: ".!?\n:")) == nil
    {
      let e = buf.index(after: c)
      say(String(buf[..<e]))
      buf = String(buf[e...])
    }
    while let r = buf.rangeOfCharacter(from: CharacterSet(charactersIn: ".!?\n:")), buf.distance(from: buf.startIndex, to: r.upperBound) >= 2 {
      if r.upperBound == buf.endIndex, buf[r] != "\n" { return }  // may be "3.5"; wait for the next character
      if buf[r] != "\n", !buf[r.upperBound].isWhitespace {
        let rest = buf[r.upperBound...]
        guard let sp = rest.firstIndex(where: { $0.isWhitespace }) else { return }
        say(String(buf[..<sp]))
        buf = String(buf[sp...])
        continue
      }
      say(String(buf[..<r.upperBound]))
      buf = String(buf[r.upperBound...])
    }
  }
  func flush() {
    let b = buf
    buf = ""
    say(b)
    opening = true
  }
  func say(_ raw: String) {
    let t = raw.replacingOccurrences(of: "[*_`#]", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !Config.shared.quiet, t.contains(where: { $0.isLetter || $0.isNumber }) else { return }
    recent.append(t)
    if recent.count > 12 { recent.removeFirst() }
    if pending == 0 { fresh = true }
    pending += 1
    speaking = true
    opening = false
    let g = gen
    let prev = order.last
    if Config.shared.voice == "system" || Config.secret("openai").isEmpty {
      let u = AVSpeechUtterance(string: t)
      u.voice = AVSpeechSynthesisVoice(language: "he-IL")
      u.volume = volume
      u.rate = 0.52
      apple.speak(u)
      return
    }
    let sound = Task.detached(priority: .userInitiated) { try await self.fetch(t) }
    order.append(
      Task { @MainActor in
        _ = await prev?.value
        do {
          for try await b in try await sound.value {
            if g != self.gen { return }
            self.play(b)
          }
        } catch {
          log("voice: \(error.localizedDescription)")
          if g == self.gen { self.fallback(t) }
          return
        }
        if g == self.gen { self.mark(g) }
      })
    if order.count > 20 { order.removeFirst(10) }
  }
  private func fallback(_ t: String) {
    let u = AVSpeechUtterance(string: t)
    u.voice = AVSpeechSynthesisVoice(language: "he-IL")
    u.volume = volume
    apple.speak(u)
  }
  private func play(_ b: AVAudioPCMBuffer) {
    if fresh {
      fresh = false
      onFirst?()
    }
    let g = gen
    var s: Float = 0
    if let c = b.floatChannelData?[0] { for i in stride(from: 0, to: Int(b.frameLength), by: 4) { s += c[i] * c[i] } }
    let lv = min(1, sqrt(s / Float(max(1, b.frameLength / 4))) * 5)
    _ = put(b) { if g == self.gen { self.onLevel?(lv) } }
  }
  private func put(_ b: AVAudioPCMBuffer, _ then: @escaping () -> Void) -> Bool {
    live()
      && caught { self.player.scheduleBuffer(b, completionCallbackType: .dataPlayedBack) { _ in DispatchQueue.main.async(execute: then) } } == nil
  }
  private func live() -> Bool {  // a device that disappears costs a sentence, not the whole app
    if let e = caught({
      if self.engine.outputConnectionPoints(for: self.player, outputBus: 0).isEmpty {
        self.engine.connect(self.player, to: self.engine.mainMixerNode, format: self.fmt)
      }
      if !self.engine.isRunning { try? self.engine.start() }
      if self.engine.isRunning, !self.player.isPlaying { self.player.play() }
    }) {
      log("voice: \(e.localizedDescription)")
      return false
    }
    return engine.isRunning
  }
  private func mark(_ g: Int) {
    let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 240)!
    b.frameLength = 240
    if !put(b, { if g == self.gen { self.ended() } }) { ended() }
  }
  private func ended() {
    pending = max(0, pending - 1)
    if pending == 0 {
      speaking = false
      onLevel?(0)
    }
  }
  func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { DispatchQueue.main.async { self.ended() } }
  func hush() {
    gen += 1
    buf = ""
    opening = true
    pending = 0
    _ = caught { self.player.stop() }
    apple.stopSpeaking(at: .immediate)
    order.forEach { $0.cancel() }
    order = []
    speaking = false
    onLevel?(0)
  }

  private func fetch(_ t: String) async throws -> AsyncThrowingStream<AVAudioPCMBuffer, Error> {
    let c = Config.shared
    let key = SHA256.hash(data: Data("\(c.voice)|\(c.speed)|\(t)".utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    let file = cache.appendingPathComponent(key)
    let short = t.count < 28
    if short, let d = try? Data(contentsOf: file) {
      return AsyncThrowingStream { k in
        if let b = self.pcm(d) { k.yield(b) }
        k.finish()
      }
    }
    var r = URLRequest(url: URL(string: "https://api.openai.com/v1/audio/speech")!)
    r.httpMethod = "POST"
    r.timeoutInterval = 12
    r.setValue("Bearer " + Config.secret("openai"), forHTTPHeaderField: "Authorization")
    r.setValue("application/json", forHTTPHeaderField: "Content-Type")
    r.httpBody = try JSONSerialization.data(withJSONObject: [
      "model": "gpt-4o-mini-tts", "voice": c.voice, "input": t, "response_format": "pcm", "speed": c.speed,
      "instructions": "Native Israeli Hebrew, warm, lively and quick, like a sharp friend sitting next to you. Natural pace, no drama.",
    ])
    let (bytes, resp) = try await URLSession.shared.bytes(for: r)
    guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw NSError(domain: "voice", code: (resp as? HTTPURLResponse)?.statusCode ?? 0) }
    return AsyncThrowingStream { k in
      Task.detached {
        do {
          var d = Data()
          var all = Data()
          d.reserveCapacity(9600)
          for try await x in bytes {
            d.append(x)
            if d.count >= 4800 {
              if let b = self.pcm(d) { k.yield(b) }
              if short { all.append(d) }
              d.removeAll(keepingCapacity: true)
            }
          }
          if let b = self.pcm(d) { k.yield(b) }
          if short {
            all.append(d)
            try? all.write(to: file)
          }
          k.finish()
        } catch { k.finish(throwing: error) }
      }
    }
  }
  private func pcm(_ d: Data) -> AVAudioPCMBuffer? {
    let n = d.count / 2
    guard n > 0, let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n)) else { return nil }
    b.frameLength = AVAudioFrameCount(n)
    d.withUnsafeBytes { p in
      let s = p.bindMemory(to: Int16.self)
      let o = b.floatChannelData![0]
      for i in 0..<n { o[i] = Float(s[i]) / 32768 }
    }
    return b
  }
  func warm() {
    guard !Config.shared.quiet, Config.shared.voice != "system", !Config.secret("openai").isEmpty else { return }  // instant answers for the most common words
    for t in ["כן?", "אני כאן.", "עצרתי."] { Task.detached { if let s = try? await self.fetch(t) { for try await _ in s {} } } }
  }
}
