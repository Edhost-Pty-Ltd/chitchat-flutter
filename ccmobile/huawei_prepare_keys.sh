#!/bin/bash

# Huawei AppGallery Signing Key Preparation Script
# This script helps you prepare your existing Android signing keys for Huawei AppGallery upload

set -e

# Find Java installation
find_java() {
  # Try Android Studio's JDK first
  if [ -d "/Applications/Android Studio.app/Contents/jbr/Contents/Home" ]; then
    echo "/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/java"
  elif [ -d "$HOME/Library/Java/JavaVirtualMachines" ]; then
    JAVA_PATH=$(find "$HOME/Library/Java/JavaVirtualMachines" -name "java" -type f 2>/dev/null | head -1)
    if [ -n "$JAVA_PATH" ]; then
      echo "$JAVA_PATH"
    fi
  elif command -v java &> /dev/null; then
    echo "java"
  else
    echo ""
  fi
}

JAVA_CMD=$(find_java)

if [ -z "$JAVA_CMD" ]; then
  echo "❌ Error: Java not found!"
  echo ""
  echo "Java is required to run pepk.jar and keytool."
  echo ""
  echo "To install Java:"
  echo "  1. Download from: https://www.oracle.com/java/technologies/downloads/"
  echo "  2. Or use Homebrew: brew install openjdk@17"
  echo "  3. Or use Android Studio's bundled JDK (recommended)"
  echo ""
  exit 1
fi

echo "Using Java: $JAVA_CMD"
JAVA_VERSION=$("$JAVA_CMD" -version 2>&1 | head -1)
echo "Java version: $JAVA_VERSION"
echo ""

echo "============================================"
echo "Huawei AppGallery Key Preparation"
echo "============================================"
echo ""

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Check which flavor to process
echo "Which app flavor do you want to prepare?"
echo "1) messenger (ChitChat)"
echo "2) business (ChitChat Business)"
read -p "Enter choice (1 or 2): " FLAVOR_CHOICE

case $FLAVOR_CHOICE in
  1)
    FLAVOR="messenger"
    KEY_PREFIX="CHITCHAT_UPLOAD"
    ;;
  2)
    FLAVOR="business"
    KEY_PREFIX="BUSINESS_UPLOAD"
    ;;
  *)
    echo -e "${RED}Invalid choice${NC}"
    exit 1
    ;;
esac

echo ""
echo "Selected flavor: $FLAVOR"
echo "Looking for keys with prefix: $KEY_PREFIX"
echo ""

# Get key information from environment or gradle.properties
KEYSTORE_FILE=""
KEY_ALIAS=""
STORE_PASSWORD=""
KEY_PASSWORD=""

# Construct the full variable names
STORE_FILE_VAR="${KEY_PREFIX}_STORE_FILE"
STORE_PASSWORD_VAR="${KEY_PREFIX}_STORE_PASSWORD"
KEY_ALIAS_VAR="${KEY_PREFIX}_KEY_ALIAS"
KEY_PASSWORD_VAR="${KEY_PREFIX}_KEY_PASSWORD"

# Check environment variables using eval for indirect expansion
KEYSTORE_FILE=$(eval echo \$$STORE_FILE_VAR)
STORE_PASSWORD=$(eval echo \$$STORE_PASSWORD_VAR)
KEY_ALIAS=$(eval echo \$$KEY_ALIAS_VAR)
KEY_PASSWORD=$(eval echo \$$KEY_PASSWORD_VAR)

# If not found in environment, check gradle.properties
if [ -z "$KEYSTORE_FILE" ]; then
  GRADLE_PROPS="$HOME/.gradle/gradle.properties"
  if [ -f "$GRADLE_PROPS" ]; then
    echo "Reading from $GRADLE_PROPS..."
    KEYSTORE_FILE=$(grep "^${KEY_PREFIX}_STORE_FILE" "$GRADLE_PROPS" 2>/dev/null | cut -d'=' -f2- | tr -d ' ')
    STORE_PASSWORD=$(grep "^${KEY_PREFIX}_STORE_PASSWORD" "$GRADLE_PROPS" 2>/dev/null | cut -d'=' -f2- | tr -d ' ')
    KEY_ALIAS=$(grep "^${KEY_PREFIX}_KEY_ALIAS" "$GRADLE_PROPS" 2>/dev/null | cut -d'=' -f2- | tr -d ' ')
    KEY_PASSWORD=$(grep "^${KEY_PREFIX}_KEY_PASSWORD" "$GRADLE_PROPS" 2>/dev/null | cut -d'=' -f2- | tr -d ' ')
    
    # Expand ~ to home directory
    if [ -n "$KEYSTORE_FILE" ]; then
      KEYSTORE_FILE="${KEYSTORE_FILE/#\~/$HOME}"
      
      # If file doesn't exist, try to find it in the local keystores folder
      if [ ! -f "$KEYSTORE_FILE" ]; then
        KEYSTORE_BASENAME=$(basename "$KEYSTORE_FILE")
        LOCAL_KEYSTORE="./keystores/$KEYSTORE_BASENAME"
        if [ -f "$LOCAL_KEYSTORE" ]; then
          echo -e "${YELLOW}Note: Using local keystore: $LOCAL_KEYSTORE${NC}"
          KEYSTORE_FILE="$LOCAL_KEYSTORE"
        fi
      fi
    fi
  fi
fi

# If still not found, prompt user
if [ -z "$KEYSTORE_FILE" ]; then
  echo -e "${YELLOW}Keystore information not found in environment or gradle.properties${NC}"
  echo ""
  echo "Expected environment variables or gradle.properties entries:"
  echo "  ${KEY_PREFIX}_STORE_FILE"
  echo "  ${KEY_PREFIX}_STORE_PASSWORD"
  echo "  ${KEY_PREFIX}_KEY_ALIAS"
  echo "  ${KEY_PREFIX}_KEY_PASSWORD"
  echo ""
  read -p "Enter path to keystore file (.jks or .keystore): " KEYSTORE_FILE
  
  # Expand ~ to home directory if present
  KEYSTORE_FILE="${KEYSTORE_FILE/#\~/$HOME}"
  
  read -p "Enter key alias: " KEY_ALIAS
  read -sp "Enter keystore password: " STORE_PASSWORD
  echo ""
  read -sp "Enter key password: " KEY_PASSWORD
  echo ""
fi

# Validate keystore file exists
if [ ! -f "$KEYSTORE_FILE" ]; then
  echo -e "${RED}Error: Keystore file not found: $KEYSTORE_FILE${NC}"
  exit 1
fi

echo -e "${GREEN}✓ Found keystore file: $KEYSTORE_FILE${NC}"
echo -e "${GREEN}✓ Using alias: $KEY_ALIAS${NC}"
echo ""

# Create output directory
OUTPUT_DIR="huawei_keys_$FLAVOR"
mkdir -p "$OUTPUT_DIR"

# Step 1: Download pepk.jar if not exists
PEPK_JAR="pepk.jar"
if [ ! -f "$PEPK_JAR" ]; then
  echo "Downloading pepk.jar..."
  curl -o "$PEPK_JAR" "https://www.gstatic.com/play-apps-publisher-rapid/signing-tool/prod/pepk.jar"
  if [ $? -ne 0 ]; then
    echo -e "${RED}Failed to download pepk.jar${NC}"
    echo "You can manually download from: https://www.gstatic.com/play-apps-publisher-rapid/signing-tool/prod/pepk.jar"
    exit 1
  fi
  echo -e "${GREEN}✓ Downloaded pepk.jar${NC}"
fi

# Step 2: Generate encrypted signing key package for Huawei
echo ""
echo "============================================"
echo "Step 1: Generating Signing Key Package"
echo "============================================"

SIGNING_ZIP="$OUTPUT_DIR/${FLAVOR}_signing_key.zip"
HUAWEI_ENCRYPTION_KEY="034200041E224EE22B45D19B23DB91BA9F52DE0A06513E03A5821409B34976FDEED6E0A47DBA48CC249DD93734A6C5D9A0F43461F9E140F278A5D2860846C2CF5D2C3C02"

echo ""
echo "The pepk tool will now prompt for your keystore passwords."
echo "These passwords will NOT be stored or transmitted - only used locally to encrypt the key."
echo ""

"$JAVA_CMD" -jar "$PEPK_JAR" \
  --keystore="$KEYSTORE_FILE" \
  --alias="$KEY_ALIAS" \
  --output="$SIGNING_ZIP" \
  --encryptionkey="$HUAWEI_ENCRYPTION_KEY" \
  --include-cert

if [ $? -eq 0 ]; then
  echo -e "${GREEN}✓ Generated signing key package: $SIGNING_ZIP${NC}"
else
  echo -e "${RED}✗ Failed to generate signing key package${NC}"
  exit 1
fi

# Step 3: Generate upload certificate (optional, but recommended)
echo ""
echo "============================================"
echo "Step 2: Generating Upload Certificate"
echo "============================================"
echo ""
echo "Do you want to use a separate upload key? (Recommended for security)"
echo "If NO, the signing key will also be used for uploads."
read -p "Create separate upload key? (y/n): " CREATE_UPLOAD_KEY

if [[ "$CREATE_UPLOAD_KEY" =~ ^[Yy]$ ]]; then
  UPLOAD_KEYSTORE="$OUTPUT_DIR/${FLAVOR}_upload_key.jks"
  UPLOAD_ALIAS="${FLAVOR}_upload"
  UPLOAD_CERT="$OUTPUT_DIR/${FLAVOR}_upload_certificate.pem"
  
  echo ""
  echo "Creating new upload keystore..."
  
  # Generate upload keystore
  KEYTOOL_CMD=$(dirname "$JAVA_CMD")/keytool
  if [ ! -f "$KEYTOOL_CMD" ]; then
    KEYTOOL_CMD="keytool"
  fi
  
  "$KEYTOOL_CMD" -genkeypair \
    -keystore "$UPLOAD_KEYSTORE" \
    -alias "$UPLOAD_ALIAS" \
    -keyalg RSA \
    -keysize 2048 \
    -validity 10000 \
    -dname "CN=ChitChat $FLAVOR, OU=Mobile, O=Edhost, L=Unknown, S=Unknown, C=ZA" \
    -storepass "changeit" \
    -keypass "changeit"
  
  if [ $? -ne 0 ]; then
    echo -e "${RED}✗ Failed to create upload keystore${NC}"
    exit 1
  fi
  
  echo -e "${GREEN}✓ Created upload keystore: $UPLOAD_KEYSTORE${NC}"
  
  # Export certificate
  "$KEYTOOL_CMD" -export -rfc \
    -keystore "$UPLOAD_KEYSTORE" \
    -alias "$UPLOAD_ALIAS" \
    -file "$UPLOAD_CERT" \
    -storepass "changeit"
  
  if [ $? -eq 0 ]; then
    echo -e "${GREEN}✓ Generated upload certificate: $UPLOAD_CERT${NC}"
  else
    echo -e "${RED}✗ Failed to generate upload certificate${NC}"
    exit 1
  fi
  
  # Save upload key info
  cat > "$OUTPUT_DIR/upload_key_info.txt" <<EOL
Upload Key Information for $FLAVOR
==================================
Keystore File: $UPLOAD_KEYSTORE
Alias: $UPLOAD_ALIAS
Store Password: changeit
Key Password: changeit

IMPORTANT: Store these credentials securely!
You'll need them when building APKs/AABs for Huawei AppGallery.

To use this upload key in your builds, add to ~/.gradle/gradle.properties:
${KEY_PREFIX}_UPLOAD_STORE_FILE=$UPLOAD_KEYSTORE
${KEY_PREFIX}_UPLOAD_STORE_PASSWORD=changeit
${KEY_PREFIX}_UPLOAD_KEY_ALIAS=$UPLOAD_ALIAS
${KEY_PREFIX}_UPLOAD_KEY_PASSWORD=changeit
EOL
  
  echo ""
  echo -e "${YELLOW}Upload key credentials saved to: $OUTPUT_DIR/upload_key_info.txt${NC}"
fi

# Generate instructions
cat > "$OUTPUT_DIR/UPLOAD_INSTRUCTIONS.txt" <<EOL
==================================================
Huawei AppGallery Upload Instructions
==================================================
Flavor: $FLAVOR

STEP 1: Upload Signing Key to Huawei AppGallery
------------------------------------------------
1. Go to: https://developer.huawei.com/consumer/en/console
2. Navigate to: My Apps → Your App → App Signing
3. Select "Method 2: HarmonyOS Developer Center only manages the signing key you upload"
4. Upload the signing key package:
   File: $SIGNING_ZIP

STEP 2: (Optional) Upload Upload Certificate
--------------------------------------------
EOL

if [[ "$CREATE_UPLOAD_KEY" =~ ^[Yy]$ ]]; then
  cat >> "$OUTPUT_DIR/UPLOAD_INSTRUCTIONS.txt" <<EOL
You created a separate upload key. Upload it:
1. In the same "App Signing" page
2. Click "Upload upload key certificate"
3. Upload file: $UPLOAD_CERT

This allows Huawei to verify your APK/AAB uploads are from you,
while keeping the actual signing key secure in Huawei's system.
EOL
else
  cat >> "$OUTPUT_DIR/UPLOAD_INSTRUCTIONS.txt" <<EOL
You chose not to create a separate upload key.
Huawei will use your signing key for both signing and verifying uploads.
EOL
fi

cat >> "$OUTPUT_DIR/UPLOAD_INSTRUCTIONS.txt" <<EOL

STEP 3: Build and Upload Your App
----------------------------------
1. Build your app:
   flutter build apk --release --flavor $FLAVOR
   OR
   flutter build appbundle --release --flavor $FLAVOR

2. Upload the APK/AAB to Huawei AppGallery Console

NOTES:
------
- The signing key package ($SIGNING_ZIP) is encrypted and can only be used by Huawei
- Keep your original keystore file ($KEYSTORE_FILE) secure as a backup
- Never share your keystore passwords
- If you created an upload key, use it for all future uploads to AppGallery

For more information:
https://developer.huawei.com/consumer/en/doc/app/agc-help-releaseharmony-0000001933963166
==================================================
EOL

echo ""
echo "============================================"
echo -e "${GREEN}SUCCESS!${NC}"
echo "============================================"
echo ""
echo "Files generated in: $OUTPUT_DIR/"
echo ""
echo "Files to upload to Huawei AppGallery:"
echo "  1. Signing key: $SIGNING_ZIP"
if [[ "$CREATE_UPLOAD_KEY" =~ ^[Yy]$ ]]; then
  echo "  2. Upload certificate: $UPLOAD_CERT"
fi
echo ""
echo "Read detailed instructions:"
echo "  cat $OUTPUT_DIR/UPLOAD_INSTRUCTIONS.txt"
echo ""
echo -e "${YELLOW}Next steps:${NC}"
echo "1. Go to Huawei Developer Console"
echo "2. Upload the generated files"
echo "3. Build and upload your APK/AAB"
echo ""
