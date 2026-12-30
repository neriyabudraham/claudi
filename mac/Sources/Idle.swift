// Idle: pages of Claudi's own that nobody works in right now. A hidden page does not show anywhere, so what is not put away here stays and costs the user their battery.
import Foundation

extension Chrome {
  /// How long a page is left alone (seconds) before it goes to sleep, before it is put away, before one that had to stay is asked again; and how often all of this is looked at.
  struct Ages { var dim = 30.0, shut = 600.0, again = 600.0, step = 15.0 }
  /// One of their own pages, as the rule sees it.
  struct Own {
    let key: String, id: String
    var hidden = true, lit = true, busy = false, used = Date.distantPast, refused: Date?
  }
  /// A page that was put away after a while: opened again by itself when its name is used.
  struct Past { let url: String, title: String, ctx: String, at = Date() }
  /// A page that had to stay, and why.
  struct Stay {
    let name: String, why: String, place: String
    var told = false
  }

  /// What to do now. Everything unused goes to sleep. Only hidden pages of the conversation are put away by age, never the last one worked in; a helper's go with the helper, and a tab the user can see is theirs to close.
  static func idle(_ all: [Own], _ now: Date, _ a: Ages) -> (dim: [String], shut: [String]) {
    func age(_ m: Own) -> Double { now.timeIntervalSince(m.used) }
    let talk = all.filter { $0.hidden && $0.key.hasPrefix("main ") && !$0.key.hasPrefix("main opened-") }
    let last = talk.max { $0.used < $1.used }?.id
    let shut = talk.filter { m in !m.busy && m.id != last && age(m) > a.shut && (m.refused.map { now.timeIntervalSince($0) > a.again } ?? true) }
      .sorted { $0.used < $1.used }
    return (all.filter { $0.lit && !$0.busy && age($0) > a.dim }.map(\.id), shut.map(\.id))
  }

  func tend() {
    guard
      l.withLock({
        let first = !tending
        tending = true
        return first
      })
    else { return }
    Task.detached(priority: .utility) {
      while true {
        try? await Task.sleep(nanoseconds: UInt64(self.ages.step * 1e9))
        await self.tidy()
        self.rest()
        if self.l.withLock({
          if self.mine.isEmpty { self.tending = false }
          return !self.tending
        }) {
          return
        }
      }
    }
  }
  func tidy(_ now: Date = Date()) async {
    let (dim, shut) = l.withLock { () -> ([Sheet], [(String, String)]) in
      let all = mine.map { key, id -> Own in
        let g = pages.values.first { $0.tab == id }
        return Own(
          key: key, id: id, hidden: list[id]?.type != "page", lit: g?.lit ?? false, busy: g?.held ?? false,
          used: max(touched[id] ?? .distantPast, g?.used ?? .distantPast), refused: refused[id])
      }
      let r = Self.idle(all, now, ages)
      let d = pages.values.filter { r.dim.contains($0.tab) }
      d.forEach { $0.lit = false }
      closing.formUnion(r.shut)
      return (d, r.shut.compactMap { id in all.first { $0.id == id }.map { ($0.key, id) } })
    }
    for g in dim {
      doze(g)
      if g.lit { focus(g, true) }
    }  // work may have come back to it this very moment
    for (key, id) in shut {
      await away(key, id)
      l.withLock { _ = closing.remove(id) }
    }
  }
  /// Back to the pace of a tab nobody looks at. Chrome shows a hidden page as visible from its first address on, whatever is switched off; stopping it for a moment and letting it go again is what makes it hidden.
  private func doze(_ g: Sheet) {
    post("Emulation.setFocusEmulationEnabled", ["enabled": false], in: g.session)
    guard l.withLock({ list[g.tab]?.type != "page" }) else { return }
    for s in ["frozen", "active"] { post("Page.setWebLifecycleState", ["state": s], in: g.session) }
  }
  /// Puts one page away, unless something in it would be lost.
  private func away(_ key: String, _ id: String) async {
    let name = String(key.dropFirst(5))
    let t = tab(id)
    let url = t?.url ?? ""
    let real = url.hasPrefix("http")
    func stay(_ why: String, _ place: String = "") {
      log("a page of its own stays: \(why)")
      l.withLock {
        refused[id] = Date()
        let told = stays[id].map { $0.why == why && $0.place == place && $0.told } ?? false
        stays[id] = Stay(name: name, why: why, place: place, told: told)
      }
    }
    do {
      let g = try await sheet(id, own: true, work: false)
      if g.dialog != nil { return stay("a question is open on it") }
      if g.sending { return stay("it is still sending something") }
      if real {
        if let r = try await js(g, "C.unsaved(\(Paging.q(g.sent)))", timeout: 4) as? Obj {
          return stay(r["why"] as? String ?? "", r["where"] as? String ?? "")
        }
        // the page itself is asked too: one that would warn before leaving stays
        do {
          let r = try await send("Page.navigate", ["url": "about:blank"], in: g.session, timeout: 6)
          if let e = r["errorText"] as? String, !e.isEmpty { return stay("it did not let go") }
        } catch {
          if g.dialog != nil { _ = try? await send("Page.handleJavaScriptDialog", ["accept": false], in: g.session) }
          return stay(g.dialog == nil ? "the page says that something in it is not saved" : "a question is open on it")
        }
      }
    } catch { return stay("it could not be looked into") }
    l.withLock {
      if real {
        past[key] = Past(url: url, title: t?.title ?? "", ctx: t?.ctx ?? "")
        if past.count > 40, let old = past.min(by: { $0.value.at < $1.value.at })?.key { past[old] = nil }
      }
      stays[id] = nil
    }
    put([id])
    log("a page of its own was put away, \(l.withLock { mine.count }) left")
  }
  /// Waits while the page of that name is being put away; one that stays is worked in from here on.
  func calm(_ words: String, lane: String) async {
    for _ in 0..<240 {
      if l.withLock({ () -> Bool in
        guard let id = mine["\(lane) \(words.lowercased())"] else { return true }
        if closing.contains(id) { return false }
        touched[id] = Date()
        return true
      }) {
        return
      }
      try? await Task.sleep(nanoseconds: 50_000_000)
    }
  }
  func was(_ words: String, lane: String) -> Past? {
    l.withLock {
      let k = "\(lane) \(words.lowercased())"
      return mine[k] == nil ? past[k] : nil
    }
  }
  /// A new conversation does not know the names of the one before it.
  func forget() {
    l.withLock {
      past = [:]
      for k in stays.keys { stays[k]?.told = false }
    }
  }
  /// What Claude has to know of pages that had to stay; each is told once.
  func left(but id: String) -> String? {
    let s = l.withLock { () -> [Stay] in
      let k = stays.filter { $0.key != id && !$0.value.told && mine.values.contains($0.key) }
      k.keys.forEach { stays[$0]?.told = true }
      return Array(k.values)
    }
    return s.isEmpty
      ? nil
      : "(still open in the background with something unfinished: "
        + s.prefix(6).map { "\"\($0.name)\", \($0.why)\($0.place.isEmpty ? "" : " (\($0.place.prefix(60)))")" }.joined(separator: "; ")
        + ". Finish it if it is part of the work, tell the user if it is theirs to decide, or close it with a close step if nobody needs it)"
  }
}
