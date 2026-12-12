# ToneCraft — Creative Intelligence Backlog

> Enhancement epics beyond legacy parity, requested by the owner: features that help a user turn a raw idea
> into a high‑performing, brand‑consistent video. Captured here so they feed the right service/phase instead
> of being lost. Each maps to existing layers (ARCHITECTURE §4) and lands behind the **adapter ports** and
> **async job** patterns already established. Nothing here expands a Firestore schema without a coordinated
> rules + Dirty‑Dozen test update.

## Epic A — Brand‑Consistent Character Identity  _(extends Character Vault · Phase 1/6)_
Make characters memorable and ownable so audiences recognize the "brand."
- **Facial preference profile:** face shape, eye/brow style, signature smile, color palette, silhouette.
- **Signature expressions set:** 4–8 canonical expressions (joyful, surprised, sleepy, mischievous…) locked
  as reference frames and reused for consistency.
- **Brand kit per character:** accent color (exists), catchphrase pose, wardrobe motifs, "do/don't" notes.
- **Consistency scoring:** compare generated frames to the character sheet; flag drift.
- *Touches:* `Character` entity (+optional `brandIdentity`, `expressions`), `ImageGenerationPort` (reference
  locking), firestore.rules (new optional keys + validation), Character Vault UI.

## Epic B — Voice, Pitch & Vocal Direction  _(extends Voiceover/Music · Phase 2)_
- **Voice preferences / casting:** per‑character voice (age, timbre, accent, energy); offscreen narrator voice.
- **Pitch & prosody control:** pitch, speed, emphasis, breathiness; singing vs speaking modes.
- **Music mood & key:** tempo, key, mood tags; align lullaby softness vs upbeat hooks.
- *Touches:* `VoiceoverPort`, `MusicPort` (options dataclasses), model catalog, project settings.

## Epic C — Audience‑Retention Psychology  _(extends AI Director / Scene Planning · Phase 3)_
Plan scenes for watch‑time, not just coverage.
- **Hook‑first structure:** engineer the first 3–5s (pattern interrupt, question, motion, face close‑up).
- **Retention‑curve aware pacing:** vary shot length, add pattern interrupts, re‑hooks before drop‑off points.
- **Open loops & payoffs:** set up curiosity early, resolve late; chorus call‑backs.
- **Emotion arc:** map an intended emotional curve across the song; pick expressions/camera to match.
- **End‑screen/CTA & loopability:** design the outro to loop or drive the next view.
- *Touches:* `LlmDirectorPort.plan_scenes` prompt + a `RetentionStrategy` value object, Project Memory,
  Timeline Review UI (shows the intended retention curve).

## Epic D — Per‑Scene Expression & Facial Direction  _(extends Scene Planning / Frames · Phase 3)_
- Expression + gaze + micro‑emotion per scene, consistent with the character's signature set (Epic A).
- Lip‑sync intensity already exists; add emotional beat + facial emphasis cues to the frame prompt.
- *Touches:* `ScenePlan` (+`expression`, `emotionBeat`), `ImageGenerationPort`/`VideoGenerationPort` prompts.

## Epic E — Format & Platform Enhancements  _(extends Deliverables / Assembly · Phase 4)_
- **Platform presets:** YouTube Long, Shorts, Reels, TikTok — safe areas, caption placement, hook timing.
- **Auto‑captions / kinetic subtitles** tuned for retention (exists: burn subtitles; add styling + karaoke).
- **Thumbnail & title assist:** generate candidate thumbnails (hero expression) + title/hook variants.
- **Format QA:** loudness normalization, safe‑area checks, aspect‑correct reframing.
- *Touches:* `OutputDeliverables`, `MediaAssemblyPort`, a new `ThumbnailPort` (image adapter reuse).

## Sequencing
- Fold **A** (character identity basics) into Phase 1/6; **B** into Phase 2; **C/D** into Phase 3; **E** into Phase 4.
- Group the cross‑cutting "creative intelligence" work as **Phase 6 — Creative Intelligence Layer** in
  MIGRATION_PLAN once parity (Phases 1–5) is reached, pulling the deeper items (consistency scoring, retention
  modeling, thumbnail/title assist) together.

## Guardrails
- Each enhancement ships as a vertical slice with tests, behind a port where it calls a model.
- Schema additions are optional fields with explicit rules validation + new Dirty‑Dozen cases.
- Keep creative "strategy" (hooks, retention, emotion arcs) as **domain value objects** the director prompt
  consumes — not hard‑coded strings in a use case.
