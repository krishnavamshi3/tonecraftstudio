#!/usr/bin/env bash
# Run Firestore (Dirty-Dozen) + Storage rules suites on the emulator.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_env.sh"
cd "$ROOT"
[ -d infra/firebase/test/node_modules ] || npm --prefix infra/firebase/test install
firebase --project "$PROJECT_ID" emulators:exec --only firestore "node --test infra/firebase/test/firestore-rules.test.mjs"
firebase --project "$PROJECT_ID" emulators:exec --only storage "node --test infra/firebase/test/storage-rules.test.mjs"
