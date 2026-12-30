import AppKit
import SwiftUI

let args = CommandLine.arguments
if args.count == 2, args[1] == "--hands" { Relay.run() }  // started by the Claude app: only passes words on, before anything else wakes up
setvbuf(stdout, nil, _IOLBF, 0)  // what a run says is seen when it is said
func png(_ i: NSImage, _ p: String) {
  let r = NSBitmapImageRep(data: i.tiffRepresentation!)!
  try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: p))
}
if let i = args.firstIndex(of: "--render") {  // pictures of every mood, no window
  let d = args[i + 1]
  for (n, m, v, g) in [
    ("asleep", Mood.asleep, 0.0, CGPoint.zero), ("listening", .listening, 0, CGPoint(x: -0.6, y: 0.3)), ("thinking", .thinking, 0, .zero),
    ("speaking", .speaking, 0.7, CGPoint(x: 0.5, y: 0)),
  ] { png(Character3D.snapshot(m, 512, voice: v, gaze: g), "\(d)/\(n).png") }
  png(Character3D.icon(), "\(d)/icon.png")
  guard args.contains("--settings") else { exit(0) }
  for (n, t, own) in [
    ("words", "תחפש לי את חיים לוי באנשי הקשר", true), ("short", "לא נמצא. מנסה ״חיים״…", false),
    (
      "long",
      "מצאתי שלושה:\n1. חיים לוי, 050-000-0000\n2. חיים כהן, מהעבודה\n3. חיימקה, בלי מספר\nלמי מהם התכוונת? השני הוא היחיד שדיברתם איתו החודש, אז פתחתי אותו.",
      false
    ),
  ] {
    let m = CaptionModel()
    m.text = t
    let v = NSHostingView(rootView: Pill(m: m, mine: own))
    v.frame = CGRect(origin: .zero, size: own ? CGSize(width: 340, height: 170) : Pill.room)
    v.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    print(
      "bubble \(n): computed \(Int(Pill.height(t))) measured \(Int(NSHostingView(rootView: Pill(m: m, mine: own).fixedSize()).fittingSize.height))")
    if let b = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
      v.cacheDisplay(in: v.bounds, to: b)
      try? b.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(d)/bubble-\(n).png"))
    }
  }
  Checks.pictures(d, fine: args.contains("--fine"))
  exit(0)
}
if args.contains("--check") { exit(Checks.run() ? 0 : 1) }
if args.contains("--mouse") {
  Task.detached { exit(await Checks.mouse() ? 0 : 1) }
  RunLoop.main.run()
}  // presses for real: only on a Mac nobody sits at
if args.contains("--pages") {
  Task.detached { exit(await Checks.pages() ? 0 : 1) }
  RunLoop.main.run()
}  // a Chrome of its own, with a folder of its own: only where no Chrome is open
if args.contains("--outside") { exit(Checks.outside() ? 0 : 1) }
if let i = args.firstIndex(of: "--words"), args.count > i + 1 {  // what the ears make of a recording: --words a.wav
  Task {
    let t = Date()
    do {
      print("[\(try await Ears.words(try Data(contentsOf: URL(fileURLWithPath: args[i + 1]))))] \(Int(Date().timeIntervalSince(t) * 1000)) ms")
    } catch { print("failed: \(error)") }
    exit(0)
  }
  RunLoop.main.run()
}
if let i = args.firstIndex(of: "--tool") {  // one tool call from the command line: --tool act '{"steps":[…]}'
  print("accessibility \(Perms.hands) screen \(Perms.eyes)")
  Task {
    for k in stride(from: i + 1, to: args.count - 1, by: 2) {  // or several, one after the other: --tool look '{}' act '{…}'
      let a = (try? JSONSerialization.jsonObject(with: Data(args[k + 1].utf8))) as? [String: Any] ?? [:]
      let t0 = Date()
      let r = await Tools.call(args[k], a)
      print("\(Int(Date().timeIntervalSince(t0) * 1000)) ms error=\(r.isError) image=\(r.jpeg?.count ?? 0) chars=\(r.text.count)\n\(r.text)")
    }
    exit(0)
  }
  RunLoop.main.run()
}
if let i = args.firstIndex(of: "--hear") {  // a recorded sentence through the whole chain, silent, no mouse unless Claude acts
  let c = Conductor.shared
  c.onDone = {
    print("REPLY: \($0)")
    fflush(stdout)
  }
  c.mouth.volume = 0
  c.start(mute: args.contains("--mute"), mic: false)
  Task {
    do {
      try await c.ears.openForTest()
      try await Task.sleep(for: .seconds(6))
      for f in args[(i + 1)...] {
        print("PLAY \(f)")
        fflush(stdout)
        if f.hasPrefix("say:") {
          c.typed(String(f.dropFirst(4)))
        } else if f.hasPrefix("ears:") {
          await c.ears.test(String(f.dropFirst(5)))
          continue
        } else if f.hasPrefix("wait:") {
          try await Task.sleep(for: .seconds(Double(f.dropFirst(5)) ?? 1))
          continue
        } else {
          await Task.detached { try? c.ears.inject(URL(fileURLWithPath: f)) }.value
        }
        try await Task.sleep(for: .seconds(2.5))
      }
      print("AWAKE AT END: \(c.awake) TROUBLE: \(c.trouble ?? "none")")
    } catch { print("ERR \(error)") }
    exit(0)
  }
  RunLoop.main.run()
}
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
if args.count == 1, !Place.wrong { Fall.watch() }
app.run()
