import AVFoundation
import AVKit
import CallKit
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Flutter
import Intents
import PushKit
import UIKit
import UserNotifications
import WebRTC
import flutter_callkit_incoming
import flutter_webrtc

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, PKPushRegistryDelegate, CallkitIncomingAppDelegate {
  private var voipRegistry: PKPushRegistry?
  private let replyHandler = NotificationReplyHandler()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // VoIP pushes (sent by the startCall function straight to APNs) ring the
    // phone through CallKit even when the app is not running.
    let registry = PKPushRegistry(queue: DispatchQueue.main)
    registry.delegate = self
    registry.desiredPushTypes = [.voIP]
    voipRegistry = registry
    NotificationReplyHandler.registerCategories()
    let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    // The APNs token for message notifications (sent straight to APNs by the
    // functions, like calls). Showing them still needs the user's permission,
    // which Dart asks for; registering only fetches the token.
    application.registerForRemoteNotifications()
    replyHandler.install()
    return launched
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChitChatVideoEdit") {
      VideoEditChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChitChatAppIcon") {
      AppIconChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChitChatCallAudio") {
      CallAudioChannel.shared.attach(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChitChatApnsToken") {
      ApnsTokenChannel.shared.attach(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChitChatCallPip") {
      CallPipChannel.shared.attach(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChitChatForegroundPush") {
      ForegroundPushChannel.shared.attach(messenger: registrar.messenger())
    }
    // INSendMessageIntent donations: surfaces ChitChat contacts in the
    // iOS share sheet (the faces row) alongside WhatsApp.
        if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChitChatIntentDonation") {
      IntentDonationChannel.shared.attach(messenger: registrar.messenger())
    }
    // "Continue with <number>" across ChitChat and ChitChat Business.
        if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChitChatSharedAccounts") {
      SharedAccountsChannel.register(messenger: registrar.messenger())
    }
    // Live trip on the lock screen / Dynamic Island (LiveActivity/).
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChitChatLiveActivity") {
      TripLiveActivityChannel.register(messenger: registrar.messenger())
    }
    // Plugins take over the notification delegate as they register; sit in
    // front of whichever one won, on this pass and the next run loop.
    replyHandler.install()
    DispatchQueue.main.async { [replyHandler] in replyHandler.install() }
  }

  // MARK: APNs device token (message notifications)
  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Foundation.Data
  ) {
    ApnsTokenChannel.shared.set(token: deviceToken.map { String(format: "%02x", $0) }.joined())
    // Firebase Messaging still gets it too.
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  // MARK: CallKit (flutter_callkit_incoming calls these on the app delegate)
  // CallKit, not the app, activates the audio session for a call answered
  // from the lock screen or the call banner. LiveKit must not start its
  // audio engine before that, or iOS refuses it in the background and the
  // call connects with no sound. Dart waits for CallAudioChannel's signal
  // (lib/features/calls/services/call_audio.dart).
  func onAccept(_ call: flutter_callkit_incoming.Call, _ action: CXAnswerCallAction) {
    action.fulfill()
  }
  func onDecline(_ call: flutter_callkit_incoming.Call, _ action: CXEndCallAction) {
    action.fulfill()
  }
  func onEnd(_ call: flutter_callkit_incoming.Call, _ action: CXEndCallAction) {
    action.fulfill()
  }
  func onTimeOut(_ call: flutter_callkit_incoming.Call) {}
  func didActivateAudioSession(_ audioSession: AVAudioSession) {
    CallAudioChannel.shared.set(active: true)
  }
  func didDeactivateAudioSession(_ audioSession: AVAudioSession) {
    CallAudioChannel.shared.set(active: false)
  }
  func providerDidReset() {
    CallAudioChannel.shared.set(active: false)
  }

  // MARK: PushKit

  func pushRegistry(_ registry: PKPushRegistry, didUpdate credentials: PKPushCredentials, for type: PKPushType) {
    let token = credentials.token.map { String(format: "%02x", $0) }.joined()
    // Read by the app through FlutterCallkitIncoming.getDevicePushTokenVoIP()
    // and saved as `voipToken` on the device row.
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP(token)
  }

  func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP("")
  }

  /// Payload from functions/src/calls/calls.service.ts:
  /// { type: 'call', callId, room, callType, callerId, callerName, callerPhone }
  /// or { type: 'call_cancelled', callId }.
  func pushRegistry(
    _ registry: PKPushRegistry,
    didReceiveIncomingPushWith payload: PKPushPayload,
    for type: PKPushType,
    completion: @escaping () -> Void
  ) {
    guard type == .voIP else {
      completion()
      return
    }
    let p = payload.dictionaryPayload
    let callId = p["callId"] as? String ?? UUID().uuidString
    let callerName = p["callerName"] as? String ?? "Incoming call"
    let phone = p["callerPhone"] as? String ?? ""
    let data = flutter_callkit_incoming.Data(
      id: callId,
      nameCaller: callerName,
      handle: phone.isEmpty ? callerName : phone.replacingOccurrences(of: " ", with: ""),
      type: (p["callType"] as? String) == "video" ? 1 : 0
    )
    // Pass callerPhotoPath so the Android full-screen UI shows the caller's photo.
    if let photoUrl = p["callerPhotoPath"] as? String, !photoUrl.isEmpty {
      data.avatar = photoUrl
    }
    data.extra = ["callId": callId, "room": p["room"] as? String ?? ""]
    data.duration = 60000
    data.supportsVideo = true
    // Call waiting: iOS offers "Hold & Accept" when a second call comes in.
    data.maximumCallGroups = 2
    // Recents shows the caller's number (matched to their contact) or name,
    // not the plugin's encoded blob of name, number, call id and room
    // (normalHandle; same as CallKitHandle in native_call_ui.dart).
    data.normalHandle = 1
    data.handleType = phone.isEmpty ? "generic" : "number"
    // The ringtone picked in Settings > Sounds (shared_preferences keeps it in
    // UserDefaults under "flutter.sound_call"); the bundled files are cc_<id>.wav.
    if let id = UserDefaults.standard.string(forKey: "flutter.sound_call"),
       id.hasPrefix("ring_"),
       Bundle.main.url(forResource: "cc_\(id)", withExtension: "wav") != nil {
      data.ringtonePath = "cc_\(id).wav"
    } else {
      data.ringtonePath = "system_ringtone_default"
    }
    data.supportsDTMF = false
    data.supportsHolding = true
    data.supportsGrouping = false
    data.supportsUngrouping = false
    // Show the app icon inside the CallKit lock-screen UI.
    // Each build scheme sets CALLKIT_ICON_NAME (see Xcode target Build Settings)
    // to "CallKitLogo-business" or "CallKitLogo-messenger". The fallback
    // "CallKitLogo" is used when the env var is not set (e.g. debug runs).
    data.iconName = Bundle.main.object(forInfoDictionaryKey: "CallKitIconName") as? String
        ?? "CallKitLogo"

    guard let plugin = SwiftFlutterCallkitIncomingPlugin.sharedInstance else {
      // iOS requires every VoIP push to be reported to CallKit, or it stops
      // delivering them. Without the plugin, report and end the call at once.
      let provider = CXProvider(configuration: CXProviderConfiguration())
      let update = CXCallUpdate()
      update.remoteHandle = CXHandle(type: .generic, value: callerName)
      let uuid = UUID(uuidString: callId) ?? UUID()
      provider.reportNewIncomingCall(with: uuid, update: update) { _ in
        provider.reportCall(with: uuid, endedAt: nil, reason: .failed)
        completion()
      }
      return
    }

    if (p["type"] as? String) == "call_cancelled" {
      // Still has to be reported; show and end immediately.
      plugin.showCallkitIncoming(data, fromPushKit: true) {
        plugin.endCall(data)
        completion()
      }
      return
    }
    plugin.showCallkitIncoming(data, fromPushKit: true) {
      completion()
    }
    // Notify the server that this phone has the call so the caller's screen
    // changes from "Calling..." to "Ringing..." immediately — before Dart runs.
    // Dart calls ackCall again when it starts, which is a no-op (the server
    // only records the first acknowledgement).
    AckCallService.ack(callId: callId)
  }
}


// MARK: - AckCallService
// Called from the PushKit delegate immediately when a VoIP push arrives so
// the caller's screen shows "Ringing..." before the Flutter engine starts.
// Uses Firebase Auth's stored ID token (cached on disk) so no sign-in is
// needed. Falls back silently — Dart calls ackCall again when it boots.
enum AckCallService {
  static func ack(callId: String) {
    guard let user = Auth.auth().currentUser else { return }
    user.getIDToken { token, error in
      guard let token = token, error == nil else { return }
      let region = "africa-south1"
      let project = FirebaseApp.app()?.options.projectID ?? ""
      guard !project.isEmpty else { return }
      let urlStr = "https://\(region)-\(project).cloudfunctions.net/ackCall"
      guard let url = URL(string: urlStr) else { return }
      var req = URLRequest(url: url)
      req.httpMethod = "POST"
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
      req.timeoutInterval = 10
      let body: [String: Any] = ["data": ["callId": callId]]
      req.httpBody = try? JSONSerialization.data(withJSONObject: body)
      URLSession.shared.dataTask(with: req) { _, _, _ in }.resume()
    }
  }
}

/// Alternate app icons (Settings > Appearance > App icon):
///   supported() -> Bool
///   current()   -> String   ("default" or "dark" / "gradient" / "mono" / "classic")
///   set(id)     -> nil      ("default" restores the main icon)
/// The icon sets are named AppIcon-<id>-<flavor> in Assets.xcassets and
/// listed in ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES (project.pbxproj).
enum AppIconChannel {
  private static var flavor: String {
    (Bundle.main.bundleIdentifier ?? "").lowercased().contains("business") ? "business" : "messenger"
  }

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "chitchat/app_icon", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let app = UIApplication.shared
      switch call.method {
      case "supported":
        result(app.supportsAlternateIcons)
      case "current":
        let suffix = "-\(flavor)"
        if let name = app.alternateIconName, name.hasPrefix("AppIcon-"), name.hasSuffix(suffix) {
          result(String(name.dropFirst("AppIcon-".count).dropLast(suffix.count)))
        } else {
          result("default")
        }
      case "set":
        let args = call.arguments as? [String: Any] ?? [:]
        guard let id = args["id"] as? String, id.range(of: "^[a-z]+$", options: .regularExpression) != nil else {
          result(FlutterError(code: "bad_args", message: "id is required", details: nil))
          return
        }
        let name: String? = id == "default" ? nil : "AppIcon-\(id)-\(flavor)"
        DispatchQueue.main.async {
          app.setAlternateIconName(name) { error in
            if let error = error {
              result(FlutterError(code: "icon_failed", message: error.localizedDescription, details: nil))
            } else {
              result(nil)
            }
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// Status video trimming (iOS only), on AVFoundation:
///   thumbnails(path, count, height) -> [FlutterStandardTypedData JPEG]
///   trim(path, startMs, endMs)      -> String output path (.mp4)
/// Passthrough export: no re-encode, so it is fast and keeps the quality.
enum VideoEditChannel {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "chitchat/video_edit", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      guard let path = args["path"] as? String else {
        result(FlutterError(code: "bad_args", message: "path is required", details: nil))
        return
      }
      let asset = AVURLAsset(url: URL(fileURLWithPath: path))
      switch call.method {
      case "concatAudio":
        // Voice note recorded with pauses: one .m4a from its segments.
        let paths = args["paths"] as? [String] ?? [path]
        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
          result(FlutterError(code: "concat_failed", message: "Could not join the recording", details: nil))
          return
        }
        var cursor = CMTime.zero
        for p in paths {
          let part = AVURLAsset(url: URL(fileURLWithPath: p))
          guard let source = part.tracks(withMediaType: .audio).first else { continue }
          let range = CMTimeRange(start: .zero, duration: part.duration)
          try? track.insertTimeRange(range, of: source, at: cursor)
          cursor = CMTimeAdd(cursor, part.duration)
        }
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
          result(FlutterError(code: "concat_failed", message: "Could not join the recording", details: nil))
          return
        }
        let out = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("voice_\(UUID().uuidString).m4a")
        export.outputURL = out
        export.outputFileType = .m4a
        export.exportAsynchronously {
          DispatchQueue.main.async {
            if export.status == .completed {
              result(out.path)
            } else {
              result(FlutterError(code: "concat_failed", message: export.error?.localizedDescription ?? "Could not join the recording", details: nil))
            }
          }
        }
      case "thumbnails":
        let count = max(1, args["count"] as? Int ?? 10)
        let height = CGFloat(args["height"] as? Double ?? 120)
        DispatchQueue.global(qos: .userInitiated).async {
          let gen = AVAssetImageGenerator(asset: asset)
          gen.appliesPreferredTrackTransform = true
          gen.maximumSize = CGSize(width: height * 2, height: height * 2)
          gen.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
          gen.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
          let seconds = CMTimeGetSeconds(asset.duration)
          var frames: [FlutterStandardTypedData] = []
          for i in 0..<count {
            let t = CMTime(seconds: seconds * (Double(i) + 0.5) / Double(count), preferredTimescale: 600)
            if let cg = try? gen.copyCGImage(at: t, actualTime: nil),
               let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.6) {
              frames.append(FlutterStandardTypedData(bytes: jpeg))
            }
          }
          DispatchQueue.main.async { result(frames) }
        }
      case "trim":
        let startMs = args["startMs"] as? Int ?? 0
        let endMs = args["endMs"] as? Int ?? 0
        // Stickers: a silent copy (only the video track).
        var source: AVAsset = asset
        if args["mute"] as? Bool == true {
          let silent = AVMutableComposition()
          if let v = asset.tracks(withMediaType: .video).first,
             let t = silent.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try? t.insertTimeRange(CMTimeRange(start: .zero, duration: asset.duration), of: v, at: .zero)
            t.preferredTransform = v.preferredTransform
          }
          source = silent
        }
        guard endMs > startMs,
              let export = AVAssetExportSession(asset: source, presetName: AVAssetExportPresetPassthrough) else {
          result(FlutterError(code: "bad_range", message: "Invalid trim range", details: nil))
          return
        }
        let out = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("trim_\(UUID().uuidString).mp4")
        export.outputURL = out
        export.outputFileType = export.supportedFileTypes.contains(.mp4) ? .mp4 : .mov
        export.timeRange = CMTimeRange(
          start: CMTime(value: CMTimeValue(startMs), timescale: 1000),
          end: CMTime(value: CMTimeValue(endMs), timescale: 1000)
        )
        export.exportAsynchronously {
          DispatchQueue.main.async {
            if export.status == .completed {
              result(out.path)
            } else {
              result(FlutterError(code: "trim_failed", message: export.error?.localizedDescription ?? "Trim failed", details: nil))
            }
          }
        }
      case "compress":
        // Smaller copy for uploading (Settings > Storage and data). The built-in
        // presets pick the size: short edge 480 -> 640x480, else 1280x720.
        let height = args["height"] as? Int ?? 720
        guard let track = asset.tracks(withMediaType: .video).first else {
          result(FlutterError(code: "compress_failed", message: "No video track", details: nil))
          return
        }
        let natural = track.naturalSize.applying(track.preferredTransform)
        let shortEdge = min(abs(natural.width), abs(natural.height))
        // Already small: send as it is.
        if Int(shortEdge) <= height {
          result(path)
          return
        }
        let wanted = height <= 480 ? AVAssetExportPreset640x480 : AVAssetExportPreset1280x720
        let preset = AVAssetExportSession.exportPresets(compatibleWith: asset).contains(wanted) ? wanted : AVAssetExportPresetMediumQuality
        guard let export = AVAssetExportSession(asset: asset, presetName: preset) else {
          result(FlutterError(code: "compress_failed", message: "Could not compress the video", details: nil))
          return
        }
        let out = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cmp_\(UUID().uuidString).mp4")
        export.outputURL = out
        export.outputFileType = .mp4
        export.shouldOptimizeForNetworkUse = true
        export.exportAsynchronously {
          DispatchQueue.main.async {
            if export.status == .completed {
              result(out.path)
            } else {
              result(FlutterError(code: "compress_failed", message: export.error?.localizedDescription ?? "Could not compress the video", details: nil))
            }
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// "Reply" on message notifications (push category MESSAGE, from
/// functions/src/messages/messages.service.ts). iOS hands a reply typed on a
/// server-sent notification to the notification delegate, which the Flutter
/// plugins do not pass on with the text, so it is sent from here. This also
/// works when the app was closed: iOS starts it in the background.
/// Everything else is passed on to the delegate that was there before.
final class NotificationReplyHandler: NSObject, UNUserNotificationCenterDelegate {
  static let category = "MESSAGE"
  static let replyAction = "reply"
  /// Same database as lib/core/firebase/firebase_providers.dart.
  static let databaseId = "chitchat-za"

  private weak var next: UNUserNotificationCenterDelegate?

  // The Firebase Messaging plugin also forwards to the delegate it found
  // before it, which can be this one: the call comes straight back. Without
  // these guards that loop recursed until the stack overflowed and the app
  // died on a notification tap (crash 17 Dec 2026). A re-entered call
  // finishes there: it owns the completion handler the plugin passed in.
  private var inWillPresent = false
  private var inDidReceive = false

  static func registerCategories() {
    let reply = UNTextInputNotificationAction(
      identifier: replyAction,
      title: "Reply",
      options: [],
      textInputButtonTitle: "Send",
      textInputPlaceholder: "Message"
    )
    let message = UNNotificationCategory(
      identifier: category,
      actions: [reply],
      intentIdentifiers: [],
      options: []
    )
    UNUserNotificationCenter.current().setNotificationCategories([message])
  }

  func install() {
    let center = UNUserNotificationCenter.current()
    guard center.delegate !== self else { return }
    next = center.delegate
    center.delegate = self
  }

  /// Shown by iOS only if Dart is not listening yet. Normally a push that
  /// arrives while the app is open is drawn by the app itself (Dart
  /// InAppNotificationOverlay) and iOS shows nothing but the badge.
  private static let showInApp: UNNotificationPresentationOptions = [.banner, .list, .sound, .badge]
  private static let inAppTypes: Set<String> = ["message", "reaction", "status_reaction"]

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let isPush = notification.request.trigger is UNPushNotificationTrigger
    let userInfo = notification.request.content.userInfo
    // Chat pushes go to the app's own banner when Dart takes them.
    let inApp = isPush
      && !inWillPresent
      && Self.inAppTypes.contains(userInfo["type"] as? String ?? "")
      && ForegroundPushChannel.shared.deliver(notification.request.content)
    let options: UNNotificationPresentationOptions = inApp ? [.badge] : Self.showInApp
    // Pushes decide here; local notifications keep the plugins' choice.
    let decide: (UNNotificationPresentationOptions) -> Void = isPush
      ? { _ in completionHandler(options) }
      : completionHandler
    if inWillPresent { return decide([]) }
    inWillPresent = true
    defer { inWillPresent = false }
    if let next = next, next.responds(to: #selector(UNUserNotificationCenterDelegate.userNotificationCenter(_:willPresent:withCompletionHandler:))) {
      // Still forwarded, so Firebase Messaging delivers onMessage to Dart.
      next.userNotificationCenter?(center, willPresent: notification, withCompletionHandler: decide)
    } else {
      decide([])
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if inDidReceive { return completionHandler() }
    inDidReceive = true
    defer { inDidReceive = false }
    let isPush = response.notification.request.trigger is UNPushNotificationTrigger
    if isPush,
       response.actionIdentifier == Self.replyAction,
       let text = (response as? UNTextInputNotificationResponse)?.userText,
       let chatId = response.notification.request.content.userInfo["chatId"] as? String {
      send(text: text, chatId: chatId, done: completionHandler)
      return
    }
    if let next = next, next.responds(to: #selector(UNUserNotificationCenterDelegate.userNotificationCenter(_:didReceive:withCompletionHandler:))) {
      next.userNotificationCenter?(center, didReceive: response, withCompletionHandler: completionHandler)
    } else {
      completionHandler()
    }
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, openSettingsFor notification: UNNotification?) {
    next?.userNotificationCenter?(center, openSettingsFor: notification)
  }

  private func send(text: String, chatId: String, done: @escaping () -> Void) {
    let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !body.isEmpty, !chatId.isEmpty else { return done() }
    // Started in the background for this reply: Dart has not configured
    // Firebase yet. FlutterFire reuses this default app when it starts.
    if FirebaseApp.app() == nil { FirebaseApp.configure() }
    guard let uid = Auth.auth().currentUser?.uid else { return done() }

    var task = UIBackgroundTaskIdentifier.invalid
    var finished = false
    let finish = {
      DispatchQueue.main.async {
        if finished { return }
        finished = true
        done()
        if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
      }
    }
    task = UIApplication.shared.beginBackgroundTask(withName: "notification-reply") { finish() }
    // Same shape as ChatRepository.sendText; the rules check it.
    Firestore.firestore(database: Self.databaseId)
      .collection("chats").document(chatId).collection("messages")
      .addDocument(data: [
        "senderId": uid,
        "type": "text",
        "text": String(body.prefix(8192)),
        "createdAt": FieldValue.serverTimestamp(),
        "deliveredTo": [String: Any](),
        "readBy": [String: Any](),
        "reactions": [String: Any](),
      ]) { error in
        if let error = error { NSLog("[push] notification reply failed: \(error)") }
        finish()
      }
    // Offline: the write is queued and syncs later; do not hold iOS waiting.
    DispatchQueue.main.asyncAfter(deadline: .now() + 20) { finish() }
  }
}

/// Whether CallKit's audio session is active, for Dart:
///   isActive() -> Bool, and "changed"(Bool) pushed to Dart on every change.
/// Kept natively because CallKit can activate it before Dart is running
/// (a call answered while the app was closed).
final class CallAudioChannel {
  static let shared = CallAudioChannel()
  private var channel: FlutterMethodChannel?
  private(set) var active = false

  func attach(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "chitchat/call_audio", binaryMessenger: messenger)
    ch.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "isActive": result(self?.active ?? false)
      default: result(FlutterMethodNotImplemented)
      }
    }
    channel = ch
  }

  func set(active: Bool) {
    DispatchQueue.main.async {
      self.active = active
      self.channel?.invokeMethod("changed", arguments: active)
    }
  }
}

/// This install's APNs device token for Dart: token() -> String?, and
/// "changed"(String) when iOS issues a new one. Saved on the device row as
/// apnsToken (lib/features/notifications/services/push_service.dart).
final class ApnsTokenChannel {
  static let shared = ApnsTokenChannel()
  private static let key = "chitchat.apnsToken"
  private var channel: FlutterMethodChannel?

  func attach(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "chitchat/apns", binaryMessenger: messenger)
    ch.setMethodCallHandler { call, result in
      switch call.method {
      case "token": result(UserDefaults.standard.string(forKey: ApnsTokenChannel.key))
      default: result(FlutterMethodNotImplemented)
      }
    }
    channel = ch
  }

  func set(token: String) {
    DispatchQueue.main.async {
      UserDefaults.standard.set(token, forKey: ApnsTokenChannel.key)
      self.channel?.invokeMethod("changed", arguments: token)
    }
  }
}

/// Pushes that arrive while the app is open, for Dart's in-app banner:
/// "message"(Map) with the push's data fields plus title and body.
final class ForegroundPushChannel {
  static let shared = ForegroundPushChannel()
  private var channel: FlutterMethodChannel?

  func attach(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "chitchat/foreground_push", binaryMessenger: messenger)
  }

  /// False when Dart is not attached, so iOS shows the notification itself.
  func deliver(_ content: UNNotificationContent) -> Bool {
    guard let channel = channel else { return false }
    var data: [String: Any] = [:]
    for (key, value) in content.userInfo {
      if let k = key as? String, k != "aps", let v = value as? String { data[k] = v }
    }
    if data["title"] == nil { data["title"] = content.title }
    if data["body"] == nil { data["body"] = content.body }
    DispatchQueue.main.async { channel.invokeMethod("message", arguments: data) }
    return true
  }
}

// MARK: - Picture-in-picture for video calls

/// Dart side: lib/features/calls/widgets/floating_call.dart (CallPip).
///   setEnabled(Bool)   a video call is going on
///   setTrack(String?)  the other person's video track (flutter_webrtc id)
/// iOS 15+ shows the other person in the system picture-in-picture window
/// when the app goes to the background during the call.
final class CallPipChannel {
  static let shared = CallPipChannel()
  private var channel: FlutterMethodChannel?
  private var pip: AnyObject?

  func attach(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "chitchat/pip", binaryMessenger: messenger)
    ch.setMethodCallHandler { [weak self] call, result in
      guard #available(iOS 15.0, *) else { return result(nil) }
      let controller = (self?.pip as? CallPip) ?? CallPip()
      self?.pip = controller
      switch call.method {
      case "setEnabled": controller.setEnabled(call.arguments as? Bool ?? false)
      case "setTrack": controller.setTrack(call.arguments as? String)
      default: return result(FlutterMethodNotImplemented)
      }
      result(nil)
    }
    channel = ch
  }
}

/// AVSampleBufferDisplayLayer as a view.
private final class SampleBufferView: UIView {
  override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
  var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
}

/// Holds the video, turned to the frame's rotation (WebRTC sends it apart).
private final class PipContainerView: UIView {
  let video = SampleBufferView()
  var rotation = 0 { didSet { setNeedsLayout() } }

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .black
    video.displayLayer.videoGravity = .resizeAspectFill
    addSubview(video)
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  override func layoutSubviews() {
    super.layoutSubviews()
    let b = bounds
    let sideways = rotation == 90 || rotation == 270
    video.bounds = sideways ? CGRect(x: 0, y: 0, width: b.height, height: b.width) : b
    video.center = CGPoint(x: b.midX, y: b.midY)
    video.transform = CGAffineTransform(rotationAngle: CGFloat(rotation) * .pi / 180)
  }
}

@available(iOS 15.0, *)
final class CallPip: NSObject, RTCVideoRenderer, AVPictureInPictureControllerDelegate {
  private let container = PipContainerView(frame: CGRect(x: 0, y: 0, width: 360, height: 640))
  /// Must sit in the app's window for iOS to start PiP from it.
  private let sourceView = UIView(frame: CGRect(x: 0, y: 0, width: 4, height: 4))
  private var controller: AVPictureInPictureController?
  private var track: RTCVideoTrack?
  private var trackId: String?
  private var enabled = false
  private var lastFrame: CFTimeInterval = 0

  func setEnabled(_ on: Bool) {
    enabled = on
    if on { setUp() } else { tearDown() }
  }

  func setTrack(_ id: String?) {
    if id == trackId, track != nil { return }
    detach()
    trackId = id
    if enabled { setUp() }
  }

  private func keyWindow() -> UIWindow? {
    UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
  }

  private func setUp() {
    if controller == nil, AVPictureInPictureController.isPictureInPictureSupported(),
       let root = keyWindow()?.rootViewController?.view {
      sourceView.isUserInteractionEnabled = false
      sourceView.backgroundColor = .clear
      root.addSubview(sourceView)
      let call = AVPictureInPictureVideoCallViewController()
      call.preferredContentSize = CGSize(width: 1080, height: 1920)
      container.frame = call.view.bounds
      container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      call.view.addSubview(container)
      let source = AVPictureInPictureController.ContentSource(activeVideoCallSourceView: sourceView, contentViewController: call)
      let c = AVPictureInPictureController(contentSource: source)
      // Leaving the app during the call opens the PiP window by itself.
      c.canStartPictureInPictureAutomaticallyFromInline = true
      c.delegate = self
      controller = c
    }
    attach()
  }

  private func tearDown() {
    controller?.stopPictureInPicture()
    controller = nil
    detach()
    sourceView.removeFromSuperview()
    container.video.displayLayer.flushAndRemoveImage()
  }

  private func attach() {
    guard track == nil, let id = trackId,
          let t = FlutterWebRTCPlugin.sharedSingleton()?.remoteTrack(forId: id) as? RTCVideoTrack else { return }
    t.add(self)
    track = t
  }

  private func detach() {
    track?.remove(self)
    track = nil
  }

  // MARK: RTCVideoRenderer (WebRTC's decode thread)

  func setSize(_ size: CGSize) {}

  func renderFrame(_ frame: RTCVideoFrame?) {
    guard let frame = frame else { return }
    // ~20 fps is plenty for the small window.
    let now = CACurrentMediaTime()
    if now - lastFrame < 0.05 { return }
    lastFrame = now
    guard let pixels = Self.pixelBuffer(frame), let sample = Self.sampleBuffer(pixels) else { return }
    let rotation = frame.rotation.rawValue
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      if self.container.rotation != rotation { self.container.rotation = rotation }
      let layer = self.container.video.displayLayer
      if layer.status == .failed { layer.flush() }
      layer.enqueue(sample)
    }
  }

  private static func pixelBuffer(_ frame: RTCVideoFrame) -> CVPixelBuffer? {
    if let cv = frame.buffer as? RTCCVPixelBuffer { return cv.pixelBuffer }
    // Software-decoded (VP8 etc.): I420 into a bi-planar buffer.
    let i420 = frame.buffer.toI420()
    let w = Int(i420.width), h = Int(i420.height)
    var out: CVPixelBuffer?
    let attrs = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
    guard CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, attrs, &out) == kCVReturnSuccess,
          let buffer = out else { return nil }
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    guard let yDst = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)?.assumingMemoryBound(to: UInt8.self),
          let uvDst = CVPixelBufferGetBaseAddressOfPlane(buffer, 1)?.assumingMemoryBound(to: UInt8.self) else { return nil }
    let yStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
    let uvStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 1)
    for row in 0..<h {
      memcpy(yDst + row * yStride, i420.dataY + row * Int(i420.strideY), w)
    }
    let cw = (w + 1) / 2, ch = (h + 1) / 2
    for row in 0..<ch {
      let u = i420.dataU + row * Int(i420.strideU)
      let v = i420.dataV + row * Int(i420.strideV)
      let dst = uvDst + row * uvStride
      for col in 0..<cw {
        dst[2 * col] = u[col]
        dst[2 * col + 1] = v[col]
      }
    }
    return buffer
  }

  private static func sampleBuffer(_ pixels: CVPixelBuffer) -> CMSampleBuffer? {
    var format: CMVideoFormatDescription?
    guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixels, formatDescriptionOut: &format) == noErr,
          let format = format else { return nil }
    var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixels, formatDescription: format,
                                                   sampleTiming: &timing, sampleBufferOut: &sample) == noErr,
          let sample = sample else { return nil }
    if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
       CFArrayGetCount(attachments) > 0 {
      let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
      CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                           Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
    return sample
  }
}

// MARK: - IntentDonationChannel
// Donates an INSendMessageIntent for every message sent so iOS surfaces the
// recipient in the share sheet contacts row (the faces row in your screenshot).
// Called from Dart via donateSendMessage() in incoming_share.dart.
final class IntentDonationChannel {
  static let shared = IntentDonationChannel()
  private var channel: FlutterMethodChannel?

  func attach(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "com.edhost.chitchat/intent_donate",
                                  binaryMessenger: messenger)
    ch.setMethodCallHandler { [weak self] call, result in
      if call.method == "donate", let args = call.arguments as? [String: Any] {
        self?.donate(args)
      }
      result(nil)
    }
    channel = ch
  }

  /// One conversation for the share sheet's people row (WhatsApp-style):
  /// args = { conversationId, name, isGroup, phone, uid, avatar (bytes) }.
  /// A direct chat is one recipient with their phone number (so iOS can match
  /// the Contacts card and show the saved name and photo); a group carries
  /// its name and photo as the group.
  private func donate(_ args: [String: Any]) {
    guard let name = args["name"] as? String, !name.isEmpty,
          let conversationId = args["conversationId"] as? String, !conversationId.isEmpty else { return }
    let isGroup = args["isGroup"] as? Bool ?? false
    let phone = args["phone"] as? String ?? ""
    let uid = args["uid"] as? String ?? conversationId
    var image: INImage? = nil
    if let bytes = args["avatar"] as? FlutterStandardTypedData, !bytes.data.isEmpty {
      image = INImage(imageData: bytes.data)
    }
    let handle = phone.isEmpty
      ? INPersonHandle(value: uid, type: .unknown)
      : INPersonHandle(value: phone, type: .phoneNumber)
    let recipient = INPerson(personHandle: handle,
                             nameComponents: nil,
                             displayName: name,
                             image: isGroup ? nil : image,
                             contactIdentifier: nil,
                             customIdentifier: uid,
                             isMe: false)
    let intent = INSendMessageIntent(recipients: [recipient],
                                     outgoingMessageType: .outgoingMessageText,
                                     content: nil,
                                     speakableGroupName: isGroup ? INSpeakableString(spokenPhrase: name) : nil,
                                     conversationIdentifier: conversationId,
                                     serviceName: nil,
                                     sender: nil,
                                     attachments: nil)
    // A person's photo travels on the INPerson; a group's on its name.
    if isGroup, let image = image {
      intent.setImage(image, forParameterNamed: \.speakableGroupName)
    }
    let interaction = INInteraction(intent: intent, response: nil)
    interaction.direction = .outgoing
    interaction.groupIdentifier = conversationId
    interaction.donate { error in
      if let error = error { NSLog("[donate] \(error.localizedDescription)") }
    }
  }
  // Get the app icon as an INImage for the badge
  private func getAppIcon() -> INImage? {
    // Try to get the app icon from the bundle
    guard let iconFiles = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any],
          let primaryIcon = iconFiles["CFBundlePrimaryIcon"] as? [String: Any],
          let iconFileNames = primaryIcon["CFBundleIconFiles"] as? [String],
          let lastIconName = iconFileNames.last,
          let appIcon = UIImage(named: lastIconName) else {
      
      // Fallback: try to load from Assets
      if let appIcon = UIImage(named: "AppIcon") {
        if let pngData = appIcon.pngData() {
          return INImage(imageData: pngData)
        }
      }
      return nil
    }
    
    // Convert UIImage to INImage
    if let pngData = appIcon.pngData() {
      return INImage(imageData: pngData)
    }
    
    return nil
  }
}



/// Numbers signed in on this phone, shared by ChitChat and ChitChat Business
/// through their App Group (group.com.edhost.chitchat, in Runner.entitlements
/// for both flavours). Each app writes its own key; `read` returns the other
/// app's numbers. Only phone numbers are shared, never tokens.
enum SharedAccountsChannel {
  private static let group = "group.com.edhost.chitchat"
  private static let prefix = "known_numbers."

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "chitchat/shared_accounts", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard let store = UserDefaults(suiteName: group) else { result([String]()); return }
      let me = prefix + (Bundle.main.bundleIdentifier ?? "app")
      switch call.method {
      case "publish":
        let numbers = ((call.arguments as? [String: Any])?["numbers"] as? [String]) ?? []
        store.set(numbers, forKey: me)
        result(nil)
      case "read":
        var out: [String] = []
        for (key, value) in store.dictionaryRepresentation() where key.hasPrefix(prefix) && key != me {
          for n in (value as? [String]) ?? [] where !out.contains(n) { out.append(n) }
        }
        result(out)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
