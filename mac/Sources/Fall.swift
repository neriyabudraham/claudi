import AppKit
import os

// Brings Claudi back when it falls, or when it is open and frozen. A small shell waits at the other end of a pipe: "fell" (a crash) opens the app again, while "bye", or silence because they force-quit it, leaves it closed.
enum Fall {
  static let times = Int(ProcessInfo.processInfo.environment["CLAUDI_FALL"] ?? "") ?? 0
  static let script = #"""
    s=$(date +%s); read -r x; [ "$x" = fell ] || exit 0; cat > /dev/null; n=$1
    if [ $(($(date +%s) - s)) -lt 60 ]; then n=$((n + 1)); [ $n -gt 3 ] && exit 0; sleep $((n * 2)); else n=1; sleep 1; fi
    exec ${CLAUDI_OPEN:-/usr/bin/open} --env CLAUDI_FALL=$n "$0"
    """#
  private static let line = Pipe(), fell: StaticString = "fell\n", bye: StaticString = "bye\n"
  private static var out: Int32 = -1
  static func watch() {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", script, Bundle.main.bundlePath, "\(times)"]
    p.standardInput = line
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return log("fall: \(error)") }
    out = line.fileHandleForWriting.fileDescriptor
    _ = fcntl(out, F_SETNOSIGPIPE, 1)
    NSSetUncaughtExceptionHandler { e in
      log("fell: \(e.name.rawValue): \(e.reason ?? "")")
      logged()
    }
    for s in [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGFPE] {
      signal(s) { s in
        Fall.tell(Fall.fell)
        signal(s, SIG_DFL)
      }
    }  // then the crash goes on as usual, so macOS still writes its report
    signal(SIGTERM) { _ in
      Fall.tell(Fall.bye)
      _exit(0)
    }  // an update ends it this way
    if times > 0 { log("back after a fall (\(times))") }
    pulse()
  }
  // Every 2 s the main thread is asked for a sign of life. None for 30 s (a sleeping Mac doesn't count): the threads are written to stuck.txt, so that the reason can be found, and it starts again like after a fall.
  struct Pulse {
    var asked: Double?, missed = 0
    mutating func beat(_ t: Double) -> (ask: Bool, stuck: Bool) {
      guard let a = asked else {
        asked = t
        missed = 0
        return (true, false)
      }
      missed += 1
      return (false, t - a > 30 && missed >= 8)
    }
  }
  private static let heart = OSAllocatedUnfairLock(initialState: Pulse()),
    clock = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "claudi.pulse", qos: .userInitiated))
  private static var up: Double { ProcessInfo.processInfo.systemUptime }
  static var still: Double { heart.withLock { h in h.asked.map { up - $0 } ?? 0 } }  // seconds without a sign of life
  private static func pulse() {
    clock.schedule(deadline: .now() + 2, repeating: 2)
    clock.setEventHandler {
      let r = heart.withLock { $0.beat(up) }
      if r.ask { DispatchQueue.main.async { heart.withLock { $0.asked = nil } } }
      if r.stuck {
        log("no sign of life for \(Int(still)) s: starting again")
        look()
        tell(fell)
        _exit(70)
      }
    }
    clock.resume()
  }
  private static func look() {
    let p = Process()
    let done = DispatchSemaphore(value: 0)
    p.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
    p.arguments = ["\(getpid())", "1", "-file", Config.dir.appendingPathComponent("stuck.txt").path]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    p.terminationHandler = { _ in done.signal() }
    if (try? p.run()) != nil { _ = done.wait(timeout: .now() + 12) }
  }
  static func over() { tell(bye) }  // they quit it
  private static func tell(_ w: StaticString) { if out >= 0 { _ = write(out, w.utf8Start, w.utf8CodeUnitCount) } }
}
