// ─── ChitChat Cloud Functions ────────────────────────────────────────────────
// Callable names are the contract with the Flutter app
// (lib/core/firebase/functions_api.dart). Keep both in sync.
import { setGlobalOptions } from 'firebase-functions/v2';

setGlobalOptions({ maxInstances: 50, memory: '256MiB' });

export { requestOtp, verifyOtp, confirmNumberChange, switchApp } from './auth/auth.controller';
export { openAlertsChat } from './auth/alerts_bot';
export { confirmFaceVerification } from './auth/face.service';
export {
  createDeviceLink,
  getDeviceLink,
  findDeviceLinkByCode,
  claimDeviceLink,
  registerDevice,
  touchDevice,
  removeDevice,
  removeOtherDevices,
} from './devices/devices.service';
// Exported under new names: the React Native backend already has functions
// called recordProfileView / cleanupExpiredMessages / cleanupExpiredStatuses
// (us-central1) in this project, and a same-name deploy would delete them.
export { completeRegistration, matchContacts, recordProfileView as logProfileView, deleteAccount } from './users/users.service';
export {
  createDirectChat,
  createGroup,
  updateGroup,
  setMemberRole,
  leaveGroup,
  getInviteCode,
  resetInviteCode,
  previewInvite,
  joinByInvite,
  setDisappearingTimer,
} from './chats/chats.service';
export { onMessageCreated, onMessageUpdated, onHiddenMessageCreated, ackDelivery } from './messages/messages.service';
export { sendBroadcast } from './business/business.service';
export {
  getTeamDashboard,
  addBusinessAgent,
  requestAgentFaceGrant,
  completeAgentFaceEnrollment,
  setMyAgentStatus,
} from './business/agents.service';
export {
  startCall,
  answerCall,
  rejectCall,
  endCall,
  addCallParticipant,
  holdCall,
  ackCall,
  mergeCalls,
  joinCall,
  liveKitToken,
  expireRingingCalls,
} from './calls/calls.service';
export {
  createMeeting,
  endMeeting,
  cancelMeeting,
  getMeetingPreview,
  requestMeetingJoin,
  knockMeeting,
  lookupMeetingGuest,
  joinMeetingRoom,
  respondToJoinRequest,
  removeMeetingParticipant,
  muteMeetingParticipant,
  muteAllMeetingParticipants,
  setMeetingSpotlight,
  startMeetingRecording,
  stopMeetingRecording,
  getMeetingRecordings,
  createGuestUpgradeTicket,
  claimGuestSeat,
  saveMeetingSticker,
  updateMeetingSettings,
  setMeetingHost,
  expireMeetings,
  scheduleRepeatingMeetings,
  createMeetingSignInLink,
  redeemMeetingSignInLink,
} from './meetings/meetings.service';
export { onStatusReaction, onStatusReshared, onReportCreated } from './triggers/firestore.triggers';
export { onMeetingEnded } from './meetings/meeting_minutes';
export {
  onStatusViewCreated,
  onStatusReactionCounted,
  onStatusPollVote,
  onStatusAnswer,
  onStatusLinkTap,
  publishScheduledStatuses,
} from './status/status.service';
export {
  cleanupExpiredMessages as purgeExpiredMessages,
  cleanupExpiredStatuses as archiveExpiredStatuses,
  cleanupStaleRecords,
  cleanupDisappearingMessages,
} from './scheduled/message_cleanup';
export { openCalendarChat, onCalendarChatMessage, calendarReminders } from './calendar/calendar_bot';
export { toggleTask } from './tasks/tasks.service';
export { refreshPresenceAccess, onPrivacySettingsWritten, onPeerAdded, onBlockChanged } from './presence/presence.service';
export { enforceSingleLogin } from './auth/single_login.service';
export { setTwoStepPin, disableTwoStepPin, verifyTwoStepPin, setRecoveryEmail, requestPinReset, cancelPinReset } from './security/twostep.service';
export { onNewSignIn, secureMyAccount, updateLinkedDevice, requestBusinessVerification } from './security/account_security.service';
export { setBusinessPlan } from './business/plans.service';
export { sendAnonymousMessage } from './messages/anonymous.service';
export { onPollVoteWritten, remindPollVoters, pollAutoReminders, publishScheduledPolls } from './messages/polls.service';
export { createCallLink, revokeCallLink, previewCallLink } from './calls/calls.service';
export { onLiveTripWritten, liveTripChecks } from './chats/live_trips';
