// Pen: writing to Claudi instead of talking. A small field beside the character. It is gone the moment it is sent, so that what Claudi types reaches the app it is meant for.
import AppKit
import SwiftUI

final class Pen: ObservableObject {
  static let shared = Pen(), size = NSSize(width: 372, height: 74)
  private final class Paper: NSPanel { override var canBecomeKey: Bool { true } }  // takes the keyboard, and leaves the app they work in at the front
  @Published var text = ""  // half a sentence waits here until they are back
  private var paper: NSPanel?
  var open: Bool { paper?.isVisible == true }

  /// On the character's left, or on its right when there is no room, and always whole on the screen.
  static func spot(_ f: NSRect, _ s: NSRect) -> CGPoint {
    let left = f.minX - size.width + 6
    let x = left >= s.minX ? left : f.maxX - 6
    return CGPoint(x: max(s.minX, min(s.maxX - size.width, x)), y: max(s.minY, min(s.maxY - size.height, f.midY - size.height / 2)))
  }
  func toggle() { if open { close() } else { show() } }
  func show() {
    guard let f = Conductor.shared.stage?.panel.frame else { return }
    let p = paper ?? make()
    paper = p
    let s = (NSScreen.screens.first { $0.frame.contains(CGPoint(x: f.midX, y: f.midY)) } ?? NSScreen.main)?.visibleFrame ?? f
    p.contentView = NSHostingView(rootView: PenView(pen: self))
    p.setFrameOrigin(Self.spot(f, s))
    p.makeKeyAndOrderFront(nil)
  }
  func close() { paper?.orderOut(nil) }
  /// Half a sentence that waited goes on from its end. macOS marks everything in a field that opens, and the first letter would have erased it.
  func tail() {
    for w in NSApp.windows where w.isVisible {
      if let t = w.firstResponder as? NSTextView, t.string == text { t.setSelectedRange(NSRange(location: text.utf16.count, length: 0)) }
    }
  }
  func send() {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.isEmpty { return }
    text = ""
    close()
    DispatchQueue.main.async { Conductor.shared.typed(t) }
  }
  private func make() -> NSPanel {
    let p = Paper(
      contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.level = .screenSaver
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = false
    p.hidesOnDeactivate = false
    p.isReleasedWhenClosed = false
    p.animationBehavior = .none
    p.becomesKeyOnlyIfNeeded = false
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    p.title = "לכתוב לקלודי"
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
      if e.keyCode == 53, self.open, e.window === self.paper {
        self.close()
        return nil
      }
      return e
    }
    NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: p, queue: .main) { _ in self.close() }
    return p
  }
}

struct PenView: View {
  @ObservedObject var pen: Pen
  @FocusState private var on: Bool
  private var empty: Bool { pen.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  var body: some View {
    HStack(spacing: 9) {
      TextField("מה לעשות?", text: $pen.text).textFieldStyle(.plain).font(.system(size: 16, weight: .medium)).foregroundStyle(
        Color(red: 0.16, green: 0.1, blue: 0.09)
      ).fromRight().focused($on).onSubmit { pen.send() }.accessibilityLabel("לכתוב לקלודי")
      Button {
        pen.send()
      } label: {
        Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(.white).frame(width: 29, height: 29).background(
          Circle().fill(Color.coral.opacity(empty ? 0.45 : 1)))
      }.buttonStyle(.plain).disabled(empty).accessibilityLabel("שליחה")
    }
    .padding(.leading, 15).padding(.trailing, 8).padding(.vertical, 8)
    .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Color(red: 1, green: 0.965, blue: 0.94)))
    .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(Color.coral.opacity(0.5)))
    .shadow(color: .black.opacity(0.22), radius: 9, y: 3).padding(13)
    .frame(width: Pen.size.width, height: Pen.size.height).environment(\.layoutDirection, .rightToLeft).environment(\.colorScheme, .light).onAppear {
      on = true
    }.onChange(of: on) { if on { DispatchQueue.main.async { pen.tail() } } }
  }
}
