# Trip Live Activity (lock screen + Dynamic Island)

The app side is already in place (`Runner/LiveActivity/`, `NSSupportsLiveActivities`
in Runner/Info.plist, the `chitchat/live_activity` channel). This adds the widget
extension that draws it. About 10 minutes in Xcode.

1. Open `ios/Runner.xcworkspace` in Xcode.
2. File > New > Target… > iOS > **Widget Extension** > Next.
3. Fill in:
   - Product Name: `TripLiveActivity`
   - Team: Edhost (3D9KRP86P4)
   - Include Live Activity: **on**
   - Include Control: off
   - Include Configuration App Intent: off
   - Project: Runner · Embed in Application: Runner
   Finish. When asked "Activate TripLiveActivityExtension scheme?" choose **Don't Activate**.
4. In the new `TripLiveActivity` group, delete every generated `.swift` file
   (Move to Trash). Keep `Assets.xcassets` and `Info.plist`.
5. Drag `ios/TripLiveActivitySource/TripLiveActivityBundle.swift` and
   `TripLiveActivityWidget.swift` into that group. In the dialog: Copy items if
   needed **off**, Add to targets: **TripLiveActivityExtension only**.
6. Select `Runner/LiveActivity/TripAttributes.swift` > File inspector (right panel)
   > Target Membership: tick **TripLiveActivityExtension** (keep Runner ticked).
7. Select the TripLiveActivityExtension target:
   - General > Minimum Deployments: **iOS 16.2**
   - Build Settings (All, Combined) > Product Bundle Identifier: `$(TRIP_ACTIVITY_BUNDLE_ID)`
     (gives com.edhost.chitchat.app.TripLiveActivity / com.edhost.ChitChatBusiness.TripLiveActivity)
   - Signing & Capabilities: Automatically manage signing, Team Edhost.
8. Runner target > Build Phases: drag **Embed Foundation Extensions** above
   **Thin Binary** if Xcode put it below (otherwise Flutter reports a build cycle).
9. Run the messenger or business scheme on the iPhone. On the phone:
   Settings > ChitChat > Live Activities: on.
10. Share a live location with a destination: the trip appears on the lock
    screen and in the Dynamic Island, and keeps moving with the screen off.
