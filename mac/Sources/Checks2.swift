// Checks, second part: steps that start while Claude is still writing them.
import Foundation

private final class Box: @unchecked Sendable { var r: Any? }
extension Checks {
  static func wait<T>(_ limit: Double = 8, _ work: @escaping () async -> T) -> T? {
    let b = Box()
    let s = DispatchSemaphore(value: 0)
    Task.detached {
      b.r = await work()
      s.signal()
    }
    _ = s.wait(timeout: .now() + limit)
    return b.r as? T
  }
  static func more(_ ok: (Bool, String) -> Void) {
    Hands.dry = true
    defer { Hands.dry = false }
    let h = Hands.shared
    h.arm()
    // without the mouse: what needs it says so, the rest goes on
    let chosen = Pointer.now
    Config.shared.pointer = .never
    let tried: ([String: Any]) -> String = { st in
      Checks.wait { () async -> String in do { return try await h.step(st) } catch { return "no: \(error.localizedDescription)" } } ?? "nothing"
    }
    let still = tried(["do": "click", "text": "שמירה"])
    let pulled = tried(["do": "drag", "x": 1, "y": 1, "to": ["x": 5, "y": 5]])
    let moved = tried(["do": "move", "x": 1, "y": 1])
    let wrote = tried(["do": "type", "text": "שלום"])
    ok(still.contains("without the mouse"), "a press leaves the mouse alone: \(still.prefix(80))")
    ok(
      pulled.contains("needs the mouse") && moved.contains("needs the mouse"),
      "moving says that it needs the mouse: \(pulled.prefix(60)) / \(moved.prefix(60))")
    ok(!wrote.hasPrefix("no:"), "typing goes on: \(wrote.prefix(60))")
    Config.shared.pointer = chosen
    // the scanner: whole steps only, whatever the text is cut into
    let src =
      #"{"note":"steps","steps":[{"do":"type","text":"a \"}] { [ \\"},{"do":"drag","to":{"x":1,"y":[2]}} , {"do":"key","keys":"cmd+t"}],"image":true,"more":[{"do":"no"}]}"#
    for size in [1, 3, 7, 400] {
      var sc = Scan()
      var got: [[String: Any]] = []
      var i = src.startIndex
      while i < src.endIndex {
        let j = src.index(i, offsetBy: size, limitedBy: src.endIndex) ?? src.endIndex
        got += sc.feed(String(src[i..<j]))
        i = j
      }
      ok(
        got.count == 3 && got[0]["text"] as? String == #"a "}] { [ \"# && got[1]["do"] as? String == "drag" && got[2]["keys"] as? String == "cmd+t",
        "scan in pieces of \(size): \(got.count)")
    }
    var sc = Scan()
    ok(sc.feed(#"{"steps":[{"do":"open","app":"No"#).isEmpty && sc.feed(#"tes"}"#).count == 1, "scan: a step counts only when it is whole")
    ok(
      Act.parse(#"[{"do":"wait"}]"#).count == 1 && Act.parse(["do": "wait"] as [String: Any]).count == 1 && Act.parse(nil).isEmpty,
      "steps written as text are still steps")
    // steps run before the call arrives, and only once
    let w = #"{"do":"wait","seconds":0.2}"#
    let args: ([String]) -> [String: Any] = { ["steps": $0.map { try! JSONSerialization.jsonObject(with: Data($0.utf8)) }] }
    Act.begin("t1")
    Act.feed("t1", #"{"steps":["# + w + "," + w + ",")
    usleep(700_000)
    ok(Act.ran("t1") == 2, "early: both steps ran while the call was being written (\(Act.ran("t1")))")
    var r = wait { await Act.call("t1", args([w, w, w])).text } ?? "never"
    ok(r.contains("3. ") && !r.contains("4. ") && r.contains("--- screen now ---"), "early: the call finishes the rest and answers")
    // the message broke off and Claude writes it again: what was done is not done twice
    let odd = #"{"do":"wait","seconds":0.3}"#
    Act.begin("t2")
    Act.feed("t2", #"{"steps":["# + w + "," + odd + ",")
    usleep(800_000)
    let before = Act.ran("t2")
    Act.drop()
    let t0 = Date()
    r = wait { await Act.call("t3", args([w, odd])).text } ?? "never"
    ok(before == 2 && r.contains("2. waited") && Date().timeIntervalSince(t0) < 2, "cut off: the same steps are not repeated")
    // consent is never taken early
    Act.begin("t4")
    Act.feed("t4", #"{"steps":[{"do":"click","text":"שלח"},"#)
    usleep(300_000)
    ok(Act.ran("t4") == 0, "early: a send button waits for the whole call (\(Act.ran("t4")))")
    Act.drop(all: true)
    // stop ends a call that is still being written, and frees the hands
    Act.begin("t5")
    Act.feed("t5", #"{"steps":["# + w + ",")
    usleep(300_000)
    h.stop()
    usleep(60_000)
    h.arm()
    Act.drop(all: true)
    ok(wait(4) { await Act.call(nil, args([w])).text }?.contains("1. waited") == true, "stop: the hands are free again")
    ways(ok)
    afar(ok)
  }
}
