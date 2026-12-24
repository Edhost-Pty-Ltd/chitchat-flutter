# ChitChat Flutter: implementation progress

Last updated: 2026-12-11

## Locations
- React Native reference (do not modify): `../react-native`
- Flutter app: `.` (`chitchat/`)
- Backup taken before flavorizr: `../chitchat.backup-20261213-1913`
- Note: the repo-root `.gitignore` ignores `chitchat/` entirely, so this project is not tracked by git yet. Nothing has been committed or pushed.

## Phases
| Phase | State |
|---|---|
| 1. Inspect RN + Flutter | Done |
| 2. Inventory | Done |
| 3. Assets + architecture | Done |
| 4. White-label + native identities | Done (flavors, per-flavor Firebase files, signing) |
| 5. Firebase + Cloud Functions | Done, not deployed. `npm test`: 10 unit + 40 emulator tests pass |
| 6-10. Flutter features | Screens done; face verification and linked devices added |
| 11. Tests/validation | Backend done; Flutter device testing by the owner |
| 12. Docs | In progress |

## Sign-in flow
Terms → Quick sign-in → OTP (own 6-digit code, HMAC at rest, `requestOtp`/`verifyOtp`) →
**face check** (`/face-verification`) → profile setup for a new account → **Chats**.

### Login face check (same as the RN app, recovery mode)
- Liveness on the phone: `animated_face_detection` (two random movements, then
  "look at the camera"; one tracked face, multi-face fails, blink hysteresis).
- FaceAISDK (`face_recognition_flutter` 2.1.1 = the RN SDK builds, iOS
  FaceAISDK_Core 2026.09.22 / Android 2026.09.29) turns the selfie into the
  1024-char feature the Django service validates.
- Old Django face API, unchanged (`AppEnv.faceApiUrl`, default
  `https://d3v29n52uoj0h2.cloudfront.net`): `GET /api/face/status/`,
  `POST /api/face/enroll/` (first-time setup), `POST /api/face/verify-login/`.
  The match is made on the server (InsightFace on the photo).
- The Django receipt goes to the new callable `confirmFaceVerification`, which
  checks the HMAC (`FACE_VERIFICATION_RECEIPT_SECRET`, shared with Django), the
  uid, the sign-in's `auth_time` and single use, then adds the `auth_time` to the
  user's `faceSessions` claim.
- Enforcement: every callable (`requireUid`), firestore.rules and storage.rules
  refuse a sign-in until it is face-verified (`sessionOk()`), like the RN server.
- Exempt: companions; test numbers in `FACE_LOGIN_EXEMPT_PHONES` (emulator only);
  everyone when `FACE_LOGIN_REQUIRED=false`.

### Linked (companion) devices (port of RN device-links)
- Callables: `createDeviceLink`, `getDeviceLink`, `findDeviceLinkByCode`,
  `claimDeviceLink`, `registerDevice`, `touchDevice`, `removeDevice`, `removeOtherDevices`.
- Data: `deviceLinks/{requestId}` (server-only), `users/{uid}/linkedDevices/{deviceId}` (owner reads).
- New device: Quick sign-in → "Link as Companion Device" → QR `chitchat://link/<64 hex>`
  or code `XXXXX-XXXXX`, polled every 2 s for 10 min.
- Primary: Settings → Linked Devices → + → Scan QR Code / Enter Code. Remove one or all.
- A removed companion is refused by rules and callables (within 10 s) and signs
  out with "Device removed".
- Companion limits: no presence, no status views/posting/editing/deleting, no
  account, privacy or profile changes, read-only Linked Devices.

## iOS build
CocoaPods only (pubspec `enable-swift-package-manager: false`): FaceAISDK_Core
and ML Kit are CocoaPods-only and share GoogleUtilities with Firebase. Minimum iOS 15.5.

## Known blockers (need a decision or a credential)
1. Production data is in Postgres (react-native/server). A Postgres → Firestore migration and cutover plan are required.
2. Secrets not set yet: `OTP_PEPPER`, `LIVEKIT_URL`, SMS provider secrets, `FACE_VERIFICATION_RECEIPT_SECRET` (copy the existing Django value).
3. SMS provider choice (BulkSMS or Twilio).
4. Storage rules can only read the `(default)` Firestore database; the app uses `chitchat-za`. Decision pending.
5. Anonymous sign-in must be enabled in Firebase Console for device linking.
6. FaceAISDK needs a commercial licence for production (its LICENSE file); confirm the RN app's licence covers these bundle ids.
7. Deploying rules/functions to chitchatbusiness-880ce needs explicit approval.
