// LinksView: the page where services are connected. One press for the known ones, one field for everything else, and a look at what other programs on this Mac already use.
import Combine
import SwiftUI

final class Toolbox: ObservableObject {
  static let now = Toolbox()
  @Published var beat = 0
  let go = PassthroughSubject<Page, Never>()
}  // main thread

struct ToolsCard: View {
  @Binding var page: Page
  @ObservedObject var box = Toolbox.now
  static func note(_ all: [Link], stuck: Int) -> String {
    stuck == 1 ? "אחד לא עובד כרגע" : stuck > 1 ? "\(stuck) לא עובדים כרגע" : count(all.filter(\.on).count, "כלי אחד", "מחוברים")
  }
  static var stuck: Int {
    Links.shared.all.filter { k in
      if k.on, case .trouble = Links.shared.state(k.id) { return true }
      return false
    }.count
  }
  var body: some View {
    Card(title: "הכלים שלך") {
      Hint("יומן, משימות ושירותים שקלודי עובד איתם ישירות ברקע, בלי לפתוח מסך ובלי לתפוס את העכבר.")
      Way(title: "חיבור כלים", note: Self.note(Links.shared.all, stuck: Self.stuck)) { page = .tools }
    }
  }
}

@MainActor final class Linking: ObservableObject {
  struct Ready: Identifiable { let id: String, name: String, about: String, url: String }
  /// Services that were seen to accept a new app with one press (dynamic registration), and ours.
  static let ready = [
    Ready(id: "botomat", name: "בוטומט", about: "וואטסאפ, אנשי קשר ובוטים", url: "https://botomat.co.il/mcp"),
    Ready(id: "hebdate", name: "תאריך עברי", about: "חגים, פרשה וזמני היום. בלי הרשמה", url: "https://date.botomat.co.il/mcp"),
    Ready(id: "monday", name: "monday", about: "לוחות ומשימות", url: "https://mcp.monday.com/mcp"),
    Ready(id: "notion", name: "Notion", about: "דפים ומאגרים", url: "https://mcp.notion.com/mcp"),
    Ready(id: "clickup", name: "ClickUp", about: "משימות ופרויקטים", url: "https://mcp.clickup.com/mcp"),
    Ready(id: "todoist", name: "Todoist", about: "רשימת משימות", url: "https://ai.todoist.net/mcp"),
    Ready(id: "airtable", name: "Airtable", about: "טבלאות", url: "https://mcp.airtable.com/mcp"),
    Ready(id: "canva", name: "Canva", about: "עיצובים", url: "https://mcp.canva.com/mcp"),
    Ready(id: "wix", name: "Wix", about: "ניהול אתרים", url: "https://mcp.wix.com/mcp"),
    Ready(id: "stripe", name: "Stripe", about: "תשלומים ולקוחות", url: "https://mcp.stripe.com"),
    Ready(id: "atlassian", name: "Jira ו-Confluence", about: "משימות ומסמכים של Atlassian", url: "https://mcp.atlassian.com/v1/mcp"),
    Ready(id: "linear", name: "Linear", about: "משימות לצוותי פיתוח", url: "https://mcp.linear.app/mcp"),
    Ready(id: "sentry", name: "Sentry", about: "תקלות באתרים ובאפליקציות", url: "https://mcp.sentry.dev/mcp"),
    Ready(id: "vercel", name: "Vercel", about: "אתרים והעלאות", url: "https://mcp.vercel.com"),
    Ready(id: "supabase", name: "Supabase", about: "בסיסי נתונים", url: "https://mcp.supabase.com/mcp"),
  ]
  @Published var text = ""
  @Published var key = ""
  @Published var busy = ""  // what is being connected right now
  @Published var word: String?  // what came of it
  @Published var draft: Links.Draft?  // a program that would run here: shown whole before it does
  @Published var wants: Link?  // waits for its key
  @Published var here: [Links.Draft]?
  @Published var refused: String?  // of the Mac itself
  private var job: Task<Void, Never>?
  private var hub: Links { Links.shared }

  func look() {
    word = nil
    wants = nil
    draft = nil
    let found = Links.drafts(text)
    if found.count > 1 {
      here = found
    } else if let d = found.first {
      take(d)
    } else {
      word = "לא הצלחתי להבין את זה. מדביקים כתובת שמתחילה ב-https, או את הקטע שהשירות נותן להעתקה."
    }
  }
  func take(_ d: Links.Draft) {
    word = nil
    wants = nil
    if d.link.kind == .local {
      let k = d.link
      draft = Links.Draft(link: Link(id: hub.id(k.name), name: k.name, kind: .local, command: k.command), secret: d.secret)
      return
    }  // a name of its own, so that a second program does not take its place
    let k = d.link
    reach(
      k.url, name: "", key: k.auth == .bearer ? "Bearer " + d.secret : k.auth == .header ? d.secret : "", field: k.auth == .header ? k.field : nil)
  }
  func reach(_ url: String, name: String, key: String = "", field: String? = nil) {
    let shown = name.isEmpty ? URLComponents(string: url)?.host ?? "השירות" : name
    begin(shown)
    job = Task {
      do {
        let f = try await hub.probe(url, key: key, name: name, field: field)
        guard !Task.isCancelled else { return }
        switch f.need {
        case .nothing: finish(f.link, hub.add(f.link, secret: f.secret, tools: f.known))
        case .key:
          busy = ""
          wants = f.link
          self.key = ""
        case .signIn: await enter(f.link, fresh: true)
        }
      } catch { failed(shown, error) }
    }
  }
  private func begin(_ n: String) {
    job?.cancel()
    hub.giveUp()
    busy = n
    word = nil
    refused = nil
  }
  private func finish(_ k: Link, _ kept: Bool) {
    busy = ""
    key = ""
    guard kept else {
      word = LinkTrouble(.locked).said
      return
    }
    text = ""
    draft = nil
    wants = nil
    here?.removeAll { $0.link.url == k.url && $0.link.command == k.command }
    let n = hub.tools(k.id).count
    word = "\u{2068}\(k.name)\u{2069} מחובר" + (n == 0 ? "." : n == 1 ? ", עם כלי אחד." : ", עם \(n) כלים.")
  }
  private func failed(_ n: String, _ e: Error) {
    busy = ""
    let t = e as? LinkTrouble
    if Task.isCancelled || e is CancellationError { return }
    word = "החיבור של \u{2068}\(n)\u{2069} לא הצליח: " + (t ?? LinkTrouble(.offline)).said + "."
  }
  /// The sign-in goes on in the browser. A service that never got through is not left in the list.
  private func enter(_ k: Link, fresh: Bool) async {
    if fresh { hub.add(k) }
    do {
      try await hub.signIn(k)
      let s = await hub.refresh(k.id)
      if case .trouble(let t) = s { throw t }
      finish(k, true)
      App.shared?.open(page: .tools)
    } catch {
      if fresh { hub.drop(k.id) }
      failed(k.name, error)
    }
  }
  func again(_ k: Link) {
    if case .trouble(let t) = hub.state(k.id), t.code == .key {
      if k.auth != .oauth {
        word = nil
        wants = k
        key = ""
        return
      }
      begin(k.name)
      job = Task { await enter(k, fresh: false) }
      return
    }
    begin(k.name)
    job = Task {
      let s = await hub.refresh(k.id)
      if case .trouble(let t) = s { failed(k.name, t) } else { finish(k, true) }
    }
  }
  func unlock() {
    guard let k = wants else { return }
    let t = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return }
    guard hub.link(k.id) != nil else {
      reach(k.kind == .api && !k.note.isEmpty ? k.note : k.url, name: k.name, key: t)
      return
    }
    begin(k.name)
    job = Task {
      guard hub.add(k, secret: Links.keyed(t).secret) else {
        finish(k, false)
        return
      }
      let s = await hub.refresh(k.id)
      if case .trouble(let t) = s { failed(k.name, t) } else { finish(k, true) }
    }
  }
  func start() {  // they have seen the command and want it
    guard let d = draft else { return }
    begin(d.link.name)
    job = Task {
      guard hub.add(d.link, secret: d.secret) else {
        finish(d.link, false)
        return
      }
      let s = await hub.refresh(d.link.id)
      if case .trouble(let t) = s {
        hub.drop(d.link.id)
        failed(d.link.name, t)
      } else {
        finish(d.link, true)
      }
    }
  }
  func stop() {
    job?.cancel()
    hub.giveUp()
    busy = ""
  }
  func search() {
    word = nil
    Task {
      let all = await Task.detached { Links.scan() }.value.map { $0.draft }
      let mine = hub.all
      here = all.filter { d in !mine.contains { $0.url == d.link.url && $0.command == d.link.command } }
    }
  }
  func mac(_ id: String, _ on: Bool) {
    refused = nil
    if !on {
      hub.turn(id, on: false)
      return
    }
    Task {
      guard await MacLinks.shared.ask(id) else {
        refused = id
        return
      }
      if hub.link(id) == nil { hub.add(MacLinks.link(id)) } else { hub.turn(id, on: true) }
    }
  }
}

struct ToolsPage: View {
  @ObservedObject var box = Toolbox.now
  @StateObject private var m = Linking()
  @State private var gone: String?
  private var hub: Links { Links.shared }
  private var mine: [Link] { hub.all.filter { $0.kind != .mac } }
  var body: some View {
    Hint("קלודי עובד עם מה שמחובר כאן ישירות וברקע. המפתחות נשמרים בצרור המפתחות של המק הזה. קלוד לא רואה אותם, והם לא עוברים לחשבון.")
    status
    if !mine.isEmpty { Card(title: "מחוברים") { ForEach(mine) { row($0) } } }
    Card(title: "של המק") { ForEach(MacLinks.ids, id: \.self) { own($0) } }
    Card(title: "חיבור בלחיצה") { ForEach(Linking.ready.filter { r in !mine.contains { $0.url == r.url } }) { offer($0) } }
    Card(title: "כל שירות אחר") { field }
    Card(title: "כבר מחובר לתוכנה אחרת במק") { search }
  }

  @ViewBuilder private var status: some View {
    if !m.busy.isEmpty {
      HStack(spacing: 10) {
        ProgressView().controlSize(.small)
        Text(verbatim: "מחבר את \u{2068}\(m.busy)\u{2069}. אם נפתח דפדפן, ממשיכים בו.")
        Spacer()
        Button("ביטול") { m.stop() }
      }.padding(12).slab()
    }
    if let w = m.word {
      Text(verbatim: w).fixedSize(horizontal: false, vertical: true).padding(12).frame(maxWidth: .infinity, alignment: .leading).slab()
    }
    if let k = m.wants { secret(k) }
    if let d = m.draft { program(d) }
  }
  private func secret(_ k: Link) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      Text(verbatim: "\u{2068}\(k.name)\u{2069} מבקש מפתח גישה").font(.headline)
      Hint("יוצרים אותו בדרך כלל באתר של השירות, בהגדרות, תחת API.")
      SecureField("מפתח", text: $m.key).textFieldStyle(.roundedBorder).environment(\.layoutDirection, .leftToRight).onSubmit { m.unlock() }
      HStack {
        Button("חיבור") { m.unlock() }.buttonStyle(.borderedProminent).tint(Color.coral).disabled(m.key.isEmpty || !m.busy.isEmpty)
        Button("ביטול") {
          m.wants = nil
          m.key = ""
        }
      }
    }.padding(12).slab()
  }
  private func program(_ d: Links.Draft) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      Text(verbatim: "\u{2068}\(d.link.name)\u{2069} הוא תוכנה שתרוץ במק הזה").font(.headline)
      Text(verbatim: d.link.command.joined(separator: " ")).font(.callout.monospaced()).textSelection(.enabled).environment(
        \.layoutDirection, .leftToRight
      ).fixedSize(horizontal: false, vertical: true)
      Hint("יש לה גישה לקבצים שלך. מחברים רק תוכנה ממקור שסומכים עליו.")
      HStack {
        Button("הפעלה וחיבור") { m.start() }.buttonStyle(.borderedProminent).tint(Color.coral).disabled(!m.busy.isEmpty)
        Button("ביטול") { m.draft = nil }
      }
    }.padding(12).slab()
  }

  static func say(_ k: Link, _ s: Links.State, _ n: Int) -> String {
    if !k.on { return "כבוי" }
    if case .trouble(let t) = s { return t.said }
    if s == .checking { return "בודק…" }
    return n == 0 ? (s == .ready ? "מחובר" : "עוד לא נבדק") : n == 1 ? "כלי אחד" : "\(n) כלים"
  }
  private func row(_ k: Link) -> some View {
    let s = hub.state(k.id)
    var bad = false
    if case .trouble = s { bad = k.on }
    return VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: k.name)
          Text(verbatim: Self.say(k, s, hub.tools(k.id).count)).font(.callout).foregroundStyle(bad ? Color.coral : .secondary).fixedSize(
            horizontal: false, vertical: true)
        }
        Spacer()
        if bad { Button("חיבור מחדש") { m.again(k) }.disabled(!m.busy.isEmpty) }
        Toggle(isOn: Binding(get: { k.on }, set: { hub.turn(k.id, on: $0) })) { Text(verbatim: k.name) }.labelsHidden().toggleStyle(.switch)
          .controlSize(.small)
        Icon("הסרה", "trash") { gone = k.id }
      }
      if gone == k.id {
        Sure(
          ask: "להסיר את \u{2068}\(k.name)\u{2069}? המפתח שלו יימחק מהמק הזה.", yes: "להסיר",
          go: {
            gone = nil
            hub.drop(k.id)
          }, no: { gone = nil })
      }
    }
  }
  private func own(_ id: String) -> some View {
    let k = MacLinks.link(id)
    let on = hub.link(id)?.on == true
    let shut = m.refused == id || on && !MacLinks.allowed(id)
    return VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 10) {
        Text(verbatim: k.name).accessibilityHidden(true)
        Spacer()
        Toggle(isOn: Binding(get: { on }, set: { m.mac(id, $0) })) { Text(verbatim: k.name) }.labelsHidden().toggleStyle(.switch).controlSize(.small)
      }
      if shut {
        HStack(alignment: .firstTextBaseline) {
          Hint("המק עוד לא מרשה. ברשימה שנפתחת מדליקים את \(Place.name).")
          Spacer()
          Button("פתיחת ההגדרה") { Perms.pane(MacLinks.pane(id)) }
        }
      }
    }
  }
  private func offer(_ r: Linking.Ready) -> some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: r.name)
        Hint(r.about)
      }
      Spacer()
      Button("חיבור") { m.reach(r.url, name: r.name) }.disabled(!m.busy.isEmpty).accessibilityLabel(Text(verbatim: "חיבור \(r.name)"))
    }
  }
  @ViewBuilder private var field: some View {
    Hint("מדביקים כתובת, או את הקטע שהשירות נותן להעתקה. קלודי בודק לבד מה זה ואיך מתחברים.")
    TextField("https://", text: $m.text, axis: .vertical).lineLimit(1...5).textFieldStyle(.roundedBorder).environment(\.layoutDirection, .leftToRight)
      .accessibilityLabel("כתובת או קטע להדבקה").onSubmit { m.look() }
    Button("בדיקה וחיבור") { m.look() }.disabled(m.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !m.busy.isEmpty)
  }
  @ViewBuilder private var search: some View {
    Hint("קלודי יכול לחפש חיבורים שהוגדרו ב-Claude Code, ב-Claude, ב-Cursor ובתוכנות דומות, ולהציע אותם. מחובר רק מה שבוחרים.")
    if let all = m.here {
      if all.isEmpty { Text("לא נמצא חיבור חדש.") }
      ForEach(Array(all.enumerated()), id: \.offset) { _, d in
        HStack(spacing: 10) {
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: d.link.name)
            Text(verbatim: d.link.url.isEmpty ? d.link.command.first ?? "" : URLComponents(string: d.link.url)?.host ?? "").font(.callout)
              .foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer()
          Button("חיבור") { m.take(d) }.disabled(!m.busy.isEmpty)
        }
      }
    } else {
      Button("חיפוש במק הזה") { m.search() }
    }
  }
}
