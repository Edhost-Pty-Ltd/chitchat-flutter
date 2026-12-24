#!/bin/bash

# Manual dSYM upload script for Firebase Crashlytics
# This uploads dSYM files that were missing from previous builds

echo "🔍 Searching for dSYM files for version 1.4.9 (13)..."

# Common locations where dSYMs might be
DSYM_LOCATIONS=(
  "build/ios/archive/Runner.xcarchive/dSYMs"
  "build/ios/Release-iphoneos"
  "~/Library/Developer/Xcode/Archives"
)

# Find the Firebase upload script
UPLOAD_SCRIPT=""
if [ -f "ios/Pods/FirebaseCrashlytics/upload-symbols" ]; then
  UPLOAD_SCRIPT="ios/Pods/FirebaseCrashlytics/upload-symbols"
elif [ -f "ios/Pods/FirebaseCrashlytics/run" ]; then
  UPLOAD_SCRIPT="ios/Pods/FirebaseCrashlytics/run"
else
  echo "❌ Error: Firebase Crashlytics upload script not found"
  echo "Make sure you've run 'cd ios && pod install'"
  exit 1
fi

# Find GoogleService-Info.plist for the business flavor (version 1.4.9)
GOOGLE_SERVICE_INFO="ios/Runner/business/GoogleService-Info.plist"
if [ ! -f "$GOOGLE_SERVICE_INFO" ]; then
  GOOGLE_SERVICE_INFO="ios/Runner/GoogleService-Info.plist"
fi

if [ ! -f "$GOOGLE_SERVICE_INFO" ]; then
  echo "❌ Error: GoogleService-Info.plist not found"
  exit 1
fi

echo "✅ Found upload script: $UPLOAD_SCRIPT"
echo "✅ Found GoogleService-Info.plist: $GOOGLE_SERVICE_INFO"

# Search for dSYM files
echo ""
echo "Searching for dSYM files..."
FOUND_DSYMS=false

for location in "${DSYM_LOCATIONS[@]}"; do
  if [ -d "$location" ]; then
    echo "Checking $location..."
    DSYMS=$(find "$location" -name "*.dSYM" 2>/dev/null)
    if [ -n "$DSYMS" ]; then
      FOUND_DSYMS=true
      echo "Found dSYM files in $location:"
      echo "$DSYMS"
      echo ""
      echo "Uploading dSYMs..."
      "$UPLOAD_SCRIPT" -gsp "$GOOGLE_SERVICE_INFO" -p ios "$location"/*.dSYM
      echo "✅ Upload complete"
    fi
  fi
done

if [ "$FOUND_DSYMS" = false ]; then
  echo "❌ No dSYM files found in common locations"
  echo ""
  echo "To generate and upload dSYMs:"
  echo "1. Build an archive: flutter build ipa --release --flavor business"
  echo "2. The dSYMs will be in: build/ios/archive/Runner.xcarchive/dSYMs"
  echo "3. Run this script again"
  echo ""
  echo "Or you can download dSYMs from App Store Connect:"
  echo "1. Go to https://appstoreconnect.apple.com"
  echo "2. Select your app → TestFlight or App Store"
  echo "3. Select version 1.4.9 (13)"
  echo "4. Click 'Download dSYM'"
  echo "5. Extract and upload: $UPLOAD_SCRIPT -gsp $GOOGLE_SERVICE_INFO -p ios /path/to/downloaded/dSYMs"
fi
