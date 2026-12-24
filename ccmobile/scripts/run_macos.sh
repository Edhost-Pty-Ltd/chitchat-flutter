#!/usr/bin/env bash
# Run ChitChat on macOS. Desktop has no flavors (only Android and iOS do), so
# the app is picked by the entry point and APP_VARIANT instead.
#   ./scripts/run_macos.sh                 messenger (default)
#   ./scripts/run_macos.sh business        business
# Extra arguments go to flutter run, e.g. --dart-define=USE_EMULATOR=true
set -euo pipefail
cd "$(dirname "$0")/.."
app="messenger"
if [[ "${1:-}" == "messenger" || "${1:-}" == "business" ]]; then
  app="$1"
  shift
fi
exec flutter run -d macos -t "lib/main_${app}.dart" --dart-define=APP_VARIANT="${app}" "$@"
