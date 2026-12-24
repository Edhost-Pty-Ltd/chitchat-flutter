# Building ChitChat in Xcode (Business vs Messenger)

This guide explains how to open and build the iOS app in Xcode, switching between **ChitChat Business** and **ChitChat Messenger** flavors.

---

## Prerequisites

✅ You've already run `pod install` in `chitchat/ios/`  
✅ Xcode 27.2+ is installed  
✅ Your Apple Developer account is logged in to Xcode (Preferences → Accounts)

---

## Step 1: Open the Workspace in Xcode

**Important:** Always open the `.xcworkspace` file, never the `.xcodeproj`!

```bash
cd chitchat/ios
open Runner.xcworkspace
```

Or from Finder:
1. Navigate to `chitchat/ios/`
2. Double-click `Runner.xcworkspace`

Xcode will open and resolve Swift Package dependencies (this takes ~10 seconds on first open).

---

## Step 2: Select the Correct Scheme

In Xcode's toolbar at the top, you'll see:

```
[Scheme dropdown ▾]  [Device dropdown ▾]  [▶ Play button]
```

### For ChitChat Business:

1. Click the **Scheme dropdown** (left side of toolbar)
2. Select **business**
3. The scheme name will now show `business > <your device>`

### For ChitChat Messenger:

1. Click the **Scheme dropdown**
2. Select **messenger**
3. The scheme name will now show `messenger > <your device>`

**What this does:**
- The `business` scheme builds with:
  - Bundle ID: `com.edhost.ChitChatBusiness`
  - Config: `Release-business`, `Debug-business`, `Profile-business`
  - GoogleService-Info.plist from `ios/Runner/business/`
  - App name: "ChitChat Business"

- The `messenger` scheme builds with:
  - Bundle ID: `com.edhost.chitchat.app`
  - Config: `Release-messenger`, `Debug-messenger`, `Profile-messenger`
  - GoogleService-Info.plist from `ios/Runner/messenger/`
  - App name: "ChitChat"

---

## Step 3: Select Your Device

Click the **Device dropdown** (right side of scheme):

### For Real Device:
- Connect your iPhone/iPad via cable or WiFi
- Select your device name (e.g., "Kgaogelo Mthimkhulu's iPhone")
- Xcode will auto-sign the app with your Development certificate

### For Simulator:
- Select any iPhone simulator (e.g., "iPhone 16 Pro")
- Simulators are free and don't require a paid Apple Developer account
- **Note:** Some features don't work in Simulator:
  - Camera (face verification)
  - Push notifications
  - CallKit incoming call UI

---

## Step 4: Build and Run

Press **⌘R** (Cmd+R) or click the **▶ Play** button.

Xcode will:
1. Run `pod install` if needed (you'll see "Installing Pods...")
2. Compile Swift code from CocoaPods (~2 minutes first time, ~20s incremental)
3. Compile Dart code from Flutter
4. Install the app on your device/simulator
5. Launch the app

**First build takes 10-15 minutes.** Subsequent builds are ~2-3 minutes.

---

## Step 5: Switching Between Business and Messenger

To build the other flavor:

1. **Stop the current run** (⌘. or click the Stop button)
2. **Change the scheme** (business ↔ messenger)
3. **Clean the build** (⌘⇧K or Product → Clean Build Folder) — **important!**
4. **Build and run** again (⌘R)

**Why clean?** Xcode caches compiled files per scheme. If you don't clean, the wrong flavor's Firebase config might be used.

---

## Step 6: Archive for Release (IPA)

To create a signed IPA for TestFlight or App Store:

### Method 1: Use the Build Script (Recommended)

```bash
cd chitchat
./scripts/build_ipa.sh business app-store
./scripts/build_ipa.sh messenger app-store
```

Output: `build/outputs/ipa/business/ChitChatBusiness-1.0.0+1-app-store.ipa`

### Method 2: Archive in Xcode GUI

1. **Select the scheme** (business or messenger)
2. **Select "Any iOS Device (arm64)"** as the destination (not a specific device)
3. **Product → Archive** (or ⌘⇧B doesn't work — use the menu)
4. Wait 10-15 minutes for the archive to complete
5. The **Organizer** window opens automatically
6. Select the archive → **Distribute App** → **App Store Connect** → **Upload**

**Important:** You need an **Apple Distribution** certificate for App Store archives. If you only have Apple Development, the script will build a "development" IPA that installs on registered test devices.

---

## Common Issues

### ❌ "No code signing identities found"

**Solution:**
1. Xcode → Settings → Accounts → Download Manual Profiles
2. Connect a test device → Xcode auto-generates a Development profile
3. Or install a Distribution certificate from Apple Developer portal

---

### ❌ "Command PhaseScriptExecution failed"

This usually means CocoaPods didn't install correctly.

**Solution:**
```bash
cd chitchat/ios
rm -rf Pods Podfile.lock .symlinks
pod install
```

Then clean and rebuild in Xcode (⌘⇧K → ⌘R).

---

### ❌ Wrong Firebase project (business app connects to messenger's Firebase)

**Solution:**
1. Product → Clean Build Folder (⌘⇧K)
2. Close Xcode
3. Delete `ios/Flutter/ephemeral` and `ios/.symlinks`
   ```bash
   cd chitchat/ios
   rm -rf Flutter/ephemeral .symlinks
   ```
4. Reopen Xcode and build

---

### ❌ "Module 'Firebase' not found"

**Solution:**
```bash
cd chitchat/ios
pod deintegrate
pod install
```

Then restart Xcode.

---

## Verifying Which Flavor is Running

### In Xcode Console:
When the app launches, you'll see a log line:
```
[bootstrap] Business variant active
```
or
```
[bootstrap] Messenger variant active
```

### On Device:
- **Business:** App icon shows "ChitChat Business" label
- **Messenger:** App icon shows "ChitChat" label
- Different bundle IDs mean they can be installed side-by-side

---

## Scheme Details (Advanced)

If you need to edit the schemes:

1. Product → Scheme → Edit Scheme...
2. Each scheme has:
   - **Build Configuration** (Debug-business, Release-business, etc.)
   - **Build Pre-actions** that copy the correct `GoogleService-Info.plist`
   - **Arguments** like `APP_VARIANT=business`

The schemes are defined in:
- `ios/Runner.xcodeproj/xcshareddata/xcschemes/business.xcscheme`
- `ios/Runner.xcodeproj/xcshareddata/xcschemes/messenger.xcscheme`

---

## Hot Reload in Xcode

Xcode doesn't support Flutter's hot reload (that's a Flutter CLI feature). To get hot reload:

1. Build once in Xcode (⌘R) to install the app
2. Stop the Xcode run
3. Use the terminal:
   ```bash
   cd chitchat
   flutter attach --flavor business -t lib/main_business.dart
   ```
4. Press `r` in the terminal for hot reload

Or just use:
```bash
./scripts/run_business.sh
```

This gives you hot reload while still using Xcode for debugging, breakpoints, and Instruments.

---

## Summary

| Task | Business | Messenger |
|------|----------|-----------|
| **Open in Xcode** | `open ios/Runner.xcworkspace` | Same |
| **Select Scheme** | Choose `business` from scheme dropdown | Choose `messenger` |
| **Run on Device** | ⌘R | ⌘R |
| **Clean Build** | ⌘⇧K | ⌘⇧K |
| **Archive** | Product → Archive | Product → Archive |
| **Bundle ID** | `com.edhost.ChitChatBusiness` | `com.edhost.chitchat.app` |
| **Firebase Config** | `ios/Runner/business/GoogleService-Info.plist` | `ios/Runner/messenger/GoogleService-Info.plist` |

Both apps connect to the same Firebase project (`chitchatbusiness-880ce`) but use different OAuth clients and app identifiers.

---

## Next Steps

After building successfully in Xcode:

1. ✅ Test the app on a real device (camera, calls, notifications)
2. ✅ Archive for TestFlight (Product → Archive → Distribute App)
3. ✅ Implement the Share Extension (see `SHARE_EXTENSION_GUIDE.md`)
4. ✅ Submit to App Store Review

You now have full control over the iOS build process!
