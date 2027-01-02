import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/brand_config.dart';
import '../errors/app_exception.dart';
import 'callable_http.dart';
import 'firebase_providers.dart';

/// Windows and Linux: the cloud_functions plugin has no native code there,
/// so callables go over HTTPS instead (same protocol, same errors).
/// `--dart-define=CALLABLES_OVER_HTTP=true` forces it elsewhere (to test
/// the Windows path on a Mac).
bool get callablesOverHttp =>
    !kIsWeb &&
    (const bool.fromEnvironment('CALLABLES_OVER_HTTP') ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux);

/// Set by bootstrap when the app runs against the emulators (HTTPS callables).
String? functionsEmulatorOrigin;

/// Typed wrappers for every callable in functions/src/index.ts.
class FunctionsApi {
  // A private field cannot be a named initializing formal.
  // ignore: prefer_initializing_formals
  FunctionsApi(this._functions, {CallableHttp? http}) : _http = http;
  final FirebaseFunctions _functions;
  final CallableHttp? _http;

  Future<Map<String, dynamic>> _call(
    String name, [
    Map<String, dynamic>? data,
  ]) async {
    final http = _http;
    if (http != null) return http.call(name, data);
    try {
      final result = await _functions
          .httpsCallable(
            name,
            options: HttpsCallableOptions(timeout: const Duration(seconds: 60)),
          )
          .call<Object?>(data ?? const {});
      final value = result.data;
      return value is Map
          ? Map<String, dynamic>.from(value)
          : <String, dynamic>{};
    } catch (e) {
      throw AppException.from(e);
    }
  }

  // ── Auth ──
  Future<
    ({String customToken, bool hasProfile, String phone, bool faceRequired})
  >
  switchApp(String app) async {
    final r = await _call('switchApp', {'app': app});
    return (
      customToken: r['customToken'] as String,
      hasProfile: r['hasProfile'] == true,
      phone: (r['phone'] as String?) ?? '',
      faceRequired: r['faceRequired'] != false,
    );
  }

  Future<({String challengeId, String phone, int resendAfterSeconds})>
  requestOtp(
    String phone, {
    required String app,
    String purpose = 'signIn',
  }) async {
    final r = await _call('requestOtp', {
      'phone': phone,
      'app': app,
      'purpose': purpose,
    });
    return (
      challengeId: r['challengeId'] as String,
      phone: r['phone'] as String,
      resendAfterSeconds: (r['resendAfterSeconds'] as num?)?.toInt() ?? 30,
    );
  }

  Future<
    ({
      String? customToken,
      String uid,
      bool hasProfile,
      String phone,
      bool faceRequired,
      String? pinTicket,
    })
  >
  verifyOtp(String challengeId, String code) async {
    final r = await _call('verifyOtp', {
      'challengeId': challengeId,
      'code': code,
    });
    return (
      customToken: r['customToken'] as String?,
      uid: r['uid'] as String,
      hasProfile: r['hasProfile'] == true,
      phone: (r['phone'] as String?) ?? '',
      faceRequired: r['faceRequired'] != false,
      // Set when two-step verification is on: the token comes after the PIN.
      pinTicket: r['pinRequired'] == true ? r['pinTicket'] as String? : null,
    );
  }

  /// Second step of a phone sign-in when two-step verification is on.
  Future<({String customToken, String phone, bool faceRequired})>
  verifyTwoStepPin(String ticket, String pin) async {
    final r = await _call('verifyTwoStepPin', {'ticket': ticket, 'pin': pin});
    return (
      customToken: r['customToken'] as String,
      phone: (r['phone'] as String?) ?? '',
      faceRequired: r['faceRequired'] != false,
    );
  }

  Future<void> setTwoStepPin(
    String pin, {
    String? currentPin,
    String? recoveryEmail,
  }) => _call('setTwoStepPin', {
    'pin': pin,
    'currentPin': ?currentPin,
    'recoveryEmail': ?recoveryEmail,
  });
  Future<void> disableTwoStepPin(String pin) =>
      _call('disableTwoStepPin', {'pin': pin});
  Future<void> requestPinReset() => _call('requestPinReset');
  Future<void> cancelPinReset() => _call('cancelPinReset');
  Future<void> setRecoveryEmail(String? email) =>
      _call('setRecoveryEmail', {'email': email});

  /// Signs every other device out. Returns a token this device signs in with again.
  Future<({String customToken, int signedOut})> secureMyAccount({
    String keepDeviceId = '',
  }) async {
    final r = await _call('secureMyAccount', {'keepDeviceId': keepDeviceId});
    return (
      customToken: r['customToken'] as String,
      signedOut: (r['signedOut'] as num?)?.toInt() ?? 0,
    );
  }

  Future<void> updateLinkedDevice(
    String deviceId, {
    String? name,
    bool? hidden,
  }) => _call('updateLinkedDevice', {
    'deviceId': deviceId,
    'name': ?name,
    'hidden': ?hidden,
  });

  Future<void> requestBusinessVerification({
    required String businessName,
    String? registrationNumber,
    String? website,
    String? note,
  }) => _call('requestBusinessVerification', {
    'businessName': businessName,
    'registrationNumber': ?registrationNumber,
    'website': ?website,
    'note': ?note,
  });

  /// Hands the Django face receipt to the backend, which unlocks this sign-in.
  /// Refresh the ID token afterwards to pick up the new claim.
  Future<void> confirmFaceVerification(String receipt) =>
      _call('confirmFaceVerification', {'receipt': receipt});

  // ── Linked (companion) devices — functions/src/devices/devices.service.ts ──
  Future<void> createDeviceLink(Map<String, dynamic> request) =>
      _call('createDeviceLink', request);

  Future<({bool consumed, bool expired, String? ownerUid, String? customToken})>
  getDeviceLink(String requestId) async {
    final r = await _call('getDeviceLink', {'requestId': requestId});
    return (
      consumed: r['consumed'] == true,
      expired: r['expired'] == true,
      ownerUid: r['ownerUid'] as String?,
      customToken: r['customToken'] as String?,
    );
  }

  Future<String?> findDeviceLinkByCode(String code) async =>
      (await _call('findDeviceLinkByCode', {'code': code}))['requestId']
          as String?;
  Future<void> claimDeviceLink(
    String requestId, {
    String? ownerName,
    String? app,
  }) => _call('claimDeviceLink', {
    'requestId': requestId,
    'ownerName': ?ownerName,
    'app': ?app,
  });
  Future<void> registerDevice(Map<String, dynamic> device) =>
      _call('registerDevice', device);

  /// A group message without my name or photo (anonymous.service.ts).
  Future<String> sendAnonymousMessage(
    String chatId,
    String text, {
    Map<String, dynamic>? replyTo,
    String type = 'text',
    Map<String, dynamic>? media,
  }) async =>
      (await _call('sendAnonymousMessage', {
            'chatId': chatId,
            'text': text,
            'type': type,
            'replyTo': ?replyTo,
            'media': ?media,
          }))['messageId']
          as String;

  /// ChitChat Business plan (demo until store payments: plans.service.ts).
  Future<void> setBusinessPlan(String plan, {String period = 'monthly'}) =>
      _call('setBusinessPlan', {'plan': plan, 'period': period});

  Future<void> touchDevice(String deviceId) =>
      _call('touchDevice', {'deviceId': deviceId});
  Future<void> removeDevice(String deviceId) =>
      _call('removeDevice', {'deviceId': deviceId});
  Future<int> removeOtherDevices(String keepDeviceId) async =>
      ((await _call('removeOtherDevices', {'keep': keepDeviceId}))['removed']
              as num?)
          ?.toInt() ??
      0;

  /// Returns the new number and a custom token: the server revokes every
  /// session, and this device signs straight back in with the token.
  Future<({String phone, String? customToken})> confirmNumberChange(
    String challengeId,
    String code,
  ) async {
    final r = await _call('confirmNumberChange', {
      'challengeId': challengeId,
      'code': code,
    });
    return (
      phone: r['phone'] as String,
      customToken: r['customToken'] as String?,
    );
  }

  // ── Account ──
  Future<void> completeRegistration(Map<String, dynamic> profile) =>
      _call('completeRegistration', profile);
  Future<List<Map<String, dynamic>>> matchContacts(List<String> phones) async {
    final r = await _call('matchContacts', {'phones': phones});
    return ((r['matches'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<void> recordProfileView(String viewedUid) =>
      _call('logProfileView', {'viewedUid': viewedUid});
  Future<void> deleteAccount() => _call('deleteAccount');

  /// The ChitChat Calendar chat (created, with a hello, the first time).
  Future<String?> openCalendarChat() async =>
      (await _call('openCalendarChat'))['chatId'] as String?;

  Future<String?> openAlertsChat() async =>
      (await _call('openAlertsChat'))['chatId'] as String?;

  // ── Chats ──
  Future<String> createDirectChat(String otherUid) async =>
      (await _call('createDirectChat', {'otherUid': otherUid}))['chatId']
          as String;

  Future<({String chatId, List<String> refused})> createGroup({
    required String name,
    required List<String> members,
    String? photoPath,
    String? description,
  }) async {
    final r = await _call('createGroup', {
      'name': name,
      'members': members,
      'photoPath': ?photoPath,
      'description': ?description,
    });
    return (
      chatId: r['chatId'] as String,
      refused: List<String>.from((r['refused'] as List?) ?? const []),
    );
  }

  Future<List<String>> updateGroup(
    String chatId,
    Map<String, dynamic> patch,
  ) async {
    final r = await _call('updateGroup', {'chatId': chatId, ...patch});
    return List<String>.from((r['refused'] as List?) ?? const []);
  }

  Future<void> setMemberRole(String chatId, String userId, String role) =>
      _call('setMemberRole', {
        'chatId': chatId,
        'userId': userId,
        'role': role,
      });

  /// Disappearing messages for a chat; [seconds] 0 turns it off (functions setDisappearingTimer).
  Future<void> setDisappearingTimer(String chatId, int seconds) =>
      _call('setDisappearingTimer', {'chatId': chatId, 'seconds': seconds});

  /// The poll's creator reminds members who have not voted; returns how many.
  Future<int> remindPollVoters(String chatId, String messageId) async =>
      ((await _call('remindPollVoters', {
                'chatId': chatId,
                'messageId': messageId,
              }))['reminded']
              as num?)
          ?.toInt() ??
      0;

  Future<void> leaveGroup(String chatId) =>
      _call('leaveGroup', {'chatId': chatId});
  Future<String> getInviteCode(String chatId) async =>
      (await _call('getInviteCode', {'chatId': chatId}))['inviteCode']
          as String;
  Future<String> resetInviteCode(String chatId) async =>
      (await _call('resetInviteCode', {'chatId': chatId}))['inviteCode']
          as String;
  Future<Map<String, dynamic>> previewInvite(String code) =>
      _call('previewInvite', {'code': code});

  Future<Map<String, dynamic>> previewCallLink(String code) =>
      _call('previewCallLink', {'code': code});

  Future<({String code, String url})> createCallLink({
    required bool video,
  }) async {
    final r = await _call('createCallLink', {
      'type': video ? 'video' : 'audio',
    });
    return (code: r['code'] as String, url: r['url'] as String);
  }

  Future<void> revokeCallLink(String code) =>
      _call('revokeCallLink', {'code': code});

  Future<({String chatId, bool alreadyMember})> joinByInvite(
    String code,
  ) async {
    final r = await _call('joinByInvite', {'code': code});
    return (
      chatId: r['chatId'] as String,
      alreadyMember: r['alreadyMember'] == true,
    );
  }

  // ── Business ──
  Future<({int sent, int skipped})> sendBroadcast(
    String listId, {
    required String type,
    String? text,
    Map<String, dynamic>? media,
  }) async {
    final r = await _call('sendBroadcast', {
      'listId': listId,
      'type': type,
      'text': ?text,
      'media': ?media,
    });
    return (
      sent: (r['sent'] as num).toInt(),
      skipped: ((r['skipped'] as List?) ?? const []).length,
    );
  }

  // ── Business team (agents) ──
  Future<Map<String, dynamic>> getTeamDashboard() async =>
      Map<String, dynamic>.from(
        (await _call('getTeamDashboard'))['dashboard'] as Map,
      );

  /// Returns {agent, enrollmentGrant, enrollmentGrantExpiresAt, ...}.
  Future<Map<String, dynamic>> addBusinessAgent({
    required String businessId,
    required String firstName,
    required String surname,
    required String phoneNumber,
  }) => _call('addBusinessAgent', {
    'businessId': businessId,
    'firstName': firstName,
    'surname': surname,
    'phoneNumber': phoneNumber,
    'consentConfirmed': true,
  });

  Future<Map<String, dynamic>> requestAgentFaceGrant(
    String businessId,
    String agentId,
  ) => _call('requestAgentFaceGrant', {
    'businessId': businessId,
    'agentId': agentId,
  });

  Future<Map<String, dynamic>> completeAgentFaceEnrollment(
    String businessId,
    String agentId,
    String receipt,
  ) => _call('completeAgentFaceEnrollment', {
    'businessId': businessId,
    'agentId': agentId,
    'receipt': receipt,
  });

  Future<void> setMyAgentStatus(String businessId, String? status) =>
      _call('setMyAgentStatus', {'businessId': businessId, 'status': status});

  // ── Calls & meetings ──
  Future<({String status, String room})> startCall({
    required String callId,
    required String calleeUid,
    required String type,
  }) async {
    final r = await _call('startCall', {
      'callId': callId,
      'calleeUid': calleeUid,
      'type': type,
    });
    return (status: r['status'] as String, room: r['room'] as String);
  }

  Future<void> answerCall(String callId) =>
      _call('answerCall', {'callId': callId});
  Future<void> rejectCall(String callId) =>
      _call('rejectCall', {'callId': callId});

  /// Ring [calleeUid] into an existing live call (group call "add person").
  Future<void> addCallParticipant(String callId, String calleeUid) =>
      _call('addCallParticipant', {'callId': callId, 'calleeUid': calleeUid});
  Future<void> endCall(String callId) => _call('endCall', {'callId': callId});

  /// Join a call I missed being added to, while it goes on (functions joinCall).
  Future<({String room, String type})> joinCall(String callId) async {
    final r = await _call('joinCall', {'callId': callId});
    return (room: r['room'] as String, type: r['type'] as String? ?? 'audio');
  }

  /// Merge calls: the people on [heldCallId] join [callId] (functions mergeCalls).
  Future<void> mergeCalls(String callId, String heldCallId) =>
      _call('mergeCalls', {'callId': callId, 'heldCallId': heldCallId});

  /// My side of an answered call on hold or back (call waiting).
  Future<void> holdCall(String callId, {required bool held}) =>
      _call('holdCall', {'callId': callId, 'held': held});
  Future<({String token, String url})> liveKitToken(String room) async {
    final r = await _call('liveKitToken', {'room': room});
    return (token: r['token'] as String, url: r['url'] as String);
  }

  Future<String> createMeeting(Map<String, dynamic> meeting) async =>
      (await _call('createMeeting', meeting))['meetingId'] as String;
    Future<void> endMeeting(String meetingId) =>
      _call('endMeeting', {'meetingId': meetingId});
  /// Hosts: the meeting's recordings, with a download link once ready.
  Future<List<Map<String, dynamic>>> meetingRecordings(String meetingId) async {
    final r = await _call('getMeetingRecordings', {'meetingId': meetingId});
    return [for (final x in (r['recordings'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
  }

  /// One-time code so "Open in browser" signs the browser in as me (2 min, single use).
  Future<String> createMeetingSignInLink(String meetingId) async =>
      (await _call('createMeetingSignInLink', {'meetingId': meetingId}))['code']
          as String;
  Future<void> cancelMeeting(String meetingId, {bool series = false}) =>
      _call('cancelMeeting', {'meetingId': meetingId, if (series) 'series': true});

  /// Host controls (functions meetings.service.ts updateMeetingSettings).
  Future<void> updateMeetingSettings(
    String meetingId, {
    bool? locked,
    bool? guestAccess,
  }) => _call('updateMeetingSettings', {
    'meetingId': meetingId,
    'locked': ?locked,
    'guestAccess': ?guestAccess,
  });
  // ── Presence ──
  /// Rebuild who may see my last seen and online (presenceAccess).
  Future<void> refreshPresenceAccess() => _call('refreshPresenceAccess');

  /// This phone has the incoming call: the caller sees "Ringing...".
  Future<void> ackCall(String callId) => _call('ackCall', {'callId': callId});

  // ── Task lists ──
  Future<void> toggleTask(
    String chatId,
    String messageId,
    String itemId, {
    required bool done,
  }) => _call('toggleTask', {
    'chatId': chatId,
    'messageId': messageId,
    'itemId': itemId,
    'done': done,
  });
}

final functionsApiProvider = Provider<FunctionsApi>(
  (ref) => FunctionsApi(
    ref.watch(functionsProvider),
    http: callablesOverHttp
        ? CallableHttp(
            app: ref.watch(firebaseAppProvider),
            region: ref.watch(brandProvider).functionsRegion,
            emulatorOrigin: functionsEmulatorOrigin,
          )
        : null,
  ),
);
