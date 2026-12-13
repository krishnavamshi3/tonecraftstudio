#!/usr/bin/env bash
# Start the Firebase emulators (auth, functions, firestore, storage, UI).
#
#   scripts/emulators.sh [--debug] [--persist] [--only a,b]
#     --debug    verbose firebase-tools logging (--debug) + functions log at DEBUG
#     --persist  import/export emulator data from .emulator-data (survives restarts)
#     --only     restrict emulators, e.g. --only firestore,auth
#
# Functions load the repo-root .env (server-side keys: GEMINI_API_KEY, …) automatically.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_env.sh"
cd "$ROOT"

DEBUG=0; PERSIST=0; ONLY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --debug) DEBUG=1 ;;
    --persist) PERSIST=1 ;;
    --only) ONLY="${2:?--only needs a value}"; shift ;;
    -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
  shift
done

[ -x functions/venv/bin/python ] || {
  echo "functions/venv missing. Create it (the CLI uses venv/, not .venv/):" >&2
  echo "  python3.11 -m venv functions/venv && functions/venv/bin/pip install -r functions/requirements.txt" >&2
  exit 1
}
[ -f .env ] || echo "warn: no .env at repo root — copy .env.example (AI calls will fail without GEMINI_API_KEY)" >&2

# Functions emulator reads .env from functions/; link the repo-root one for this run.
LINKED=0
if [ ! -e functions/.env ] && [ -f .env ]; then ln -s ../.env functions/.env; LINKED=1; fi
trap '[ "$LINKED" = 1 ] && rm -f functions/.env' EXIT

ARGS=(--project "$PROJECT_ID")
[ -n "$ONLY" ] && ARGS+=(--only "$ONLY")
[ "$DEBUG" = 1 ] && { ARGS+=(--debug); export LOG_LEVEL=DEBUG; }
[ "$PERSIST" = 1 ] && ARGS+=(--import .emulator-data --export-on-exit .emulator-data)

echo "Starting emulators (project: $PROJECT_ID)…"
echo "  UI        http://127.0.0.1:4000"
echo "  Functions http://127.0.0.1:5001/$PROJECT_ID/us-central1"
firebase "${ARGS[@]}" emulators:start
