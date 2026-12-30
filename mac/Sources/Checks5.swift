// Checks, fifth part: the key of the hands never travels as an argument.
import Foundation

extension Checks {
  static func keys(_ ok: (Bool, String) -> Void) {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("claudi-keys-\(UUID().uuidString)")
    let bin = home.appendingPathComponent(".local/bin")
    defer { try? FileManager.default.removeItem(at: home) }
    try? FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    let fake =
      "#!/bin/sh\nfor a in \"$@\"; do printf 'arg:%s\\n' \"$a\"; done\nfor a in \"$@\"; do [ -f \"$a\" ] && { printf 'file:%s\\n' \"$(cat \"$a\")\"; ls -l \"$a\" | cut -c1-10 | sed 's/^/mode:/'; }; done\nIFS= read -r l; printf 'in:%s\\n' \"$l\"\n"
    FileManager.default.createFile(
      atPath: bin.appendingPathComponent("claude").path, contents: Data(fake.utf8), attributes: [.posixPermissions: 0o700])
    let key = "k\"ey'1"
    let said = "it's \"$HOME\" `x` שלום"
    let p = Process()
    let i = Pipe()
    let o = Pipe()
    p.executableURL = URL(fileURLWithPath: "/bin/zsh")
    p.arguments = ["-f", "-c", ProcessPipe.there(["--say", said, "--mcp-config", "$f"])]
    p.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin", "TMPDIR": home.path + "/", "LC_ALL": "en_US.UTF-8"]
    p.standardInput = i
    p.standardOutput = o
    guard (try? p.run()) != nil else {
      ok(false, "keys: the shell did not start")
      return
    }
    i.fileHandleForWriting.write(Data((key + "\nfirst line\n").utf8))
    try? i.fileHandleForWriting.close()
    let out = String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).components(separatedBy: "\n")
    p.waitUntilExit()
    ok(out.contains("arg:" + said), "keys: words arrive as they are")
    ok(!out.contains { $0.hasPrefix("arg:") && $0.contains("ey'1") }, "keys: not among the arguments")
    ok(out.contains("file:" + key) && out.contains("mode:-rw-------"), "keys: waits in a private file")
    ok(out.contains("in:first line"), "keys: the conversation starts right after it")
    let left = (try? FileManager.default.contentsOfDirectory(atPath: home.path))?.filter { $0 != ".local" } ?? []
    ok(left.isEmpty, "keys: nothing stays behind \(left)")
    ok(!CodeBrain.args(hands: "/x/hands.json", seat: .main).contains { $0.contains("Bearer") }, "keys: here either")
  }
}
