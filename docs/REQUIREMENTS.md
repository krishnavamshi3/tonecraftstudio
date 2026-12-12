# ToneCraft — Product & Engineering Requirements

> **Owner:** VKLabs · **Status:** Living document · **Phase:** 0 (Migration foundation)
> Source of truth for *what* ToneCraft does. The *how* lives in [ARCHITECTURE.md](./ARCHITECTURE.md).

---

## 1. Product Summary

**ToneCraft** (internal codename *LullabyCut Studio*) is an **agentic AI video studio** that turns a
nursery‑rhyme song or story script into a finished, character‑consistent YouTube video — in both
**16:9 (long‑form)** and **9:16 (Shorts)** — with an audio‑synced timeline, reusable character cast,
and strict per‑project credit budgeting.

It is a **private, invite‑only** studio (AI generation costs real money), owned by VKLabs.

### Target platforms (migration goal)
| Platform | Phase | Notes |
|---|---|---|
| iOS / iPadOS (phone + tablet) | 1 | Primary |
| Android (phone + tablet) | 1 | Primary |
| Web (responsive) | 3 | Future; same Flutter codebase |
| Desktop (macOS/Windows) | later | Possible, same codebase |

---

## 2. Actors & Roles

- **Studio Admin** — bootstrapped owner (`vamshidude77@gmail.com`). Manages the allowlist, sees all.
- **Creator** — invited Google account that can create/edit/generate projects they own.
- **Viewer** — invited Google account with read‑only access.
- **AI Director Agent** — the server‑side agentic pipeline that plans scenes, writes prompts, and
  drives generation using a persistent per‑project *Project Memory File*.

Access is gated at **two layers**: the app login gate (allowlist check) and Firestore security rules
(`isApprovedUser()`), preserved from the legacy app. See [reference/legacy-security-spec.md](./reference/legacy-security-spec.md).

---

## 3. Core Capabilities (functional requirements)

Each maps to a **modular backend service** (see ARCHITECTURE §4) and a **Flutter feature** (§5).

### 3.1 Authentication & Access Control
- Google Sign‑In (OAuth) on device.
- Allowlist gate: only Admin or `/allowedUsers/{email}` with `active == true` may enter.
- Admin‑only management of invited users (add/pause/revoke, roles `creator`/`viewer`).
- Server verifies the Firebase ID token on every privileged call.

### 3.2 Character Vault (consistency system)
- Global Vault (reusable across projects) + per‑project cast.
- Sources: `uploaded`, `ai_generated`, `starter_vault`, `google_flow`.
- Each character stores: name, role, **styleDNA**, lip‑sync style, accent color, reference images.
- CRUD + **AI character generation** + image upload (client downscales large images).

### 3.3 Project Lifecycle
- Create/edit/delete projects; per‑project **credit budget** (0/null = unlimited, else 0..1,000,000).
- Production flows: `song_lyrics` (music video) and `story_voiceover` (narrated story).
- Entry methods: `from_script` (user supplies text) and `from_song` (transcribe audio).
- Persistent **Project Memory File** (world bible, character continuity, story arc, directives, scene log).

### 3.4 Audio & Script Services
- Upload audio asset (with duration/sample‑rate/channels via ffprobe) or use a sample.
- **Transcription** of song audio → timestamped lyric segments.
- **Script generation** (duration‑free lyrics or storyscript) from a concept.
- **Song generation** (Lyria‑style music) and **voiceover generation** (TTS) for story flow.

### 3.5 AI Director / Scene Planning
- `analyze` project → derive structure.
- `recommend-scenes` → full scene plan (sections, characters, singer, lip‑sync intensity,
  visual prompt, camera motion, continuity/extend flags, Shorts highlight recommendations).
- `agent-direct` → targeted re‑prompting of one scene or the whole timeline.

### 3.6 Image Generation (starting frames)
- Draft frame + final frame per scene, 1K/2K/4K, 10+ aspect ratios.
- Image‑to‑image reprompting; locks Character Vault references for consistency.

### 3.7 Video Generation
- Per‑scene clips (3–15s; 3–10s when extending the previous scene for continuous motion).
- 16:9 and 9:16; lip‑sync; **Extend Previous Scene** chaining up to ~30s.
- **Chorus reuse**: reuse an identical earlier chorus clip to cut cost.

### 3.8 Shorts Modes
- `reframe_highlights` (FFmpeg 9:16 crop of recommended highlights, 0 extra video credits),
- `native_highlights` (native 9:16 only for highlights),
- `native_full` (native 9:16 for the whole song).

### 3.9 Assembly & Export (FFmpeg)
- Concatenate scene clips, sync to audio, optional 1080p upscale, optional burned subtitles.
- Output `long16x9` and/or `short9x16` deliverables with metadata.

### 3.10 Credits & Economics
- Pre‑generation **cost estimate** (per‑line breakdown, baseline vs optimized, savings).
- **Append‑only credit ledger** (immutable; update/delete denied by rules).
- Enforce per‑project budget before spending.

### 3.11 Timeline Review Gate
- Interactive **audio‑synced waveform timeline**; per‑scene approval before batch generation.

---

## 4. Non‑Functional Requirements

- **Security:** no API keys on device; secrets in Firebase Secret Manager / server `.env`.
  Allowlist + Firestore rules enforced server‑side. Append‑only ledger. Ownership isolation.
- **Cost control:** every spend passes a budget check and writes a ledger entry; estimates before action.
- **Swappable models:** all AI providers behind **adapter ports** (Gemini today; others tomorrow)
  with zero changes to domain/use‑case code. See [AI_MODEL_ADAPTERS.md](./AI_MODEL_ADAPTERS.md).
- **Clean architecture:** domain is pure; dependencies point inward (Uncle Bob). Testable layers.
- **Responsive:** phone and tablet layouts from one codebase; adaptive, not scaled.
- **Observability:** structured logs, request IDs, typed failures.
- **Offline‑tolerant reads** where Firestore allows; long AI jobs are async with status polling.
- **Testability:** domain + use cases unit‑tested; adapters contract‑tested; critical flows integration‑tested on the emulator.

---

## 5. Flutter Feature Map (client)

Each is a feature‑first module with `data / domain / presentation` layers:

`auth`, `admin_access`, `character_vault`, `projects_dashboard`, `studio_workbench`,
`audio_timeline`, `scene_planning`, `frame_generation`, `video_generation`,
`timeline_review`, `exports_shorts`, `credits_economics`, `model_selection`.

Shared: `core` (theme, routing, env, result/failure, network client, DI), `design_system`.

---

## 6. Out of Scope (Phase 0)

- Full feature parity in one pass (migration is phased — see MIGRATION_PLAN.md).
- Payment/billing UI. Multi‑tenant orgs beyond the allowlist model.
- On‑device video rendering (stays server‑side).

---

## 7. Open Decisions / Assumptions

Documented as ADRs in [`docs/adr/`](./adr). Key assumptions this phase:
1. Backend = **Firebase Cloud Functions (Python, gen2)** + Firestore + Auth + Storage, per user steer. (ADR‑0002)
2. Heavy FFmpeg assembly runs on **Cloud Run** (ffmpeg in the image), invoked by Functions. (ADR‑0002)
3. Legacy TypeScript app retained under `legacy/web-ts/` as the porting reference until parity, then deleted. (ADR‑0007)
4. If the ChatGPT planning transcript contains additional product decisions, they are folded in on request (the share link rendered no server‑side content).
