# Test Accounts Configuration

## Overview

Test accounts configured in this app will automatically bypass facial recognition verification. When these numbers sign in, they'll see "Verified (test account)" instead of being prompted for face capture.

## Currently Configured Test Numbers

| Phone Number | Verification Code | Purpose |
|-------------|-------------------|---------|
| +27 84 123 4567 | 123456 | Test account 1 |
| +27 64 123 4567 | 123456 | Test account 2 |

## How It Works

### 1. Firebase Console Configuration

The test numbers are configured in Firebase Console:
1. Go to **Authentication** → **Sign-in method**
2. Click **Phone** provider settings
3. Scroll to **Phone numbers for testing**
4. Add the numbers with verification code `123456`

**These numbers can sign in without receiving an actual SMS.**

### 2. Face Verification Bypass

The app checks if a signed-in phone number is in the test accounts list:
- File: `lib/core/config/test_accounts.dart`
- When a test account signs in, face verification is automatically skipped
- Shows "Verified (test account)" message instead of face capture screen
- User proceeds directly to the app

### 3. What Test Accounts Can Do

✅ **Sign in without SMS** (uses hardcoded verification code 123456)  
✅ **Skip face capture** (automatically verified)  
✅ **Full app access** (can send messages, make calls, etc.)  
✅ **Works on TestFlight and Play Console** (testers use these numbers)

❌ **Should NOT be real user numbers** (security risk)

## Adding More Test Accounts

### Step 1: Add to Firebase Console

1. Open Firebase Console → chitchatbusiness-880ce project
2. Authentication → Sign-in method → Phone
3. Under "Phone numbers for testing", click **Add number**
4. Enter phone number (e.g., +27 71 555 1234)
5. Enter verification code (e.g., 123456)
6. Click **Add**

### Step 2: Add to App Code

Edit `lib/core/config/test_accounts.dart`:

```dart
static const _testPhoneNumbers = {
  '+27841234567',  // Test account 1
  '+27641234567',  // Test account 2
  '+27715551234',  // Add new test number here (remove spaces/dashes)
};
```

**Important:** Phone numbers in code must be normalized (no spaces, dashes, or parentheses).

### Step 3: Rebuild the App

```bash
# Android
./scripts/build_aab.sh business
./scripts/build_apk.sh business

# iOS
./scripts/build_ipa.sh business app-store
```

Upload the new build to TestFlight/Play Console.

## Testing the Feature

### Manual Test

1. Install the app on a test device
2. Sign in with a test number (e.g., +27 84 123 4567)
3. Enter verification code: `123456`
4. **Expected:** Screen shows "Verified (test account)" for ~1 second, then proceeds to home screen
5. **No face capture screen should appear**

### Debug Logs

When a test account signs in, you'll see in console:
```
[FaceVerification] Test account detected: +27841234567
```

## Security Notes

⚠️ **IMPORTANT:**
- Never add real user phone numbers to `test_accounts.dart`
- Test numbers are compiled into the app binary
- Anyone with the app can sign in as these numbers (without SMS or face verification)
- Only use dedicated test numbers that have no real user data

## Removing Test Accounts

To remove a test account:

1. **Remove from Firebase Console** (Authentication → Phone → Phone numbers for testing)
2. **Remove from `test_accounts.dart`**
3. **Rebuild and redeploy the app**

Existing installations with the old code will still bypass verification until users update.

## Troubleshooting

### Test account still prompts for face verification

**Check:**
- Is the number in `lib/core/config/test_accounts.dart`?
- Is it normalized (no spaces/dashes)?
- Did you rebuild the app after adding it?
- Is the user signed in with that exact number?

### Test account can't receive verification code

**Check:**
- Is the number added to Firebase Console → Phone numbers for testing?
- Is the verification code exactly `123456`?
- Is the number format correct (+country code)?

### "Service unavailable" error on test account

Test accounts skip face verification but still need network access for other features (messages, calls). Check internet connection.

## For QA Testers

When testing ChitChat Business or Messenger:

1. Use one of the test numbers above
2. Sign in normally
3. When asked for verification code, enter: **123456**
4. You'll see "Verified (test account)" — this is normal
5. You now have full access to the app
6. Test all features (messages, calls, contacts, etc.)

**Do NOT share test account numbers publicly** — they're for internal QA only.
