import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show MethodChannel;

import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show Helper;
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart' hide ConnectionState;
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/data_saver/data_saver.dart';
import '../../../core/data_saver/usage_meter.dart';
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
import '../data/call_data_mode.dart';
import '../data/call_repository.dart';
import '../domain/call_models.dart';
import '../services/caller_label.dart';
import '../../profile/providers/display_name.dart';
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
    this.remoteOnHold = false,
    this.nativeCallId,
    this.endReason,
    this.error,
    this.signaling = false,
    this.reached = false,
    this.reconnecting = false,
  });

  /// Outgoing, before the server took the call: "Connecting...".
  final bool signaling;

  /// Outgoing: the other phone has the invitation (ackCall), so it rings:
  /// "Ringing...". Until then "Calling..." (a push accepted by FCM or APNs
  /// is not proof that a phone is ringing).
  final bool reached;

  /// The media connection dropped and is being restored: "Reconnecting...".
  final bool reconnecting;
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

  /// The other side put this call on hold (they answered another call).
  final bool remoteOnHold;

  /// The phone's call UI (CallKit) entry for this call. Differs from [callId]
  /// after my call was merged into another one: the phone keeps its entry.
  final String? nativeCallId;
  String get nativeId => nativeCallId ?? callId;
  final CallEndReason? endReason;
  final String? error;

  bool get isVideo => type == CallType.video;
  bool get live =>
      phase == CallPhase.ringing ||
      phase == CallPhase.connecting ||
      phase == CallPhase.connected;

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
    bool? remoteOnHold,
    CallEndReason? endReason,
    String? error,
    bool? signaling,
    bool? reached,
    bool? reconnecting,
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
    remoteOnHold: remoteOnHold ?? this.remoteOnHold,
    nativeCallId: nativeCallId,
    endReason: endReason ?? this.endReason,
    error: error ?? this.error,
    signaling: signaling ?? this.signaling,
    reached: reached ?? this.reached,
    reconnecting: reconnecting ?? this.reconnecting,
  );
}

/// The call on hold while another one is answered (call waiting). Its media
/// is disconnected; the call itself stays live on the server (heldBy).
class HeldCall extends Notifier<CallSession?> {
  @override
  CallSession? build() => null;
  void set(CallSession? s) => state = s;
}

final heldCallProvider = NotifierProvider<HeldCall, CallSession?>(HeldCall.new);

/// Owns the one active call: LiveKit room, call doc listener, ringtones and
/// the native call UI (CallKit / ConnectionService via flutter_callkit_incoming).
class CallController extends Notifier<CallSession?> {
  Room? _room;
  EventsListener<RoomEvent>? _roomEvents;
  StreamSubscription<CallDoc?>? _docSub;

  /// Watches the call on hold, to drop it if the other side hangs up.
  StreamSubscription<CallDoc?>? _heldDocSub;

  /// The held call's LiveKit room, still connected with my mic and camera off
  /// and their audio and video paused. Staying in the room is what keeps the
  /// call alive on the other phone (any app version sees me still there, just
  /// muted), and makes Resume instant.
  Room? _heldRoom;

  /// The caller's "ring-ring" while waiting (loops).
  final _ringback = AudioPlayer();

  /// One-shot tones: hung up, busy, declined. A separate player, so a tone
  /// still loading from the last call can never play in place of the
  /// ringback (on the web it did: the caller heard the hang-up sound).
  final _effects = AudioPlayer();

  /// Played to me while the other side has me on hold (loops).
  final _holdTone = AudioPlayer();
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
      unawaited(_closeRoom(_heldRoom));
      unawaited(_ringback.dispose());
      unawaited(_effects.dispose());
      unawaited(_holdTone.dispose());
      _reactions.close();
    });
    return null;
  }

  FunctionsApi get _api => ref.read(functionsApiProvider);

  /// This call saves data (callDataModeProvider, set when it connects).
  bool _saveData = false;

  /// The master data switch kept the audio bitrate low on this call.
  bool _lowAudio = false;

  void _pushCallRoute(String callId) {
    final router = ref.read(goRouterProvider);
    final config = router.routerDelegate.currentConfiguration;
    final target = Routes.call(callId);
    // Pushed routes sit at the end of the match list; check the top one too.
    final top = config.matches.isEmpty ? null : config.last.matchedLocation;
    if (config.uri.toString() == target || top == target) return;
    // Switching calls (hold / resume): replace the other call's screen.
    if (top != null && top.startsWith('/call/')) {
      router.pushReplacement(target);
    } else {
      router.push(target);
    }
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
    final callId = const Uuid().v4();
    final profile = await ref
        .read(firestoreProvider)
        .collection('users')
        .doc(otherUid)
        .get();
    // The name I saved them under (else their number), not the one they chose.
    final saved = ref.read(displayNameProvider(otherUid));
    final name =
        title ??
        (saved.isNotEmpty
            ? saved
            : (profile.data()?['displayName'] as String?) ?? 'Calling...');
    state = CallSession(
      callId: callId,
      room: 'call_$callId',
      type: video ? CallType.video : CallType.audio,
      isOutgoing: true,
      otherUid: otherUid,
      otherName: name,
      otherPhotoPath: title != null
          ? photoPath
          : profile.data()?['photoPath'] as String?,
      cameraEnabled: video,
      speakerOn: video,
      signaling: true,
    );
    if (context.mounted) _pushCallRoute(callId);
    // iOS: the call goes into CallKit like an answered one, so a phone call
    // coming in offers "Hold & Accept" and only puts this call on hold.
    // CallKit then owns the audio session (services/call_audio.dart).
    if (PlatformInfo.isIOS) {
      try {
        await NativeCallUi.startOutgoing(
          _callKitParams(
            id: callId,
            name: name,
            handle: (profile.data()?['phoneNumber'] as String?) ?? name,
            video: video,
            room: 'call_$callId',
          ),
        );
        await CallAudio.instance.beginCallKitCall().timeout(
          const Duration(seconds: 5),
          onTimeout: () {},
        );
      } catch (e) {
        debugPrint('[call] CallKit start failed: $e');
        await CallAudio.instance.useAutomatic();
      }
    } else {
      await CallAudio.instance.useAutomatic();
    }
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
      if (state?.callId == callId) state = state!.copyWith(signaling: false);
      _listenDoc(callId);
      // "Calling..." is silent; the ringback starts once their phone rings
      // (the call doc's reachedAt, see _listenDoc).
      // The no-answer deadline begins when signaling starts, not only after
      // LiveKit connects. A slow TURN/ICE connection cannot ring forever.
      _ringTimeout = Timer(const Duration(seconds: 65), () {
        if (state?.phase == CallPhase.ringing) {
          unawaited(hangUp(reason: CallEndReason.missed));
        }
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

  /// Switch the active call from the other device to this one.
  /// Shows a confirmation modal first (handled in the UI). On confirm,
  /// rejoins the same call on this device — `joinOngoing` gets a fresh
  /// LiveKit token and the other device is disconnected from the room.
  Future<void> switchToThisDevice(BuildContext context) async {
    final s = state;
    if (s == null || !s.live) return;
    await joinOngoing(context, s.callId, title: s.otherName);
  }

  /// Join a call that is still going, from call history (I was added to it
  /// and missed the ringing). [title] is the people on it ("A, B & C").
  Future<void> joinOngoing(
    BuildContext context,
    String callId, {
    required String title,
  }) async {
    if (state?.live ?? false) {
      showSnack(context, 'You are already on a call.');
      return;
    }
    await _teardown();
    final ({String room, String type}) joined;
    try {
      joined = await _api.joinCall(callId).timeout(const Duration(seconds: 15));
    } catch (e) {
      if (context.mounted) {
        showSnack(context, AppException.from(e).message, error: true);
      }
      return;
    }
    final video = joined.type == 'video';
    if (!await _ensurePermissions(video: video)) {
      unawaited(_api.endCall(callId).catchError((_) {}));
      if (context.mounted) {
        showSnack(
          context,
          'Allow microphone access to join the call.',
          error: true,
        );
      }
      return;
    }
    CallDoc? doc;
    try {
      doc = await ref.read(callRepositoryProvider).getCall(callId);
    } catch (_) {}
    final me = ref.read(currentUidProvider);
    final other = doc == null
        ? ''
        : (doc.callerId != me ? doc.callerId : doc.calleeId);
    // Joined from here like a call I make: in CallKit on iOS (hold works).
    state = CallSession(
      callId: callId,
      room: joined.room,
      type: video ? CallType.video : CallType.audio,
      isOutgoing: true,
      otherUid: other,
      otherName: title,
      phase: CallPhase.connecting,
      cameraEnabled: video,
      speakerOn: video,
      participants: doc?.participants ?? const [],
    );
    if (context.mounted) _pushCallRoute(callId);
    if (PlatformInfo.isIOS) {
      try {
        await NativeCallUi.startOutgoing(
          _callKitParams(
            id: callId,
            name: title,
            handle: title,
            video: video,
            room: joined.room,
          ),
        );
        await CallAudio.instance.beginCallKitCall().timeout(
          const Duration(seconds: 5),
          onTimeout: () {},
        );
      } catch (_) {
        await CallAudio.instance.useAutomatic();
      }
    }
    _listenDoc(callId);
    await _connectMedia(joined.room);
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
    await startCall(
      context,
      invite.first,
      video: video,
      title: title,
      photoPath: photoPath,
    );
    final s = state;
    if (s == null || s.phase == CallPhase.ended || invite.length == 1) return;
    await Future.wait(
      invite
          .skip(1)
          .map((u) => _api.addCallParticipant(s.callId, u).catchError((_) {})),
    );
  }

  // ── Incoming ──
  /// Answer from the in-app ringer or from the native call UI.
  Future<void> answer(String callId, {BuildContext? context}) async {
    if (_answering == callId || state?.callId == callId) return;
    if (ref.read(heldCallProvider)?.callId == callId) {
      await resumeHeld();
      return;
    }
    _answering = callId;
    _answerStartedAt = DateTime.now();
    try {
      // Call waiting: the call I am on goes on hold, like a phone call.
      final current = state;
      if (current != null && current.live && current.callId != callId) {
        if (current.phase == CallPhase.ringing) {
          await hangUp(); // my own call that nobody answered yet
        } else {
          await _parkActive();
        }
      }
      await _answer(callId);
    } finally {
      _answering = null;
    }
    // Could not take the new call: back to the one on hold.
    if (!(state?.live ?? false) && ref.read(heldCallProvider) != null) {
      unawaited(resumeHeld());
    }
  }

  // ── Call waiting (hold) ──

  /// Put the active call on hold: the server marks it held (the other side
  /// shows "On hold" and keeps the call), its media is released, and it waits
  /// in [heldCallProvider]. [fromCallKit]: CallKit already holds it ("Hold &
  /// Accept", or a phone call came in).
  Future<void> _parkActive({bool fromCallKit = false}) {
    // CallKit's hold event and its accept event arrive together for "Hold &
    // Accept": both wait for the same hold.
    final inFlight = _parking;
    if (inFlight != null) return inFlight;
    final f = _park(fromCallKit: fromCallKit);
    _parking = f;
    return f.whenComplete(() {
      if (identical(_parking, f)) _parking = null;
    });
  }

  Future<void>? _parking;

  Future<void> _park({required bool fromCallKit}) async {
    final s = state;
    if (s == null || !s.live || s.phase == CallPhase.ringing) return;
    if (ref.read(heldCallProvider) != null) return; // one call on hold at most
    try {
      await _api
          .holdCall(s.callId, held: true)
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('[call] holdCall failed: $e');
    }
    if (!fromCallKit && _inCallKit(s)) {
      unawaited(
        NativeCallUi.holdCall(s.nativeId, onHold: true).catchError((_) {}),
      );
    }
    ref.read(heldCallProvider.notifier).set(s.copyWith(minimized: false));
    _watchHeld(s.callId);
    // Only if nothing replaced it while the server was asked.
    if (state?.callId == s.callId) state = null;
    await _stopTones();
    // Leave the room connected (see [_heldRoom]); only this call's listeners
    // and timers stop. Its events must not end the next call.
    _ringTimeout?.cancel();
    _ringTimeout = null;
    final docSub = _docSub;
    _docSub = null;
    unawaited(docSub?.cancel());
    final events = _roomEvents;
    _roomEvents = null;
    try {
      await events?.dispose();
    } catch (_) {}
    final room = _room;
    _room = null;
    if (room != null) {
      await _closeRoom(_heldRoom); // never two on hold
      _heldRoom = room;
      await _setHeldMedia(room, held: true);
    }
    roomVersion.value++;
  }

  /// On hold: nothing goes out (mic, camera, screen off) and nothing plays
  /// (their tracks paused). Off hold: their tracks again; my mic and camera
  /// are restored from the call's state by the caller.
  Future<void> _setHeldMedia(Room room, {required bool held}) async {
    final local = room.localParticipant;
    if (held && local != null) {
      for (final off in [
        () => local.setMicrophoneEnabled(false),
        () => local.setCameraEnabled(false),
        () => local.setScreenShareEnabled(false),
      ]) {
        try {
          await off().timeout(const Duration(seconds: 2));
        } catch (_) {}
      }
    }
    for (final p in room.remoteParticipants.values) {
      for (final pub in p.trackPublications.values) {
        try {
          await (held ? pub.disable() : pub.enable());
        } catch (_) {}
      }
    }
  }

  /// Disconnect and dispose a LiveKit room (a held call that ended).
  Future<void> _closeRoom(Room? room) async {
    if (room == null) return;
    try {
      final local = room.localParticipant;
      await local
          ?.setMicrophoneEnabled(false)
          .timeout(const Duration(seconds: 2));
      await local?.setCameraEnabled(false).timeout(const Duration(seconds: 2));
    } catch (_) {}
    try {
      await room.disconnect();
    } catch (_) {}
    try {
      await room.dispose();
    } catch (_) {}
  }

  void _watchHeld(String callId) {
    _heldDocSub?.cancel();
    _heldDocSub = ref.read(callRepositoryProvider).watchCall(callId).listen((
      doc,
    ) {
      final h = ref.read(heldCallProvider);
      if (h == null || h.callId != callId) return;
      if (doc == null || !doc.isLive) {
        unawaited(_dropHeld());
      } else if (doc.participants.isNotEmpty) {
        ref
            .read(heldCallProvider.notifier)
            .set(h.copyWith(participants: doc.participants));
      }
    }, onError: (_) {});
  }

  /// The call on hold is over (hung up by the other side, or by me).
  Future<void> _dropHeld({bool endOnServer = false}) async {
    final h = ref.read(heldCallProvider);
    if (h == null) return;
    ref.read(heldCallProvider.notifier).set(null);
    final sub = _heldDocSub;
    _heldDocSub = null;
    unawaited(sub?.cancel());
    if (endOnServer) unawaited(_api.endCall(h.callId).catchError((_) {}));
    final room = _heldRoom;
    _heldRoom = null;
    await _closeRoom(room);
    try {
      await NativeCallUi.endCall(h.nativeId);
    } catch (_) {}
  }

  /// Merge calls: the call on hold joins the active one, so everyone talks
  /// together. Their apps move to this call's room by themselves (mergedInto).
  /// Returns an error message, or null when merged.
  Future<String?> mergeHeld() async {
    final s = state;
    final h = ref.read(heldCallProvider);
    if (s == null || h == null || s.phase != CallPhase.connected) {
      return 'Both calls must be connected to merge them.';
    }
    try {
      await _api
          .mergeCalls(s.callId, h.callId)
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      return AppException.from(e).message;
    }
    // My part of the held call is over; its people are in this call now.
    await _dropHeld();
    return null;
  }

  Future<void>? _moving;

  /// My call was merged into [callId] by the person who had me on hold:
  /// leave the old room and join that call (I am a participant of it now).
  Future<void> _moveToMerged(String callId) {
    return _moving ??= _move(callId).whenComplete(() => _moving = null);
  }

  Future<void> _move(String callId) async {
    final s = state;
    if (s == null || !s.live || s.callId == callId) return;
    CallDoc? doc;
    try {
      doc = await ref.read(callRepositoryProvider).getCall(callId);
    } catch (_) {}
    if (doc == null || !doc.isLive) {
      await _finish(CallEndReason.remote, playTone: 'call-ended.wav');
      return;
    }
    await _setHoldTone(false);
    state = CallSession(
      callId: callId,
      room: doc.room,
      type: s.type,
      isOutgoing: s.isOutgoing,
      otherUid: s.otherUid,
      otherName: s.otherName,
      otherPhotoPath: s.otherPhotoPath,
      phase: CallPhase.connecting,
      connectedAt: s.connectedAt,
      micEnabled: s.micEnabled,
      cameraEnabled: s.cameraEnabled,
      speakerOn: s.speakerOn,
      frontCamera: s.frontCamera,
      participants: doc.participants,
      // The phone's call screen keeps showing the call it knows.
      nativeCallId: s.nativeId,
    );
    _pushCallRoute(callId);
    await _teardown();
    _listenDoc(callId);
    try {
      if (_inCallKit(s)) {
        await CallAudio.instance.beginCallKitCall().timeout(
          const Duration(seconds: 5),
          onTimeout: () {},
        );
      }
      await _connectMedia(doc.room);
    } catch (e, st) {
      unawaited(reportError(e, st, reason: 'move to merged call failed'));
      await _finish(CallEndReason.failed);
    }
  }

  /// End the call on hold without touching the active one.
  Future<void> endHeld() => _dropHeld(endOnServer: true);

  /// Back to the call on hold. With another call active the two swap.
  Future<void> resumeHeld({bool fromCallKit = false}) async {
    final h = ref.read(heldCallProvider);
    if (h == null) return;
    final current = state;
    if (current != null && current.live && current.phase == CallPhase.ringing) {
      return;
    }
    ref.read(heldCallProvider.notifier).set(null);
    final sub = _heldDocSub;
    _heldDocSub = null;
    unawaited(sub?.cancel());
    // Taken before the swap below puts the current call's room on hold.
    final heldRoom = _heldRoom;
    _heldRoom = null;
    if (current != null && current.live) await _parkActive();
    state = h.copyWith(
      phase: CallPhase.connecting,
      minimized: false,
      remoteOnHold: false,
    );
    _pushCallRoute(h.callId);
    unawaited(_api.holdCall(h.callId, held: false).catchError((_) {}));
    if (!fromCallKit && _inCallKit(h)) {
      unawaited(
        NativeCallUi.holdCall(h.nativeId, onHold: false).catchError((_) {}),
      );
    }
    await _teardown();
    _listenDoc(h.callId);
    try {
      if (_inCallKit(h)) {
        await CallAudio.instance.beginCallKitCall().timeout(
          const Duration(seconds: 5),
          onTimeout: () {},
        );
      } else {
        await CallAudio.instance.useAutomatic();
      }
      if (heldRoom != null &&
          heldRoom.connectionState == ConnectionState.connected) {
        await _resumeRoom(heldRoom);
      } else {
        // The held room dropped meanwhile (network): join again.
        await _closeRoom(heldRoom);
        await _connectMedia(h.room);
      }
    } catch (e, st) {
      unawaited(reportError(e, st, reason: 'resume held call failed'));
      await _finish(CallEndReason.failed);
    }
  }

  Future<void> _answer(String callId) async {
    final t0 = DateTime.now();
    void step(String what) => debugPrint(
      '[call] answer $callId +${DateTime.now().difference(t0).inMilliseconds}ms: $what',
    );
    step('start');
    // An answer that cannot go ahead must still reach the server, or the
    // caller keeps hearing it ring. The reason goes to Crashlytics.
    Future<void> giveUp(String why, [Object? error, StackTrace? st]) async {
      step(why);
      unawaited(
        reportError(
          error ?? StateError('answer failed: $why'),
          st,
          reason: 'answer failed: $why',
        ),
      );
      await NativeCallUi.endCall(callId);
      unawaited(_api.endCall(callId).catchError((_) {}));
    }

    // Woken by CallKit from a cold start, the sign-in may still be restoring.
    final me = await _signedInUid(timeout: const Duration(seconds: 20));
    step(me == null ? 'not signed in' : 'signed in');
    CallDoc? doc;
    try {
      doc = await ref.read(callRepositoryProvider).getCall(callId);
    } catch (e, st) {
      // One retry: the first read right after a cold start can race the token.
      try {
        await Future<void>.delayed(const Duration(seconds: 1));
        doc = await ref.read(callRepositoryProvider).getCall(callId);
      } catch (_) {
        await giveUp(
          'could not read the call (signed in: ${me != null})',
          e,
          st,
        );
        return;
      }
    }
    // The original callee answers a ringing call; someone added to a group
    // call answers while the call is live (it may be answered already).
    final canAnswer =
        doc != null &&
        ((doc.calleeId == me && doc.status == CallDocStatus.ringing) ||
            (me != null && doc.ringingFor.contains(me) && doc.isLive));
    if (!canAnswer) {
      final why =
          'not answerable (status ${doc?.status}, signed in ${me != null}, callee ${doc?.calleeId == me})';
      // Already ended or answered elsewhere: nothing to tell the server.
      if (doc != null && !doc.isLive) {
        step(why);
        if (state?.callId != callId) await NativeCallUi.endCall(callId);
        return;
      }
      if (state?.callId != callId) await giveUp(why);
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
      // The saved name follows (callerLabel below); until then the number.
      otherName: ref.read(displayNameProvider(doc.callerId)).isNotEmpty
          ? ref.read(displayNameProvider(doc.callerId))
          : doc.caller.displayName,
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
    unawaited(
      callerLabel(
            phone: doc.caller.phoneNumber,
            uid: doc.callerId,
            fallback: doc.caller.displayName,
          )
          .then((name) {
            final s = state;
            if (s != null && s.callId == callId && s.otherName != name) {
              state = CallSession(
                callId: s.callId,
                room: s.room,
                type: s.type,
                isOutgoing: s.isOutgoing,
                otherUid: s.otherUid,
                otherName: name,
                otherPhotoPath: s.otherPhotoPath,
                phase: s.phase,
                connectedAt: s.connectedAt,
                micEnabled: s.micEnabled,
                cameraEnabled: s.cameraEnabled,
                speakerOn: s.speakerOn,
                frontCamera: s.frontCamera,
                screenShare: s.screenShare,
                minimized: s.minimized,
                micMode: s.micMode,
                participants: s.participants,
                remoteOnHold: s.remoteOnHold,
                nativeCallId: s.nativeCallId,
                endReason: s.endReason,
                error: s.error,
              );
            }
          })
          .catchError((_) {}),
    );
    try {
      // iOS answers every incoming call through CallKit, which activates the
      // audio session; LiveKit waits for it (services/call_audio.dart).
      await CallAudio.instance.beginCallKitCall().timeout(
        const Duration(seconds: 5),
        onTimeout: () {},
      );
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
  Future<String?> _signedInUid({
    Duration timeout = const Duration(seconds: 10),
  }) async {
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
    // Tell the caller this phone has the call: they see "Ringing...".
    unawaited(_api.ackCall(doc.id).catchError((_) {}));
    // Call waiting: one call may already be going (it goes on hold when this
    // one is answered); with one on hold as well there is no room for more.
    if (state?.callId == doc.id || ref.read(heldCallProvider)?.callId == doc.id) {
      return;
    }
    if ((state?.live ?? false) && ref.read(heldCallProvider) != null) return;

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
    if (PlatformInfo.ringsInApp) {
      // No native call screen in a browser or on macOS: ring in the app.
      final ctx = ref
          .read(goRouterProvider)
          .routerDelegate
          .navigatorKey
          .currentContext;
      if (ctx != null && ctx.mounted) {
        unawaited(showWebIncomingCall(ctx, doc, label));
      }
      return;
    }
    final params = _callKitParams(
      id: doc.id,
      name: label,
      handle: doc.caller.phoneNumber ?? label,
      video: doc.type == CallType.video,
      room: doc.room,
      avatar: avatarUrl,
    );
    await NativeCallUi.showIncoming(params);
  }

  /// The phone's call UI entry for a call (incoming or outgoing). Two calls
  /// and holding: call waiting, also for phone calls during this one.
  CallKitParams _callKitParams({
    required String id,
    required String name,
    required String handle,
    required bool video,
    required String room,
    String? avatar,
  }) => CallKitParams(
    id: id,
    nameCaller: name,
    appName: ref.read(brandProvider).appName,
    handle: CallKitHandle.valueOf(handle),
    type: video ? 1 : 0,
    duration: 60000,
    // Show the caller's photo on the Android full-screen incoming-call UI.
    avatar: avatar,
    extra: {'callId': id, 'room': room},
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
      // The plain number or name in the Phone app's Recents, not the
      // plugin's encoded blob (see CallKitHandle).
      handleType: CallKitHandle.typeOf(handle),
      normalHandle: 1,
      supportsVideo: true,
      maximumCallGroups: 2,
      maximumCallsPerCallGroup: 1,
      audioSessionMode: video ? 'videoChat' : 'voiceChat',
      audioSessionActive: true,
      supportsDTMF: false,
      supportsHolding: true,
      supportsGrouping: false,
      supportsUngrouping: false,
      ringtonePath: 'system_ringtone_default',
    ),
  );

  /// In the phone's call system: answered calls everywhere, outgoing ones on
  /// iOS (startCall).
  bool _inCallKit(CallSession s) => !s.isOutgoing || PlatformInfo.isIOS;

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
        case CallEventActionCallToggleHold(:final id, :final isOnHold):
          // CallKit: "Hold & Accept", a phone call coming in, or the user
          // resumed the call from the phone's call screen.
          if (isOnHold && state?.nativeId == id) {
            await _parkActive(fromCallKit: true);
          } else if (!isOnHold && ref.read(heldCallProvider)?.nativeId == id) {
            await resumeHeld(fromCallKit: true);
          }
        case CallEventActionCallEnded(:final callKitParams)
            when ref.read(heldCallProvider)?.nativeId == callKitParams.id:
          await endHeld();
        case CallEventActionCallEnded(:final callKitParams):
          // Some platforms report "ended" for the ringer as it hands over to
          // the in-app call. That is not the user hanging up.
          final started = _answerStartedAt;
          final handingOver =
              state?.phase == CallPhase.connecting &&
              started != null &&
              DateTime.now().difference(started) < const Duration(seconds: 5);
          if (state?.nativeId == callKitParams.id &&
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
  /// [reason]: hangup (I ended it, or cancelled it before an answer), or
  /// missed (nobody answered in time).
  Future<void> hangUp({CallEndReason reason = CallEndReason.hangup}) async {
    final s = state;
    if (s == null || s.phase == CallPhase.ended) {
      await _teardown();
      return;
    }
    unawaited(_api.endCall(s.callId).catchError((_) {}));
    // _finish owns CallKit + WebRTC cleanup in one idempotent path.
    await _finish(reason, playTone: 'call-ended.wav');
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
    // Only a call on hold (a phone call took over): show it with Resume.
    final held = ref.read(heldCallProvider);
    if (held != null) {
      _pushCallRoute(held.callId);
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
    final track = myCameraTrack(_room?.localParticipant);
    if (track is LocalVideoTrack) {
      await track.setCameraPosition(
        s.frontCamera ? CameraPosition.back : CameraPosition.front,
      );
      state = s.copyWith(frontCamera: !s.frontCamera);
      // The other camera starts at 1×.
      cameraZoom.value = 1.0;
      _zoomSent = 1.0;
      roomVersion.value++;
    }
  }

  // ── Camera zoom (pinch on the call screen) ──
  /// My camera's zoom, 1× and up. It zooms the captured picture, so the
  /// other people see it at once. The phone caps it at its camera's maximum.
  final cameraZoom = ValueNotifier<double>(1.0);
  static const maxCameraZoom = 10.0;
  double _zoomSent = 1.0;
  Timer? _zoomTimer;

  /// Zoom my camera to [zoom] (sent at most every 60 ms while pinching).
  void setCameraZoom(double zoom) {
    if (!(PlatformInfo.isIOS || PlatformInfo.isAndroid)) return; // phones only
    final z = zoom.clamp(1.0, maxCameraZoom);
    cameraZoom.value = z;
    if (_zoomTimer?.isActive ?? false) return;
    _zoomTimer = Timer(const Duration(milliseconds: 60), () async {
      final want = cameraZoom.value;
      if ((want - _zoomSent).abs() < 0.01) return;
      final track = myCameraTrack(_room?.localParticipant);
      if (track is! LocalVideoTrack) return;
      try {
        await Helper.setZoom(track.mediaStreamTrack, want);
        _zoomSent = want;
      } catch (e) {
        debugPrint('[call] zoom failed: $e');
      }
    });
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
      final publish = _room?.localParticipant?.setScreenShareEnabled(
        want,
        // iOS: capture the whole device through the ReplayKit
        // BroadcastExtension. Without it only ChitChat itself is captured.
        screenShareCaptureOptions: const ScreenShareCaptureOptions(
          useiOSBroadcastExtension: true,
        ),
      );
      if (want && PlatformInfo.isIOS) {
        // iOS shows Apple's broadcast picker and waits for "Start Broadcast";
        // no time limit (a timeout here said "not available" while the
        // person was still reading the picker). The sharing flag follows
        // LocalTrackPublishedEvent once the broadcast really starts.
        unawaited(publish?.catchError((Object e) {
          debugPrint('[call] iOS screen share failed: $e');
          return null;
        }));
        return true;
      }
      await publish?.timeout(const Duration(seconds: 8));
      // iOS only shows the system broadcast picker here; the track (and the
      // sharing flag, via LocalTrackPublishedEvent) follows once the user
      // starts the broadcast. Android and stopping take effect immediately.
      if (!(want && PlatformInfo.isIOS)) _setScreenShareState(want);
      if (!want) unawaited(_stopScreenShareService());
      return true;
    } catch (_) {
      if (want) unawaited(_stopScreenShareService());
      return false;
    }
  }

  void _setScreenShareState(bool on) {
    // Read state again: the capture prompt may have been open for a while.
    final now = state;
    if (now != null && now.screenShare != on) {
      state = now.copyWith(screenShare: on);
    }
    roomVersion.value++;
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
      showSnack(
        context,
        'A call can have up to $maxCallParticipants people.',
        error: true,
      );
      return;
    }
    final invite = picked.take(free).toList();
    // One failure (busy, privacy) must not hide the ones that worked.
    final errors = <String>[];
    var added = 0;
    await runWithProgress(
      context,
      () => Future.wait(
        invite.map((uid) async {
          try {
            await _api.addCallParticipant(now.callId, uid);
            added++;
          } catch (e) {
            errors.add(AppException.from(e).message);
          }
        }),
      ),
      label: 'Adding to the call...',
    );
    if (!context.mounted) return;
    final skipped = picked.length - invite.length;
    if (errors.isEmpty && skipped == 0) {
      showSnack(
        context,
        added == 1 ? 'Ringing 1 person' : 'Ringing $added people',
      );
    } else {
      final parts = [
        if (added > 0) 'Ringing $added',
        if (errors.isNotEmpty) errors.first,
        if (skipped > 0)
          '$skipped not added: the limit is $maxCallParticipants people',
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
    // Desktop: permission_handler has no macOS/Linux plugin; the OS asks for
    // the microphone and camera itself the first time a call opens them
    // (macOS: NSMicrophone/NSCameraUsageDescription in Info.plist).
    if (PlatformInfo.isDesktop) return true;
    final mic = await Permission.microphone.request();
    // Android 12+: needed to route audio to Bluetooth headsets. Refusing
    // only keeps audio on the phone, so the result is not checked.
    if (PlatformInfo.isAndroid) await Permission.bluetoothConnect.request();
    if (!mic.isGranted) return false;
    if (video) await Permission.camera.request();
    return true;
  }

  /// Join a call link room (link_<code>). No call doc; LiveKit tracks who is in.
  Future<void> joinCallLink(
    String code, {
    required String myName,
    required bool video,
  }) async {
    await _teardown();
    if (!await _ensurePermissions(video: video)) {
      throw Exception(
        'Allow microphone\${video ? \' and camera\' : \'\'} access to join.',
      );
    }
    final roomName = 'link_\$code';
    state = CallSession(
      callId: code,
      room: roomName,
      type: video ? CallType.video : CallType.audio,
      isOutgoing: true,
      phase: CallPhase.connecting,
      otherUid: '',
      otherName: myName,
      micEnabled: true,
      cameraEnabled: video,
      speakerOn: video,
    );
    _pushCallRoute(code);
    await _connectMedia(roomName);
  }

    /// Join a meeting's video room (`meeting_<id>`) in the app, with the normal
  /// call screen, so screen sharing works on phones (the website cannot
  /// share a phone's screen). The server lets invitees in (liveKitToken).
  Future<void> joinMeetingRoom(
    String meetingId, {
    required String title,
    bool video = true,
  }) async {
    await _teardown();
    if (!await _ensurePermissions(video: video)) {
      throw Exception('Allow microphone${video ? ' and camera' : ''} access to join.');
    }
    final roomName = 'meeting_$meetingId';
    state = CallSession(
      callId: meetingId,
      room: roomName,
      type: video ? CallType.video : CallType.audio,
      isOutgoing: true,
      phase: CallPhase.connecting,
      otherUid: '',
      otherName: title,
      micEnabled: true,
      cameraEnabled: video,
      speakerOn: true,
    );
    _pushCallRoute(meetingId);
    await _connectMedia(roomName);
  }

  Future<void> _connectMedia(String roomName) async {
    final s = state;
    if (s == null) return;
    final token = await _api.liveKitToken(roomName);
    // Settings > Storage and data > Video calls: lower quality to save data
    // (always, or on mobile data only).
    _saveData = await ref.read(callDataModeProvider.notifier).saveDataNow();
    _lowAudio = DataSaver.instance.ultra;
    final room = Room(
      roomOptions: callRoomOptions(
        saveData: _saveData,
        lowAudio: _lowAudio,
        noise: ref.read(callNoiseSettingsProvider),
      ),
    );
    _room = room;
    _roomEvents = _listenRoom(room);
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
        !(current.isOutgoing && current.phase == CallPhase.ringing) &&
            current.micEnabled,
      );
      if (current.isVideo) {
        await participant.setCameraEnabled(current.cameraEnabled);
      }
      await AudioManager.instance.setSpeakerOutputPreferred(
        current.speakerOn,
        force: true,
      );
      await WakelockPlus.enable();
      if (room.remoteParticipants.isNotEmpty) _onRemoteJoined();
      roomVersion.value++;
    } catch (e, stack) {
      debugPrint('[call] LiveKit connection failed: $e');
      reportError(e, stack, reason: 'LiveKit room.connect failed');
      await _finish(CallEndReason.failed);
    }
  }

  /// A held call's room back as the active one: listeners, my mic and
  /// camera as they were, their tracks playing again.
  Future<void> _resumeRoom(Room room) async {
    final s = state;
    if (s == null) return;
    _room = room;
    _roomEvents = _listenRoom(room);
    await _setHeldMedia(room, held: false);
    final local = room.localParticipant;
    try {
      await local?.setMicrophoneEnabled(s.micEnabled);
      if (s.isVideo && s.cameraEnabled) await local?.setCameraEnabled(true);
      await AudioManager.instance.setSpeakerOutputPreferred(
        s.speakerOn,
        force: true,
      );
      await WakelockPlus.enable();
    } catch (_) {}
    if (room.remoteParticipants.isNotEmpty) _onRemoteJoined();
    roomVersion.value++;
  }

  EventsListener<RoomEvent> _listenRoom(Room room) {
    return room.createListener()
      ..on<ParticipantConnectedEvent>((_) {
        if (state?.reconnecting ?? false) {
          state = state!.copyWith(reconnecting: false);
        }
        _onRemoteJoined();
      })
      ..on<TrackSubscribedEvent>((e) {
        // Saving data: receive the others' smallest video too (when they
        // send more than one size).
        if (_saveData && e.publication.kind == TrackType.VIDEO) {
          unawaited(
            e.publication.setVideoQuality(VideoQuality.LOW).catchError((_) {}),
          );
        }
        _onRemoteJoined();
        roomVersion.value++;
      })
      // Keep the "sharing" flag in sync with the actual screen track. On iOS
      // the track appears only after the user taps Start Broadcast, and goes
      // away when they stop it from the status bar or Control Center.
      ..on<LocalTrackPublishedEvent>((e) {
        if (e.publication.source == TrackSource.screenShareVideo) {
          _setScreenShareState(true);
        }
      })
      ..on<LocalTrackUnpublishedEvent>((e) {
        if (e.publication.source == TrackSource.screenShareVideo) {
          _setScreenShareState(false);
        }
      })
      ..on<TrackUnsubscribedEvent>((_) => roomVersion.value++)
      ..on<TrackMutedEvent>((_) => roomVersion.value++)
      ..on<TrackUnmutedEvent>((_) => roomVersion.value++)
      ..on<ParticipantConnectionQualityUpdatedEvent>((e) {
        connectionQuality.value = switch (e.connectionQuality) {
          ConnectionQuality.excellent ||
          ConnectionQuality.good => 'Good connection',
          ConnectionQuality.poor || ConnectionQuality.lost => 'Poor connection',
          _ => 'Connecting...',
        };
        roomVersion.value++;
      })
      ..on<DataReceivedEvent>((e) {
        try {
          final m = jsonDecode(utf8.decode(e.data));
          if (m is Map && m['emoji'] is String) {
            _reactions.add(
              CallReaction(
                emoji: m['emoji'] as String,
                name: m['name'] as String?,
              ),
            );
          }
        } catch (_) {}
      })
      ..on<ParticipantDisconnectedEvent>((_) {
        roomVersion.value++;
        // The other side left the room: the call is over once everyone has,
        // unless they only put it on hold (call waiting). Their app marks the
        // hold just before leaving; the doc may arrive a moment after this.
        if (state?.phase != CallPhase.connected ||
            room.remoteParticipants.isNotEmpty) {
          return;
        }
        if (state?.remoteOnHold ?? false) return;
        // Their connection may be dropping (network change, tunnel): show
        // "Reconnecting..." and wait for them to come back before ending.
        // A hang-up on their side ends the call through the call doc first.
        state = state!.copyWith(reconnecting: true);
        Future<void>.delayed(const Duration(seconds: 20), () {
          final now = state;
          if (identical(_room, room) &&
              room.remoteParticipants.isEmpty &&
              now?.phase == CallPhase.connected &&
              !(now?.remoteOnHold ?? false)) {
            unawaited(hangUp());
          }
        });
      })
      // My connection dropped: LiveKit tries to restore it before giving up.
      ..on<RoomReconnectingEvent>((_) {
        if (state?.live ?? false) state = state!.copyWith(reconnecting: true);
      })
      ..on<RoomReconnectedEvent>((_) {
        if (state?.reconnecting ?? false) {
          state = state!.copyWith(reconnecting: false);
        }
      })
      ..on<RoomDisconnectedEvent>((e) {
        if (state != null &&
            state!.phase != CallPhase.ended &&
            e.reason != DisconnectReason.clientInitiated) {
          unawaited(_finish(CallEndReason.failed));
        }
      });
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
    // A call back from hold keeps its timer.
    state = s.copyWith(
      phase: CallPhase.connected,
      connectedAt: s.connectedAt ?? DateTime.now(),
    );
    if (s.isOutgoing && s.connectedAt == null && PlatformInfo.isIOS) {
      unawaited(NativeCallUi.setCallConnected(s.nativeId).catchError((_) {}));
    }
  }

  void _listenDoc(String callId) {
    _docSub?.cancel();
    _docSub = ref
        .read(callRepositoryProvider)
        .watchCall(callId)
        .listen(
          (doc) {
            final s = state;
            if (doc == null || s == null || s.callId != callId) return;
            if (doc.participants.isNotEmpty) {
              state = state!.copyWith(participants: doc.participants);
            }
            // The other side merged this call into another one: move there.
            final merged = doc.mergedInto;
            if (merged != null && merged != callId) {
              unawaited(_moveToMerged(merged));
              return;
            }
            // Their phone has the invitation: "Calling..." becomes "Ringing...".
            if (s.isOutgoing &&
                !s.reached &&
                doc.reachedAt != null &&
                s.phase == CallPhase.ringing) {
              state = state!.copyWith(reached: true);
              unawaited(_playLoop('ringback.wav'));
            }
            final me = ref.read(currentUidProvider);
            final heldByOther = doc.heldBy.any((u) => u != me);
            if (heldByOther != state!.remoteOnHold) {
              state = state!.copyWith(remoteOnHold: heldByOther);
              unawaited(
                _setHoldTone(
                  heldByOther && doc.status == CallDocStatus.accepted,
                ),
              );
            }
            switch (doc.status) {
              case CallDocStatus.accepted:
                if (s.phase == CallPhase.ringing) {
                  unawaited(_stopTones());
                  state = s.copyWith(phase: CallPhase.connecting);
                  final mic = state?.micEnabled ?? true;
                  unawaited(
                    _room?.localParticipant?.setMicrophoneEnabled(mic) ??
                        Future.value(),
                  );
                  if (_room?.remoteParticipants.isNotEmpty ?? false) {
                    state = state!.copyWith(
                      phase: CallPhase.connected,
                      connectedAt: DateTime.now(),
                    );
                  }
                }
              case CallDocStatus.rejected:
                unawaited(
                  _finish(
                    CallEndReason.rejected,
                    playTone: 'call-rejected.wav',
                  ),
                );
              case CallDocStatus.missed:
                unawaited(_finish(CallEndReason.missed));
              case CallDocStatus.ended:
                if (s.phase != CallPhase.ended) {
                  unawaited(
                    _finish(CallEndReason.remote, playTone: 'call-ended.wav'),
                  );
                }
              case CallDocStatus.busy:
                unawaited(
                  _finish(CallEndReason.busy, playTone: 'call-busy.wav'),
                );
              default:
                break;
            }
          },
          onError: (_) {
            // After leaving a group call this device can no longer read the doc.
          },
        );
  }

  Future<void> _finish(CallEndReason reason, {String? playTone}) async {
    final s = state;
    if (s == null || s.phase == CallPhase.ended) {
      await _teardown();
      return;
    }
    // Change state first so simultaneous CallKit/doc/room callbacks collapse
    // into this single cleanup run.
    state = s.copyWith(
      phase: CallPhase.ended,
      endReason: reason,
      minimized: false,
    );
    // My ChitChat usage: minutes, and an estimate of the data used and saved.
    final connected = s.connectedAt;
    if (connected != null) {
      final length = DateTime.now().difference(connected);
      UsageMeter.instance.recordCall(
        duration: length,
        video: s.isVideo,
        usedBytes: callBytesUsed(
          duration: length,
          video: s.isVideo,
          saverVideo: _saveData,
          lowAudio: _lowAudio,
        ),
        savedBytes: callBytesSaved(
          duration: length,
          video: s.isVideo,
          saverVideo: _saveData,
          lowAudio: _lowAudio,
        ),
      );
    }
    // Media failed on this side: end it for the other person too, instead of
    // leaving them on a call that looks connected but is silent.
    if (reason == CallEndReason.failed) {
      unawaited(_api.endCall(s.callId).catchError((_) {}));
    }
    await _stopTones();
    // Stop native capture before ending CallKit. This makes iOS remove the
    // orange microphone indicator immediately when End is tapped.
    await _teardown();
    try {
      await NativeCallUi.endCall(s.nativeId);
    } catch (_) {}
    if (playTone != null) unawaited(_playOnce(playTone));
    // Call waiting: the call on hold comes back once this one has ended
    // (after a moment on "Call ended").
    if (ref.read(heldCallProvider) != null) {
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 900), () async {
          final now = state;
          if (now == null || !now.live) await resumeHeld();
        }),
      );
    }
  }

  /// Idempotent teardown: callers share one in-flight cleanup. Crucially,
  /// local tracks are stopped before any network disconnect work.
  Future<void> _teardown() {
    final existing = _teardownInFlight;
    if (existing != null) return existing;
    // The next call starts at 1×.
    _zoomTimer?.cancel();
    cameraZoom.value = 1.0;
    _zoomSent = 1.0;
    final future = _performTeardown();
    _teardownInFlight = future;
    unawaited(
      future.whenComplete(() {
        if (identical(_teardownInFlight, future)) _teardownInFlight = null;
      }),
    );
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
          await local
              .setMicrophoneEnabled(false)
              .timeout(const Duration(seconds: 2));
        } catch (_) {}
        try {
          await local
              .setCameraEnabled(false)
              .timeout(const Duration(seconds: 2));
        } catch (_) {}
        try {
          await local
              .setScreenShareEnabled(false)
              .timeout(const Duration(seconds: 2));
        } catch (_) {}
        final tracks = local.trackPublications.values
            .map((p) => p.track)
            .whereType<LocalTrack>()
            .toList();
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
      await Future.wait([_ringback.stop(), _effects.stop(), _holdTone.stop()]);
    } catch (_) {}
  }

  /// The tone I hear while the other side has me on hold.
  Future<void> _setHoldTone(bool on) async {
    try {
      if (!on) {
        await _holdTone.stop();
        return;
      }
      await _holdTone.setLoopMode(LoopMode.one);
      await _holdTone.setAsset('assets/call-hold.wav');
      unawaited(_holdTone.play());
    } catch (_) {}
  }
}

final callControllerProvider = NotifierProvider<CallController, CallSession?>(
  CallController.new,
);


/// The video to show for someone: their shared screen when they share one
/// (it matters more than their face), else their camera. For other people
/// only tracks that arrived ([subscribed]); none when muted.
VideoTrack? preferredVideoTrack(Participant? p, {bool local = false}) {
  if (p == null) return null;
  VideoTrack? pick(TrackSource source) {
    for (final pub in p.videoTrackPublications) {
      if (pub.source != source || pub.muted) continue;
      if (!local && !pub.subscribed) continue;
      final t = pub.track;
      if (t is VideoTrack) return t;
    }
    return null;
  }
  return pick(TrackSource.screenShareVideo) ?? pick(TrackSource.camera);
}

/// My own camera (the small self view never shows my shared screen).
VideoTrack? myCameraTrack(LocalParticipant? p) {
  if (p == null) return null;
  for (final pub in p.videoTrackPublications) {
    if (pub.source == TrackSource.camera && pub.track is VideoTrack) return pub.track as VideoTrack;
  }
  return null;
}
