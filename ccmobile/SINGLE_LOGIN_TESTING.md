# Single Login Testing Checklist

## Pre-Deployment Verification

### ✅ Backend Function Deployed
```bash
cd functions
npm run build
firebase deploy --only functions:enforceSingleLogin
```

**Verify in Firebase Console:**
- [ ] Function `enforceSingleLogin` is listed
- [ ] Region: `africa-south1`
- [ ] Status: Healthy (green checkmark)

---

## Test Scenarios

### Test 1: Same App, Two Devices (Basic Case)
**Setup:**
- Device A: iPhone with ChitChat Messenger
- Device B: iPad with ChitChat Messenger
- Phone Number: +27821234567

**Steps:**
1. [ ] Login on Device A with Messenger
2. [ ] Verify Device A is fully functional (send message, etc.)
3. [ ] Login on Device B with Messenger (same phone number)
4. [ ] Wait 2 seconds

**Expected Results:**
- [ ] Device A automatically logs out (no dialog)
- [ ] Device A shows SnackBar: "You were logged out because you signed in on ChitChat Messenger (iPad model)"
- [ ] Device A navigates to login screen
- [ ] Device B remains logged in and functional

**Firestore Verification:**
```
users/{userId}/devices/{deviceA}
  - forceLogout: true
  - logoutReason: "Logged in on ChitChat Messenger"
  - loggedInOn: "ChitChat Messenger (iPad model)"
  
users/{userId}/devices/{deviceB}
  - forceLogout: false
```

---

### Test 2: Switching Between Apps (Cross-App)
**Setup:**
- Device: iPhone
- Phone Number: +27821234567

**Steps:**
1. [ ] Login with ChitChat Messenger
2. [ ] Close Messenger (keep running in background)
3. [ ] Open ChitChat Business
4. [ ] Login with Business (same phone number)
5. [ ] Switch back to Messenger app

**Expected Results:**
- [ ] Messenger app detects logout within 2 seconds
- [ ] Shows SnackBar: "You were logged out because you signed in on ChitChat Business (iPhone model)"
- [ ] Navigates to login screen
- [ ] Business app remains logged in

---

### Test 3: Multiple Sessions (3+ Devices)
**Setup:**
- Device A: iPhone with Messenger
- Device B: iPad with Messenger
- Device C: Android with Business
- Phone Number: +27821234567

**Steps:**
1. [ ] Login on Device A
2. [ ] Login on Device B (A should logout)
3. [ ] Login on Device C (B should logout)
4. [ ] Verify only Device C is logged in

**Expected Results:**
- [ ] Device A: Logged out when B logged in
- [ ] Device B: Logged out when C logged in
- [ ] Device C: Remains logged in
- [ ] All previous devices showed SnackBar notifications

---

### Test 4: Different Phone Numbers (No Logout)
**Setup:**
- Device A: iPhone with Messenger, +27821111111
- Device B: iPad with Business, +27822222222

**Steps:**
1. [ ] Login on Device A with phone +27821111111
2. [ ] Login on Device B with phone +27822222222
3. [ ] Wait 10 seconds

**Expected Results:**
- [ ] Both devices remain logged in
- [ ] No SnackBar notifications
- [ ] Both apps fully functional

---

### Test 5: Rapid Login/Logout Loop
**Setup:**
- Device A and Device B
- Same phone number

**Steps:**
1. [ ] Login on Device A
2. [ ] Immediately login on Device B (within 1 second)
3. [ ] Immediately login on Device A again (within 1 second)
4. [ ] Wait 5 seconds

**Expected Results:**
- [ ] Final device logged in remains active
- [ ] All other devices logout
- [ ] No infinite loop
- [ ] No duplicate SnackBar messages

---

### Test 6: Network Interruption
**Setup:**
- Device A: Logged in
- Device B: About to login

**Steps:**
1. [ ] Login on Device A
2. [ ] Turn off WiFi/Mobile Data on Device A
3. [ ] Login on Device B (same phone)
4. [ ] Turn on WiFi/Mobile Data on Device A
5. [ ] Wait 10 seconds

**Expected Results:**
- [ ] Device A detects logout once reconnected
- [ ] Shows SnackBar notification
- [ ] Navigates to login screen
- [ ] No crash or error dialog

---

### Test 7: Backend Function Failure (Resilience)
**Setup:**
- Temporarily break the Cloud Function (comment out batch.commit())

**Steps:**
1. [ ] Deploy broken function
2. [ ] Login on Device A
3. [ ] Login on Device B
4. [ ] Check Device A status

**Expected Results:**
- [ ] Device A remains logged in (function failed silently)
- [ ] Device B logs in successfully
- [ ] Both devices work normally
- [ ] Error logged in Firebase Console → Functions → Logs

**Cleanup:**
- [ ] Fix and redeploy function
- [ ] Verify Test 1 works again

---

### Test 8: Logout Timing (Performance)
**Setup:**
- Two devices with fast internet

**Steps:**
1. [ ] Login on Device A
2. [ ] Start timer
3. [ ] Login on Device B
4. [ ] Stop timer when Device A shows SnackBar

**Expected Results:**
- [ ] Logout detected within 2 seconds
- [ ] Typically <500ms on good connection
- [ ] SnackBar appears immediately after logout
- [ ] No delay or hanging

---

### Test 9: User Experience (No Dialog)
**Setup:**
- Device A logged in
- User is actively using the app (typing message)

**Steps:**
1. [ ] Device A: Start typing a message
2. [ ] Device B: Login with same phone
3. [ ] Observe Device A behavior

**Expected Results:**
- [ ] No AlertDialog interrupting user
- [ ] Immediate logout with SnackBar (bottom of screen)
- [ ] Message draft may be lost (expected)
- [ ] Clean navigation to login screen
- [ ] User can immediately login again

---

## Firestore Manual Checks

### Check Device Document Structure
```
users/{userId}/devices/{deviceId}
  ✓ phoneNumber: string (exists)
  ✓ app: "messenger" or "business"
  ✓ platform: "ios" or "android"
  ✓ forceLogout: boolean (defaults to false)
  ✓ logoutReason: string (when forceLogout=true)
  ✓ loggedInOn: string (when forceLogout=true)
  ✓ updatedAt: Timestamp
```

### Query Duplicate Phone Numbers
In Firestore Console:
1. [ ] Go to `users` collection
2. [ ] Pick any user document
3. [ ] Go to `devices` subcollection
4. [ ] Check all devices with same `phoneNumber`
5. [ ] Verify only one has `forceLogout=false`

---

## Firebase Function Logs

### Check Successful Enforcement
```
INFO: Enforcing single login
  phoneNumber: +2782*****67
  newDevice: { userId: "abc...", deviceId: "xyz...", app: "ChitChat Messenger" }
  terminatingSessions: 1

INFO: Single login enforced
  phoneNumber: +2782*****67
  sessionsTerminated: 1
```

### Check Error Cases
```
ERROR: Error enforcing single login
  userId: "abc123"
  deviceId: "xyz789"
  phoneNumber: +2782*****67
  error: "Permission denied"
```

---

## Edge Cases

### Edge Case 1: User Clears App Data
**Steps:**
1. [ ] Login on Device A
2. [ ] Clear app data/cache on Device A
3. [ ] Login on Device A again

**Expected:**
- [ ] No duplicate devices (old one not registered)
- [ ] Clean login

### Edge Case 2: Anonymous User (No Phone)
**Steps:**
1. [ ] Sign in anonymously (if supported)
2. [ ] Check device document

**Expected:**
- [ ] `phoneNumber` field is null/missing
- [ ] Function skips enforcement
- [ ] No logout triggered

### Edge Case 3: Companion/Linked Device
**Steps:**
1. [ ] Login on primary phone
2. [ ] Link tablet as companion device
3. [ ] Login on another phone with same number

**Expected:**
- [ ] Both primary and companion log out
- [ ] New phone is the only active session

---

## Rollback Verification

If you need to rollback:

1. [ ] Comment out function export in `functions/src/index.ts`
2. [ ] Deploy: `npm run build && firebase deploy --only functions`
3. [ ] Verify: Test 1 should allow dual login (no logout)
4. [ ] Restore: Uncomment and redeploy

---

## Sign-Off Checklist

Before declaring production-ready:

- [ ] All 9 test scenarios passed
- [ ] Edge cases verified
- [ ] Firestore structure correct
- [ ] Function logs show no errors
- [ ] Performance <2 seconds
- [ ] User experience smooth (SnackBar, no dialog)
- [ ] Different phone numbers don't interfere
- [ ] Rollback plan tested and documented
- [ ] Team trained on troubleshooting

---

## Notes & Observations

**Date Tested:** _______________

**Devices Used:**
- Device A: _______________
- Device B: _______________

**Issues Found:**
- 
- 
- 

**Performance:**
- Average logout time: _______ ms
- Network conditions: _______

**Signed Off By:** _______________
