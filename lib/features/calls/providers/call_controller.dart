import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show MethodChannel;

import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../app/brand_config.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/routing/routes.dart';
import '../../../core/storage/media_service.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/reaction_overlay.dart';
import '../../auth/providers/session.dart';
import '../../contacts/widgets/contact_picker.dart';
import '../data/call_repository.dart';
import '../domain/call_models.dart';
import '../services/caller_label.dart';
import '../../../core/platform/platform_info.dart';
import '../services/call_audio.dart';
import '../services/native_call_ui.dart';
import '../widgets/web_incoming_call.dart';
import '../../../core/errors/crash_report.dart';

/// ringing: waiting for the other side · connecting: answered, media starting · connected.
enum CallPhase { ringing, connecting, connected, ended }

/// Everyone on one call, me included (functions MAX_CALL_PARTICIPANTS).
const maxCallParticipants = 30;

enum CallEndReason { hangup, remote, rejected, missed, busy, failed }

/// Mic processing modes offered in the call's "..." sheet.
enum CallMicMode { standard, isolation }

@immutable
class CallSession {
  const CallSession({
    required this.callId,
    required this.room,
    required this.type,
    required this.isOutgoing,
    required this.otherUid,
    required this.otherName,
    this.otherPhotoPath,
    this.phase = CallPhase.ringing,
    this.connectedAt,
    this.micEnabled = true,
    this.cameraEnabled = false,
    this.speakerOn = false,
    this.frontCamera = true,
    this.screenShare = false,
    this.minimized = false,
    this.micMode = CallMicMode.standard,
    this.participants = const [],
    this.endReason,
    this.error,
  });

  final String callId;
  final String room;
  final CallType type;
  final bool isOutgoing;
  final String otherUid;
  final String otherName;
  final String? otherPhotoPath;
  final CallPhase phase;
  final DateTime? connectedAt;
  final bool micEnabled;
  final bool cameraEnabled;
  final bool speakerOn;
  final bool frontCamera;
  final bool screenShare;

  /// The call screen was collapsed into the top banner (pip).
  final bool minimized;
  final CallMicMode micMode;

  /// Everyone now in the call (the pair plus added participants).
  final List<String> participants;
  final CallEndReason? endReason;
  final String? error;

  bool get isVideo => type == CallType.video;
  bool get live => phase == CallPhase.ringing || phase == CallPhase.connecting || phase == CallPhase.connected;

  CallSession copyWith({
    CallPhase? phase,
    DateTime? connectedAt,
    bool? micEnabled,
    bool? cameraEnabled,
    bool? speakerOn,
    bool? frontCamera,
    bool? screenShare,
    bool? minimized,
    CallMicMode? micMode,
    List<String>? participants,
    CallEndReason? endReason,
    String? error,
  }) => CallSession(
    callId: callId,
    room: room,
    type: type,
    isOutgoing: isOutgoing,
    otherUid: otherUid,
    otherName: otherName,
    otherPhotoPath: otherPhotoPath,
    phase: phase ?? this.phase,
    connectedAt: connectedAt ?? this.connectedAt,
    micEnabled: micEnabled ?? this.micEnabled,
    cameraEnabled: cameraEnabled ?? this.cameraEnabled,
    speakerOn: speakerOn ?? this.speakerOn,
    frontCamera: frontCamera ?? this.frontCamera,
    screenShare: screenShare ?? this.screenShare,
    minimized: minimized ?? this.minimized,
    micMode: micMode ?? this.micMode,
    participants: participants ?? this.participants,
    endReason: endReason ?? this.endReason,
    error: error ?? this.error,
  );
}

/// Owns the one active call: LiveKit room, call doc listener, ringtones and
/// the native call UI (CallKit / ConnectionService via flutter_callkit_incoming).
class CallController extends Notifier<CallSession?> {
  Room? _room;
  EventsListener<RoomEvent>? _roomEvents;
  StreamSubscription<CallDoc?>? _docSub;
  /// The caller's "ring-ring" while waiting (loops).
  final _ringback = AudioPlayer();

  /// One-shot tones: hung up, busy, declined. A separate player, so a tone
  /// still loading from the last call can never play in place of the
  /// ringback (on the web it did: the caller heard the hang-up sound).
  final _effects = AudioPlayer();
  Timer? _ringTimeout;
  Future<void>? _teardownInFlight;

  /// Call being answered right now. The accept event and the cold-start
  /// resume can both fire for one tap; the second must not end the call.
  String? _answering;
  DateTime? _answerStartedAt;

  /// Bumped on room/track changes so the call screen rebuilds video views.
  /// The LiveKit room is mutable native state, so it is exposed beside
  /// [state] rather than copied into it.
  final roomVersion = ValueNotifier<int>(0);

  /// 'Good connection' / 'Poor connection' label for the call sheet.
  final connectionQuality = ValueNotifier<String>('Good connection');

  /// Reactions sent by either side; the call screen floats them up.
  final StreamController<CallReaction> _reactions =
      StreamController<CallReaction>.broadcast();
  Stream<CallReaction> reactionStream() => _reactions.stream;

  /// The LiveKit room is mutable native state, so it is read through a method
  /// rather than copied into [state].
  Room? currentRoom() => _room;

  @override
  CallSession? build() {
    ref.onDispose(() {
      unawaited(_teardown());
      unawaited(_ringback.dispose());
      unawaited(_effects.dispose());
      _reactions.close();
    });
    return null;
  }

  FunctionsApi get _api => ref.read(functionsApiProvider);

  void _pushCallRoute(String callId) {
    final router = ref.read(goRouterProvider);
    final config = router.routerDelegate.currentConfiguration;
    final target = Routes.call(callId);
    // Pushed routes sit at the end of the match list; check the top one too.
    final top = config.matches.isEmpty ? null : config.last.matchedLocation;
    if (config.uri.toString() == target || top == target) return;
    router.push(target);
  }

  // ── Outgoing ──
  Future<void> startCall(
    BuildContext context,
    String otherUid, {
    required bool video,
    String? title,
    String? photoPath,
  }) async {
    if (state != null && state!.phase != CallPhase.ended) {
      showSnack(context, 'You are already on a call.');
      return;
    }
    // A previous failed/ended call may still be releasing native WebRTC.
    await _teardown();
    if (!await _ensurePermissions(video: video)) {
      if (context.mounted) {
        showSnack(
          context,
          'Allow microphone${video ? ' and camera' : ''} access to make calls.',
          error: true,
        );
      }
      return;
    }
    // Outgoing calls do not go through CallKit: LiveKit manages audio.
    await CallAudio.instance.useAutomatic();
    final callId = const Uuid().v4();
    final profile = await ref
        .read(firestoreProvider)
        .collection('users')
        .doc(otherUid)
        .get();
    final name = title ?? (profile.data()?['displayName'] as String?) ?? 'Calling...';
    state = CallSession(
      callId: callId,
      room: 'call_$callId',
      type: video ? CallType.video : CallType.audio,
      isOutgoing: true,
      otherUid: otherUid,
      otherName: name,
      otherPhotoPath: title != null ? photoPath : profile.data()?['photoPath'] as String?,
      cameraEnabled: video,
      speakerOn: video,
    );
    if (context.mounted) _pushCallRoute(callId);
    try {
      final started = await _api.startCall(
        callId: callId,
        calleeUid: otherUid,
        type: video ? 'video' : 'audio',
      );
      if (started.status == 'busy') {
        await _finish(CallEndReason.busy, playTone: 'call-busy.wav');
        return;
      }
      _listenDoc(callId);
      unawaited(_playLoop('ringback.wav'));
      // The no-answer deadline begins when signaling starts, not only after
      // LiveKit connects. A slow TURN/ICE connection cannot ring forever.
      _ringTimeout = Timer(const Duration(seconds: 65), () {
        if (state?.phase == CallPhase.ringing) unawaited(hangUp());
      });
      await _connectMedia(started.room);
    } catch (e) {
      state = state?.copyWith(
        phase: CallPhase.ended,
        endReason: CallEndReason.failed,
        error: AppException.from(e).message,
      );
      await _stopTones();
      await _teardown();
    }
  }

  /// Group call: ring the first person, then add the rest to the same call.
  /// The call screen shows [title] (the group name) instead of one person.
  Future<void> startGroupCall(
    BuildContext context,
    List<String> uids, {
    required bool video,
    String? title,
    String? photoPath,
  }) async {
    if (uids.isEmpty) return;
    // Up to [maxCallParticipants] people, me included (the server enforces it too).
    final invite = uids.take(maxCallParticipants - 1).toList();
    await startCall(context, invite.first, video: video, title: title, photoPath: photoPath);
    final s = state;
    if (s == null || s.phase == CallPhase.ended || invite.length == 1) return;
    await Future.wait(invite.skip(1).map((u) => _api.addCallParticipant(s.callId, u).catchError((_) {})));
  }

  // ── Incoming ──
  /// Answer from the in-app ringer or from the native call UI.
  Future<void> answer(String callId, {BuildContext? context}) async {
    if (_answering == callId || state?.callId == callId) return;
    _answering = callId;
    _answerStartedAt = DateTime.now();
    try {
      await _answer(callId);
    } finally {
      _answering = null;
    }
  }

  Future<void> _answer(String callId) async {
    final t0 = DateTime.now();
    void step(String what) => debugPrint('[call] answer $callId +${DateTime.now().difference(t0).inMilliseconds}ms: $what');
    step('start');
    // Woken by CallKit, the sign-in may still be restoring.
    final me = await _signedInUid();
    step(me == null ? 'not signed in' : 'signed in');
    final CallDoc? doc;
    try {
      doc = await ref.read(callRepositoryProvider).getCall(callId);
    } catch (e) {
      step('could not read the call: $e');
      await NativeCallUi.endCall(callId);
      return;
    }
    // The original callee answers a ringing call; someone added to a group
    // call answers while the call is live (it may be answered already).
    final canAnswer = doc != null &&
        ((doc.calleeId == me && doc.status == CallDocStatus.ringing) ||
            (me != null && doc.ringingFor.contains(me) && doc.isLive));
    if (!canAnswer) {
      step('not answerable (status ${doc?.status}, me ${me != null})');
      if (state?.callId != callId) await NativeCallUi.endCall(callId);
      return;
    }
    final video = doc.type == CallType.video;
    // Microphone first: answering without it would be a silent call.
    final allowed = await _ensurePermissions(video: video)
        .timeout(const Duration(seconds: 8), onTimeout: () => true);
    if (!allowed) {
      step('microphone refused');
      await reject(callId);
      return;
    }
    // Tell the server (and so the caller) right away. Everything after this
    // is local and must not be able to keep the caller on "Calling...".
    state = CallSession(
      callId: callId,
      room: doc.room,
      type: doc.type,
      isOutgoing: false,
      otherUid: doc.callerId,
      otherName: doc.caller.displayName,
      otherPhotoPath: doc.caller.photoPath,
      phase: CallPhase.connecting,
      cameraEnabled: video,
      speakerOn: video,
      participants: doc.participants,
    );
    // Open the call screen the moment Answer is tapped ("Connecting..."),
    // in the app or from CallKit's banner, not after the network work below.
    state = state!.copyWith(minimized: false);
    _pushCallRoute(callId);
    step('call screen opened');
    try {
      await _api.answerCall(callId).timeout(const Duration(seconds: 15));
      step('answered on the server');
    } catch (e, st) {
      step('answerCall failed: $e');
      unawaited(reportError(e, st, reason: 'answerCall failed'));
      state = state?.copyWith(error: AppException.from(e).message);
      await _finish(CallEndReason.failed);
      return;
    }
    // A previous call may still be releasing its room and audio. Before the
    // listeners below: teardown cancels them.
    await _teardown().timeout(const Duration(seconds: 5), onTimeout: () {});
    // Again, in case the app was still starting when the first push ran.
    _pushCallRoute(callId);
    _listenDoc(callId);
    unawaited(_stopTones());
    // The caller's saved name (contacts) for the call screen; best effort.
    unawaited(callerLabel(phone: doc.caller.phoneNumber, uid: doc.callerId, fallback: doc.caller.displayName)
        .then((name) {
      final s = state;
      if (s != null && s.callId == callId && s.otherName != name) {
        state = CallSession(
          callId: s.callId, room: s.room, type: s.type, isOutgoing: s.isOutgoing,
          otherUid: s.otherUid, otherName: name, otherPhotoPath: s.otherPhotoPath,
          phase: s.phase, connectedAt: s.connectedAt, micEnabled: s.micEnabled,
          cameraEnabled: s.cameraEnabled, speakerOn: s.speakerOn, frontCamera: s.frontCamera,
          screenShare: s.screenShare, minimized: s.minimized, micMode: s.micMode,
          participants: s.participants, endReason: s.endReason, error: s.error,
        );
      }
    }).catchError((_) {}));
    try {
      // iOS answers every incoming call through CallKit, which activates the
      // audio session; LiveKit waits for it (services/call_audio.dart).
      await CallAudio.instance.beginCallKitCall().timeout(const Duration(seconds: 5), onTimeout: () {});
      step('audio handed to CallKit');
      await _connectMedia(doc.room);
      step('media connected (phase ${state?.phase})');
      await NativeCallUi.setCallConnected(callId);
    } catch (e, st) {
      step('media failed: $e');
      unawaited(reportError(e, st, reason: 'answer media failed'));
      state = state?.copyWith(error: AppException.from(e).message);
      // Ends CallKit and the call on the server, so the caller is not left
      // on a line that looks answered but is silent.
      await _finish(CallEndReason.failed);
    }
  }

  /// The signed-in uid, waiting up to [timeout] while the session restores.
  Future<String?> _signedInUid({Duration timeout = const Duration(seconds: 10)}) async {
    final end = DateTime.now().add(timeout);
    while (true) {
      final uid = ref.read(currentUidProvider);
      if (uid != null || DateTime.now().isAfter(end)) return uid;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  Future<void> reject(String callId) async {
    await _stopTones();
    await NativeCallUi.endCall(callId);
    try {
      await _api.rejectCall(callId);
    } catch (_) {}
  }

  /// Show the native incoming-call UI (push in background, or app open).
  Future<void> showIncoming(CallDoc doc) async {
    if (state != null && state!.phase != CallPhase.ended) {
      return; // busy on another call
    }
    final brand = ref.read(brandProvider);

    // Resolve the caller's photo to a download URL for the Android call screen.
    // Silently ignored on failure — the call still rings without the photo.
    String? avatarUrl;
    if (doc.caller.photoPath != null) {
      try {
        avatarUrl = await ref
            .read(mediaServiceProvider)
            .url(doc.caller.photoPath!);
      } catch (_) {}
    }

    final label = await callerLabel(
      phone: doc.caller.phoneNumber,
      uid: doc.callerId,
      fallback: doc.caller.displayName,
    );
    if (kIsWeb) {
      // No native call screen in a browser: ring in the app.
      final ctx = ref.read(goRouterProvider).routerDelegate.navigatorKey.currentContext;
      if (ctx != null && ctx.mounted) unawaited(showWebIncomingCall(ctx, doc, label));
      return;
    }
    final params = CallKitParams(
      id: doc.id,
      nameCaller: label,
      appName: brand.appName,
      handle: doc.caller.phoneNumber ?? label,
      type: doc.type == CallType.video ? 1 : 0,
      duration: 60000,
      // Show the caller's photo on the Android full-screen incoming-call UI.
      avatar: avatarUrl,
      extra: {'callId': doc.id, 'room': doc.room},
      android: const AndroidParams(
        isCustomNotification: true,
        isShowLogo: false,
        // ic_notification.png ships per flavor (drawable-*/ic_notification.png)
        // and is used by the plugin as the status-bar small icon.
        ringtonePath: 'system_ringtone_default',
        backgroundColor: '#0A2463',
        actionColor: '#3E92CC',
        textColor: '#ffffff',
        incomingCallNotificationChannelName: 'Incoming calls',
        missedCallNotificationChannelName: 'Missed calls',
        isShowFullLockedScreen: true,
        textAccept: 'Answer',
        textDecline: 'Decline',
      ),
      ios: IOSParams(
        handleType: 'generic',
        supportsVideo: true,
        maximumCallGroups: 1,
        maximumCallsPerCallGroup: 1,
        audioSessionMode: doc.type == CallType.video
            ? 'videoChat'
            : 'voiceChat',
        audioSessionActive: true,
        supportsDTMF: false,
        supportsHolding: false,
        supportsGrouping: false,
        supportsUngrouping: false,
        ringtonePath: 'system_ringtone_default',
      ),
    );
    await NativeCallUi.showIncoming(params);
  }

  /// Wire native call UI events (call once at start-up).
  /// A call answered on the lock screen can cold-start the app before Dart
  /// listens for CallKit events. Once signed in, pick that call up.
  Future<void> resumeAcceptedCall() async {
    if (state?.live ?? false) return;
    try {
      final calls = await NativeCallUi.activeCalls();
      final accepted = calls
          .where((c) => c.isAccepted && c.id.isNotEmpty)
          .firstOrNull;
      if (accepted != null) await answer(accepted.id);
    } catch (_) {
      // Nothing to resume.
    }
  }

  void attachCallKitEvents() {
    NativeCallUi.events.listen((event) async {
      switch (event) {
        case CallEventActionCallAccept(:final callKitParams):
          await answer(callKitParams.id);
        case CallEventActionCallDecline(:final callKitParams):
          await reject(callKitParams.id);
        case CallEventActionCallEnded(:final callKitParams):
          // Some platforms report "ended" for the ringer as it hands over to
          // the in-app call. That is not the user hanging up.
          final started = _answerStartedAt;
          final handingOver = state?.phase == CallPhase.connecting &&
              started != null &&
              DateTime.now().difference(started) < const Duration(seconds: 5);
          if (state?.callId == callKitParams.id &&
              state?.phase != CallPhase.ended &&
              !handingOver) {
            await hangUp();
          }
        case CallEventActionCallTimeout():
          break; // the server marks it missed
        default:
          break;
      }
    });
  }

  // ── In-call controls ──
  Future<void> hangUp() async {
    final s = state;
    if (s == null || s.phase == CallPhase.ended) {
      await _teardown();
      return;
    }
    unawaited(_api.endCall(s.callId).catchError((_) {}));
    // _finish owns CallKit + WebRTC cleanup in one idempotent path.
    await _finish(CallEndReason.hangup, playTone: 'call-ended.wav');
  }

  /// Collapse the call into the banner pinned above every screen (pip).
  /// The call screen closes itself (see CallScreen); this only flips state.
  void minimize() {
    final s = state;
    if (s == null || !s.live) return;
    state = s.copyWith(minimized: true);
  }

  /// The app came to the foreground (opened from CallKit's call screen, the
  /// lock screen or the app switcher): show the live call instead of leaving
  /// it hidden, and pick up a call answered in CallKit while the app missed
  /// the event.
  Future<void> onAppResumed() async {
    final s = state;
    if (s != null && s.live) {
      state = s.copyWith(minimized: false);
      _pushCallRoute(s.callId);
      return;
    }
    await resumeAcceptedCall();
  }

  /// The banner was tapped: bring the full call screen back.
  void reopen() {
    final s = state;
    if (s == null || !s.live) return;
    state = s.copyWith(minimized: false);
    _pushCallRoute(s.callId);
  }

  Future<void> toggleMic() async {
    final s = state;
    if (s == null) return;
    final enabled = !s.micEnabled;
    // Outgoing calls do not start capture until the other side accepts.
    if (!(s.isOutgoing && s.phase == CallPhase.ringing && enabled)) {
      await _room?.localParticipant?.setMicrophoneEnabled(enabled);
    }
    state = s.copyWith(micEnabled: enabled);
  }

  Future<void> toggleCamera() async {
    final s = state;
    if (s == null) return;
    if (!s.cameraEnabled && !await Permission.camera.request().isGranted) {
      return;
    }
    await _room?.localParticipant?.setCameraEnabled(!s.cameraEnabled);
    state = s.copyWith(cameraEnabled: !s.cameraEnabled);
    roomVersion.value++;
  }

  Future<void> toggleSpeaker() async {
    final s = state;
    if (s == null) return;
    await AudioManager.instance.setSpeakerOutputPreferred(
      !s.speakerOn,
      force: true,
    );
    state = s.copyWith(speakerOn: !s.speakerOn);
  }

  Future<void> switchCamera() async {
    final s = state;
    if (s == null) return;
    final track =
        _room?.localParticipant?.videoTrackPublications.firstOrNull?.track;
    if (track is LocalVideoTrack) {
      await track.setCameraPosition(
        s.frontCamera ? CameraPosition.back : CameraPosition.front,
      );
      state = s.copyWith(frontCamera: !s.frontCamera);
      roomVersion.value++;
    }
  }

  /// Publish the device screen into the call. iOS needs the ReplayKit
  /// broadcast started first; both raise on failure, reported to the caller.
  Future<bool> toggleScreenShare() async {
    final s = state;
    if (s == null) return false;
    final want = !s.screenShare;
    if (want && PlatformInfo.isAndroid && !await _prepareAndroidScreenShare()) {
      return false;
    }
    try {
      await _room?.localParticipant
          ?.setScreenShareEnabled(want)
          .timeout(const Duration(seconds: 8));
      // Read state again: the capture prompt may have been open for a while.
      final now = state;
      if (now != null) state = now.copyWith(screenShare: want);
      roomVersion.value++;
      if (!want) unawaited(_stopScreenShareService());
      return true;
    } catch (_) {
      if (want) unawaited(_stopScreenShareService());
      return false;
    }
  }

  static const _screenShareChannel = MethodChannel('chitchat/screen_share');

  /// Android allows screen capture only while a foreground service of type
  /// mediaProjection runs, and Android 14+ starts that service only after the
  /// user accepted the capture prompt. So: prompt first (flutter_webrtc keeps
  /// the grant and the next getDisplayMedia uses it without asking again),
  /// then start ScreenShareService and wait until it is in the foreground.
  Future<bool> _prepareAndroidScreenShare() async {
    try {
      // Thin livekit wrapper over flutter_webrtc's Helper.requestCapturePermission.
      // ignore: experimental_member_use
      if (!await Hardware.instance.requestCapturePermission()) return false;
      if (!(state?.live ?? false)) return false; // the call ended meanwhile
      final started = await _screenShareChannel
          .invokeMethod<bool>('startService')
          .timeout(const Duration(seconds: 5));
      if (started ?? false) return true;
    } catch (e) {
      debugPrint('[call] screen share setup failed: $e');
    }
    unawaited(_stopScreenShareService());
    return false;
  }

  /// Stops ScreenShareService (screen sharing turned off, or the call ended).
  Future<void> _stopScreenShareService() async {
    if (!PlatformInfo.isAndroid) return;
    try {
      await _screenShareChannel.invokeMethod<void>('stopService');
    } catch (_) {}
  }

  void setMicMode(CallMicMode mode) {
    final s = state;
    if (s == null) return;
    state = s.copyWith(micMode: mode);
  }

  /// Send an emoji reaction to everyone on the call (LiveKit data channel)
  /// and float it locally right away.
  Future<void> sendReaction(String emoji) async {
    final s = state;
    if (s == null) return;
    final me = ref.read(meProvider);
    final payload = utf8.encode(
      jsonEncode({'emoji': emoji, 'name': me.bestName}),
    );
    try {
      await _room?.localParticipant?.publishData(payload, reliable: false);
    } catch (_) {}
    _reactions.add(CallReaction(emoji: emoji, name: me.bestName));
  }

  /// Ring one more contact into the current call (group call).
  Future<void> addParticipant(BuildContext context) async {
    final s = state;
    if (s == null || !s.live) return;
    final picked = await pickContacts(
      context,
      title: 'Add to call',
      initial: const [],
      disabled: {
        for (final p in {...s.participants, s.otherUid})
          if (p.isNotEmpty) p: 'Already on this call',
      },
    );
    if (picked == null || picked.isEmpty || !context.mounted) return;
    final now = state;
    if (now == null || !now.live) return;
    final free = maxCallParticipants - now.participants.length;
    if (free <= 0) {
      showSnack(context, 'A call can have up to $maxCallParticipants people.', error: true);
      return;
    }
    final invite = picked.take(free).toList();
    // One failure (busy, privacy) must not hide the ones that worked.
    final errors = <String>[];
    var added = 0;
    await runWithProgress(
      context,
      () => Future.wait(invite.map((uid) async {
        try {
          await _api.addCallParticipant(now.callId, uid);
          added++;
        } catch (e) {
          errors.add(AppException.from(e).message);
        }
      })),
      label: 'Adding to the call...',
    );
    if (!context.mounted) return;
    final skipped = picked.length - invite.length;
    if (errors.isEmpty && skipped == 0) {
      showSnack(context, added == 1 ? 'Ringing 1 person' : 'Ringing $added people');
    } else {
      final parts = [
        if (added > 0) 'Ringing $added',
        if (errors.isNotEmpty) errors.first,
        if (skipped > 0) '$skipped not added: the limit is $maxCallParticipants people',
      ];
      showSnack(context, parts.join(' · '), error: added == 0);
    }
  }

  /// The call screen closed after the call ended.
  void dismiss() {
    if (state?.phase == CallPhase.ended) state = null;
  }

  // ── Internals ──
  Future<bool> _ensurePermissions({required bool video}) async {
    final mic = await Permission.microphone.request();
    // Android 12+: needed to route audio to Bluetooth headsets. Refusing
    // only keeps audio on the phone, so the result is not checked.
    if (PlatformInfo.isAndroid) await Permission.bluetoothConnect.request();
    if (!mic.isGranted) return false;
    if (video) await Permission.camera.request();
    return true;
  }

  Future<void> _connectMedia(String roomName) async {
    final s = state;
    if (s == null) return;
    final token = await _api.liveKitToken(roomName);
    final room = Room(
      roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true),
    );
    _room = room;
    _roomEvents = room.createListener()
      ..on<ParticipantConnectedEvent>((_) => _onRemoteJoined())
      ..on<TrackSubscribedEvent>((_) {
        _onRemoteJoined();
        roomVersion.value++;
      })
      ..on<TrackUnsubscribedEvent>((_) => roomVersion.value++)
      ..on<TrackMutedEvent>((_) => roomVersion.value++)
      ..on<TrackUnmutedEvent>((_) => roomVersion.value++)
      ..on<ParticipantConnectionQualityUpdatedEvent>((e) {
        connectionQuality.value = switch (e.connectionQuality) {
          ConnectionQuality.excellent || ConnectionQuality.good =>
            'Good connection',
          ConnectionQuality.poor || ConnectionQuality.lost =>
            'Poor connection',
          _ => 'Connecting...',
        };
        roomVersion.value++;
      })
      ..on<DataReceivedEvent>((e) {
        try {
          final m = jsonDecode(utf8.decode(e.data));
          if (m is Map && m['emoji'] is String) {
            _reactions.add(
              CallReaction(emoji: m['emoji'] as String, name: m['name'] as String?),
            );
          }
        } catch (_) {}
      })
      ..on<ParticipantDisconnectedEvent>((_) {
        // The other side left the room: the call is over once everyone has.
        if (state?.phase == CallPhase.connected &&
            room.remoteParticipants.isEmpty) {
          unawaited(hangUp());
        } else {
          roomVersion.value++;
        }
      })
      ..on<RoomDisconnectedEvent>((e) {
        if (state != null &&
            state!.phase != CallPhase.ended &&
            e.reason != DisconnectReason.clientInitiated) {
          unawaited(_finish(CallEndReason.failed));
        }
      });
    try {
      await room.connect(token.url, token.token);
      final participant = room.localParticipant;
      if (participant == null) {
        debugPrint('[call] No local participant after connect');
        await _finish(CallEndReason.failed);
        return;
      }
      // The caller stays silent while ringing; capture starts on accept.
      // State may have changed to connecting while ICE was negotiating.
      final current = state ?? s;
      await participant.setMicrophoneEnabled(
        !(current.isOutgoing && current.phase == CallPhase.ringing) && current.micEnabled,
      );
      if (current.isVideo) await participant.setCameraEnabled(current.cameraEnabled);
      await AudioManager.instance.setSpeakerOutputPreferred(
        current.speakerOn,
        force: true,
      );
      await WakelockPlus.enable();
      if (room.remoteParticipants.isNotEmpty) _onRemoteJoined();
      roomVersion.value++;
    } catch (e, stack) {
      debugPrint('[call] LiveKit connection failed: $e');
      reportError(
        e,
        stack,
        reason: 'LiveKit room.connect failed',
      );
      await _finish(CallEndReason.failed);
    }
  }

  void _onRemoteJoined() {
    final s = state;
    if (s == null ||
        s.phase == CallPhase.connected ||
        s.phase == CallPhase.ended) {
      return;
    }
    // Still ringing until answered.
    if (s.isOutgoing && s.phase == CallPhase.ringing) return;
    _stopTones();
    _ringTimeout?.cancel();
    state = s.copyWith(phase: CallPhase.connected, connectedAt: DateTime.now());
  }

  void _listenDoc(String callId) {
    _docSub?.cancel();
    _docSub = ref.read(callRepositoryProvider).watchCall(callId).listen((doc) {
      final s = state;
      if (doc == null || s == null || s.callId != callId) return;
      if (doc.participants.isNotEmpty) {
        state = state!.copyWith(participants: doc.participants);
      }
      switch (doc.status) {
        case CallDocStatus.accepted:
          if (s.phase == CallPhase.ringing) {
            unawaited(_stopTones());
            state = s.copyWith(phase: CallPhase.connecting);
            final mic = state?.micEnabled ?? true;
            unawaited(_room?.localParticipant?.setMicrophoneEnabled(mic) ?? Future.value());
            if (_room?.remoteParticipants.isNotEmpty ?? false) {
              state = state!.copyWith(
                phase: CallPhase.connected,
                connectedAt: DateTime.now(),
              );
            }
          }
        case CallDocStatus.rejected:
          unawaited(_finish(CallEndReason.rejected, playTone: 'call-rejected.wav'));
        case CallDocStatus.missed:
          unawaited(_finish(CallEndReason.missed));
        case CallDocStatus.ended:
          if (s.phase != CallPhase.ended) {
            unawaited(_finish(CallEndReason.remote, playTone: 'call-ended.wav'));
          }
        case CallDocStatus.busy:
          unawaited(_finish(CallEndReason.busy, playTone: 'call-busy.wav'));
        default:
          break;
      }
    }, onError: (_) {
      // After leaving a group call this device can no longer read the doc.
    });
  }

  Future<void> _finish(CallEndReason reason, {String? playTone}) async {
    final s = state;
    if (s == null || s.phase == CallPhase.ended) {
      await _teardown();
      return;
    }
    // Change state first so simultaneous CallKit/doc/room callbacks collapse
    // into this single cleanup run.
    state = s.copyWith(phase: CallPhase.ended, endReason: reason, minimized: false);
    // Media failed on this side: end it for the other person too, instead of
    // leaving them on a call that looks connected but is silent.
    if (reason == CallEndReason.failed) unawaited(_api.endCall(s.callId).catchError((_) {}));
    await _stopTones();
    // Stop native capture before ending CallKit. This makes iOS remove the
    // orange microphone indicator immediately when End is tapped.
    await _teardown();
    try {
      await NativeCallUi.endCall(s.callId);
    } catch (_) {}
    if (playTone != null) unawaited(_playOnce(playTone));
  }

  /// Idempotent teardown: callers share one in-flight cleanup. Crucially,
  /// local tracks are stopped before any network disconnect work.
  Future<void> _teardown() {
    final existing = _teardownInFlight;
    if (existing != null) return existing;
    final future = _performTeardown();
    _teardownInFlight = future;
    unawaited(future.whenComplete(() {
      if (identical(_teardownInFlight, future)) _teardownInFlight = null;
    }));
    return future;
  }

  Future<void> _performTeardown() async {
    _ringTimeout?.cancel();
    _ringTimeout = null;

    final docSub = _docSub;
    _docSub = null;
    if (docSub != null) {
      try {
        await docSub.cancel();
      } catch (_) {}
    }

    final events = _roomEvents;
    _roomEvents = null;
    if (events != null) {
      try {
        await events.dispose();
      } catch (_) {}
    }

    final room = _room;
    _room = null;
    if (room != null) {
      final local = room.localParticipant;
      if (local != null) {
        // Mute first, then stop every native MediaStreamTrack. We do not rely
        // solely on ICE/TURN disconnect to release the microphone.
        try {
          await local.setMicrophoneEnabled(false).timeout(const Duration(seconds: 2));
        } catch (_) {}
        try {
          await local.setCameraEnabled(false).timeout(const Duration(seconds: 2));
        } catch (_) {}
        try {
          await local.setScreenShareEnabled(false).timeout(const Duration(seconds: 2));
        } catch (_) {}
        final tracks = local.trackPublications.values.map((p) => p.track).whereType<LocalTrack>().toList();
        for (final track in tracks) {
          try {
            await track.stop().timeout(const Duration(seconds: 2));
          } catch (_) {}
        }
        try {
          await local.unpublishAllTracks().timeout(const Duration(seconds: 4));
        } catch (_) {}
      }
      try {
        await room.disconnect();
      } catch (e) {
        debugPrint('[call] room.disconnect failed: $e');
      } finally {
        // dispose() runs LiveKit's _cleanUp again and NativeAudioManagement.stop;
        // it must run even if disconnect throws.
        try {
          await room.dispose();
        } catch (e) {
          debugPrint('[call] room.dispose failed: $e');
        }
      }
    }

    try {
      await AudioManager.instance.setSpeakerOutputPreferred(false, force: true);
    } catch (_) {}
    try {
      await WakelockPlus.disable();
    } catch (_) {}
    await CallAudio.instance.useAutomatic();
    // Clean up the MediaProjection foreground service if screen sharing was active.
    unawaited(_stopScreenShareService());
    roomVersion.value++;
  }

  Future<void> _playLoop(String asset) async {
    try {
      await _effects.stop();
      await _ringback.setLoopMode(LoopMode.one);
      await _ringback.setAsset('assets/$asset');
      unawaited(_ringback.play());
    } catch (_) {}
  }

  Future<void> _playOnce(String asset) async {
    try {
      await _ringback.stop();
      await _effects.setLoopMode(LoopMode.off);
      await _effects.setAsset('assets/$asset');
      unawaited(_effects.play());
    } catch (_) {}
  }

  Future<void> _stopTones() async {
    try {
      await Future.wait([_ringback.stop(), _effects.stop()]);
    } catch (_) {}
  }
}

final callControllerProvider = NotifierProvider<CallController, CallSession?>(
  CallController.new,
);
