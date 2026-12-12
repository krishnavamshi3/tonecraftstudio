---
name: port-legacy-endpoint
description: Turn a legacy Express/TypeScript endpoint in legacy/web-ts/server.ts into a Firebase Function capability — contract, server clean-architecture slice, and the client call — with tests. Use to migrate one backend endpoint.
---

# Port one legacy endpoint → Firebase Function

1. **Read legacy behavior** in `legacy/web-ts/server.ts` for the route: validation, Gemini prompts/params,
   credit math, ffmpeg args, response shape, errors, and security checks. Note anything fictional/aliased.
2. **Contract** → add/confirm the entry in `docs/API_CONTRACT.md` (method, function name, request, response,
   errors, auth, async‑job or sync).
3. **Server slice** (`functions/src/tonecraft/`):
   - `domain/` entities + `Failure`s (pure);
   - `application/<capability>/<verb>_use_case.py` depending on **ports** (incl. budget check + ledger write
     where legacy did);
   - `interface/` handler: verify ID token + allowlist → parse → use case → map `Failure` → HTTP; long jobs
     use the async job pattern;
   - wire in `container.py`.
4. **Adapter** (if AI): follow the `new-ai-adapter` skill.
5. **Client call**: add the method to the relevant Flutter repository/data layer (or follow `new-flutter-feature`
   if the UI doesn't exist yet).
6. **Tests**: use‑case unit tests (fakes), adapter contract test, and an emulator integration test if available.
7. **Update** `docs/PROGRESS.md`: flip the capability matrix cells and append a changelog line.

## Rules
Preserve security and credit accounting exactly. No SDK calls in use cases. Keep the legacy file untouched
(reference only). Don't claim done without tests.
