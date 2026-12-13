# Client build-time config (`--dart-define-from-file`)

Non-secret values only — the Flutter client never holds AI keys (CLAUDE.md golden rule 3).
The server-side `.env` at the repo root (GEMINI_API_KEY, …) is **not** used here.

- `local.json` — emulator, iOS sim / macOS / web / desktop (`127.0.0.1`)
- `local-android.json` — emulator, Android emulator (`10.0.2.2` = host loopback)
- `dev.example.json` / `prod.example.json` — copy to `dev.json` / `prod.json` (gitignored) and fill in; `USE_FIREBASE_EMULATOR=false` targets the real project
