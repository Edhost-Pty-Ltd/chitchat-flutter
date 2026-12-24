# Huawei AppGallery Distribution Guide

## Overview

You need to prepare your Android signing keys for Huawei AppGallery. There are two methods:

### Method 1: Huawei Generates Key (Simple, but limiting)
- ✅ Easy - no key management needed
- ❌ Locked to AppGallery only
- ❌ Can't export the key later
- ❌ Can't use the same key on other stores

### Method 2: Upload Your Own Key (Recommended)
- ✅ You control the signing key
- ✅ Can distribute to multiple app stores
- ✅ Can integrate with third-party platforms
- ✅ Maintains consistency with Google Play signing
- ❌ Requires key management (which you already do)

**Recommendation**: Use Method 2 since you already manage keys for Google Play.

---

## Quick Start

### Step 1: Prepare Your Keys

Run the automated script:

```bash
./huawei_prepare_keys.sh
```

This script will:
1. Find your existing Android signing key (from Google Play)
2. Download `pepk.jar` (Google's key encryption tool)
3. Generate an encrypted signing key package for Huawei
4. Optionally create a separate upload key for security
5. Generate all necessary certificates

**Choose your app flavor:**
- **messenger** → ChitChat (com.edhost.chitchat)
- **business** → ChitChat Business (com.edhost.chitchatbusiness)

### Step 2: Upload to Huawei AppGallery

1. Go to [Huawei Developer Console](https://developer.huawei.com/consumer/en/console)
2. Navigate to: **My Apps → [Your App] → App Signing**
3. Select: **"Method 2: HarmonyOS Developer Center only manages the signing key you upload"**
4. Upload the generated files:
   - **Signing key package**: `huawei_keys_<flavor>/<flavor>_signing_key.zip`
   - **Upload certificate** (if created): `huawei_keys_<flavor>/<flavor>_upload_certificate.pem`

### Step 3: Build and Upload Your App

```bash
# For ChitChat (messenger)
flutter build appbundle --release --flavor messenger

# For ChitChat Business
flutter build appbundle --release --flavor business
```

Then upload the generated AAB to Huawei AppGallery Console.

---

## Understanding the Key Types

### 1. Signing Key
- **What it is**: The key used to sign your app before distribution
- **Where it's stored**: In Huawei's secure infrastructure
- **Purpose**: Ensures your app's integrity and authenticity
- **Security**: You encrypt it with Huawei's public key before uploading
- **Can you export it?**: No (Huawei keeps it secure)

### 2. Upload Key (Optional but Recommended)
- **What it is**: A separate key used to verify your APK/AAB uploads
- **Where it's stored**: On your machine
- **Purpose**: Proves you're the legitimate app developer
- **Security**: Only the certificate (.pem) is uploaded, not the private key
- **Can you export it?**: Yes, you created it and own it

### Why use a separate upload key?
- **Security**: If your upload key is compromised, you can reset it without affecting users
- **Flexibility**: You can rotate upload keys without re-signing all published versions
- **Best practice**: Google Play and most app stores recommend this approach

---

## Manual Steps (if script doesn't work)

### 1. Download pepk.jar

```bash
curl -o pepk.jar "https://www.gstatic.com/play-apps-publisher-rapid/signing-tool/prod/pepk.jar"
```

### 2. Encrypt Your Signing Key

```bash
java -jar pepk.jar \
  --keystore=/path/to/your/keystore.jks \
  --alias=your_key_alias \
  --output=signing_key.zip \
  --encryptionkey=034200041E224EE22B45D19B23DB91BA9F52DE0A06513E03A5821409B34976FDEED6E0A47DBA48CC249DD93734A6C5D9A0F43461F9E140F278A5D2860846C2CF5D2C3C02 \
  --include-cert
```

**Note**: The `encryptionkey` is Huawei's fixed public key (provided in their documentation).

### 3. (Optional) Create Upload Key

Generate new keystore:
```bash
keytool -genkeypair \
  -keystore upload_key.jks \
  -alias upload \
  -keyalg RSA \
  -keysize 2048 \
  -validity 10000
```

Export certificate:
```bash
keytool -export -rfc \
  -keystore upload_key.jks \
  -alias upload \
  -file upload_certificate.pem
```

---

## Troubleshooting

### "Cannot find keystore file"
- Check your `~/.gradle/gradle.properties` for key paths
- Or check environment variables: `CHITCHAT_UPLOAD_STORE_FILE`, `BUSINESS_UPLOAD_STORE_FILE`

### "Wrong password for keystore"
- Verify passwords in `~/.gradle/gradle.properties`
- Or check environment variables: `*_STORE_PASSWORD`, `*_KEY_PASSWORD`

### "pepk.jar download failed"
- Download manually from: https://www.gstatic.com/play-apps-publisher-rapid/signing-tool/prod/pepk.jar
- Place it in the project root directory

### "java command not found"
- Install Java JDK: `brew install openjdk@17`
- Or download from: https://www.oracle.com/java/technologies/downloads/

---

## Security Best Practices

✅ **DO:**
- Use Method 2 for multi-store distribution
- Create a separate upload key
- Store keystore files securely (never commit to git)
- Use strong passwords
- Keep backup copies of your keystores in a secure location

❌ **DON'T:**
- Share your keystore files
- Commit keystores or passwords to version control
- Use the same password for different keys
- Lose your keystore (you can't recover it!)

---

## References

- [Huawei App Signing Documentation](https://developer.huawei.com/consumer/en/doc/app/agc-help-releaseharmony-0000001933963166)
- [AppGallery Connect Console](https://developer.huawei.com/consumer/en/console)
- [Flutter Huawei Integration](https://developer.huawei.com/consumer/en/doc/development/AppGallery-connect-Guides/agc-flutter-introduction)

---

## Need Help?

Run the automated script with verbose output:
```bash
bash -x ./huawei_prepare_keys.sh
```

Or check the generated instructions:
```bash
cat huawei_keys_*/UPLOAD_INSTRUCTIONS.txt
```
