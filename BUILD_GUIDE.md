# ChitChat Release Build Guide

Production-ready build scripts for creating signed APK, AAB, and IPA files for both **ChitChat** (messenger) and **ChitChat Business**.

---

## Prerequisites

### Android

- **Android SDK 37** installed
- **NDK 27.1.12297006** (or 28.2 fully installed with all ABIs)
- Signing keys in `~/.gradle/gradle.properties`:
  ```properties
  CHITCHAT_UPLOAD_STORE_FILE=/path/to/react-native/keystores/chitchat-messenger-release.keystore
  CHITCHAT_UPLOAD_KEY_ALIAS=your-key-alias
  CHITCHAT_UPLOAD_STORE_PASSWORD=your-store-password
  CHITCHAT_UPLOAD_KEY_PASSWORD=your-key-password

  BUSINESS_UPLOAD_STORE_FILE=/path/to/react-native/keystores/chitchat-business-release.keystore
  BUSINESS_UPLOAD_KEY_ALIAS=your-key-alias
  BUSINESS_UPLOAD_STORE_PASSWORD=your-store-password
  BUSINESS_UPLOAD_KEY_PASSWORD=your-key-password
  ```

### iOS

- **macOS** with Xcode 27.2+
- **CocoaPods** installed (`gem install cocoapods`)
- **Apple Developer account** logged in to Xcode
- Signing certificates:
  - **Apple Development** (for testing on registered devices)
  - **Apple Distribution** (for App Store / TestFlight upload)
- Run `cd ios && pod install` after every `flutter pub get`

---

## Build Scripts

All scripts are in `chitchat/scripts/`:

### 1. Android App Bundle (AAB)

For Google Play Store upload:

```bash
./scripts/build_aab.sh               # both flavors
./scripts/build_aab.sh business      # only ChitChat Business
./scripts/build_aab.sh messenger     # only ChitChat
```

**Output:** `build/outputs/aab/business/com-edhost-chitchatbusiness-1.4.7+22-release.aab`

Upload to Play Console → Internal testing or Production.

---

### 2. Android APK (Split by ABI)

For sideloading or direct distribution:

```bash
./scripts/build_apk.sh               # both flavors
./scripts/build_apk.sh business
```

**Output:**
- `build/outputs/apk/business/com-edhost-chitchatbusiness-1.4.7+22-arm64-release.apk` (for modern phones)
- `build/outputs/apk/business/com-edhost-chitchatbusiness-1.4.7+22-arm32-release.apk` (for older phones)
- `build/outputs/apk/business/com-edhost-chitchatbusiness-1.4.7+22-x86_64-release.apk` (for emulator)

Use the **arm64** APK for real devices (smallest size, best performance).

---

### 3. iOS IPA

For App Store, TestFlight, or device testing:

```bash
./scripts/build_ipa.sh               # both flavors, auto-detect signing method
./scripts/build_ipa.sh business      # only ChitChat Business

# Force a specific signing method:
./scripts/build_ipa.sh business app-store     # App Store / TestFlight
./scripts/build_ipa.sh business development  # Install on registered test devices
```

**Signing method auto-detection:**
- If `Apple Distribution` certificate is in Keychain → `app-store` (for TestFlight / App Store)
- Otherwise (only `Apple Development`) → `development` (installs on registered test devices)

**Output:**
- `build/outputs/ipa/business/ChitChatBusiness-1.4.7+22-app-store.ipa` (for App Store Connect upload)
- `build/outputs/ipa/business/ChitChatBusiness-1.4.7+22-development.ipa` (for device testing)

Upload the **app-store** IPA to App Store Connect via Transporter or `xcrun altool`.

---

### 4. Build Everything

Run all three in sequence:

```bash
./scripts/build_all.sh                            # everything (AAB + APK + IPA)
./scripts/build_all.sh --flavor business          # only ChitChat Business
./scripts/build_all.sh --flavor messenger         # only ChitChat
./scripts/build_all.sh --skip ipa                 # Android only (AAB + APK)
./scripts/build_all.sh --flavor business --method app-store
```

Displays a summary with file sizes at the end.

---

## Troubleshooting

### Android: "No space left on device"

The build directory can grow to 7+ GB. Clean it:

```bash
cd chitchat
flutter clean
rm -rf android/.gradle android/app/build
```

### Android: "NDK not found" or CMake linker errors

The `jni` plugin requires **NDK 28.2** but can work with **NDK 27.1** (we pin to 27.1 in `build.gradle.kts` because NDK 28.2 on this machine is missing the x86 sysroot).

If you see linker errors like `cannot open crtbegin_dynamic.o`, either:
1. Reinstall NDK 28.2 completely via Android Studio SDK Manager, or
2. Keep NDK 27.1 pinned (current setup — works fine, just shows a warning).

### iOS: "No signing certificate found"

**For development builds:**
1. Xcode → Settings → Accounts → Download Manual Profiles
2. Connect a test device → Xcode will auto-generate a Development profile

**For App Store builds:**
1. Create a Distribution certificate in Apple Developer portal
2. Download and double-click to install in Keychain
3. The script will auto-detect it and use `app-store` mode

### iOS: "pod install fails with merge conflicts"

The warnings about `BUILD_LIBRARY_FOR_DISTRIBUTION` and `EXCLUDED_ARCHS` are expected — the `post_install` hook in `Podfile` resolves them. As long as `pod install` completes (exit code 0), the build will work.

### iOS: First build takes 15+ minutes

Xcode compiles all CocoaPods from source on first run. Subsequent builds are ~2-3 minutes (incremental).

---

## Version Bumping

Before releasing, update the version in `chitchat/pubspec.yaml`:

```yaml
version: 1.4.8+23  # format: <semver>+<build_number>
```

- **Semantic version** (1.4.8) is shown to users
- **Build number** (+23) must increment on every upload to stores

Then run the build scripts — they read the version from `pubspec.yaml` automatically.

---

## CI/CD Integration

These scripts are designed to run in CI/CD pipelines (GitHub Actions, Bitrise, Codemagic, etc.):

```yaml
# Example: GitHub Actions
- name: Build Android AAB
  run: |
    cd chitchat
    ./scripts/build_aab.sh business

- name: Build iOS IPA
  run: |
    cd chitchat
    ./scripts/build_ipa.sh business app-store
  env:
    # Set signing certificates via fastlane match or import-certs action
```

Signing keys can be injected as environment variables (the scripts check env vars if `gradle.properties` is missing).

---

## Output Summary

After a full build (`./scripts/build_all.sh`), you'll have:

```
build/outputs/
├── aab/
│   ├── business/com-edhost-chitchatbusiness-1.4.7+22-release.aab  (~190 MB)
│   └── messenger/com-edhost-chitchat-2.2.4+25-release.aab          (~195 MB)
├── apk/
│   ├── business/
│   │   ├── com-edhost-chitchatbusiness-1.4.7+22-arm64-release.apk  (~117 MB)
│   │   ├── com-edhost-chitchatbusiness-1.4.7+22-arm32-release.apk  (~102 MB)
│   │   └── com-edhost-chitchatbusiness-1.4.7+22-x86_64-release.apk (~126 MB)
│   └── messenger/
│       └── ...
└── ipa/
    ├── business/ChitChatBusiness-1.4.7+22-app-store.ipa            (~180 MB)
    └── messenger/ChitChat-2.2.4+25-app-store.ipa                   (~185 MB)
```

Upload:
- **AAB** → Google Play Console
- **IPA** → App Store Connect (via Transporter or `xcrun altool`)

---

## Support

For issues with the build scripts, check:
1. This guide's Troubleshooting section
2. The script output (errors are shown with context)
3. `flutter doctor -v` to verify Flutter/Android/iOS setup
4. `flutter analyze` to catch Dart/Flutter code issues before building

Build times (first clean build, M1 Mac):
- **AAB**: ~3 minutes
- **APK**: ~3 minutes (3 ABIs in parallel)
- **IPA**: ~15 minutes first time, ~3 minutes incremental
