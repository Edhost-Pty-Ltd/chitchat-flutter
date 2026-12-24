#!/usr/bin/env bash
# Run the ChitChat messenger app on a connected device or simulator.
# Extra arguments are passed to flutter run, e.g. -d <device-id> or
# --dart-define=USE_EMULATOR=true to use the local Firebase emulators.
set -euo pipefail
cd "$(dirname "$0")/.."
exec flutter run --flavor messenger -t lib/main_messenger.dart --dart-define=APP_VARIANT=messenger "$@"
