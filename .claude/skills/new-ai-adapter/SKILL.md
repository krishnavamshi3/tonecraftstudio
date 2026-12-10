---
name: new-ai-adapter
description: Scaffold a new AI provider adapter implementing an existing port (transcription, director, image, video, music, voiceover), add its model-catalog entries, register it, and write a contract test. Use when adding a provider or model to ToneCraft.
---

# Add an AI provider adapter

Given a provider `<p>` and capability/port `<Cap>Port`:

1. **Adapter** → `functions/src/tonecraft/infrastructure/ai/<p>/<cap>_adapter.py`
   - Implement `<Cap>Port`. Construct a thin provider client (key from env/Secret Manager).
   - Map SDK request/response ↔ **domain** types. Never return an SDK object past this boundary.
   - Translate provider errors to typed `Failure`s. Mirror legacy prompts/params from `server.ts` where applicable.
2. **Catalog** → add entries to `infrastructure/ai/models.py` (model ids, tier, credits, resolutions,
   capabilities). Map any legacy/aliased id to the real provider id here, not in business logic.
3. **Register** → in `container.py`: `registry.register_<cap>("<p>", lambda cfg: <Cap>Adapter(client, cfg))`.
4. **Fake** → `infrastructure/ai/fakes/<cap>_fake.py` implementing the same port deterministically.
5. **Contract test** → `functions/tests/ai/test_<cap>_contract.py`: a shared test suite the fake and the
   real adapter (against recorded fixtures) both pass. No live keys in CI.

## Acceptance
Adding the provider must require **zero** changes to domain, use cases, or UI — only adapter + catalog +
registry + tests. Keep `ruff`/`mypy`/`pytest` clean.
