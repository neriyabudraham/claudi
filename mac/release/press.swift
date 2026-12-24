// press <process> <button> [seconds]: finds a button in the windows of a program and presses it, like a hand would.
// Without such a button it says which ones it did see, so a failed test tells why. With "?" as the button it only reads out what the windows say.
import AppKit
import ApplicationServices

let words = CommandLine.arguments
guard words.count >= 3 else {
  print("press <process> <button> [seconds]")
  exit(2)
}
let label = words[2]
let most = words.count > 3 ? Double(words[3]) ?? 15 : 15

func read(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
  var v: CFTypeRef?
  return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}
func text(_ e: AXUIElement, _ name: String) -> String { (read(e, name) as? String) ?? "" }
func inside(_ e: AXUIElement) -> [AXUIElement] { (read(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }

func process(_ name: String) -> pid_t? {
  let p = Process()
  let out = Pipe()
  p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
  p.arguments = ["-x", name]
  p.standardOutput = out
  guard (try? p.run()) != nil else { return nil }
  let d = out.fileHandleForReading.readDataToEndOfFile()
  p.waitUntilExit()
  return String(decoding: d, as: UTF8.self).split(separator: "\n").first.flatMap { pid_t($0) }
}

// A button carries its name as a title, as a description, or as a text inside it.
func names(_ e: AXUIElement) -> [String] {
  var all = [text(e, kAXTitleAttribute), text(e, kAXDescriptionAttribute)]
  for c in inside(e) where text(c, kAXRoleAttribute) == kAXStaticTextRole {
    all += [text(c, kAXValueAttribute), text(c, kAXDescriptionAttribute)]
  }
  return all.filter { !$0.isEmpty }
}

func say(_ e: AXUIElement, _ depth: Int = 0) -> [String] {
  if depth > 60 { return [] }
  let role = text(e, kAXRoleAttribute)
  var all: [String] = []
  if role == kAXStaticTextRole { all = [text(e, kAXValueAttribute)] }
  if role == kAXButtonRole { all = names(e).prefix(1).map { "[\($0)]" } }
  return all.filter { !$0.isEmpty } + inside(e).flatMap { say($0, depth + 1) }
}

var seen: [String] = []
func find(_ e: AXUIElement, _ depth: Int = 0) -> AXUIElement? {
  if depth > 60 { return nil }
  if text(e, kAXRoleAttribute) == kAXButtonRole {
    let n = names(e)
    if n.contains(label) { return e }
    seen.append(n.first ?? "(\(text(e, kAXSubroleAttribute)))")
  }
  for c in inside(e) {
    if let f = find(c, depth + 1) { return f }
  }
  return nil
}

let end = Date().addingTimeInterval(most)
var windows = 0
var pid: pid_t?
repeat {
  pid = process(words[1])
  if let pid {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 5)
    let all = (read(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
    windows = all.count
    seen = []
    if label == "?" && windows > 0 {
      print(all.map { say($0).joined(separator: " | ") }.joined(separator: "\n"))
      exit(0)
    }
    for w in all {
      if let b = find(w) {
        let r = AXUIElementPerformAction(b, kAXPressAction as CFString)
        // A button that makes the app quit never gets to answer: the press worked all the same.
        let left = r == .cannotComplete
        print("pressed: \(label) (\(left ? "it closed while being pressed" : String(r.rawValue)))")
        exit(r == .success || left ? 0 : 1)
      }
    }
  }
  usleep(500_000)
} while Date() < end
print("no such button: \(label) | process \(pid.map(String.init) ?? "none") | allowed to look: \(AXIsProcessTrusted()) | windows \(windows) | buttons: \(seen.joined(separator: ", "))")
exit(1)
