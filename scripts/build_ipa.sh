#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# build_ipa.sh  –  Build signed IPA files for both iOS app flavors.
#
# Output:
#   build/outputs/ipa/business/   ChitChatBusiness-<version>-<method>.ipa
#   build/outputs/ipa/messenger/  ChitChat-<version>-<method>.ipa
#
# Method is chosen automatically:
#   • If an "Apple Distribution" certificate is in Keychain  → app-store
#   • Otherwise (Development cert only)                      → development
#     (suitable for installing on registered test devices)
#
# You can override the method:
#   ./scripts/build_ipa.sh                      # both flavors, auto method
#   ./scripts/build_ipa.sh business             # only business, auto method
#   ./scripts/build_ipa.sh messenger app-store  # messenger, force app-store
#
# Prerequisites:
#   • Xcode command-line tools (xcodebuild)
#   • CocoaPods installed and `pod install` already run
#   • Valid Apple Developer account logged in to Xcode
#   • For app-store: an "Apple Distribution" certificate in Keychain
#
# iOS only – this script does nothing on non-macOS systems.
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "$(uname)" != "Darwin" ]]; then
  echo "✗  IPA builds require macOS."
  exit 1
fi

# Parse arguments (support both positional and --flag syntax)
FLAVOR="all"
METHOD_OVERRIDE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --flavor)
      FLAVOR="$2"
      shift 2
      ;;
    --method)
      METHOD_OVERRIDE="$2"
      shift 2
      ;;
    business|messenger|all)
      FLAVOR="$1"
      shift
      ;;
    app-store|development)
      METHOD_OVERRIDE="$1"
      shift
      ;;
    *)
      echo "Unknown argument: $1"
      echo "Usage: $0 [--flavor business|messenger|all] [--method app-store|development]"
      echo "   or: $0 [business|messenger|all] [app-store|development]"
      exit 1
      ;;
  esac
done

OUT_ROOT="build/outputs/ipa"
WORKSPACE="ios/Runner.xcworkspace"

# ── Detect available signing method ─────────────────────────────────────────
detect_method() {
  if security find-identity -v -p codesigning 2>/dev/null \
       | grep -q "Apple Distribution"; then
    echo "app-store"
  else
    echo "development"
  fi
}

METHOD="${METHOD_OVERRIDE:-$(detect_method)}"
echo "Signing method: $METHOD"

# ── Build one IPA ────────────────────────────────────────────────────────────
build_ipa() {
  local flavor="$1"
  local target="$2"
  local display_name="$3"
  local scheme="$flavor"
  local export_plist="ios/ExportOptions-${flavor}-${METHOD}.plist"

  echo ""
  echo "┌─────────────────────────────────────────────────────────────────────"
  echo "│  IPA  ·  flavor: $flavor  ·  method: $METHOD"
  echo "└─────────────────────────────────────────────────────────────────────"

  if [[ ! -f "$export_plist" ]]; then
    echo "✗  Export options plist not found: $export_plist"
    exit 1
  fi

  # 1. flutter build ios produces a Release-<flavor> build in the Xcode project.
  echo "→  flutter build ios …"
  flutter build ios \
    --flavor "$flavor" \
    -t "$target" \
    --dart-define=APP_VARIANT="$flavor" \
    --release \
    --no-codesign

  # 2. xcodebuild archive using the flavor scheme.
  local version
  version=$(grep '^version:' pubspec.yaml | head -1 | awk '{print $2}')
  local archive_path="build/ios/archive/${flavor}.xcarchive"

  echo "→  xcodebuild archive …"
  xcodebuild archive \
    -workspace "$WORKSPACE" \
    -scheme "$scheme" \
    -configuration "Release-${flavor}" \
    -archivePath "$archive_path" \
    -allowProvisioningUpdates \
    CODE_SIGN_STYLE=Automatic \
    DEVELOPMENT_TEAM=3D9KRP86P4 \
    | xcpretty --simple 2>/dev/null || true

  if [[ ! -d "$archive_path" ]]; then
    echo "✗  Archive not found at $archive_path"
    exit 1
  fi

  # 3. Export the archive to an IPA.
  local export_dir="$OUT_ROOT/$flavor"
  mkdir -p "$export_dir"

  echo "→  xcodebuild -exportArchive …"
  xcodebuild -exportArchive \
    -archivePath "$archive_path" \
    -exportPath "$export_dir/export_tmp" \
    -exportOptionsPlist "$export_plist" \
    -allowProvisioningUpdates \
    | xcpretty --simple 2>/dev/null || true

  # 4. Rename the IPA to something human-readable.
  local raw_ipa
  raw_ipa=$(find "$export_dir/export_tmp" -name "*.ipa" | head -1)
  if [[ -z "$raw_ipa" ]]; then
    echo "✗  No IPA found in $export_dir/export_tmp"
    exit 1
  fi

  local dest="${export_dir}/${display_name}-${version}-${METHOD}.ipa"
  cp "$raw_ipa" "$dest"
  rm -rf "$export_dir/export_tmp"

  echo ""
  echo "✓  $flavor IPA → $dest"
}

# ── xcpretty is optional ─────────────────────────────────────────────────────
if ! command -v xcpretty &>/dev/null; then
  # Redefine xcpretty as a no-op pipe so the commands above still work.
  xcpretty() { cat; }
  export -f xcpretty
fi

# ── Dispatch ─────────────────────────────────────────────────────────────────
case "$FLAVOR" in
  business)
    build_ipa business  lib/main_business.dart  "ChitChatBusiness"
    ;;
  messenger)
    build_ipa messenger lib/main_messenger.dart "ChitChat"
    ;;
  all)
    build_ipa business  lib/main_business.dart  "ChitChatBusiness"
    build_ipa messenger lib/main_messenger.dart "ChitChat"
    ;;
  *)
    echo "Usage: $0 [business|messenger|all] [app-store|development]"
    exit 1
    ;;
esac

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  IPA build complete.  Files are in $OUT_ROOT/"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
