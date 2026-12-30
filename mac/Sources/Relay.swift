// Relay: `Claudi --hands`. The Claude app starts this small process and speaks to it in lines; each line goes to the Claudi that is open. It never touches the settings or the keychain items of others, and prints nothing of its own.
import Foundation
import Security

enum Relay {
  private static let gate = NSLock(), wait = NSCondition()
  private static var open = 0, asked = Date.distantPast
  static func run() -> Never {
    setvbuf(stdout, nil, _IONBF, 0)
    _ = SecKeychainSetUserInteractionAllowed(false)
    while let l = readLine(strippingNewline: true) {
      guard let d = l.data(using: .utf8), let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { continue }
      wait.lock()
      open += 1
      wait.unlock()
      Task.detached {
        await pass(d, j["id"])
        wait.lock()
        open -= 1
        wait.signal()
        wait.unlock()
      }
    }
    let end = Date().addingTimeInterval(3)
    wait.lock()
    while open > 0, wait.wait(until: end) {}
    wait.unlock()
    exit(0)  // Claude has closed
  }
  private static func put(_ d: Data) { gate.withLock { FileHandle.standardOutput.write(d + Data([10])) } }
  private static func pass(_ d: Data, _ id: Any?) async {
    let end = Date().addingTimeInterval(25)
    var told = "Claudi is not open on this Mac. Open it, then try again."
    repeat {
      let port = UserDefaults.standard.integer(forKey: "port")
      var r = URLRequest(url: URL(string: "http://127.0.0.1:\(port == 0 ? 47970 : port)/mcp?lane=app")!)
      r.httpMethod = "POST"
      r.httpBody = d
      r.timeoutInterval = 600
      r.setValue("application/json", forHTTPHeaderField: "Content-Type")
      r.setValue("Bearer " + Config.secret("bridge"), forHTTPHeaderField: "Authorization")
      do {
        let (b, a) = try await URLSession.shared.data(for: r)
        let code = (a as? HTTPURLResponse)?.statusCode ?? 0
        if code == 200, id != nil {
          put(b)
          return
        }
        if code == 202 || id == nil { return }
        told =
          code == 401
          ? "Claudi did not recognise this connection. In Claudi's settings, disconnect the Claude app and connect it again."
          : "Claudi answered \(code)"
        if code != 401 { break }
      } catch {
        if (error as? URLError)?.code == .timedOut || (error as? URLError)?.code == .networkConnectionLost {
          told = "Claudi did not answer in time. Look at the screen before doing it again."
          break
        }  // it may have been done: never sent twice
        let first = gate.withLock { () -> Bool in
          guard Date().timeIntervalSince(asked) > 10 else { return false }
          asked = Date()
          return true
        }
        if first {
          let p = Process()
          p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
          p.arguments = ["-g", Bundle.main.bundlePath]
          p.standardOutput = FileHandle.nullDevice
          p.standardError = FileHandle.nullDevice
          try? p.run()
        }
      }
      try? await Task.sleep(for: .milliseconds(700))
    } while Date() < end
    if let id,
      let e = try? JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "error": ["code": -32000, "message": told] as [String: Any]])
    {
      put(e)
    }
  }
}
