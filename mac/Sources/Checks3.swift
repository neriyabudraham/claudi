// Checks, third part: what is done without Claude, and what they know about their world.
import AppKit

extension Checks {
  static func ways(_ ok: (Bool, String) -> Void) {
    Quick.scan()
    let name = { (s: String, q: Bool) in Quick.match(s, quiet: q)?.name ?? "-" }
    for s in [
      "תשתוק", "היי קלודי, תשתוק בבקשה.", "קלודי תשתוק", "אל תדבר", "תפסיק לדבר", "רק תתמלל לי", "בלי קול", "תכבה את הקול", "די לדבר", "תענה רק בכתב",
      "שקט",
    ] { ok(name(s, false).hasPrefix("his voice is off"), "voice off: \(s) → \(name(s, false))") }
    for s in [
      "אני לא שומע אותך", "לא שומע אותך", "קלודי, אני לא שומע אותך!", "תחזיר את הקול", "תדבר איתי", "למה אתה לא מדבר", "תחזור לדבר", "איפה הקול שלך",
      "אני רוצה לשמוע אותך",
    ] { ok(name(s, true).hasPrefix("his voice is on") && name(s, false).hasPrefix("his voice is on"), "voice on: \(s) → \(name(s, true))") }
    ok(name("שקט", true) == "-", "quiet when already quiet is a stop, not a voice command")
    for s in [
      "תגיד לאמא שאני לא שומע אותה", "תדבר עם מיכל על הפגישה", "אני לא שומע את ההקלטה בוואטסאפ", "תשתוק לי את הקבוצה של הגן",
      "תפתח וואטסאפ ותכתוב למיכל", "תפתח את הקובץ של הדוח", "תסגור את הטאב של פייסבוק ותפתח חדש", "תגלול עד המחירים", "מה השעה בניו יורק",
      "תמחק את זה", "תשלח", "תחזור אליי עם תשובה", "תפתח לקוח חדש", "כן", "לא", "תוסיף טאב חדש להגדרות באתר",
    ] { for q in [true, false] { ok(name(s, q) == "-", "for Claude: \(s) → \(name(s, q))") } }
    let there = { (id: String) in NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil }
    let maybe = [("תפתח כרום", "com.google.Chrome"), ("קלודי תפתח את וואטסאפ", "net.whatsapp.WhatsApp")].filter { there($0.1) }.map {
      ($0.0, "opened")
    }
    for (s, w) in maybe + [("תפתח ספארי", "opened"), ("קלודי תפתח את הפתקים", "opened"), ("מה השעה", ""), ("תגלול למטה", ""), ("תגביר", "")] {
      let n = name(s, true)
      ok(n != "-" && (w.isEmpty || n.contains(w)), "instant: \(s) → \(n)")
    }
    for s in [
      "תעדכן את עצמך", "קלודי, תתעדכן", "תעדכן גרסה", "תעדכן לי את קלודי", "תשדרג את עצמך", "תתקין את העדכון", "תעדכן את הגרסה", "update yourself",
    ] { ok(name(s, true) == "updating himself", "updates himself: \(s) → \(name(s, true))") }
    for s in ["יש עדכון?", "יש לך גרסה חדשה?", "תבדוק אם יש עדכון", "תבדוק עדכונים", "אתה מעודכן?"] {
      ok(name(s, true) == "looked for a newer version of himself", "looks for a version: \(s) → \(name(s, true))")
    }
    for s in ["איזו גרסה אתה?", "מה הגרסה שלך", "איזה גרסה יש לך"] {
      ok(name(s, true) == "told his version", "tells his version: \(s) → \(name(s, true))")
    }
    for s in [
      "תעדכן את הלקוח שהכול מוכן", "תעדכן את המחיר באתר", "יש עדכון ממיכל?", "תעדכן אותי מה קורה", "תעדכן את הגרסה של האתר", "יש גרסה חדשה של כרום?",
    ] { ok(name(s, true) == "-", "not about himself: \(s) → \(name(s, true))") }
    for s in ["תפתח גישה מלאה לכונן", "גישה מלאה לכונן", "איך נותנים לך גישה מלאה לכונן?"] {
      ok(name(s, true) == "opened the list of full disk access", "the disk: \(s) → \(name(s, true))")
    }
    ok(name("תן ליוסי גישה מלאה לכונן המשותף", true) == "-", "somebody else's disk is not this")
    // the mouse: the choice, by saying it
    for s in [
      "תשתמש בעכבר", "תשתמש אתה בעכבר", "קלודי, תשתמש בעצמך בעכבר", "היי קלודי תשתמש בעכבר בעצמך", "תעבוד עם העכבר", "תשתלט על העכבר",
      "אני רוצה שתשתמש בעכבר", "תעשה הכל עם העכבר", "מעכשיו תעבוד עם העכבר והמקלדת", "use the mouse", "Please use the mouse yourself.",
    ] { ok(name(s, true) == "set the mouse to show", "the mouse, always: \(s) → \(name(s, true))") }
    for s in [
      "אל תיגע בעכבר", "אל תיגע לי בעכבר שלי", "אל תזיז את העכבר", "לא תזיז את העכבר", "אל תשתמש בעכבר", "תעבוד בלי העכבר", "תעבוד בלי עכבר",
      "בלי העכבר בבקשה", "תפסיק להזיז את העכבר", "תפסיק להזיז לי את העכבר", "תעזוב את העכבר", "תעבוד בלי להזיז את העכבר", "don't move the mouse",
      "do not use my mouse", "work without the mouse",
    ] { ok(name(s, true) == "set the mouse to never", "the mouse, never: \(s) → \(name(s, true))") }
    for s in ["תשתמש בעכבר רק כשצריך", "תשתמש בעכבר כשאין ברירה", "תעבוד עם העכבר לפי הצורך", "עכבר רק כשצריך", "use the mouse only when needed"] {
      ok(name(s, true) == "set the mouse to smart", "the mouse, when needed: \(s) → \(name(s, true))")
    }
    for s in [
      "אתה יכול להשתמש בעכבר", "אתה יכול להשתמש בעכבר?", "תשתמש בעכבר?", "תזיז את העכבר ימינה", "תעבוד ברקע", "תשתמש בעכבר ותפתח את כרום",
      "תקנה לי עכבר", "תחפש עכבר בלי חוט", "תשלח לדנה שתשתמש בעכבר",
    ] { ok(!name(s, true).contains("mouse"), "not a setting of the mouse: \(s) → \(name(s, true))") }
    ok(name("תזיז את העכבר", true) == "moved the mouse to show it works", "the demonstration by asking")
    let chosen = Pointer.now
    defer { Config.shared.pointer = chosen }
    for p in Pointer.allCases {
      Config.shared.pointer = p
      ok(
        Prompt.system.contains(p.rule) && Pointer.allCases.filter { Prompt.system.contains($0.rule) }.count == 1
          && UserDefaults.standard.string(forKey: "pointer") == p.rawValue, "Claude is told, and it is kept: \(p.rawValue)")
    }
    ok(
      Pointer.show.hides("click", front: true, lane: "main") && !Pointer.show.hides("read", front: true, lane: "main")
        && !Pointer.show.hides("click", front: false, lane: "main") && !Pointer.show.hides("click", front: true, lane: "2")
        && !Pointer.smart.hides("click", front: true, lane: "main"), "in front of them: only the steps on the page they look at")
    Config.shared.pointer = chosen
    ok(
      Hands.barred("ls: /x: Operation not permitted") && !Hands.barred("ls: /x: No such file or directory"),
      "a closed folder is told apart from a missing one")
    ok(Perms.reach(["/no/such/place", "/etc/hosts"]) && !Perms.reach(["/no/such/place"]), "the look at the disk skips what is not there")
    let t0 = Date()
    for _ in 0..<200 { _ = Quick.match("תבדוק בבקשה מה קורה עם ההזמנות של אתמול ותגיד לי", quiet: true) }
    let ms = Date().timeIntervalSince(t0) * 5
    ok(ms < 8, "matching a sentence takes \(String(format: "%.2f", ms)) ms")
    // their world
    let y = Know.parse("- בוטומט (הבוטים, flow botomat) https://botomat.co.il — WhatsApp bots")
    ok(
      y?.name == "בוטומט" && y?.url == "https://botomat.co.il" && y?.about == "WhatsApp bots" && y?.aliases.contains("הבוטים") == true,
      "a system line is understood")
    ok(Know.parse("  indented https://x.co") == nil && Know.parse("# title") == nil, "other lines are not systems")
    ok(
      Know.clean("https://a.co/x?token=abc") == "https://a.co/x" && Know.clean("https://a.co/x?page=2") == "https://a.co/x?page=2",
      "addresses lose their secrets")
    ok(Know.systems.isEmpty || Know.systems.allSatisfy { $0.url.hasPrefix("http") && !$0.name.isEmpty }, "systems: \(Know.systems.count)")
    ok(Prompt.system.count < 29_000 && Prompt.worker(1).count < 24_000, "prompt sizes \(Prompt.system.count), \(Prompt.worker(1).count)")
  }
}
