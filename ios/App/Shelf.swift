// Shelf: what was asked so far, one list for all of his devices.
// It is written here first, so it is there without a connection too, and the server hears of it as soon as there is one.
import SwiftUI

struct Turn: Codable, Identifiable {
  var id = UUID().uuidString, at = Date(), asked: String, answer = "", done: [String] = [], by: String?, from: String?
  init(asked: String) { self.asked = asked }
  init?(_ o: [String: Any]) {
    guard let id = o["id"] as? String, let a = o["asked"] as? String, let ms = o["at"] as? Double else { return nil }
    self.id = id
    asked = a
    at = Date(timeIntervalSince1970: ms / 1000)
    answer = o["answer"] as? String ?? ""
    done = o["done"] as? [String] ?? []
    by = o["by"] as? String
    from = o["from"] as? String
  }
  var wire: [String: Any] {
    [
      "id": id, "asked": String(asked.prefix(2000)), "answer": String(answer.prefix(6000)), "done": done.prefix(12).map { String($0.prefix(200)) },
      "at": Int(at.timeIntervalSince1970 * 1000),
    ]
  }
}

@MainActor @Observable final class Shelf {
  private struct Book: Codable { var turns: [Turn] = [], seq = 0, unsent: Set<String> = [], dropped: Set<String> = [], wiped = false }
  var turns: [Turn] { b.turns }
  private var b: Book
  @ObservationIgnored private var job: Task<Void, Never>?
  @ObservationIgnored private var again = false
  @ObservationIgnored private let pen = DispatchQueue(label: "shelf", qos: .utility)
  private static let file = URL.applicationSupportDirectory.appending(path: "shelf.json"),
    old = URL.applicationSupportDirectory.appending(path: "turns.json")

  init() {
    if let d = try? Data(contentsOf: Self.file), let x = try? JSONDecoder().decode(Book.self, from: d) {
      b = x
      return
    }
    let was = (try? Data(contentsOf: Self.old)).flatMap { try? JSONDecoder().decode([Turn].self, from: $0) } ?? []  // the list of the first versions, which lived on this phone alone
    b = Book(turns: was, unsent: Set(was.map(\.id)))
  }
  private func save() {
    let x = b
    let file = Self.file
    let old = Self.old
    pen.async {
      let m = FileManager.default
      try? m.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      guard let d = try? JSONEncoder().encode(x),
        (try? d.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
      else { return }
      try? m.removeItem(at: old)
    }
  }
  func add(_ t: Turn) {
    b.turns.insert(t, at: 0)
    b.unsent.insert(t.id)
    if b.turns.count > 500 { b.turns.removeLast(b.turns.count - 500) }
    save()
    sync()
  }
  /// One, or everything: here at once, on the other devices with the next connection.
  func forget(_ id: String?) {
    if let id {
      b.turns.removeAll { $0.id == id }
      b.unsent.remove(id)
      b.dropped.insert(id)
    } else {
      b.turns = []
      b.unsent = []
      b.dropped = []
      b.wiped = true
    }
    save()
    sync()
  }
  /// Another account, or none: this phone keeps nothing of what was asked here.
  func reset() {
    job?.cancel()
    job = nil
    again = false
    b = Book()
    save()
  }

  func sync() {
    guard Vault.key != nil else { return }
    guard job == nil else {
      again = true
      return
    }
    job = Task {
      repeat {
        again = false
        do { try await meet() } catch {
          if Task.isCancelled { return }
          if case MindError.badKey = error {
            job = nil
            Talk.shared.unlinked()
            return
          }
          break
        }
      } while again
      job = nil
    }
  }
  private func meet() async throws {
    func ask(_ m: String, _ p: String, _ body: [String: Any]? = nil) async throws -> [String: Any] {
      let o = try await Mind.call(m, p, body)
      try Task.checkCancellation()
      return o
    }
    if b.wiped {
      let o = try await ask("DELETE", "me/turns")
      b.wiped = false
      b.seq = o["seq"] as? Int ?? 0
      save()
    }
    for id in b.dropped {
      _ = try await ask("DELETE", "me/turns/" + id)
      b.dropped.remove(id)
      save()
    }
    while true {
      b.unsent.formIntersection(b.turns.map(\.id))
      var size = 0
      let part = b.turns.filter { b.unsent.contains($0.id) }.prefix(60).prefix {
        size += min($0.asked.utf8.count, 8000) + min($0.answer.utf8.count, 24000) + 3000
        return size < 220_000
      }
      let had = b.seq
      let o = try await part.isEmpty ? ask("GET", "me/turns?after=\(had)") : ask("POST", "me/turns", ["turns": part.map(\.wire), "after": had])
      b.unsent.subtract(part.map(\.id))
      merge(o)
      save()
      if part.isEmpty || b.unsent.isEmpty { return }
    }
  }
  #if DEBUG
  func pretend(_ t: [Turn]) { b.turns = t }
  #endif
  private func merge(_ o: [String: Any]) {
    if b.wiped { return }  // everything was erased while this was on its way: the next round tells the server
    let cleared = Date(timeIntervalSince1970: (o["cleared"] as? Double ?? 0) / 1000)
    let gone = Set(o["gone"] as? [String] ?? [])
    let new = (o["turns"] as? [[String: Any]] ?? []).compactMap(Turn.init)
    let ids = Set(new.map(\.id))
    var all = b.turns.filter { t in !ids.contains(t.id) && !gone.contains(t.id) && (t.at > cleared || b.unsent.contains(t.id)) }
    all += new.filter { !b.dropped.contains($0.id) }
    all.sort { $0.at > $1.at }
    withAnimation(Talk.move) { b.turns = Array(all.prefix(500)) }
    b.seq = o["seq"] as? Int ?? b.seq
  }
}
