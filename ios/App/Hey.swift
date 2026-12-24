// Hey: the shortcut "היי קלודי" in the person's own library. The iPhone's Vocal Shortcuts lists what is in that library and never an app's own actions.
import Intents
import IntentsUI
import SwiftUI

enum Hey {
  static let kind = "co.botomat.claudi.phone.hey", words = "היי קלודי"
  static var page: URL { Mind.base.appendingPathComponent("hey") }
  private static var shortcut: INShortcut {
    let a = NSUserActivity(activityType: kind)
    a.title = words
    a.suggestedInvocationPhrase = words
    a.persistentIdentifier = kind
    a.isEligibleForPrediction = true
    a.isEligibleForSearch = false
    return INShortcut(userActivity: a)
  }
  /// Whether the shortcut made from the sheet is still in the library; nil when the phone does not say.
  static func added() async -> Bool? {
    do { return try await INVoiceShortcutCenter.shared.allVoiceShortcuts().contains { $0.shortcut.userActivity?.activityType == kind } } catch {
      note("hey: \(error)")
      return nil
    }
  }

  /// Apple's own sheet that puts it there, in one press.
  struct Sheet: UIViewControllerRepresentable {
    let done: (Bool) -> Void
    func makeCoordinator() -> Keeper { Keeper(done) }
    func makeUIViewController(context: Context) -> INUIAddVoiceShortcutViewController {
      let v = INUIAddVoiceShortcutViewController(shortcut: Hey.shortcut)
      v.delegate = context.coordinator
      return v
    }
    func updateUIViewController(_ v: INUIAddVoiceShortcutViewController, context: Context) {}
    final class Keeper: NSObject, INUIAddVoiceShortcutViewControllerDelegate {
      private let done: (Bool) -> Void
      init(_ done: @escaping (Bool) -> Void) { self.done = done }
      func addVoiceShortcutViewController(_ c: INUIAddVoiceShortcutViewController, didFinishWith s: INVoiceShortcut?, error: (any Error)?) {
        if let error { note("hey: \(error)") }
        done(s != nil)
      }
      func addVoiceShortcutViewControllerDidCancel(_ c: INUIAddVoiceShortcutViewController) { done(false) }
    }
  }
}
