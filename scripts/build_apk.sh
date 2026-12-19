#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# build_apk.sh  –  Build signed release APKs for both app flavors.
#
# Output:
#   build/outputs/apk/business/   chitchatbusiness-<version>-arm64.apk
#                                 chitchatbusiness-<version>-arm32.apk
#                                 chitchatbusiness-<version>-x86_64.apk
#   build/outputs/apk/messenger/  chitchat-<version>-arm64.apk
#                                 …
#
# A universal APK (--split-per-abi produces three files, one per ABI).
# Use the arm64-v8a one for sideloading on modern devices.
#
# Signing keys are read from ~/.gradle/gradle.properties.
#
# Usage:
#   ./scripts/build_apk.sh                  # both flavors
#   ./scripts/build_apk.sh business         # only business
#   ./scripts/build_apk.sh messenger        # only messenger
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail
cd "$(dirname "$0")/.."

FLAVOR="${1:-all}"
OUT_ROOT="build/outputs/apk"

build_apk() {
  local flavor="$1"
  local target="$2"
  local appid="$3"

  echo ""
  echo "┌─────────────────────────────────────────────────────────────────────"
  echo "│  APK  ·  flavor: $flavor"
  echo "└─────────────────────────────────────────────────────────────────────"

  flutter build apk \
    --flavor "$flavor" \
    -t "$target" \
    --dart-define=APP_VARIANT="$flavor" \
    --release \
    --split-per-abi

  local version
  version=$(grep '^version:' pubspec.yaml | head -1 | awk '{print $2}')
  local pkg
  pkg=$(echo "$appid" | tr '.' '-')
  local dest_dir="$OUT_ROOT/$flavor"
  mkdir -p "$dest_dir"

  # Flutter with --split-per-abi produces: app-<abi>-<flavor>-release.apk
  # (note: ABI comes before flavor in the filename)
  local abi_map=( "arm64-v8a:arm64" "armeabi-v7a:arm32" "x86_64:x86_64" )
  for entry in "${abi_map[@]}"; do
    local abi="${entry%%:*}"
    local label="${entry##*:}"
    local src="build/app/outputs/flutter-apk/app-${abi}-${flavor}-release.apk"
    if [[ -f "$src" ]]; then
      local dest="$dest_dir/${pkg}-${version}-${label}-release.apk"
      cp "$src" "$dest"
      echo "✓  $flavor ($abi) → $dest"
    fi
  done
}

case "$FLAVOR" in
  business)
    build_apk business  lib/main_business.dart  com.edhost.chitchatbusiness
    ;;
  messenger)
    build_apk messenger lib/main_messenger.dart com.edhost.chitchat
    ;;
  all)
    build_apk business  lib/main_business.dart  com.edhost.chitchatbusiness
    build_apk messenger lib/main_messenger.dart com.edhost.chitchat
    ;;
  *)
    echo "Usage: $0 [business|messenger|all]"
    exit 1
    ;;
esac

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  APK build complete.  Files are in $OUT_ROOT/"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
