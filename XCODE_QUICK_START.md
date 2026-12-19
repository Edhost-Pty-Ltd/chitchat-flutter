# Xcode Quick Start

## Open Project

```bash
cd chitchat/ios
open Runner.xcworkspace
```

## Select Flavor

**Xcode toolbar:** Click scheme dropdown → Choose **business** or **messenger**

## Build and Run

**⌘R** (or click ▶ Play button)

## Switch Flavors

1. Stop (⌘.)
2. Change scheme (business ↔ messenger)
3. **Clean** (⌘⇧K) ← **Important!**
4. Build (⌘R)

## Archive for App Store

**Terminal (easier):**
```bash
./scripts/build_ipa.sh business app-store
./scripts/build_ipa.sh messenger app-store
```

**Xcode GUI:**
1. Select scheme (business/messenger)
2. Select destination: "Any iOS Device (arm64)"
3. Product → Archive
4. Wait 10-15 min
5. Distribute App → App Store Connect → Upload

## Verify Flavor

Check Xcode console log on launch:
- `[bootstrap] Business variant active` ✓
- `[bootstrap] Messenger variant active` ✓

## Common Fixes

**Pod errors:** `cd ios && pod install`  
**Wrong Firebase:** Clean (⌘⇧K) then rebuild  
**Signing issues:** Xcode → Settings → Accounts → Download Manual Profiles  

---

**Full guide:** See `XCODE_BUILD_GUIDE.md`
