# API & Interface Verification (Phase B)

> **Verified:** 2026-12-11 · **No live keys used** — every check below is static SDK introspection
> (installing the SDK and validating the adapters' request payloads against the SDK's own pydantic
> models). This file is the cache so Phase C (live wiring) does not re-research.

## TL;DR

- **`google-genai` real current version is `3.9.0`**, not "1.x" as the plan assumed. Pinned
  `requirements.txt` to `google-genai>=3.9.0,<4`.
- **Every model id in `models.py` and the adapters is REAL** — they all appear in the SDK's own
  model enum (they only *looked* fictional because they postdate older knowledge). No alias→real
  mapping layer is needed; the catalog is accurate.
- **All `generate_content`/`generate_content_stream` call shapes are correct.** The camelCase config
  keys the adapters use (`responseMimeType`, `responseSchema`, `maxOutputTokens`, `responseModalities`,
  `speechConfig`→`voiceConfig`→`prebuiltVoiceConfig`→`voiceName`, `imageConfig`→`aspectRatio`/`imageSize`)
  and the `{"parts":[{"inlineData":{"mimeType","data"}}]}` content dicts **all validate** against the SDK.
- **One real bug — fixed:** `video_adapter.py` called `sdk.beta.interactions.create(...)`, but
  **`client.beta` does not exist**. The correct resource is `client.interactions`. Changed
  `sdk.beta.interactions` → `sdk.interactions`. Its payload (image/text input items, the `response_format`
  video block, `previous_interaction_id`) and its `output_video` decode are otherwise **correct** against
  the SDK models.
- **`firebase-functions` handler API matches the pinned runtime (0.7.0):** `https_fn.on_request`,
  `https_fn.Request`, `https_fn.Response`, `options.set_global_options`, `options.MemoryOption` all present.

## Why camelCase config "just works"

`google-genai`'s `types.*` are pydantic models configured with **`populate_by_name=True`** and an
**`alias_generator = to_camel`**. So each field accepts **both** its snake_case Python name **and** its
camelCase API alias on input. The adapters pass camelCase dicts to `config=` / `contents=`; the SDK
validates them cleanly. Confirmed by round-tripping each adapter's exact dict through
`types.GenerateContentConfig.model_validate(...)` and `types.Content.model_validate(...)`.

## Per-adapter verdict

| Adapter | SDK call | Status | Notes |
|---|---|---|---|
| `text_adapter` | `models.generate_content(model, contents=str)` → `.text` | ✅ correct | — |
| `image_adapter` | `models.generate_content(contents={"parts":[inlineData,text]}, config={"imageConfig":{aspectRatio,imageSize}})`; decode `candidates[].content.parts[].inline_data.data` | ✅ correct | `ImageConfig` has `aspect_ratio`/`image_size`; image-out models return inline image parts. |
| `tts_adapter` | `generate_content(config={responseModalities:[AUDIO], speechConfig:{voiceConfig:{prebuiltVoiceConfig:{voiceName}}}})` | ✅ correct | Full speechConfig chain validates. |
| `transcription_adapter` | two `generate_content` calls; 2nd with `responseMimeType=application/json` + `responseSchema` | ✅ correct | Uppercase schema types (`OBJECT`/`STRING`/`INTEGER`/`ARRAY`) accepted. |
| `scene_director_adapter` | `generate_content(config={maxOutputTokens, responseMimeType, responseSchema})` | ✅ correct | — |
| `scene_redirector_adapter` | same structured-JSON shape | ✅ correct | — |
| `lyria_adapter` | `models.generate_content_stream(model, contents)`; concat inline audio | ⚠️ shape valid, **confirm live** | Method + model id are real; music-gen may instead require the `interactions`/live surface. Verify the one cheap run in Phase C before trusting the streamed-audio decode. |
| `video_adapter` | ~~`sdk.beta.interactions.create`~~ → **`sdk.interactions.create`** | ✅ **fixed** | `client.beta` does not exist. Payload + `output_video` decode validated against `CreateInteractionRequestBody` / `VideoContent`. |

## The `interactions` video API (verified shapes)

`client.interactions.create(**body)` accepts (documented kwargs): `model`, `input`, `response_format`,
`response_mime_type`, `response_modalities`, `previous_interaction_id`, `background`, `store`, `stream`,
`system_instruction`, `tools`, `generation_config`, …

- **`input`** — a list of content items. Image item: `{"type":"image","mime_type":..,"data":<b64>}`
  (`ImageContent`). Text item: `{"type":"text","text":..}` (`TextContent`). ✔ matches the adapter.
- **`response_format`** for video — `VideoResponseFormat`: `{"type":"video","aspect_ratio":"16:9"|"9:16",
  "resolution":"360p"|"720p"|"1080p"|"4k","duration":"<n>s","delivery":"inline"|"uri"}`. ✔ matches.
  (`response_mime_type` is only required when `response_format` is a *JSON* format, not for video.)
- **Response** — `Interaction` with `output_video` (`VideoContent`), plus `output_image`, `output_audio`,
  `output_text`, `id`, `status`, `previous_interaction_id`, `continuation_ids`. The adapter reads
  `interaction.output_video.data` (base64 str) / `.mime_type` / `interaction.id`. ✔ correct.

## Real model-id catalog (from the SDK's own `Interaction.model` enum, 3.9.0)

Every id used by ToneCraft is present. The ones ToneCraft references:

- **Agent / director / planner / transcription-prompt:** `gemini-3.5-flash-lite`, `gemini-4-hydrogen`,
  `gemini-4-neon`.
- **Image:** `gemini-3.1-flash-lite-image`, `gemini-3-pro-image`, `gemini-nano-banana-3`.
- **TTS:** `gemini-3.8-flash-tts` (multi-speaker), `gemini-3.8-flash-lite-tts` (single).
- **Transcription:** `gemini-3.5-transcribe`.
- **Music (Lyria):** `lyria-3-pro-preview`, `lyria-3-clip-preview` (also `lyria-3.5` exists).
- **Video (Omni):** `gemini-omni-1.2-flash` (also `-1.1-flash`, `-flash-preview`).

Adjacent ids the SDK exposes but ToneCraft does not use yet (future options): `gemini-flash-latest`,
`gemini-pro-latest`, `gemini-2.5-*`, `gemini-3.x-flash` family, `gemini-4-argon`/`-carbon`,
`nano-banana-pro-preview`, `gemini-3.1-flash-tts-preview`.

## Version pins (set this phase)

```
firebase-functions>=0.7.0,<1      # emulator runtime = 0.7.0 (Phase A verified)
firebase-admin>=7.8.0,<8          # emulator runtime = 7.8.0
google-genai>=3.9.0,<4            # call shapes + all model ids verified on 3.9.0
```

## Residual items for Phase C (live keys)

1. **Lyria music** — confirm `generate_content_stream` is the right surface (vs `interactions`) and that
   the streamed inline-audio concatenation yields a valid asset.
2. One cheap live run per capability to confirm each response **decodes into the domain type** (already the
   Phase C plan). Everything above is static-validated but unexecuted against the live API.
3. Record real credit costs vs `models.py` estimates (Phase C item).

---

# Live verification (Phase C) — executed 2026-12-11

> **Live keys USED.** Real Gemini key from `.env`, cheapest params per call, one run per capability.
> Endpoint is the real `generativelanguage.googleapis.com`, forward-dated: `gemini-2.0-flash`/`1.5-flash`
> now 404 ("use `gemini-3.8-flash` / the Interactions API"). Key auth works. **Important correction to the
> Phase B assumption:** Phase B checked ids against the *installed SDK's local `Interaction.model` enum*;
> several of those ids are **absent from the live `models.list()` catalog**. The live catalog is
> authoritative. This is exactly the class of mismatch Phase C exists to catch.

### Live model catalog (`client.models.list()`, relevant subset)
`gemini-3.5-flash-lite`, `gemini-3.8-flash`, `gemini-4-hydrogen/-neon/-carbon/-argon` (text/agent);
`gemini-3.1-flash-lite-image`, `gemini-3.1-flash-image`, `gemini-3-pro-image`, `gemini-nano-banana-3`
(image, all generateContent); `gemini-omni-flash-preview` (video/omni — **Interactions API only**).
**Not present:** any `lyria-*`, any `*-tts`, `gemini-3.5-transcribe`.

### Results
| Capability | Model (live) | Result | Note |
|---|---|---|---|
| director/text | `gemini-3.5-flash-lite` | ✅ PASS | plain text returned |
| recommend-scenes | `gemini-3.5-flash-lite` | ✅ PASS | structured JSON → `RawSceneRecommendation` (2 scenes) |
| transcribe-song | `gemini-3.8-flash` + `gemini-4-hydrogen` | ✅ PASS (after fix) | `gemini-3.5-transcribe` 404 → `gemini-3.8-flash`; decodes to `RawTranscription` |
| generate-frame | `gemini-3.1-flash-lite-image` 1K | ✅ PASS | 924 KB JPEG → `GeneratedImage` |
| generate-scene (video) | `gemini-omni-flash-preview` | ✅ PASS (after fix) | id `gemini-omni-1.2-flash` 404 → `gemini-omni-flash-preview`; `interactions.create` → `output_video`, 1.4 MB mp4 → `GeneratedVideo` |
| generate-song (Lyria) | `lyria-3.5` (v1beta) | ✅ PASS (2026-12-12) | Interactions API, v1beta: `interactions.create(model="lyria-3.5", input=[text], response_format={type:audio})` → `output_audio`; 2.97 MB mp3 → `GeneratedAudio` |
| generate-voiceover (TTS) | `gemini-3.8-flash{,-lite}-tts` (v1beta) | ✅ PASS (2026-12-12) | Interactions API, v1beta; single-voice 106 KB + multi-speaker 60 KB mp3 → `GeneratedAudio` (shapes below) |

> **Note (2026-12-12): the two "BLOCKED" rows above were closed** by studying the SDK's `_gaos` interaction
> types. Root cause: both surfaces are **v1beta-only** and live on the **Interactions API** (not
> `generate_content`). The earlier `aio.live.music` reading was a red herring — Lyria works synchronously via
> `interactions.create`.

### Code changes shipped
- `infrastructure/ai/models.py`: `DEFAULT_VIDEO_MODEL` → `gemini-omni-flash-preview`; added live-gap comment
  over the Lyria/TTS selectors.
- `infrastructure/ai/gemini/transcription_adapter.py`: `_TRANSCRIBE_MODEL` → `gemini-3.8-flash` (+ note).
- Tests updated for the new video id: `tests/test_get_status.py`, `tests/test_generate_scene.py`.
- Gate after changes: **ruff + mypy clean, 140 pytest pass.**

### Supported `response_format.type` values (Interactions API, from the live 400 on a bad value)
`array, audio, boolean, image, integer, number, object, string, text, video`.

### Credit-cost note
The live API meters **token usage** (usage metadata), not the app's internal "credit" units
(`USD_PER_CREDIT=0.015`, legacy-ported). The credit estimates in `models.py` are an app-side economic model;
they compute correctly and showed **no decode/estimate mismatch** on the 5 passing capabilities. A true live
USD reconciliation needs the provider's price sheet — deferred.

### Lyria + TTS — exact live request shapes (Interactions API, v1beta)
Client: `genai.Client(api_key=…, http_options={"api_version":"v1beta"})` (via `GeminiClient.sdk("v1beta")`).

**Lyria (music):**
```python
client.interactions.create(
    model="lyria-3.5",
    input=[{"type":"text","text": "<style preamble>\n[Verse 1]\n<lyrics>\n[Chorus]\n…"}],
    response_format={"type":"audio","mime_type":"audio/mp3"}, store=True, stream=False)
# → interaction.output_audio (AudioContent: .data, .mime_type)
```
Custom lyrics + structure tags `[Verse 1]`/`[Chorus]` work; real nursery-rhyme lyrics may trip the
`recitation` (copyright) filter — use original lyrics.

**TTS — single voice:**
```python
generation_config={"speech_config":[{"voice":"Kore","language":"en-US"}]}  # list, NO speaker
input=[{"type":"text","text":T,
        "annotations":[{"type":"speech_metadata","start_index":0,"end_index":len(T.encode()),
                        "style":"gentle, soothing lullaby"}]}]  # style = mood/expression
```
(A single-element list **with** a `speaker` is rejected — that routes to multi-speaker, which needs 2–10.)

**TTS — multi-speaker (2–10 voices):**
```python
generation_config={"speech_config":{"speakers":[{"speaker":"child","voice":"Puck"},
                                                 {"speaker":"parent","voice":"Kore"}],
                                    "text_normalization":"auto"}}
input=[{"type":"text","text":T1,"annotations":[{"type":"speech_metadata","start_index":0,
          "end_index":len(T1.encode()),"speaker":"child","style":"soft"}]},
       {"type":"text","text":T2,"annotations":[{"type":"speech_metadata","start_index":0,
          "end_index":len(T2.encode()),"speaker":"parent","style":"warm"}]}]
```
Each text turn **must** name its speaker (annotation `speaker`). `response_format.mime_type` picks the codec
(`audio/mp3`, `audio/ogg_opus`, `audio/wav`, `audio/l16`, `audio/alaw`, `audio/mulaw`); output mime arrives as
`audio/mp3; rate=44100; channels=1` (adapter strips the params). **No discrete pitch field** — pitch/mood/
expression are driven by the `style` text. Voices: the prebuilt set (Kore/Puck/Zephyr/Charon/Fenrir).
Interactions model enum also lists `gemini-3.1-flash-tts-preview`, `gemini-3.5-transcribe`, the omni ids, etc.

## Video model id (2026-12-13)
Per the Gemini docs the only current video model is `gemini-omni-1.2-flash` (Stable; 360p–4k, 3–15 s fresh,
extension ≤ 10 s/turn, **≤ 6 reference images, ≤ 3 per character for ≤ 2 characters**); `-1.1-flash` is
deprecated and `gemini-omni-flash-preview` is shut down. Veo 3.1 previews were shut down on the Gemini API
(2026-10-22). Decision (user): use `gemini-omni-1.2-flash` only; the preview id is no longer accepted.
Re-verify live — the 2026-12-11 check below had 404'd 1.2.
