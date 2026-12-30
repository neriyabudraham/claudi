import Foundation

// What Claude already has in front of it. A result then holds only what changed, so a long session stays light and does not stop in the middle to sum itself up.
final class Screen {
  typealias Row = (id: Int, text: String)
  var whole = false  // for a brain that drops old results: the full list every time
  private let l = NSLock()
  private var ids: [AnyHashable: Int] = [:], top = 0, clean = false, had: [Int: String] = [:], order: [Int] = [], spent = 0
  func begin() {
    l.withLock {
      if clean {
        ids = [:]
        top = 0
        clean = false
      }
    }
  }  // numbers start over only between two readings, never inside one
  func id(_ e: AnyHashable) -> Int {
    l.withLock {
      if let i = ids[e] { return i }
      top += 1
      ids[e] = top
      return top
    }
  }  // one number is one element, as long as the conversation lasts
  func forget(all: Bool = false) {
    l.withLock {
      had = [:]
      order = []
      spent = 0
      if all { clean = true }
    }
  }  // Claude may not have the last list any more
  func tell(_ head: String, _ rows: [Row], _ notes: [String] = [], full: Bool = false) -> String {
    l.withLock {
      let list = ([head] + rows.map { "[\($0.id)] \($0.text)" } + notes).joined(separator: "\n")
      let now = Set(rows.map(\.id))
      let kept = rows.map(\.id).filter { had[$0] != nil }
      let was = had
      let gone = order.filter { !now.contains($0) }
      let moved = kept != order.filter(now.contains)
      had = Dictionary(rows.map { ($0.id, $0.text) }, uniquingKeysWith: { a, _ in a })
      order = rows.map(\.id)
      func all() -> String {
        spent = 0
        ids = ids.filter { now.contains($0.value) }
        return list
      }
      if full || whole || moved || kept.isEmpty || kept.count * 2 < rows.count { return all() }  // first time, another page, or the same rows in another order
      var out: [String] = []
      var last = 0
      var open = false
      for r in rows {
        if was[r.id] == r.text {
          open = false
        } else {
          if was[r.id] == nil, !open { out.append(last == 0 ? "new, at the top:" : "new, after [\(last)]:") }
          out.append("[\(r.id)] \(r.text)")
          open = true
        }
        last = r.id
      }
      if !gone.isEmpty { out.append("no longer listed: " + Self.spans(gone)) }
      let s = ([head, out.isEmpty ? "(the list is the same as before)" : "(only what changed; the other rows are as you have them)"] + out + notes)
        .joined(separator: "\n")
      spent += s.count
      return s.count * 10 > list.count * 7 || spent > list.count * 2 ? all() : s  // now and then the whole list again, to keep the picture sharp
    }
  }
  static func spans(_ a: [Int]) -> String {  // 3-5, 9
    var out: [(Int, Int)] = []
    for i in a.sorted() { if let z = out.last, i == z.1 + 1 { out[out.count - 1].1 = i } else { out.append((i, i)) } }
    return out.map { $0.0 == $0.1 ? "\($0.0)" : "\($0.0)-\($0.1)" }.joined(separator: ", ")
  }
}
