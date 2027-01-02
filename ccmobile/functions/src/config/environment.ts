// ─── Runtime configuration ───────────────────────────────────────────────────
// Every credential is a Secret Manager secret (defineSecret) and every tunable
// is a parameter (defineString/defineInt). Nothing sensitive lives in code or
// in the Flutter app. Set them with:
//   firebase functions:secrets:set OTP_PEPPER --project <alias>
//   firebase functions:config is NOT used (deprecated).
// Local emulator values go in functions/.secret.local and functions/.env.local
// (both gitignored). See ENVIRONMENT_VARIABLES.md.
import { defineBoolean, defineInt, defineSecret, defineString } from 'firebase-functions/params';

/** Region for every function. Keep it next to the Firestore location. */
export const REGION = defineString('FUNCTIONS_REGION', { default: 'africa-south1' });
/**
 * Scheduled jobs only. Cloud Scheduler has no africa-south1 location, so they
 * run in europe-west1 (next to the Realtime Database). They only touch
 * Firestore in the background, so the extra distance does not reach users.
 */
export const SCHEDULER_REGION = defineString('SCHEDULER_REGION', { default: 'europe-west1' });

// ── OTP ──────────────────────────────────────────────────────────────────────
/** HMAC key used to hash OTP codes at rest. 32+ random bytes, base64. */
export const OTP_PEPPER = defineSecret('OTP_PEPPER');
/** bulksms | console. `console` only works inside the emulator. */
export const SMS_PROVIDER = defineString('SMS_PROVIDER', { default: 'bulksms' });
/**
 * Lets SMS_PROVIDER=console run in a real project (codes go to the function
 * log). Temporary testing switch; keep false once BulkSMS is configured.
 */
export const ALLOW_CONSOLE_OTP = defineBoolean('ALLOW_CONSOLE_OTP', { default: false });
export const OTP_TTL_SECONDS = defineInt('OTP_TTL_SECONDS', { default: 300 });
export const OTP_MAX_ATTEMPTS = defineInt('OTP_MAX_ATTEMPTS', { default: 5 });
/** Countries (ISO alpha-2, comma separated) the app may send SMS to. */
export const OTP_ALLOWED_REGIONS = defineString('OTP_ALLOWED_REGIONS', {
  default: 'ZA,BW,LS,NA,ZW,MZ,SZ,US,AE,GH,CM,CF,CU',
});
/**
 * Review/test numbers that never receive SMS and accept a fixed code, e.g.
 * "+27841234567:123456,+27641234567:123456". Leave empty in production unless
 * the store review team needs it; every use is logged.
 */
export const OTP_TEST_NUMBERS = defineString('OTP_TEST_NUMBERS', { default: '' });
/**
 * Most verification SMS sent per day across everyone (a cost breaker against
 * SMS pumping). Codes to numbers with the app installed go in-app and do not
 * count. Raise it in functions/.env.<project> before a big launch.
 */
export const SMS_DAILY_CAP = defineInt('SMS_DAILY_CAP', { default: 10000 });

/** BulkSMS API token (bulksms.com → Settings → API Tokens). */
export const BULKSMS_TOKEN_ID = defineSecret('BULKSMS_TOKEN_ID');
export const BULKSMS_TOKEN_SECRET = defineSecret('BULKSMS_TOKEN_SECRET');
/** Sender ID for BulkSMS (alphanumeric, e.g. 'ChitChat', or empty for no sender). */
export const BULKSMS_SENDER_ID = defineString('BULKSMS_SENDER_ID', { default: 'none' });

// ── Calls (LiveKit) ──────────────────────────────────────────────────────────
export const LIVEKIT_URL = defineSecret('LIVEKIT_URL');
export const LIVEKIT_API_KEY = defineSecret('LIVEKIT_API_KEY');
export const LIVEKIT_API_SECRET = defineSecret('LIVEKIT_API_SECRET');
/**
 * Google service-account key (JSON) that LiveKit uses to upload meeting
 * recordings into the Storage bucket (Storage Object Creator + Viewer).
 * "{}" until set up; Record then says it is not available yet.
 */
export const RECORDING_GCS_CREDENTIALS = defineSecret('RECORDING_GCS_CREDENTIALS');
export const CALL_RING_TIMEOUT_SECONDS = defineInt('CALL_RING_TIMEOUT_SECONDS', { default: 60 });

// ── iOS VoIP push (PushKit via APNs; FCM cannot deliver VoIP pushes) ─────────
export const APNS_KEY_P8 = defineSecret('APNS_KEY_P8');
export const APNS_KEY_ID = defineString('APNS_KEY_ID', { default: '' });
export const APNS_TEAM_ID = defineString('APNS_TEAM_ID', { default: '3D9KRP86P4' });
export const APNS_PRODUCTION = defineBoolean('APNS_PRODUCTION', { default: true });

// ── Login face verification (the existing Django face service) ──────────────
/**
 * HMAC key shared with the Django face service (same value as its
 * FACE_VERIFICATION_RECEIPT_SECRET). Django signs a receipt after the live
 * face matched; these functions check it before unlocking the sign-in.
 */
export const FACE_VERIFICATION_RECEIPT_SECRET = defineSecret('FACE_VERIFICATION_RECEIPT_SECRET');
/**
 * HMAC key shared with Django (its AGENT_FACE_ENROLLMENT_SECRET) for the
 * manager-assisted agent face enrollment grant and completion receipt.
 */
export const AGENT_FACE_ENROLLMENT_SECRET = defineSecret('AGENT_FACE_ENROLLMENT_SECRET');
/** Kill switch, like the RN server's FACE_LOGIN_REQUIRED. */
export const FACE_LOGIN_REQUIRED = defineBoolean('FACE_LOGIN_REQUIRED', { default: true });
/**
 * Comma-separated test numbers that skip the face step. Honoured only in the
 * emulator, the same way the RN server refused it in production.
 */
export const FACE_LOGIN_EXEMPT_PHONES = defineString('FACE_LOGIN_EXEMPT_PHONES', { default: '' });

// ── Data retention (mirrors the React Native backend) ────────────────────────
/** Messages expire after this many hours (RN: MESSAGE_TTL_MS = 72h). */
export const MESSAGE_TTL_HOURS = defineInt('MESSAGE_TTL_HOURS', { default: 72 });
/** Statuses expire after this many hours. */
export const STATUS_TTL_HOURS = defineInt('STATUS_TTL_HOURS', { default: 24 });

/** iOS bundle ids per app, used as the APNs topic for VoIP pushes. */
export const IOS_BUNDLE_IDS: Record<AppVariant, string> = {
  business: 'com.edhost.ChitChatBusiness',
  messenger: 'com.edhost.chitchat.app',
};

export type AppVariant = 'business' | 'messenger';

export function isEmulator(): boolean {
  return process.env.FUNCTIONS_EMULATOR === 'true';
}

/**
 * Firestore database the app uses. A named database so it can live in
 * africa-south1 (the project's (default) database is in nam5 and still serves
 * the React Native app). The Flutter app uses the same id (firebase_providers.dart).
 */
export const FIRESTORE_DATABASE_ID = 'chitchat-za';

/** Realtime Database instance (presence, typing), europe-west1. */
export const RTDB_URL = 'https://chitchatbusiness-880ce-default-rtdb.europe-west1.firebasedatabase.app';
