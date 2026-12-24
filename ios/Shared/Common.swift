// Used by the app and by its widgets: colours, type, the timer's data and the actions the system can call.
import ActivityKit
import AlarmKit
import AppIntents
import SwiftUI

enum Paint {
  static let night = Color(red: 0.047, green: 0.034, blue: 0.037), ink = Color(red: 0.985, green: 0.955, blue: 0.935),
    dim = Color(red: 0.80, green: 0.72, blue: 0.69)
  static let coral = Color(red: 1.0, green: 0.55, blue: 0.38), peach = Color(red: 1.0, green: 0.79, blue: 0.60),
    rose = Color(red: 0.98, green: 0.46, blue: 0.56), deep = Color(red: 0.72, green: 0.27, blue: 0.17)
  static let line = Color.white.opacity(0.10)
}
extension Font {
  /// IBM Plex Sans Hebrew, growing with the text size he chose on the phone.
  static func plex(_ size: CGFloat, _ w: Font.Weight = .regular, _ like: Font.TextStyle = .body) -> Font {
    .custom(
      w == .bold ? "IBMPlexSansHebrew-Bold" : w == .semibold || w == .medium ? "IBMPlexSansHebrew-SemiBold" : "IBMPlexSansHebrew-Regular", size: size,
      relativeTo: like)
  }
}

nonisolated struct ClaudiAlarm: AlarmMetadata { var name: String, timer: Bool }

/// The app answers this when the system asks it to start listening.
enum Bell {
  @MainActor static var ring: (() -> Void)?, waiting = false
  @MainActor static func press() { if let ring { ring() } else { waiting = true } }
}

struct TalkIntent: AppIntent {
  static let title: LocalizedStringResource = "לדבר עם קלודי"
  static let description = IntentDescription("פותח את קלודי והוא מקשיב מיד.")
  static var supportedModes: IntentModes { .foreground(.immediate) }
  @MainActor func perform() async throws -> some IntentResult {
    Bell.press()
    return .result()
  }
}

struct StopTimerIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "לבטל את הטיימר"
  static let isDiscoverable = false
  @Parameter(title: "מזהה") var id: String
  init() {}
  init(_ id: UUID) { self.id = id.uuidString }
  func perform() async throws -> some IntentResult {
    if let u = UUID(uuidString: id) {
      try? AlarmManager.shared.cancel(id: u)
      try? AlarmManager.shared.stop(id: u)
    }
    return .result()
  }
}
struct HoldTimerIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "להשהות או להמשיך"
  static let isDiscoverable = false
  @Parameter(title: "מזהה") var id: String
  @Parameter(title: "להמשיך") var go: Bool
  init() {}
  init(_ id: UUID, go: Bool) {
    self.id = id.uuidString
    self.go = go
  }
  func perform() async throws -> some IntentResult {
    if let u = UUID(uuidString: id) { if go { try AlarmManager.shared.resume(id: u) } else { try AlarmManager.shared.pause(id: u) } }
    return .result()
  }
}
