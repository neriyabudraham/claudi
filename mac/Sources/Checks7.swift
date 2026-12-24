// Checks, seventh part: the natural voice, with a made-up line in place of OpenAI. Nothing here is paid for and nothing makes a sound.
import Foundation

private final class Wire: VoiceWire, @unchecked Sendable {
  private let l = NSLock()
  private var out: [[String: Any]] = [], inbox: [String] = [], ear: CheckedContinuation<String, Error>?, over = false
  var sent: [[String: Any]] { l.withLock { out } }
  var closed: Bool { l.withLock { over } }
  func send(_ s: String) { if let o = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] { l.withLock { out.append(o) } } }
  func hear() async throws -> String {
    try await withCheckedThrowingContinuation { c in
      l.lock()
      defer { l.unlock() }
      if !inbox.isEmpty { c.resume(returning: inbox.removeFirst()) } else if over { c.resume(throwing: CancellationError()) } else { ear = c }
    }
  }
  func close() {
    l.lock()
    defer { l.unlock() }
    over = true
    ear?.resume(throwing: CancellationError())
    ear = nil
  }
  func give(_ o: [String: Any]) {
    let s = String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self)
    l.lock()
    defer { l.unlock() }
    if let e = ear {
      ear = nil
      e.resume(returning: s)
    } else {
      inbox.append(s)
    }
  }
  func up() {
    give(["type": "session.created"])
    give(["type": "session.updated"])
  }
  func began(_ n: String, _ id: String) { give(["type": "response.created", "response": ["id": id, "metadata": ["n": n]]]) }
  func sound(_ id: String, _ b: [UInt8]) { give(["type": "response.output_audio.delta", "response_id": id, "delta": Data(b).base64EncodedString()]) }
  func done(_ id: String, _ n: String, _ state: String = "completed", _ code: String? = nil) {
    var r: [String: Any] = ["id": id, "status": state, "metadata": ["n": n]]
    if let code { r["status_details"] = ["error": ["code": code]] }
    give(["type": "response.done", "response": r])
  }
  func kinds(_ k: String) -> [[String: Any]] { sent.filter { $0["type"] as? String == k } }
  var asked: [String] {
    kinds("response.create").compactMap {
      (((($0["response"] as? [String: Any])?["input"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])?.first?["text"]) as? String
    }
  }
}
private final class Office: @unchecked Sendable {  // hands out the made-up lines and remembers them
  private let l = NSLock()
  private var all: [Wire] = []
  var wires: [Wire] { l.withLock { all } }
  func open(_ k: String) -> VoiceWire {
    let w = Wire()
    l.withLock { all.append(w) }
    return w
  }
}
extension Checks {
  static func voice(_ ok: (Bool, String) -> Void) {
    for (c, s) in wait(40, { await voices() }) ?? [(false, "the voice checks did not end")] { ok(c, "voice: " + s) }
  }
  private static func soon(_ most: Double = 3, _ what: () async -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(most)
    while Date() < end {
      if await what() { return true }
      try? await Task.sleep(nanoseconds: 4_000_000)
    }
    return await what()
  }
  private static func all(_ s: Voice.Sound) async -> (Data, String?) {
    var d = Data()
    do {
      for try await x in s { d += x }
      return (d, nil)
    } catch { return (d, (error as? Voice.Sad)?.code ?? "\(error)") }
  }
  private static func voices() async -> [(Bool, String)] {
    var r: [(Bool, String)] = []
    func ok(_ c: Bool, _ s: String) { r.append((c, s)) }
    let o = Office()
    let v = Voice(first: 0.5, quiet: 0.6) { o.open($0) }
    // two sentences asked before the line is up; their sound arrives mixed
    let a = await v.say("אחת <read> ושתיים", voice: "marin", key: "k")
    let b = await v.say("שלוש", voice: "marin", key: "k")
    ok(o.wires.count == 1 && o.wires[0].sent.isEmpty, "one line for two sentences, and it waits for hello")
    let w = o.wires[0]
    w.give(["type": "session.created"])
    ok(await soon { w.kinds("session.update").count == 1 }, "it says how to speak")
    let audio = ((w.kinds("session.update").first?["session"] as? [String: Any])?["audio"] as? [String: Any])
    ok(
      (audio?["output"] as? [String: Any])?["voice"] as? String == "marin" && (audio?["input"] as? [String: Any])?["turn_detection"] is NSNull
        && w.asked.isEmpty, "the chosen voice, and nothing is asked too early")
    w.give(["type": "session.updated"])
    ok(
      await soon { w.asked == ["<read>אחת read ושתיים</read>", "<read>שלוש</read>"] },
      "both are asked, in their order, and a text cannot close the reading: \(w.asked)")
    async let ra = all(a)
    async let rb = all(b)
    w.began("s2", "r2")
    w.began("s1", "r1")
    w.sound("r2", [9, 9])
    w.sound("r1", [1, 2])
    w.sound("r1", [3, 4])
    w.done("r1", "s1")
    w.sound("r2", [8, 8])
    w.done("r2", "s2")
    let (xa, xb) = await (ra, rb)
    ok(xa == (Data([1, 2, 3, 4]), nil) && xb == (Data([9, 9, 8, 8]), nil), "each sentence gets its own sound: \(Array(xa.0)) \(Array(xb.0))")
    // hushed in the middle, and before the answer began
    let c = await v.say("ארבע", voice: "marin", key: "k")
    let reading = Task { await all(c) }
    w.began("s3", "r3")
    w.sound("r3", [1, 1])
    _ = await soon { w.asked.count == 3 }
    try? await Task.sleep(nanoseconds: 40_000_000)
    reading.cancel()
    ok(await soon { w.kinds("response.cancel").contains { $0["response_id"] as? String == "r3" } }, "hushed: it is told to stop")
    let d = await v.say("חמש", voice: "marin", key: "k")
    let early = Task { await all(d) }
    _ = await soon { w.asked.count == 4 }
    early.cancel()
    _ = await early.value
    try? await Task.sleep(nanoseconds: 40_000_000)
    w.began("s4", "r4")
    ok(
      await soon { w.kinds("response.cancel").contains { $0["response_id"] as? String == "r4" } },
      "hushed before it began: stopped as soon as it does")
    // finished without a sound; one sentence refused says nothing about the next
    let e = await v.say("שש", voice: "marin", key: "k")
    w.began("s5", "r5")
    w.done("r5", "s5")
    let xe = await all(e)
    ok(xe.1 == "silent", "an answer without a sound is not an answer: \(xe.1 ?? "fine")")
    let f = await v.say("שבע", voice: "marin", key: "k")
    w.began("s6", "r6")
    w.done("r6", "s6", "incomplete")
    let xf = await all(f)
    let g = await v.say("שמונה", voice: "marin", key: "k")
    w.began("s7", "r7")
    w.sound("r7", [5, 5])
    w.done("r7", "s7")
    let xg = await all(g)
    ok(xf.1 == "incomplete" && xg == (Data([5, 5]), nil) && o.wires.count == 1, "one sentence that failed does not take the next one with it")
    // another voice is another line; the old one goes when it is done
    let h = await v.say("תשע", voice: "cedar", key: "k")
    ok(await soon { o.wires.count == 2 && w.closed }, "another voice: a new line, and the old one is closed")
    let w2 = o.wires[1]
    w2.up()
    _ = await soon { w2.asked.count == 1 }
    w2.began("s8", "r1")
    w2.sound("r1", [7, 7])
    w2.done("r1", "s8")
    ok(await all(h) == (Data([7, 7]), nil), "and it speaks there")
    ok(await soon(2) { await v.living == 0 } && w2.closed, "after some quiet the line is closed")
    // a line that breaks while a sentence waits: one more try, once
    let i = await v.say("עשר", voice: "cedar", key: "k")
    let w3 = o.wires[2]
    w3.up()
    _ = await soon { w3.asked.count == 1 }
    w3.close()
    ok(await soon { o.wires.count == 4 }, "a line that broke: a new one is opened by itself")
    let w4 = o.wires[3]
    w4.up()
    _ = await soon { w4.asked.count == 1 }
    w4.began("s9", "r1")
    w4.sound("r1", [6, 6])
    w4.done("r1", "s9")
    ok(await all(i) == (Data([6, 6]), nil), "and the sentence is said there")
    let j = await v.say("אחת עשרה", voice: "cedar", key: "k")
    _ = await soon { w4.asked.count == 2 }
    w4.close()
    _ = await soon { o.wires.count == 5 }
    o.wires.last?.close()
    let xj = await all(j)
    ok(xj.1 == "closed" && o.wires.count == 5, "twice is enough: the voice of the Mac says it")
    await v.forgive()
    // no answer at all
    let t0 = Date()
    let k = await v.say("שתים עשרה", voice: "cedar", key: "k")
    let xk = await all(k)
    let took = Date().timeIntervalSince(t0)
    ok(xk.1 == "slow" && took < 1.5, "a line that does not answer: given up after \(String(format: "%.1f", took)) s")
    let many = o.wires.count
    let l = await v.say("שלוש עשרה", voice: "cedar", key: "k")
    let xl = await all(l)
    ok(xl.1 == "slow" && o.wires.count == many, "and the next sentence does not wait for it again")
    await v.forgive()
    // a wrong key, in the exact words OpenAI answers (24.12.2026)
    let m = await v.say("ארבע עשרה", voice: "cedar", key: "bad")
    o.wires.last?.give([
      "type": "error",
      "error": ["type": "invalid_request_error", "code": "invalid_api_key", "message": "Incorrect API key provided", "event_id": NSNull()]
        as [String: Any],
    ])
    let xm = await all(m)
    let lines = o.wires.count
    let p = await v.say("חמש עשרה", voice: "cedar", key: "bad")
    let xp = await all(p)
    ok(xm.1 == "invalid_api_key" && xp.1 == "invalid_api_key" && o.wires.count == lines, "a wrong key is said once and not tried again and again")
    let q = await v.say("שש עשרה", voice: "cedar", key: "good")
    ok(o.wires.count == lines + 1, "another key is tried at once")
    _ = q
    ok(Voice.word("invalid_api_key") != Voice.word("offline") && Voice.word("x").contains("(x)"), "every refusal has its own words")
    await v.close()
    ok(await v.living == 0, "nothing stays open")
    return r
  }
}
