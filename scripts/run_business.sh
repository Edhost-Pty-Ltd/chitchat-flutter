#!/usr/bin/env bash
# Run the ChitChat business app on a connected device or simulator.
# Extra arguments are passed to flutter run, e.g. -d <device-id> or
# --dart-define=USE_EMULATOR=true to use the local Firebase emulators.
set -euo pipefail
cd "$(dirname "$0")/.."
exec flutter run --flavor business -t lib/main_business.dart --dart-define=APP_VARIANT=business "$@"
