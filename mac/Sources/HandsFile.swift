// HandsFile: the entry that lets the Claude app use Claudi's hands. Foundation only. Whatever else is in the file stays as it was.
import Foundation

enum HandsFile {
  struct Spoilt: Error {}                                    // the file is there and is not what it should be: it is left alone
  static func read(_ d: Data?) throws -> [String: Any] {
    guard let d, !String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [:] }
    guard let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], j["mcpServers"] == nil || j["mcpServers"] is [String: Any] else { throw Spoilt() }
    return j
  }
  /// The program this file starts for Claudi, if any.
  static func command(_ d: Data?) -> String? { ((((try? read(d))?["mcpServers"] as? [String: Any])?["claudi"]) as? [String: Any])?["command"] as? String }
  /// The file with Claudi in it, or without: command nil.
  static func with(_ command: String?, _ d: Data?) throws -> Data {
    var j = try read(d), s = j["mcpServers"] as? [String: Any] ?? [:]
    if let command { s["claudi"] = ["command": command, "args": ["--hands"]] as [String: Any] } else { s["claudi"] = nil }
    if s.isEmpty, command == nil { j["mcpServers"] = nil } else { j["mcpServers"] = s }
    return try JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
  }
  static let most = 13_000                                   // characters a link into the Claude app can carry
  static func link(_ said: String) -> URL? {
    var c = URLComponents(string: "claude://claude.ai/new")!; c.queryItems = [URLQueryItem(name: "q", value: String(said.prefix(4000)) + "\n\n(לבצע במחשב שלי, עם הכלים של Claudi)")]
    c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B"); return c.url.flatMap { $0.absoluteString.count <= most ? $0 : nil } ?? URL(string: "claude://claude.ai/new")
  }
}
