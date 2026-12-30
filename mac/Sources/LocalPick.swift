// LocalPick: which model on this computer, which one to suggest, and what to say when it does not answer. Foundation only, like LocalTalk.
import Foundation

struct LocalPick: Identifiable, Equatable {
  let server: LocalServer, model: LocalModel
  var id: String { server.base + "|" + model.name }
  /// What the user chose, or else: one that is already in memory, then the largest that leaves the computer room to work, then the smallest.
  static func choice(_ all: [LocalPick], _ chosen: String, memory: UInt64) -> LocalPick? {
    if let p = all.first(where: { $0.id == chosen }) { return p }
    let fit = all.filter { $0.model.tools && !$0.model.away && $0.server.here }.sorted { $0.model.size < $1.model.size }
    return fit.last { $0.model.loaded > 0 && !$0.heavy(memory) } ?? fit.last { !$0.heavy(memory) } ?? fit.first
  }
  /// More than this computer can hold together with everything else that is open.
  func heavy(_ memory: UInt64) -> Bool { server.near && model.size > 0 && Double(model.size) > Double(memory) * 0.6 }
}
extension LocalServer { var near: Bool { ["//127.0.0.1", "//localhost", "//[::1]"].contains { base.contains($0) } } }  // on this very computer, not only in the same home

/// The model to fetch for whoever has none. Tried with the tools and with Hebrew, against qwen3.5:9b, which mixed up Hebrew words and often did not act.
struct LocalAdvice: Equatable {
  let name: String, gb: Double
  static func of(memory: UInt64) -> LocalAdvice? {
    let gb = Double(memory) / 1_073_741_824
    return gb >= 15.5 ? LocalAdvice(name: "gemma4:e4b", gb: 6.6) : nil
  }
}

extension LocalFault {
  static let none = -1  // the server is there and has no model that fits
  static func told(_ e: Error) -> String {
    guard let f = e as? LocalFault else { return "המודל המקומי הפסיק באמצע. אפשר לנסות שוב." }
    let s = f.text.lowercased()
    func has(_ w: String...) -> Bool { w.contains { s.contains($0) } }
    if f.code == 0 { return "השרת של המודל המקומי לא עונה. כדאי לוודא ש-Ollama או LM Studio פתוחים." }
    if f.code == none { return "אין במחשב מודל שיודע להפעיל כלים. אפשר להוריד אחד מההגדרות." }
    if has(
      "signal: killed", "out of memory", "more system memory", "insufficient memory", "unexpected eof", "terminated", "failed to load",
      "not enough memory", "insufficient system resources")
    {
      return "אין מספיק זיכרון פנוי למודל הזה. אפשר לסגור תוכנות כבדות, או לבחור בהגדרות מודל קטן יותר."
    }
    if has("does not support tools") { return "המודל הזה לא יודע להפעיל כלים. אפשר לבחור אחר בהגדרות." }
    if has("context length", "context size", "too long", "exceeds the available context") {
      return "השיחה הזאת ארוכה מדי למודל. ״חיבור מחדש״ בהגדרות פותח שיחה חדשה."
    }
    if f.code == 401 || f.code == 403 { return "השרת של המודל לא קיבל את המפתח. אפשר להחליף אותו בהגדרות." }
    if f.code == 404 || has("not found", "no models loaded") { return "המודל שנבחר כבר לא נמצא בשרת. אפשר לבחור אחר בהגדרות." }
    let l = String(f.text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(120))
    return l.isEmpty ? "המודל המקומי החזיר שגיאה." : "המודל המקומי החזיר שגיאה: \u{2066}\(l)\u{2069}"
  }
}
