#!/usr/bin/env bash
# Run a command against the Firebase Emulator Suite (project demo-chitchat).
# Uses JDK 21 for the emulators only; Android builds keep their own JDK.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -x /opt/homebrew/opt/openjdk@21/bin/java ]; then
  export JAVA_HOME=/opt/homebrew/opt/openjdk@21
  export PATH="$JAVA_HOME/bin:$PATH"
fi
npm run build
exec npx firebase emulators:exec --project demo-chitchat \
  --only auth,firestore,database,storage,functions "$@"
