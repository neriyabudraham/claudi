// What Claudi shows outside the app: a button on the home and lock screens, one in Control Center, and the running timer.
import ActivityKit
import AlarmKit
import AppIntents
import SwiftUI
import WidgetKit

@main struct ClaudiWidgets: WidgetBundle {
  var body: some Widget {
    HeyWidget()
    HeyControl()
    TimerActivity()
  }
}

// MARK: a button that wakes him
struct Still: TimelineEntry { let date = Date() }
struct Once: TimelineProvider {
  func placeholder(in c: Context) -> Still { Still() }
  func getSnapshot(in c: Context, completion done: @escaping (Still) -> Void) { done(Still()) }
  func getTimeline(in c: Context, completion done: @escaping (Timeline<Still>) -> Void) { done(Timeline(entries: [Still()], policy: .never)) }
}
struct HeyWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "hey", provider: Once()) { _ in Hey() }
      .configurationDisplayName("לדבר עם קלודי").description("נגיעה אחת, והוא מקשיב.").supportedFamilies([.systemSmall, .accessoryCircular])
      .contentMarginsDisabled()
  }
}
private struct Hey: View {
  @Environment(\.widgetFamily) private var family
  var body: some View {
    Group {
      if family == .accessoryCircular {
        ZStack {
          AccessoryWidgetBackground()
          Image("claudi.face").font(.system(size: 34)).widgetAccentable()
        }
      } else {
        VStack(spacing: 5) {
          Image("Face").resizable().widgetAccentedRenderingMode(.fullColor).scaledToFit()
          Text("היי, קלודי").font(.plex(16, .semibold)).foregroundStyle(Paint.ink).lineLimit(1).minimumScaleFactor(0.8)
        }.padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 11)
      }
    }
    .containerBackground(for: .widget) {
      ZStack {
        Paint.night
        RadialGradient(colors: [Paint.coral.opacity(0.34), .clear], center: .init(x: 0.5, y: 0.42), startRadius: 0, endRadius: 100)
      }
    }
    .widgetURL(URL(string: "claudi://hey")).environment(\.layoutDirection, .rightToLeft).accessibilityElement(children: .ignore).accessibilityLabel(
      "לדבר עם קלודי"
    ).accessibilityAddTraits(.isButton)
  }
}
struct HeyControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "co.botomat.claudi.phone.hey") {
      ControlWidgetButton(action: TalkIntent()) { Label("קלודי", image: "claudi.face") }.tint(Paint.coral)
    }
    .displayName("לדבר עם קלודי").description("פותח את קלודי והוא מקשיב מיד.")
  }
}

// MARK: the running timer
private typealias Now = AlarmPresentationState
private typealias Look = ActivityViewContext<AlarmAttributes<ClaudiAlarm>>

struct TimerActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: AlarmAttributes<ClaudiAlarm>.self) { c in
      HStack(spacing: 14) {
        Image("Face").resizable().scaledToFit().frame(width: 54, height: 54).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 0) {
          Text(name(c)).font(.plex(15)).foregroundStyle(Paint.dim).lineLimit(1)
          Left(state: c.state, size: 40)
        }.frame(maxWidth: .infinity, alignment: .leading)
        Buttons(state: c.state)
      }.padding(.horizontal, 18).padding(.vertical, 14).foregroundStyle(Paint.ink).environment(\.layoutDirection, .rightToLeft)
        .activityBackgroundTint(Paint.night).activitySystemActionForegroundColor(Paint.coral)
    } dynamicIsland: { c in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Image("Face").resizable().scaledToFit().frame(width: 48, height: 48).padding(.leading, 4).accessibilityHidden(true)
        }
        DynamicIslandExpandedRegion(.center) {
          VStack(spacing: 0) {
            Text(name(c)).font(.plex(14)).foregroundStyle(Paint.dim).lineLimit(1)
            Left(state: c.state, size: 36, centred: true)
          }
        }
        DynamicIslandExpandedRegion(.trailing) { Buttons(state: c.state, small: true) }
      } compactLeading: {
        Image("claudi.face").font(.system(size: 17)).foregroundStyle(Paint.coral).accessibilityLabel("טיימר של קלודי")
      } compactTrailing: {
        Left(state: c.state, size: 15, tight: true).foregroundStyle(Paint.coral)
      } minimal: {
        Image("claudi.face").font(.system(size: 17)).foregroundStyle(Paint.coral).accessibilityLabel("טיימר של קלודי")
      }
      .keylineTint(Paint.coral)
    }
  }
  private func name(_ c: Look) -> String {
    if let n = c.attributes.metadata?.name, !n.isEmpty { return n }
    return c.attributes.metadata?.timer == false ? "שעון מעורר" : "טיימר"
  }
}

/// The time that is left. The system counts it down by itself.
private struct Left: View {
  let state: Now, size: CGFloat
  var tight = false, centred = false
  private func text(_ s: TimeInterval) -> String {
    let v = max(0, Int(s.rounded(.up)))
    return v >= 3600 ? String(format: "%d:%02d:%02d", v / 3600, v / 60 % 60, v % 60) : String(format: "%d:%02d", v / 60, v % 60)
  }
  var body: some View {
    Group {
      switch state.mode {
      case .countdown(let c):
        Text(timerInterval: min(c.startDate, c.fireDate)...c.fireDate, countsDown: true).multilineTextAlignment(
          centred ? .center : tight ? .trailing : .leading)
      case .paused(let p): Text(verbatim: text(p.totalCountdownDuration - p.previouslyElapsedDuration)).opacity(0.6).accessibilityHint("בהשהיה")
      case .alert: Text(tight ? "עכשיו" : "הזמן נגמר")
      @unknown default: EmptyView()
      }
    }.font(.plex(size, .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: tight ? 52 : nil).environment(
      \.layoutDirection, tight ? .leftToRight : .rightToLeft)
  }
}
private struct Buttons: View {
  let state: Now
  var small = false
  private var paused: Bool? {
    switch state.mode {
    case .paused: true
    case .countdown: false
    default: nil
    }
  }
  private func face(_ icon: String, _ strong: Bool) -> some View {
    let d: CGFloat = small ? 38 : 44
    return Image(systemName: icon).font(.system(size: small ? 15 : 17, weight: .bold)).foregroundStyle(strong ? Paint.night : Paint.ink).frame(
      width: d, height: d
    ).background(strong ? AnyShapeStyle(Paint.coral) : AnyShapeStyle(.white.opacity(0.16)), in: .circle)
  }
  var body: some View {
    HStack(spacing: small ? 7 : 9) {
      if let paused {
        Button(intent: HoldTimerIntent(state.alarmID, go: paused)) { face(paused ? "play.fill" : "pause.fill", true) }.accessibilityLabel(
          paused ? "להמשיך" : "להשהות")
      }
      Button(intent: StopTimerIntent(state.alarmID)) { face("xmark", false) }.accessibilityLabel(paused == nil ? "עצירה" : "ביטול הטיימר")
    }.buttonStyle(.plain)
  }
}
