import ActivityKit
import SwiftUI
import WidgetKit

private let tripGreen = Color(red: 0.204, green: 0.820, blue: 0.525) // #34D186
private let tripOrange = Color(red: 0.961, green: 0.647, blue: 0.141)

@available(iOS 16.2, *)
struct TripLiveActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: TripAttributes.self) { context in
      TripLockScreen(context: context)
        .activityBackgroundTint(Color.black.opacity(0.88))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      let s = context.state
      let eta = Date(timeIntervalSince1970: s.eta)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          HStack(spacing: 6) {
            Image(systemName: vehicle(context.attributes.mode)).foregroundStyle(tripGreen)
            Text(context.attributes.who).font(.headline).lineLimit(1)
          }
        }
        DynamicIslandExpandedRegion(.trailing) {
          if s.state == "arrived" {
            Text("Arrived").font(.headline).foregroundStyle(tripGreen)
          } else {
            Text(eta, style: .time).font(.headline).monospacedDigit()
          }
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 8) {
            TripProgressBar(progress: s.progress, mode: context.attributes.mode)
            HStack {
              Text("→ \(context.attributes.destName)").font(.caption).lineLimit(1)
              Spacer()
              if s.state == "active" {
                Text(timerInterval: Date()...max(Date(), eta), countsDown: true)
                  .font(.caption).monospacedDigit().foregroundStyle(.secondary)
              }
            }
          }
        }
      } compactLeading: {
        Image(systemName: vehicle(context.attributes.mode)).foregroundStyle(tripGreen)
      } compactTrailing: {
        if s.state == "arrived" {
          Image(systemName: "flag.checkered").foregroundStyle(tripGreen)
        } else {
          Text(timerInterval: Date()...max(Date(), eta), countsDown: true)
            .monospacedDigit().frame(width: 46).foregroundStyle(tripGreen)
        }
      } minimal: {
        Image(systemName: vehicle(context.attributes.mode)).foregroundStyle(tripGreen)
      }
      .keylineTint(tripGreen)
    }
  }
}

@available(iOS 16.2, *)
private struct TripLockScreen: View {
  let context: ActivityViewContext<TripAttributes>

  var body: some View {
    let s = context.state
    let eta = Date(timeIntervalSince1970: s.eta)
    let late = Int(((s.eta - s.etaFirst) / 60).rounded())
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top) {
        ZStack(alignment: .bottomTrailing) {
          Circle().fill(tripGreen).frame(width: 40, height: 40)
            .overlay(Text(String(context.attributes.who.prefix(1))).font(.headline).foregroundStyle(.black))
          Image(systemName: vehicle(context.attributes.mode))
            .font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
            .padding(4).background(Circle().fill(Color.black)).offset(x: 4, y: 4)
        }
        VStack(alignment: .leading, spacing: 2) {
          if s.state == "arrived" {
            Text("\(context.attributes.who) arrived").font(.title3.bold()).foregroundStyle(.white)
          } else {
            (Text("Arriving ") + Text(eta, style: .time)).font(.title3.bold()).foregroundStyle(.white)
          }
          Text(subtitle(s)).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
        }
        Spacer()
        Text(s.state == "arrived" ? "Arrived" : late >= 2 ? "\(late) min late" : "On time")
          .font(.caption.bold())
          .padding(.horizontal, 8).padding(.vertical, 4)
          .background(Capsule().fill((late >= 2 && s.state != "arrived" ? tripOrange : tripGreen).opacity(0.2)))
          .foregroundStyle(late >= 2 && s.state != "arrived" ? tripOrange : tripGreen)
      }
      TripProgressBar(progress: s.progress, mode: context.attributes.mode)
      HStack {
        Text(context.attributes.who == "You" ? "You" : context.attributes.who).font(.caption).foregroundStyle(.white.opacity(0.6))
        Spacer()
        Image(systemName: "flag.fill").font(.caption2).foregroundStyle(.white.opacity(0.8))
        Text(context.attributes.destName).font(.caption.bold()).foregroundStyle(.white).lineLimit(1)
      }
    }
    .padding(16)
  }

  private func subtitle(_ s: TripAttributes.ContentState) -> String {
    if s.state == "arrived" { return "At \(context.attributes.destName)" }
    let km = s.remainM < 1000 ? "\(Int((s.remainM / 10).rounded()) * 10) m" : String(format: "%.1f km", s.remainM / 1000)
    return "\(km) left · \(context.attributes.who) → \(context.attributes.destName)"
  }
}

/// Start dot ── green fill with the vehicle ── flag.
private struct TripProgressBar: View {
  let progress: Double
  let mode: String

  var body: some View {
    GeometryReader { geo in
      let w = geo.size.width
      let x = max(0, min(w - 24, (w - 24) * progress))
      ZStack(alignment: .leading) {
        Capsule().fill(Color.white.opacity(0.15)).frame(height: 6).padding(.horizontal, 4)
        Capsule().fill(tripGreen).frame(width: max(8, x + 12), height: 6).padding(.leading, 4)
        Circle().stroke(tripGreen, lineWidth: 3).background(Circle().fill(Color.white)).frame(width: 12, height: 12)
        Image(systemName: "flag.checkered.circle.fill").foregroundStyle(progress >= 1 ? tripGreen : .white)
          .frame(width: 20, height: 20).offset(x: w - 20)
        Image(systemName: vehicle(mode)).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
          .frame(width: 24, height: 24).background(Circle().fill(Color.black)).overlay(Circle().stroke(tripGreen, lineWidth: 2))
          .offset(x: x)
      }
    }
    .frame(height: 24)
  }
}

private func vehicle(_ mode: String) -> String { mode == "foot" ? "figure.walk" : "car.fill" }
