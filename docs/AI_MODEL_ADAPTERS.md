# AI Model Adapter Design (swappable providers)

> Requirement: *"follow adapter pattern — may want to use different models in future."*
> Every AI capability is a **port** (abstract interface). Concrete **adapters** implement it per provider.
> A **registry/factory** selects the adapter at the composition root. Use cases depend only on ports.

---

## 1. Why

The legacy app hard‑codes `@google/genai` calls inside route handlers (`ai.models.generateContent(...)`
appears 10+ times in `server.ts`). Swapping to another model, A/B testing, or supporting a user‑chosen
model means editing business logic everywhere. We invert this: **business logic depends on an interface;
providers are plug‑ins.**

## 2. The Ports (stable contracts)

Defined in `functions/src/tonecraft/infrastructure/ai/ports.py` (Python ABCs). Mirrored conceptually on
the client only where the client needs the *catalog* (model options/pricing for the Model Selection UI).

```
TranscriptionPort.transcribe(audio, options)        -> TranscriptResult
ScriptPort.generate_script(brief, options)          -> ScriptDraft
MusicPort.generate_song(brief, options)             -> AudioAsset
VoiceoverPort.synthesize(text, voice, options)      -> AudioAsset
LlmDirectorPort.plan_scenes(project, memory, opts)  -> ScenePlanSet
LlmDirectorPort.direct(scene_or_timeline, opts)     -> SceneDirection
ImageGenerationPort.generate_frame(prompt, refs, options) -> GeneratedImage
VideoGenerationPort.generate_clip(frame, refs, options)   -> GeneratedClip
```

Each returns a **domain result type**, never a provider‑specific SDK object. Each `options` object is a
plain dataclass (model id, resolution, aspect ratio, credits hint) — not an SDK config.

## 3. Adapter layout

```
infrastructure/ai/
├── ports.py                 # the abstract ports above
├── models.py                # ModelCatalog: ids, tiers, credits, capabilities (from legacy models.ts)
├── registry.py              # AiProviderRegistry: name -> adapter factory
├── gemini/
│   ├── client.py            # thin Gemini client wrapper (keys from Secret Manager/env)
│   ├── director_adapter.py  # LlmDirectorPort via Gemini
│   ├── transcription_adapter.py
│   ├── image_adapter.py
│   ├── video_adapter.py
│   ├── music_adapter.py
│   └── voiceover_adapter.py
└── fakes/                   # deterministic fakes for tests (no network, no keys)
```

## 4. Selection (registry + factory)

```python
# container.py (composition root) — the ONLY place providers are named.
registry = AiProviderRegistry()
registry.register_image("gemini", lambda cfg: GeminiImageAdapter(client, cfg))
# future: registry.register_image("openai", lambda cfg: OpenAiImageAdapter(...))

image_port: ImageGenerationPort = registry.image(provider="gemini", model=request.image_model)
RecommendScenesUseCase(director=registry.director(...), ...).execute(...)
```

Model **ids** (`gemini-3-pro-image`, `gemini-omni-1.2-flash`, …) and their credit tables live in
`models.py` as **config/data**, ported from `legacy/web-ts/src/lib/models.ts`. The legacy names are
treated as aliases; mapping alias → real provider model id happens inside the adapter config, so fictional
or renamed model ids never leak into use cases.

## 5. Adding a new provider (the whole job)
1. Implement the port(s) under `infrastructure/ai/<provider>/`.
2. Add its model entries to `models.py` (ids, credits, capabilities).
3. `registry.register_*("<provider>", factory)` in `container.py`.
4. Add a contract test under `tests/ai/` reusing the shared port test suite.

No domain, use‑case, or UI change. That is the acceptance bar for "swappable models."

## 6. Client side

The Flutter **Model Selection** feature reads the catalog (ids/tiers/credits/capabilities) from the server
(or a shared JSON) to render options and estimate cost. It never calls a model directly — it passes the
chosen model id to the server, which resolves the adapter.
