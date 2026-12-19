import AVFoundation
import CallKit
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Flutter
import PushKit
import UIKit
import UserNotifications
import flutter_callkit_incoming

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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChitChatCallAudio") {
      CallAudioChannel.shared.attach(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChitChatApnsToken") {
      ApnsTokenChannel.shared.attach(messenger: registrar.messenger())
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
      handle: phone.isEmpty ? callerName : phone,
      type: (p["callType"] as? String) == "video" ? 1 : 0
    )
    // Pass callerPhotoPath so the Android full-screen UI shows the caller's photo.
    if let photoUrl = p["callerPhotoPath"] as? String, !photoUrl.isEmpty {
      data.avatar = photoUrl
    }
    data.extra = ["callId": callId, "room": p["room"] as? String ?? ""]
    data.duration = 60000
    data.supportsVideo = true
    data.maximumCallGroups = 1
    data.handleType = "generic"
    data.ringtonePath = "system_ringtone_default"
    data.supportsDTMF = false
    data.supportsHolding = false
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
        guard endMs > startMs,
              let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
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

  /// Messages, reactions and status reactions show while the app is open
  /// too (banner, sound, Notification Centre), with the sender's photo from
  /// the notification extension. The functions do not push the chat the user
  /// is looking at (presence activeChat), so there is no banner for it.
  private static let showInApp: UNNotificationPresentationOptions = [.banner, .list, .sound, .badge]

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let isPush = notification.request.trigger is UNPushNotificationTrigger
    // Pushes decide here; local notifications keep the plugins' choice.
    let decide: (UNNotificationPresentationOptions) -> Void = isPush
      ? { _ in completionHandler(Self.showInApp) }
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
