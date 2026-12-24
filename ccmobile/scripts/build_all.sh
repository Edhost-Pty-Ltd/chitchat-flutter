#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# build_all.sh  –  Build AAB + APK + IPA for all flavors in one go.
#
# Runs build_aab.sh, build_apk.sh, and build_ipa.sh in sequence.
# All artifacts land in build/outputs/:
#   aab/business/     aab/messenger/
#   apk/business/     apk/messenger/
#   ipa/business/     ipa/messenger/
#
# Optional arguments forwarded to the individual scripts:
#   --flavor   business | messenger | all  (default: all)
#   --method   app-store | development     (IPA only, default: auto-detect)
#   --skip     aab,apk,ipa                 (comma-separated targets to skip)
#
# Examples:
#   ./scripts/build_all.sh
#   ./scripts/build_all.sh --flavor business
#   ./scripts/build_all.sh --flavor business --method app-store
#   ./scripts/build_all.sh --skip ipa
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail
cd "$(dirname "$0")/.."

FLAVOR="all"
IPA_METHOD=""
SKIP=""

# ── Parse flags ──────────────────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
  case "$1" in
    --flavor)   FLAVOR="$2";     shift 2 ;;
    --method)   IPA_METHOD="$2"; shift 2 ;;
    --skip)     SKIP="$2";       shift 2 ;;
    *) echo "Unknown argument: $1"; exit 1 ;;
  esac
done

should_run() {
  local target="$1"
  [[ ",$SKIP," != *",$target,"* ]]
}

START=$(date +%s)

echo "╔══════════════════════════════════════════════════════════════════════╗"
echo "║  ChitChat release build  ·  flavor: $FLAVOR"
echo "╚══════════════════════════════════════════════════════════════════════╝"
echo "Started at $(date '+%Y-%m-%d %H:%M:%S')"
echo ""

# ── Android AAB ──────────────────────────────────────────────────────────────
if should_run "aab"; then
  echo "▶  Android AAB"
  bash scripts/build_aab.sh "$FLAVOR"
else
  echo "⊘  Skipping AAB"
fi

# ── Android APK ──────────────────────────────────────────────────────────────
if should_run "apk"; then
  echo ""
  echo "▶  Android APK"
  bash scripts/build_apk.sh "$FLAVOR"
else
  echo "⊘  Skipping APK"
fi

# ── iOS IPA ──────────────────────────────────────────────────────────────────
if should_run "ipa"; then
  if [[ "$(uname)" == "Darwin" ]]; then
    echo ""
    echo "▶  iOS IPA"
    bash scripts/build_ipa.sh "$FLAVOR" "$IPA_METHOD"
  else
    echo "⊘  Skipping IPA (not macOS)"
  fi
else
  echo "⊘  Skipping IPA"
fi

END=$(date +%s)
ELAPSED=$(( END - START ))
MINS=$(( ELAPSED / 60 ))
SECS=$(( ELAPSED % 60 ))

echo ""
echo "╔══════════════════════════════════════════════════════════════════════╗"
echo "║  All done in ${MINS}m ${SECS}s"
echo "║"

if should_run "aab" && [[ -d "build/outputs/aab" ]]; then
  echo "║  AABs:"
  find build/outputs/aab -name "*.aab" | sort | while read -r f; do
    size=$(du -sh "$f" 2>/dev/null | cut -f1)
    echo "║    $f  ($size)"
  done
fi

if should_run "apk" && [[ -d "build/outputs/apk" ]]; then
  echo "║  APKs:"
  find build/outputs/apk -name "*.apk" | sort | while read -r f; do
    size=$(du -sh "$f" 2>/dev/null | cut -f1)
    echo "║    $f  ($size)"
  done
fi

if should_run "ipa" && [[ -d "build/outputs/ipa" ]]; then
  echo "║  IPAs:"
  find build/outputs/ipa -name "*.ipa" | sort | while read -r f; do
    size=$(du -sh "$f" 2>/dev/null | cut -f1)
    echo "║    $f  ($size)"
  done
fi

echo "╚══════════════════════════════════════════════════════════════════════╝"
