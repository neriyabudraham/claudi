// Checks, ninth part: the connected tools inside the app. The hub itself is tried on Linux (tools/links); here is what only a Mac has.
import Foundation

extension Checks {
  static func linked(_ ok: (Bool, String) -> Void) {
    // the Mac's own calendar, reminders and contacts
    let own = MacLinks.ids.flatMap { id in (MacLinks.tools[id] ?? []).map { (id, $0) } }
    ok(MacLinks.ids.count == 3 && own.count >= 8, "the Mac's own tools: \(own.count)")
    for (id, t) in own {
      let p = t.shape["properties"] as? [String: Any]
      let need = t.shape["required"] as? [String] ?? []
      ok(p != nil && need.allSatisfy { p?[$0] != nil } && !t.about.isEmpty, "\(id).\(t.name): what it takes is written properly")
    }
    ok(
      own.filter { $0.1.read }.map { "\($0.0).\($0.1.name)" }.sorted() == ["calendar.events", "contacts.find", "reminders.list"],
      "only looking needs no word of theirs")
    func at(_ s: String) -> (String, Bool)? { (try? MacLinks.time(s)).map { (MacLinks.stamp($0.date), $0.clock) } }
    ok(at("2027-01-31 14:30").map { $0 == ("2027-01-31 Sun 14:30", true) } ?? false, "a time \(at("2027-01-31 14:30")?.0 ?? "-")")
    ok(at("2027-01-31T09:05").map { $0 == ("2027-01-31 Sun 09:05", true) } ?? false, "a time with a T")
    ok(at("2027-01-31").map { $0 == ("2027-01-31 Sun 00:00", false) } ?? false, "a day without an hour is a whole day")
    for s in ["", "מחר", "31/01/2027", "2027-13-40 10:00"] { ok(at(s) == nil, "not a time: \(s)") }
    ok(
      MacLinks.plain("בֶּן־דָּוִד, רו״ח") == "בן דוד, רו ח" && MacLinks.plain("  Dana O'Neil\u{200F} ") == "dana o neil",
      "names are compared without points and quotes: \(MacLinks.plain("בֶּן־דָּוִד, רו״ח"))")
    func score(_ q: String, _ names: [String], _ phones: [String] = [], _ mails: [String] = []) -> Int {
      let w = MacLinks.plain(q).split(separator: " ").map(String.init)
      return MacLinks.score(w, q.filter(\.isNumber), q.contains("@") ? q.lowercased() : "", names, phones, mails)
    }
    ok(
      score("מיכל", ["מיכל"]) > score("מיכל", ["מיכל", "כהן"]) && score("מיכל", ["מיכל", "כהן"]) > score("מיכל", ["מיכלוביץ"])
        && score("מיכל", ["יוסי"]) == 0, "the closest name comes first")
    ok(
      score("050-000-0000", ["דנה"], ["+972" + " 50 000 0000"]) == 200
        && score("dana-" + "b@example.com", ["דנה"], [], ["Dana-" + "B@example.com"]) == 200
        && score("dana@example.com", ["דנה"], [], ["yossi@example.com"]) == 0, "by phone and by e-mail")
    let had = MacLinks.said(["לשלוח\nדוח", "", "Say \"hi\""], ["gh", "aws"])
    ok(had.contains("לשלוחדוח, Say hi") && had.hasSuffix("gh, aws") && MacLinks.said([], []).isEmpty, "what this Mac already has: \(had.suffix(60))")

    // what a brain may ask for
    ok(
      Tools.hands.isSuperset(of: ["use", "tools"]) && Use.gate("") == nil && Use.gate("send")?.word == Gate.send.word
        && Use.gate("change")?.word == Gate.change.word && Use.gate("new kind")?.word == Gate.change.word, "every kind of action has its rule")
    let page = Server.back(true)
    ok(
      page.contains("dir=\"rtl\"") && !page.contains("<script") && page != Server.back(false),
      "the page after a sign-in is still, and tells when it did not work")
    ok(!Links.shared.arrived(["state": "made-up", "code": "x"]), "a sign-in nobody started is refused")

    // the page
    let r = MainActor.assumeIsolated { Linking.ready }
    ok(
      Set(r.map(\.id)).count == r.count && Set(r.map(\.url)).count == r.count
        && r.allSatisfy { $0.url.hasPrefix("https://") && !$0.about.isEmpty && !$0.name.contains("|") }, "the ready services: \(r.count)")
    let k = Link(id: "notion", name: "Notion", kind: .mcp, url: "https://mcp.notion.com/mcp")
    var off = k
    off.on = false
    ok(
      ToolsPage.say(k, .ready, 1) == "כלי אחד" && ToolsPage.say(k, .ready, 12) == "12 כלים"
        && ToolsPage.say(off, .trouble(LinkTrouble(.key)), 3) == "כבוי"
        && ToolsPage.say(k, .trouble(LinkTrouble(.offline)), 3) == LinkTrouble(.offline).said, "a line for every state")
    ok(ToolsCard.note([k], stuck: 0) == "כלי אחד" && ToolsCard.note([k, off], stuck: 1) == "אחד לא עובד כרגע", "and one for them all")
  }
}
