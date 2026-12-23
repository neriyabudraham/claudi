import AppKit

// Brings Claudi back when it falls. A small shell waits at the other end of a pipe: "fell" (a crash) opens the app again, while "bye", or silence because they force-quit it, leaves it closed.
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
  }
  static func over() { tell(bye) }  // they quit it
  private static func tell(_ w: StaticString) { if out >= 0 { _ = write(out, w.utf8Start, w.utf8CodeUnitCount) } }
}
