// Local: a mind that runs on this computer. Finds Ollama, LM Studio or any server that speaks like them, chooses a model, and carries the conversation (LocalTalk.swift).
import AppKit
import SwiftUI

final class Local: ObservableObject {
  static let shared = Local(), waits = "המודל נטען…", app = "/Applications/Ollama.app"
  enum Stand: Equatable { case looking, none, empty, ready }
  struct Pull: Equatable { var name: String, part: Double? = nil, word: String? = nil }  // part: of the download; word: why it did not end well
  @Published var stand = Stand.looking
  @Published var servers: [LocalServer] = []
  @Published var picks: [LocalPick] = []
  @Published var pull: Pull?
  var still = false  // for pictures: nothing is really asked
  private var job: Task<Void, Never>?, turn = 0
  static var memory: UInt64 { ProcessInfo.processInfo.physicalMemory }
  static var installed: Bool { FileManager.default.fileExists(atPath: app) }
  var able: [LocalPick] { picks.filter { $0.model.tools } }
  var now: LocalPick? { LocalPick.choice(able, Config.shared.localModel, memory: Self.memory) }
  var ollama: LocalServer? { servers.first { $0.kind == .ollama } }

  /// Who is there and what they have.
  @MainActor func look() async {
    if still { return }
    turn += 1
    let me = turn
    let c = Config.shared
    let key = Config.secret("local")
    let all = await LocalServer.find(c.localURL, key: key)
    var got: [LocalPick] = []
    for s in all {
      do { got += try await s.models().map { LocalPick(server: s, model: $0) } } catch {
        log("local: \(s.kind.title) did not list its models: \(error)")
      }
    }
    guard me == turn else { return }  // a later look has already begun
    servers = all
    picks = got
    stand = all.isEmpty ? .none : able.isEmpty ? .empty : .ready
  }
  static func start() -> Bool {
    guard installed else { return false }
    _ = Cli.errand("/usr/bin/open", ["-g", app], 10)
    return true
  }

  /// Fetches a model through Ollama, which shows how far it got.
  @MainActor func fetch(_ a: LocalAdvice) {
    guard job == nil, let s = ollama else { return }
    if s.near,
      let free = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        .volumeAvailableCapacityForImportantUsage, Double(free) < (a.gb + 3) * 1e9
    {
      pull = Pull(name: a.name, word: "אין מספיק מקום פנוי בכונן. צריך בערך \(Int(a.gb + 3)) ג״ב.")
      return
    }
    pull = Pull(name: a.name)
    job = Task { @MainActor in
      defer { job = nil }
      do {
        var r = URLRequest(url: URL(string: s.base + "/api/pull")!)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !s.key.isEmpty { r.setValue("Bearer \(s.key)", forHTTPHeaderField: "Authorization") }
        r.httpBody = try JSONSerialization.data(withJSONObject: ["model": a.name, "stream": true])
        var fine = false
        var shown = Date.distantPast
        for try await l in LocalStream.lines(r) {
          guard let j = Loose.json(l) else { continue }
          if let e = j["error"] as? String { throw LocalFault(code: 500, text: e) }
          if j["status"] as? String == "success" { fine = true }
          if let t = (j["total"] as? NSNumber)?.doubleValue, t > 50_000_000, Date().timeIntervalSince(shown) > 0.4 {
            shown = Date()
            pull?.part = min(1, ((j["completed"] as? NSNumber)?.doubleValue ?? 0) / t)
          }
        }
        try Task.checkCancellation()
        guard fine else { throw LocalFault(code: 0, text: "") }
        pull = nil
        Config.shared.localModel = s.base + "|" + a.name
        await look()
        if Config.shared.brain == .local { Conductor.shared.connect() }
      } catch {
        if Task.isCancelled {
          pull = nil
          return
        }
        log("local: fetching \(a.name): \(error)")
        let t = (error as? LocalFault)?.text ?? ""
        pull = Pull(
          name: a.name,
          word: t.contains("newer version")
            ? "צריך לעדכן את Ollama כדי להוריד את המודל הזה."
            : t.contains("no space") ? "נגמר המקום בכונן באמצע ההורדה." : "ההורדה נעצרה באמצע. ניסיון נוסף ממשיך מאותו מקום.")
      }
    }
  }
  func quit() { job?.cancel() }
}

final class LocalBrain: Brain {  // everything here runs on the main thread
  private let ev: BrainEvents, seat: Seat
  private var talk: LocalTalk?, from = "", stale = false, waiting: [String] = [], extra: [String] = [], run: Task<Void, Never>?,
    load: Task<Void, Never>?, last = Date(), over = false
  init(_ ev: BrainEvents, _ seat: Seat = .main) {
    self.ev = ev
    self.seat = seat
  }
  func open() {
    if !seat.helper {
      Hands.shared.screen.whole = true
      Hands.shared.screen.forget(all: true)
    }
    ready()
  }
  func close() {
    over = true
    load?.cancel()
    run?.cancel()
  }
  func interrupt() {
    Act.drop(all: true, lane: seat.lane)
    run?.cancel()
    extra = []
    if !waiting.isEmpty {
      waiting = []
      ev.done()
    }
  }
  func say(_ t: String) {
    if run != nil {
      extra.append(t)
      return
    }
    waiting.append(t)
    if talk != nil, !stale { go() } else { ready() }
  }
  /// They have just called: a model that was let go in the meantime is brought back while they are still speaking.
  func near() {
    guard let talk, run == nil, load == nil, Date().timeIntervalSince(last) > 25 * 60 else { return }
    last = Date()
    load = Task { @MainActor in
      try? await talk.warm()
      load = nil
      if !waiting.isEmpty { go() }
    }
  }

  /// Finds the server and the model and has it loaded. A server that is not open yet is opened when it can be, and waited for.
  private func ready() {
    guard load == nil, !over else { return }
    load = Task { @MainActor in
      var n = 0
      var opened = false
      while !Task.isCancelled {
        do {
          await Local.shared.look()
          try Task.checkCancellation()
          let l = Local.shared
          guard let p = l.now else { throw LocalFault(code: l.servers.isEmpty ? 0 : LocalFault.none, text: "") }
          ev.state(Local.waits)
          let c = Config.shared
          let old = from == p.id ? talk?.lines ?? [] : []
          let t = LocalTalk(
            p.server, p.model, room: LocalServer.room(p.model, memory: Local.memory, kind: p.server.kind),
            system: seat.helper ? seat.system : Prompt.local,
            tools: LocalWords.tools(sees: p.model.sees, linked: !Links.shared.card().isEmpty, talks: !seat.helper),
            effort: seat.helper ? "low" : c.effort)
          let t0 = Date()
          t.lines = old
          try await t.warm()
          try Task.checkCancellation()
          log("local: \(p.model.name) on \(p.server.kind.title), room \(t.room), ready in \(Int(Date().timeIntervalSince(t0))) s")
          talk = t
          from = p.id
          stale = false
          last = Date()
          ev.state(nil)
          load = nil
          if !waiting.isEmpty { go() }
          return
        } catch {
          if Task.isCancelled || error is CancellationError { break }
          log("local: \(error)")
          let f = error as? LocalFault
          let gone = f?.code == 0
          if gone, !opened, Config.shared.localURL.isEmpty {
            opened = true
            if await Task.detached(operation: { Local.start() }).value {
              ev.state(Local.waits)
              try? await Task.sleep(for: .seconds(3))
              continue
            }
          }
          if gone, opened, n < 4, Local.installed {
            n += 1
            try? await Task.sleep(for: .seconds(2))
            continue
          }  // it takes a moment to open
          ev.state(LocalFault.told(error))
          if !waiting.isEmpty {
            waiting = []
            ev.done()
          }
          guard gone else { break }
          n += 1
          try? await Task.sleep(for: .seconds(min(60, 5 * n)))
        }
      }
      load = nil
    }
  }
  private func go() {
    guard let talk, run == nil else { return }
    let said = LocalLine(who: .user, text: waiting.joined(separator: "\n"))
    waiting = []
    let lane = seat.lane
    let helper = seat.helper
    run = Task { @MainActor in
      talk.lines.append(said)
      do {
        try await talk.turn(
          LocalTalk.Ways(
            text: { self.ev.text($0) }, tool: { self.ev.tool($0) }, alive: { self.ev.alive() },
            run: { c in
              let r = await Tools.call(c.name, c.args, id: c.id, lane: lane)
              return LocalOut(text: r.text, jpeg: r.jpeg, bad: r.isError)
            },
            extra: {
              let x = self.extra
              self.extra = []
              return x.isEmpty ? nil : x.joined(separator: "\n")
            }, over: { !helper && Conductor.shared.released }))
        ev.state(nil)
      } catch {
        if !Task.isCancelled, !(error is CancellationError) {
          log("local: \(error)")
          stale = (error as? LocalFault)?.code != 401
          ev.state(LocalFault.told(error))
        }
      }
      talk.repair()
      last = Date()
      run = nil
      ev.done()
      if !extra.isEmpty {
        waiting = extra
        extra = []
        go()
      }
    }
  }
}

struct LocalView: View {
  @ObservedObject var l = Local.shared
  @ObservedObject var c = Config.shared
  @ObservedObject var k = Conductor.shared
  @State private var at = ""
  @State private var key = ""
  private let tick = Timer.publish(every: 5, on: .main, in: .common).autoconnect()
  private var advice: LocalAdvice? { LocalAdvice.of(memory: Local.memory) }
  var body: some View {
    VStack(alignment: .leading, spacing: 11) {
      switch l.stand {
      case .looking: wait("מחפשים מודל במחשב")
      case .none: none
      case .empty:
        Text(
          l.picks.isEmpty
            ? "\u{200F}\(l.servers.first?.kind.title ?? "השרת") פתוח, ואין בו עדיין מודל."
            : "המודלים שמותקנים כאן לא יודעים להפעיל כלים, ולכן לא יוכלו לעבוד במחשב."
        ).fixedSize(horizontal: false, vertical: true)
        offer
      case .ready: ready
      }
      more
    }.onAppear {
      at = c.localURL
      Task { await l.look() }
    }.onReceive(tick) { _ in if l.stand != .ready, l.pull?.part == nil { Task { await l.look() } } }
  }
  private func wait(_ t: String) -> some View {
    HStack(spacing: 10) {
      ProgressView().controlSize(.small)
      Text(verbatim: t)
    }
  }
  @ViewBuilder private var none: some View {
    Text("קלודי יכול לחשוב עם מודל שרץ במחשב שלך, בלי חשבון ובלי תשלום. מה שאומרים לו לא נשלח לשום שרת.").fixedSize(horizontal: false, vertical: true)
    if Local.installed {
      Button("פתיחת Ollama") {
        l.stand = .looking
        Task.detached {
          _ = Local.start()
          try? await Task.sleep(for: .seconds(3))
          await Local.shared.look()
          await MainActor.run { if Config.shared.brain == .local { Conductor.shared.connect() } }
        }
      }.buttonStyle(.borderedProminent).tint(Color.coral)
    } else {
      HStack(spacing: 14) {
        Button("הורדת Ollama") { NSWorkspace.shared.open(URL(string: "https://ollama.com/download")!) }.buttonStyle(.borderedProminent).tint(
          Color.coral)
        SwiftUI.Link("או LM Studio", destination: URL(string: "https://lmstudio.ai/download")!).font(.callout)
      }
      Hint("\u{200F}Ollama היא תוכנה חינמית שמריצה מודלים. מתקינים, פותחים, וקלודי מוצא אותה לבד.")
    }
    Hint("עובדים עם LM Studio? מפעילים בה את השרת, בלשונית Developer.")
  }
  @ViewBuilder private var offer: some View {
    if let p = l.pull, p.word == nil {
      HStack(spacing: 10) {
        if let x = p.part {
          ProgressView(value: x).frame(width: 150)
          Text(verbatim: "\(Int(x * 100))%").monospacedDigit()
        } else {
          ProgressView().controlSize(.small)
        }
        Text("מורידים את \(p.name)")
        Button("ביטול") { l.quit() }
      }
    } else if l.ollama == nil {
      Hint("מורידים מודל שתומך בכלים (tools) מתוך התוכנה, וקלודי ימצא אותו.")
    } else if let a = advice {
      HStack(spacing: 14) {
        Button(l.pull == nil ? "הורדת \(a.name)" : "ניסיון נוסף") { l.fetch(a) }.buttonStyle(.borderedProminent).tint(Color.coral)
        Text(verbatim: "\u{2066}\(String(format: "%.1f", a.gb))\u{2069} ג״ב").foregroundStyle(.secondary)
      }
      if let w = l.pull?.word {
        Text(verbatim: w).foregroundStyle(Color.coral).fixedSize(horizontal: false, vertical: true)
      } else {
        Hint("זה המודל שמתאים לזיכרון של המק הזה.")
      }
    } else {
      Hint(
        "במק הזה יש \(Int((Double(Local.memory) / 1_073_741_824).rounded())) ג״ב זיכרון. מודל שיודע גם לעבוד במחשב צריך 16 לפחות, ולכן כאן עדיף חיבור אחר."
      )
    }
  }
  @ViewBuilder private var ready: some View {
    if let p = l.now {
      if l.able.count == 1 {
        HStack {
          Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true)
          Text(verbatim: "\u{2066}\(p.model.title)\u{2069} ב-\(p.server.kind.title)")
        }
      } else {
        Picker(
          "מודל",
          selection: Binding(
            get: { p.id },
            set: {
              c.localModel = $0
              k.connect()
            })
        ) {
          ForEach(l.able) { x in
            Text(verbatim: x.model.title + (l.servers.count > 1 ? " · " + x.server.kind.title : "") + (x.model.away ? " (בענן)" : "")).tag(x.id)
          }
        }
      }
      if p.model.away {
        Hint("המודל הזה רץ בשרתים של \(p.server.kind.title), לא במחשב שלך. מה שאומרים לו יוצא לשם.")
      } else if !p.server.here {
        Hint("השרת הזה לא ברשת שלך. מה שאומרים לקלודי יוצא אליו.")
      } else if p.heavy(Local.memory) {
        Hint("המודל הזה גדול לזיכרון של המק, והתשובות יהיו איטיות.")
      } else {
        Hint("מה שאומרים לקלודי נשאר אצלך, גם בלי אינטרנט. מודל מקומי איטי מקלוד ומבין פחות, במיוחד בעברית ובמשימות ארוכות, ובלי עוזרים ברקע.")
      }
      if l.ollama != nil, let a = advice, !l.picks.contains(where: { $0.model.name.hasPrefix(a.name) }) {
        if l.pull != nil {
          offer
        } else {
          HStack(spacing: 14) {
            Button("הורדת \(a.name)") { l.fetch(a) }
            Hint("מומלץ למק הזה, \(String(format: "%.1f", a.gb)) ג״ב")
          }
        }
      }
    }
  }
  private var more: some View {
    DisclosureGroup("שרת בכתובת אחרת") {
      VStack(alignment: .leading, spacing: 9) {
        TextField("http://192.168.1.20:11434", text: $at).textFieldStyle(.roundedBorder).environment(\.layoutDirection, .leftToRight)
          .accessibilityLabel("כתובת השרת")
        SecureField(Config.secret("local").isEmpty ? "מפתח, אם השרת דורש" : "המפתח שמור. אפשר להחליף", text: $key).textFieldStyle(.roundedBorder)
          .fromRight()
        Button("שמירה וחיבור") {
          c.localURL = at.trimmingCharacters(in: .whitespacesAndNewlines)
          if !key.isEmpty {
            Config.setSecret("local", key)
            key = ""
          } else if c.localURL.isEmpty {
            Config.setSecret("local", "")
          }
          l.stand = .looking
          k.connect()
        }
        Hint("מתאים לכל שרת שמדבר כמו OpenAI: ‏Ollama,‏ LM Studio,‏ llama.cpp,‏ vLLM ואחרים. ריק: המחשב הזה.")
      }.padding(.top, 8)
    }
  }
}
