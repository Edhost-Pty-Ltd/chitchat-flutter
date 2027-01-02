import SwiftUI
import WidgetKit

@main
struct TripLiveActivityBundle: WidgetBundle {
  var body: some Widget {
    if #available(iOS 16.2, *) {
      TripLiveActivityWidget()
    }
  }
}
