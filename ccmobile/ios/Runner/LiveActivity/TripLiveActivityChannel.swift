import ActivityKit
import Flutter
import Foundation

/// chitchat/live_activity: start, update and end the trip Live Activity
/// (lib/features/chats/data/trip_live_activity.dart). Does nothing until the
/// TripLiveActivityExtension widget target is in the app (see
/// ios/TripLiveActivity/README.md); `supported` then turns true.
enum TripLiveActivityChannel {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "chitchat/live_activity", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard #available(iOS 16.2, *) else { result(false); return }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "supported":
        result(ActivityAuthorizationInfo().areActivitiesEnabled)
      case "upsert":
        Task {
          await upsert(args)
          result(true)
        }
      case "end":
        Task {
          await end(args)
          result(nil)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  @available(iOS 16.2, *)
  private static func state(_ a: [String: Any]) -> TripAttributes.ContentState {
    func num(_ k: String) -> Double { (a[k] as? NSNumber)?.doubleValue ?? Double(a[k] as? String ?? "") ?? 0 }
    return TripAttributes.ContentState(
      eta: num("eta") / 1000,
      etaFirst: num("etaFirst") / 1000,
      remainM: num("remainM"),
      progress: min(1, max(0, num("progress") / 100)),
      state: a["state"] as? String ?? "active"
    )
  }

  @available(iOS 16.2, *)
  private static func find(_ id: String) -> Activity<TripAttributes>? {
    Activity<TripAttributes>.activities.first { $0.attributes.tripId == id }
  }

  @available(iOS 16.2, *)
  private static func upsert(_ a: [String: Any]) async {
    let id = a["tripId"] as? String ?? ""
    guard !id.isEmpty, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    let content = ActivityContent(state: state(a), staleDate: Date().addingTimeInterval(20 * 60))
    if let activity = find(id) {
      await activity.update(content)
      return
    }
    let attributes = TripAttributes(
      tripId: id,
      who: a["who"] as? String ?? "Your contact",
      destName: a["destName"] as? String ?? "Destination",
      mode: a["mode"] as? String ?? "car"
    )
    do {
      _ = try Activity.request(attributes: attributes, content: content, pushType: nil)
    } catch {
      NSLog("[trip] Live Activity not started: \(error)")
    }
  }

  @available(iOS 16.2, *)
  private static func end(_ a: [String: Any]) async {
    let id = a["tripId"] as? String ?? ""
    guard let activity = find(id) else { return }
    let s = state(a)
    // Arrived: leave "Arrived" up for 15 minutes; stopped: remove now.
    let policy: ActivityUIDismissalPolicy = s.state == "arrived" ? .after(Date().addingTimeInterval(15 * 60)) : .immediate
    await activity.end(ActivityContent(state: s, staleDate: nil), dismissalPolicy: policy)
  }
}
