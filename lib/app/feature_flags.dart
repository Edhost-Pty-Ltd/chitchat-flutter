/// What each app may show. Mirrors react-native/src/config/featureFlags.ts.
/// Flags hide UI only; the server rules decide what is actually allowed.
class FeatureFlags {
  const FeatureFlags({
    required this.dashboard,
    required this.broadcast,
    required this.catalog,
    required this.calendar,
    required this.status,
    required this.contacts,
    required this.voiceCalls,
    required this.videoCalls,
    required this.meetingRooms,
    required this.faceVerification,
    required this.documentViewer,
    required this.contentFilter,
    required this.smsInvite,
    required this.chatLabels,
  });

  /// Business dashboard tab (analytics, profile completeness).
  final bool dashboard;
  final bool broadcast;
  final bool catalog;
  final bool calendar;
  final bool status;
  final bool contacts;
  final bool voiceCalls;
  final bool videoCalls;
  final bool meetingRooms;

  /// Login face check after the OTP (RN FaceEnrollment). The server decides
  /// whether a sign-in needs it (FACE_LOGIN_REQUIRED, exempt test numbers);
  /// this flag only marks the feature as part of the app.
  final bool faceVerification;
  final bool documentViewer;

  /// Mask objectionable words before sending (Apple guideline 1.2).
  final bool contentFilter;
  final bool smsInvite;
  final bool chatLabels;

  static const business = FeatureFlags(
    dashboard: true,
    broadcast: true,
    catalog: true,
    calendar: true,
    status: true,
    contacts: true,
    voiceCalls: true,
    videoCalls: true,
    meetingRooms: true,
    faceVerification: true,
    documentViewer: true,
    contentFilter: true,
    smsInvite: true,
    chatLabels: true,
  );

  static const messenger = FeatureFlags(
    dashboard: false,
    broadcast: false,
    catalog: false,
    calendar: true,
    status: true,
    contacts: true,
    voiceCalls: true,
    videoCalls: true,
    meetingRooms: true,
    faceVerification: true,
    documentViewer: true,
    contentFilter: true,
    smsInvite: true,
    chatLabels: false,
  );
}
