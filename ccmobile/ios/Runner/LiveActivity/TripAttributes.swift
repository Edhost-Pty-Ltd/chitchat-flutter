import ActivityKit
import Foundation

/// A live trip on the lock screen and in the Dynamic Island (ride-app style).
/// This file belongs to BOTH targets, Runner and TripLiveActivityExtension:
/// ActivityKit matches the app's activity to the widget by this type.
@available(iOS 16.1, *)
struct TripAttributes: ActivityAttributes {
  public struct ContentState: Codable, Hashable {
    /// Expected arrival (seconds since 1970).
    var eta: Double
    /// The first estimate; later than this by 2+ min counts as late.
    var etaFirst: Double
    /// Metres still to go.
    var remainM: Double
    /// 0 at the start, 1 at the destination.
    var progress: Double
    /// active | arrived | ended
    var state: String
  }

  var tripId: String
  /// "You" on the sharer's phone, the sharer's name for viewers.
  var who: String
  var destName: String
  /// car | foot
  var mode: String
}
