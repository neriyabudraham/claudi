// Walks through the app the way a person does, against the small server in server.mjs:
//
//   node Tests/server.mjs &
//   xcodebuild test -project Claudi.xcodeproj -scheme Claudi -destination 'platform=iOS Simulator,name=<an iPhone>'
//
// Two settings travel in the environment (xcodebuild passes on what starts with TEST_RUNNER_):
//   TEST_RUNNER_CLAUDI_TEST_SERVER    where server.mjs listens, http://localhost:7998 when nothing is said
//   TEST_RUNNER_CLAUDI_TEST_PICTURES  a folder of the computer; every screen is saved there
import XCTest

final class Walk: XCTestCase {
  private static let environment = ProcessInfo.processInfo.environment
  private let server = Walk.environment["CLAUDI_TEST_SERVER"] ?? "http://localhost:7998"
  private let pictures = Walk.environment["CLAUDI_TEST_PICTURES"].map { URL(fileURLWithPath: $0) }
  private var app: XCUIApplication!
  private var count = 0

  override func setUp() { continueAfterFailure = false }

  // MARK: the whole way, from the first opening to the disconnecting

  @MainActor func testTheWholeWay() async throws {
    let code = try await ask("reset")["code"] as? String ?? ""
    XCTAssertFalse(code.isEmpty, "the test server gave no invite")

    // The first opening, and a link from another device.
    start(fresh: true)
    see("היי, אני קלודי")
    see("התחברות", .button)
    picture("first")
    open("claudi://join?code=\(code)")
    see("לחבר את האייפון הזה?")
    picture("join")
    tap("לחבר ולהתחיל")

    // The microphone: "no", because the computer that runs this has none.
    see("עכשיו האוזניים")
    picture("microphone")
    tap("המשך")
    answer(alerts: 2)
    see("שאתעורר כשאומרים היי קלודי")
    picture("teach")
    tap("המשך")

    // Something to remember, and an instruction. Both in writing.
    tap("לכתוב במקום לדבר")
    write("תזכור שהגן נסגר בארבע", in: "כתיבה לקלודי")
    tap("שליחה")
    see("אני זוכר")
    picture("kept")
    try await check("the note is on the server") { ($0["notes"] as? [[String: Any]])?.count == 1 }
    write("מעכשיו לענות באנגלית", in: "כתיבה לקלודי")
    tap("שליחה")
    see("הנחיה חדשה")
    tap("ביטול", exact: true)
    see("בוטל")
    picture("undone")
    try await check("the instruction was taken back") { ($0["rules"] as? [Any])?.isEmpty == true }

    // Closing and opening again: still connected, and the memory is there.
    app.terminate()
    start()
    tap("הגדרות")
    see("זיכרון", .button)
    picture("settings")
    tap("זיכרון")
    see("הגן נסגר בארבע")
    picture("memory")
    back()

    // Instructions: a new one, a correction, a deletion that is taken back.
    tap("הנחיות")
    write("לענות בקצרה", in: "הנחיה חדשה")
    tap("הוספה", exact: true)
    tap("לענות בקצרה")
    write(" ובעברית", in: "תיקון ההנחיה")
    picture("correcting")
    tap("שמירה", exact: true)
    see("לענות בקצרה ובעברית", .button)
    tap("מחיקה: לענות בקצרה ובעברית")
    see("נמחק.")
    picture("deleted")
    tap("להחזיר", exact: true)
    see("לענות בקצרה ובעברית", .button)
    try await check("one instruction, corrected") {
      ($0["rules"] as? [[String: Any]])?.compactMap { $0["text"] as? String } == ["לענות בקצרה ובעברית"]
    }
    back()

    // One more device, through a link.
    tap("מכשירים והוספת מכשיר")
    see("המכשיר הזה")
    tap("הוספת מכשיר")
    tap("יצירת קישור")
    unlock()
    see("קוד לסריקה במכשיר החדש")
    picture("code")
    let waiting = (try await state()["invites"] as? [String: [String: Any]] ?? [:]).first { $0.value["done"] == nil }?.key ?? ""
    let second = try await ask("join", ["code": waiting, "kind": "ios", "name": "אייפון שני"])["key"] as? String ?? ""
    XCTAssertFalse(second.isEmpty, "the second device did not get in")
    see("המכשיר נוסף")
    picture("added")
    tap("סיום", exact: true)
    see("אייפון שני")
    picture("devices")
    back()
    tap("סגירה", exact: true)

    // What was asked on the other device is in the history here, and can be deleted from here.
    _ = try await ask("turn", ["id": "second-0001", "asked": "מה מזג האוויר מחר", "answer": "מחר שמש, 18 מעלות."], key: second)
    tap("מה ביקשתי עד עכשיו")
    let row = holding("מה מזג האוויר מחר")
    XCTAssert(row.waitForExistence(timeout: 20), "the question of the other device is missing")
    XCTAssert(holding("אייפון שני").exists, "the name of the other device is missing")
    picture("history")
    row.press(forDuration: 1.3)
    tap("מחיקה", exact: true)
    try await check("deleted everywhere") { ($0["gone"] as? [Any])?.isEmpty == false }
    XCTAssert(row.waitForNonExistence(timeout: 10), "a deleted question is still shown")
    tap("סגירה", exact: true)

    // Removing the other device, and then this one.
    tap("הגדרות")
    tap("מכשירים והוספת מכשיר")
    tap("אייפון שני")
    see("ניתוק המכשיר", .button)
    picture("device")
    tap("ניתוק המכשיר")
    tap("ניתוק", exact: true)
    XCTAssert(thing("אייפון שני").waitForNonExistence(timeout: 20), "a removed device is still shown")
    back()
    tap("ניתוק האייפון הזה")
    picture("leaving")
    tap("ניתוק", exact: true)
    see("התחברות", .button)
    picture("last")
    try await check("no device is left") { ($0["keys"] as? [String: Any])?.isEmpty == true }
  }

  // MARK: every page with made-up lines, and what the accessibility inspector says about it

  @MainActor func testEveryPage() throws {
    try each([
      "rules", "rules-empty", "guest-rules", "notes", "notes-empty", "devices", "guest-devices", "device", "add", "other", "code", "joined", "over",
      "history", "join", "settings",
    ])
  }

  /// The same with the largest letters but two.
  @MainActor func testBigLetters() throws {
    try each(["rules", "notes", "devices", "device", "other", "code", "history", "join", "settings"], size: "UICTContentSizeCategoryAccessibilityXL")
  }

  @MainActor func testMoments() async throws {
    // A real key of the test server: one it does not know signs the app out, as it should.
    let code = try await ask("reset")["code"] as? String ?? ""
    let key = try await ask("join", ["code": code, "kind": "ios", "name": "Pictures"])["key"] as? String ?? ""
    XCTAssertFalse(key.isEmpty, "the test server gave no key")
    start(key: key)
    if holding("עכשיו האוזניים").waitForExistence(timeout: 8) {
      tap("המשך")
      answer(alerts: 2)
    }
    for name in ["listen", "think", "short", "events", "timer", "message", "mac", "table", "trouble", "typing", "kept"] {
      start(["-taught", "-demo", name], key: key)
      pause(2.4)
      picture("moment-" + name)
      try inspect("moment-" + name)
    }
  }

  @MainActor private func each(_ pages: [String], size: String? = nil) throws {
    for page in pages {
      start(["-page", page] + (size.map { ["-UIPreferredContentSizeCategoryName", $0] } ?? []))
      pause(1.6)
      picture((size == nil ? "page-" : "big-") + page)
      try inspect((size == nil ? "" : "big ") + page)
    }
  }

  /// Writes the findings to a file instead of failing: some of them are matters of taste, and a person has to look.
  @MainActor private func inspect(_ name: String) throws {
    var found = [String]()
    // The inspector gives up when the simulator is slow: once more, and then it is written down as not inspected.
    for attempt in 1...2 {
      found = []
      do {
        try app.performAccessibilityAudit(for: .all) { issue in
          let label = issue.element?.label.prefix(60) ?? ""
          found.append("\(name) | \(issue.compactDescription) | \(label)")
          return true
        }
        break
      } catch where (error as NSError).code == -56 {
        if attempt == 2 { found.append("\(name) | NOT INSPECTED, out of time") }
      }
    }
    guard let pictures else { return }
    let file = pictures.appendingPathComponent("inspector.txt")
    let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    try (old + (found.isEmpty ? ["\(name) | nothing"] : found).joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
  }

  // MARK: hands and eyes

  @MainActor private func start(fresh: Bool = false, _ more: [String] = [], key: String? = nil) {
    app = XCUIApplication()
    if let key { app.launchEnvironment["CLAUDI_KEY"] = key }
    app.launchArguments =
      ["-mute", "-still", "-speaks", "off", "-base", server, "-AppleLanguages", "(he)", "-AppleLocale", "he_IL"] + (fresh ? ["-fresh"] : []) + more
    app.launch()
  }

  @MainActor private func thing(_ words: String, _ kind: XCUIElement.ElementType = .any, exact: Bool = false) -> XCUIElement {
    app.descendants(matching: kind).matching(NSPredicate(format: exact ? "label == %@" : "label BEGINSWITH %@", words)).firstMatch
  }

  @MainActor private func holding(_ words: String, _ kind: XCUIElement.ElementType = .any) -> XCUIElement {
    let frames = [XCUIElement.ElementType.application.rawValue, XCUIElement.ElementType.window.rawValue]
    return app.descendants(matching: kind).matching(NSPredicate(format: "label CONTAINS %@ AND NOT (elementType IN %@)", words, frames)).firstMatch
  }

  @MainActor private func see(_ words: String, _ kind: XCUIElement.ElementType = .any, file: StaticString = #filePath, line: UInt = #line) {
    if holding(words, kind).waitForExistence(timeout: 25) { return }
    miss(words, file, line)
  }

  @MainActor private func tap(_ words: String, exact: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
    let button = thing(words, .button, exact: exact)
    guard button.waitForExistence(timeout: 25) else { return miss(words, file, line) }
    for _ in 0..<6 where !button.isHittable { app.swipeUp(velocity: .slow) }
    button.tap()
  }

  @MainActor private func write(_ words: String, in name: String, file: StaticString = #filePath, line: UInt = #line) {
    let kinds = [XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue]
    let field = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND elementType IN %@", name, kinds)).firstMatch
    guard field.waitForExistence(timeout: 25) else { return miss(name, file, line) }
    field.tap()
    field.typeText(words)
  }

  @MainActor private func back() {
    let named = app.navigationBars.buttons["BackButton"]
    if named.waitForExistence(timeout: 3) { named.tap() } else { app.navigationBars.buttons.element(boundBy: 0).tap() }
  }

  /// A link that is opened outside of the app. The iPhone may ask whether to open it.
  @MainActor private func open(_ link: String) {
    guard let url = URL(string: link) else { return XCTFail("not a link: " + link) }
    XCUIDevice.shared.system.open(url)
    let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
    if alert.waitForExistence(timeout: 5) { alert.buttons.element(boundBy: alert.buttons.count - 1).tap() }
  }

  /// The iPhone asks for its owner's code before a device is added. A simulator takes any code.
  /// Just after it was started a simulator can fail to ask at all: then the app has to say so, and a second press asks again.
  @MainActor private func unlock(file: StaticString = #filePath, line: UInt = #line) {
    let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let field = system.secureTextFields.firstMatch
    let sorry = app.staticTexts["האייפון לא הצליח לבקש את הקוד שלו. אפשר לנסות שוב."]
    for _ in 0..<4 {
      let end = Date().addingTimeInterval(40)
      while !field.exists, !sorry.exists, Date() < end { pause(0.5) }
      if field.exists { break }
      picture(sorry.exists ? "owner-not-asked" : "owner-not-asked-and-silent")
      pause(3)
      tap("יצירת קישור")
    }
    guard field.waitForExistence(timeout: 5) else { return miss("the question for the iPhone's code", file, line) }
    picture("owner")
    field.tap()
    field.typeText("1234\n")
    XCTAssert(field.waitForNonExistence(timeout: 15), "the iPhone still asks for its code", file: file, line: line)
  }

  /// The system's own questions, each answered with its first button: "Don't Allow".
  @MainActor private func answer(alerts: Int) {
    let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
    for i in 0..<alerts where alert.waitForExistence(timeout: i == 0 ? 15 : 3) {
      alert.buttons.element(boundBy: 0).tap()
      pause(0.8)
    }
  }

  @MainActor private func pause(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

  @MainActor private func picture(_ name: String) {
    guard let pictures else { return }
    count += 1
    pause(0.5)
    try? FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
    let file = pictures.appendingPathComponent(
      name.hasPrefix("page-") || name.hasPrefix("big-") || name.hasPrefix("moment-") ? name + ".png" : String(format: "way-%02d-%@.png", count, name))
    try? XCUIScreen.main.screenshot().pngRepresentation.write(to: file)
  }

  @MainActor private func miss(_ words: String, _ file: StaticString, _ line: UInt) {
    picture("missing")
    print(app.debugDescription)
    // Hidden characters in a name are written out, so a name that only looks right is seen in the log.
    let names = app.buttons.allElementsBoundByIndex.map {
      $0.label.unicodeScalars.map { $0.properties.generalCategory == .format ? "<\(String($0.value, radix: 16))>" : String($0) }.joined()
    }
    XCTFail("not on the screen: \(words). Buttons there: \(names.joined(separator: " | "))", file: file, line: line)
  }

  // MARK: the test server

  private func ask(_ door: String, _ body: [String: Any]? = [:], key: String? = nil) async throws -> [String: Any] {
    var link = URLComponents(string: server + "/test/" + door)!
    if let key { link.queryItems = [URLQueryItem(name: "key", value: key)] }
    var request = URLRequest(url: link.url!)
    if let body {
      request.httpMethod = "POST"
      request.setValue("application/json", forHTTPHeaderField: "content-type")
      request.httpBody = try JSONSerialization.data(withJSONObject: body)
    }
    let (data, _) = try await URLSession.shared.data(for: request)
    return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
  }

  private func state() async throws -> [String: Any] { try await ask("state", nil) }

  /// The app sends in the background, so the server gets a few seconds.
  private func check(_ what: String, file: StaticString = #filePath, line: UInt = #line, _ right: ([String: Any]) -> Bool) async throws {
    for _ in 0..<20 {
      if right(try await state()) { return }
      try await Task.sleep(nanoseconds: 500_000_000)
    }
    XCTFail(what, file: file, line: line)
  }
}
