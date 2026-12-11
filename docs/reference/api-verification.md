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
