// GetClaude: brings Anthropic's own app when the Mac does not have it, from the address the app updates itself from. What comes is opened only after its signature says that Anthropic made it.
import AppKit
import Security

enum GetClaude {
  enum Bad: Error { case answer, maker, room, unpack }
  static let list = URL(string: "https://downloads.claude.ai/releases/darwin/universal/RELEASES.json")!,
    page = URL(string: "https://claude.com/download")!
  /// Anthropic's own Developer ID, and this one app of theirs.
  static let maker =
    "anchor apple generic and identifier \"com.anthropic.claudefordesktop\" and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"Q6L2SF6YDW\""

  /// The file of the current version, only from Anthropic's own place.
  static func pick(_ d: Data) -> URL? {
    guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let now = o["currentRelease"] as? String,
      let all = o["releases"] as? [[String: Any]]
    else { return nil }
    let to = all.compactMap { $0["updateTo"] as? [String: Any] }
    let one = to.first { $0["version"] as? String == now }
    guard let u = (one?["url"] as? String).flatMap(URL.init), u.scheme == "https", u.host == "downloads.claude.ai", u.port == nil, u.user == nil,
      u.path.hasPrefix("/releases/darwin/"), u.path.hasSuffix(".zip"), !u.path.contains("..")
    else { return nil }
    return u
  }
  static func signed(_ u: URL) -> Bool {
    var c: SecStaticCode?
    var r: SecRequirement?
    guard SecStaticCodeCreateWithPath(u as CFURL, [], &c) == errSecSuccess, let c,
      SecRequirementCreateWithString(maker as CFString, [], &r) == errSecSuccess, let r
    else { return false }
    return SecStaticCodeCheckValidity(c, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate), r)
      == errSecSuccess
  }
  static func why(_ e: Error) -> String {
    switch e {
    case Bad.room: "אין מספיק מקום פנוי בכונן. צריך בערך 3 ג״ב."
    case Bad.maker: "הקובץ שהגיע לא חתום על ידי Anthropic, ולכן הוא לא הותקן."
    case is URLError: "ההורדה נקטעה. כדאי לבדוק את החיבור לאינטרנט ולנסות שוב."
    default: "ההתקנה של Claude לא הצליחה. אפשר לנסות שוב, או להוריד אותה מהאתר."
    }
  }

  /// far: how much of it is here, and nil once it is being unpacked and checked.
  static func bring(_ far: @escaping (Double?) -> Void) async throws -> URL {
    let fm = FileManager.default
    var home = URL(fileURLWithPath: "/Applications")
    if !fm.isWritableFile(atPath: home.path) {
      home = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
      try fm.createDirectory(at: home, withIntermediateDirectories: true)
    }
    if let free = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
      free < 3_000_000_000
    {
      throw Bad.room
    }
    let load = Load(far)
    let c = URLSessionConfiguration.ephemeral
    c.httpShouldSetCookies = false
    c.urlCache = nil
    c.timeoutIntervalForRequest = 45
    c.httpAdditionalHeaders = ["User-Agent": "Claudi"]
    let net = URLSession(configuration: c, delegate: load, delegateQueue: nil)
    defer { net.invalidateAndCancel() }
    let (d, r) = try await net.data(from: list)
    guard (r as? HTTPURLResponse)?.statusCode == 200, let from = pick(d) else { throw Bad.answer }
    let room = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: home, create: true)
    defer { try? fm.removeItem(at: room) }
    let zip = room.appendingPathComponent("claude.zip")
    try await load.whole(net, from, zip)
    far(nil)
    let out = room.appendingPathComponent("out")
    try fm.createDirectory(at: out, withIntermediateDirectories: true)
    guard await Cli.aside("/usr/bin/ditto", ["-x", "-k", zip.path, out.path], 600).code == 0 else { throw Bad.unpack }
    let app = out.appendingPathComponent("Claude.app")
    guard fm.fileExists(atPath: app.path) else { throw Bad.unpack }
    guard await Task.detached(operation: { signed(app) }).value else { throw Bad.maker }
    try Task.checkCancellation()
    if let there = ClaudeApp.app { return there }  // they have put it there themselves in the meantime
    let to = home.appendingPathComponent("Claude.app")
    try fm.moveItem(at: app, to: to)
    return to
  }

  /// One large file, with its progress. A line that breaks goes on from where it stopped.
  private final class Load: NSObject, URLSessionDownloadDelegate {
    private let far: (Double?) -> Void
    private var k: CheckedContinuation<Void, Error>?, to = URL(fileURLWithPath: "/"), bad: Error?
    init(_ far: @escaping (Double?) -> Void) { self.far = far }
    func whole(_ net: URLSession, _ from: URL, _ to: URL) async throws {
      var rest: Data?
      var tries = 0
      while true {
        do {
          try await part(net, from, to, rest)
          return
        } catch {
          tries += 1
          if Task.isCancelled { throw CancellationError() }
          guard error is URLError, tries < 6 else { throw error }
          rest = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
          log("claude app: the line broke, \(rest == nil ? "from the start" : "going on")")
          try await Task.sleep(for: .seconds(2 * tries))
        }
      }
    }
    private func part(_ net: URLSession, _ from: URL, _ to: URL, _ rest: Data?) async throws {
      let t = rest.map { net.downloadTask(withResumeData: $0) } ?? net.downloadTask(with: from)
      self.to = to
      bad = nil
      try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { k in
          self.k = k
          t.resume()
        }
      } onCancel: {
        t.cancel()
      }
    }
    func urlSession(
      _ s: URLSession, downloadTask t: URLSessionDownloadTask, didWriteData n: Int64, totalBytesWritten a: Int64, totalBytesExpectedToWrite all: Int64
    ) { if all > 0 { far(min(1, Double(a) / Double(all))) } }
    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo f: URL) {
      guard [200, 206].contains((t.response as? HTTPURLResponse)?.statusCode ?? 0) else {
        bad = Bad.answer
        return
      }
      do {
        try? FileManager.default.removeItem(at: to)
        try FileManager.default.moveItem(at: f, to: to)
      } catch { bad = error }
    }
    func urlSession(_ s: URLSession, task t: URLSessionTask, didCompleteWithError e: Error?) {
      let c = k
      k = nil
      if let e = e ?? bad { c?.resume(throwing: e) } else { c?.resume() }
    }
  }
}
