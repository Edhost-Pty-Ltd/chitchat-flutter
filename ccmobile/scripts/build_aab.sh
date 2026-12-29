#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# build_aab.sh  –  Build signed release AABs for both app flavors.
#
# Output:
#   build/outputs/aab/business/   chitchatbusiness-<version>-release.aab
#   build/outputs/aab/messenger/  chitchat-<version>-release.aab
#
# Signing keys are read from ~/.gradle/gradle.properties:
#   BUSINESS_UPLOAD_STORE_FILE / _STORE_PASSWORD / _KEY_ALIAS / _KEY_PASSWORD
#   CHITCHAT_UPLOAD_STORE_FILE / _STORE_PASSWORD / _KEY_ALIAS / _KEY_PASSWORD
#
# Usage:
#   ./scripts/build_aab.sh                  # both flavors
#   ./scripts/build_aab.sh business         # only business
#   ./scripts/build_aab.sh messenger        # only messenger
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail
cd "$(dirname "$0")/.."

FLAVOR="${1:-all}"
OUT_ROOT="build/outputs/aab"

build_aab() {
  local flavor="$1"
  local target="$2"
  local appid="$3"

  echo ""
  echo "┌─────────────────────────────────────────────────────────────────────"
  echo "│  AAB  ·  flavor: $flavor"
  echo "└─────────────────────────────────────────────────────────────────────"

  # Remove the last build first: if this one fails, an old AAB must not be
  # copied and reported as new.
  rm -f "build/app/outputs/bundle/${flavor}Release/app-${flavor}-release.aab"
  flutter build appbundle \
    --flavor "$flavor" \
    -t "$target" \
    --dart-define=APP_VARIANT="$flavor" \
    --release

  # flutter puts the AAB here:
  local src="build/app/outputs/bundle/${flavor}Release/app-${flavor}-release.aab"

  if [[ ! -f "$src" ]]; then
    echo "✗  AAB not found at $src — check the build output above."
    exit 1
  fi

  # Derive a human-readable filename from pubspec version + flavor.
  local version
  version=$(grep '^version:' pubspec.yaml | head -1 | awk '{print $2}')
  local pkg
  pkg=$(echo "$appid" | tr '.' '-')
  local dest_dir="$OUT_ROOT/$flavor"
  local dest="$dest_dir/${pkg}-${version}-release.aab"

  mkdir -p "$dest_dir"
  cp "$src" "$dest"

  echo ""
  echo "✓  $flavor AAB → $dest"
}

case "$FLAVOR" in
  business)
    build_aab business  lib/main_business.dart  com.edhost.chitchatbusiness
    ;;
  messenger)
    build_aab messenger lib/main_messenger.dart com.edhost.chitchat
    ;;
  all)
    build_aab business  lib/main_business.dart  com.edhost.chitchatbusiness
    build_aab messenger lib/main_messenger.dart com.edhost.chitchat
    ;;
  *)
    echo "Usage: $0 [business|messenger|all]"
    exit 1
    ;;
esac

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  AAB build complete.  Files are in $OUT_ROOT/"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
