# Environment & Keys Setup

> **Server-side only.** The Flutter client never holds a key. These values are read by the Python
> Cloud Functions (emulator = `.env` file; production = Firebase Secret Manager). `.env` is gitignored —
> **never commit it.**

## TL;DR — you need exactly ONE key

Everything (transcription, director agent, image, video, music, TTS) runs on a **single Gemini API key**.
There is no separate Lyria / TTS / Imagen / Veo key — they are all Gemini models under one key.

---

## Step 1 — create your `.env`

```bash
cd /Users/vamshikrishna/Documents/ContentCraftStudio/tonecraftstudio
cp .env.example .env
```

## Step 2 — get your Gemini API key

1. Go to **https://aistudio.google.com/apikey** (sign in with your Google account).
2. Click **"Create API key"** → choose a Google Cloud project (or let it create one).
3. Copy the key (starts with `AIza...`).

## Step 3 — paste it into `.env`

Open `.env` and set:

```bash
GEMINI_API_KEY="AIza...your-real-key..."
```

Leave the rest as-is for emulator-first testing:

| Variable | Value for emulator | Notes |
|---|---|---|
| `GEMINI_API_KEY` | **your real key** | the only secret you must supply |
| `FIREBASE_PROJECT_ID` | `demo-tonecraft` | `demo-` prefix = fully offline emulator, no real Firebase project |
| `FUNCTIONS_REGION` | `us-central1` | leave as-is |
| `STUDIO_ADMIN_EMAIL` | your email | bootstraps you as the studio admin |
| `ASSEMBLY_SERVICE_URL` | *(empty)* | filled only after the Cloud Run ffmpeg image is deployed — dev: `infra/cloudrun/deploy_dev.sh` writes it to `functions/.env.dev` |
| `GEMINI_RL_GLOBAL_RPM` | *(empty = off)* | Gemini rate guard: max requests/minute across **all** users+models (the primary provider-429 shield) |
| `GEMINI_RL_USER_RPM` | *(empty = off)* | Gemini rate guard: max requests/minute **per user** |
| `GEMINI_RL_USER_RPD` | *(empty = off)* | Gemini rate guard: max requests/day **per user** |

The three `GEMINI_RL_*` limits default to `0` (disabled) — leave them empty for emulator testing. Set a
positive integer to enforce that window; a breach refuses the call with HTTP `429` (`code: rate_limited`)
*before* hitting Gemini. See [ADR-0008](./adr/0008-gemini-rate-limit-guard.md).

### Offline mode: `USE_FAKE_AI`

Set `USE_FAKE_AI=true` in `functions/.env.local` to bind the offline fakes (image, video, text, music,
voiceover, transcription, director) instead of Gemini — no key needed, nothing billed. It is honoured
**only** inside the Functions emulator (`FUNCTIONS_EMULATOR=true`); on a deployed function it raises at
startup so fake output can never be served for real.

### Real Gemini in the dev project (`tonecraft-vklabs-dev`)

Deployed functions read the key from Secret Manager, not `.env`:
`firebase functions:secrets:set GEMINI_API_KEY --project tonecraft-vklabs-dev` (prompts for the value),
then redeploy functions. Cap spend with `GEMINI_RL_*` (functions env) plus a per-project budget cap in
the studio, and a quota/budget alert on the Google Cloud project that owns the key.

## Step 4 — how you "upload here"

You don't paste the key into chat. Just do Step 3 locally, then tell me **"`.env` is ready"**. The key
stays on your machine; I read it from `.env` only when running the emulator, and it is never printed back
to you or committed. (If you'd rather, you can paste it and I'll write it to `.env` for you — but the
local route keeps the secret out of the transcript.)

---

## Security notes
- A Firebase CLI token was shared in chat earlier and deliberately **not used/stored** — please revoke it
  at https://myaccount.google.com/permissions if you haven't.
- In production, do **not** use a `.env`; set `GEMINI_API_KEY` as a Firebase secret:
  `firebase functions:secrets:set GEMINI_API_KEY`.
