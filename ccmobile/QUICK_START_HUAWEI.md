# Quick Start: Huawei AppGallery Upload

## Ready to Go!

Your script is now ready to prepare your keys for Huawei AppGallery.

### Run the Script:

```bash
./huawei_prepare_keys.sh
```

### What it will do:

1. **Ask for flavor**: Choose `2` for ChitChat Business
2. **Find your keystore**: Automatically located in `./keystores/chitchat-business-release.keystore`
3. **Prompt for passwords**: You'll be asked for:
   - Keystore password (the password you use to unlock the .keystore file)
   - Key password (the password for the specific key alias)
4. **Generate encrypted signing key**: Creates a `.zip` file encrypted with Huawei's public key
5. **Optionally create upload key**: For added security (recommended)

### Your Passwords:

The script found your keystore configuration in `~/.gradle/gradle.properties`:
- **Keystore**: `./keystores/chitchat-business-release.keystore`
- **Alias**: `chitchat-business`

You'll need to enter the passwords when prompted (they're stored in your gradle.properties).

### After Running:

You'll get a folder: `huawei_keys_business/` containing:
- `business_signing_key.zip` - Upload this to Huawei
- `business_upload_certificate.pem` - Upload this too (if you create upload key)
- `UPLOAD_INSTRUCTIONS.txt` - Detailed upload steps

### Upload to Huawei:

1. Go to: https://developer.huawei.com/consumer/en/console
2. Navigate to: **My Apps → ChitChat Business → App Signing**
3. Select: **"Method 2"** (you manage the signing key)
4. Upload the generated files

---

## Troubleshooting:

**"Wrong password"**
- Check your passwords in `~/.gradle/gradle.properties`
- Variables: `BUSINESS_UPLOAD_STORE_PASSWORD` and `BUSINESS_UPLOAD_KEY_PASSWORD`

**"Java not found"**
- The script uses Android Studio's Java automatically
- Located at: `/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/java`

---

Ready to run? Execute: `./huawei_prepare_keys.sh`
