# Single Login - Quick Reference Card

## 🚀 Deploy in 3 Commands

```bash
cd functions
npm run build
firebase deploy --only functions:enforceSingleLogin
```

## ✅ Verify Deployment

```bash
firebase functions:list | grep enforceSingleLogin
# Should show: enforceSingleLogin(africa-south1)
```

## 🧪 Quick Test (2 minutes)

1. Login on Device A (iPhone, Messenger, +27821234567)
2. Login on Device B (iPad, Messenger, same phone)
3. **Expected:** Device A logs out, shows SnackBar, goes to login screen

## 📊 Check Logs

```bash
firebase functions:log --only enforceSingleLogin --limit 10
```

**Success looks like:**
```
INFO: Enforcing single login
INFO: Single login enforced
  sessionsTerminated: 1
```

## 🔍 Debug Firestore

**Path:** `users/{userId}/devices/{deviceId}`

**Check:**
- Old device: `forceLogout: true`
- New device: `forceLogout: false`

## ⚠️ Rollback (Emergency)

```bash
cd functions/src
# Comment line 60 in index.ts:
# export { enforceSingleLogin } from './auth/single_login.service';

npm run build
firebase deploy --only functions
```

## 📱 Expected UX

**Before:** AlertDialog blocks user → Click OK → Logout

**After:** Instant logout → SnackBar at bottom → Navigate to login

**SnackBar Message:**
> "You were logged out because you signed in on ChitChat Messenger (iPhone 15)"

## 🎯 Key Files

| File | Purpose |
|------|---------|
| `functions/src/auth/single_login.service.ts` | Backend enforcement |
| `lib/core/services/force_logout_service.dart` | Client listener |
| `SINGLE_LOGIN_TESTING.md` | Full test scenarios |

## 🐛 Common Issues

**Issue:** User not logging out  
**Fix:** Check Firestore `forceLogout` flag, restart app

**Issue:** Function not triggering  
**Fix:** Verify `phoneNumber` field exists in device doc

**Issue:** Both stay logged in  
**Fix:** Check function logs for errors

## 📈 Performance Targets

- Logout detection: **<500ms**
- Function execution: **1-3 seconds**
- User-perceived: **Instant**

## 💰 Cost

**Expected:** ~$0.60/month for 10,000 users

## 🎉 Success Criteria

- [x] Code written and compiled
- [ ] Function deployed
- [ ] Test 1 passed (same app, two devices)
- [ ] Test 2 passed (switch between apps)
- [ ] No errors in logs
- [ ] User experience smooth (SnackBar works)

## 📞 Need Help?

1. Check `SINGLE_LOGIN_TESTING.md` for detailed tests
2. Check Firebase Console → Functions → Logs
3. Check Firestore Console → users → devices collection

---

**Status:** ✅ Ready to deploy  
**Risk:** 🟢 Low (easy rollback)  
**Time:** ⏱️ 5 minutes to deploy + 2 minutes to test
