# ToneCraft project review

_As of 2026-12-13. Blunt by request._

## Verdict

The architecture is cleaner than the product is finished. ToneCraft declares "Migration COMPLETE, ~100%"
while it still runs against a dev Firebase project with a fake-AI flag, 145 uncommitted files, and no
recorded end-to-end generation on real infrastructure. The process around it (7 agents, 3 skills, about
1,850 lines of docs) is heavier than the code it governs.

## The roast

**1. PROGRESS.md is a 729-line diary.**

- The "Current focus" header is a single paragraph of 60+ lines narrating Phases D to G with nested
  parentheticals.
- Its own rule says "accurate over pretty". It is neither: the Branch field names
  `feat/flutter-clean-architecture-migration`, but the checked-out branch is `feat/firebase-dev-project`.
- It reads as written by agents for agents. A human gets nothing from it, and the orchestrator re-reads
  all of it every run.

**2. "Complete" is a self-assigned grade.**

- Legacy source was deleted after a parity gate the same team passed. No independent verification is recorded.
- The latest commits are "wire to dev Firebase project" and "add emulator-only USE_FAKE_AI flag". That is
  what unfinished looks like.
- Complete should mean a real user generated a video end to end on real infrastructure.

**3. Tests mostly test your fakes.**

- Roughly 29 Dart and 31 Python test files against 63 Dart and about 125 Python source files. Counts only;
  coverage was not measured.
- AI adapters are contract-tested against fakes with no live keys in CI. The thing that breaks in
  production, Gemini behaving unlike the fake, is untested.

**4. Process outweighs product.**

- 7 custom agents, 3 skills, an orchestrator, an architecture-guardian and ports for every external system.
- Ports are justified for AI providers. Applying the same ceremony everywhere is overkill for
  "call Gemini, run ffmpeg".

**5. One 1,927-line page.**

- `apps/tonecraft_app/lib/features/project_studio/presentation/project_detail_page.dart` is twice the size
  of the next-largest file, with about 40 classes and methods. `project_providers.dart` is 916 lines.
- It contradicts "small reviewable vertical slices", and it is the UI's biggest file while the backend
  gets strict layering.

**6. Repo hygiene.**

- `.claude/worktrees` is 438 MB (a full repo copy inside the repo) and `build/` is 561 MB. Neither is
  tracked, but both are clutter.
- `firestore-debug.log` sits in the repo root.
- 145 modified files, including every app icon at every size, sit on a feature branch. Commit or discard them.

**7. Security claims versus reality.**

- "No secrets on the client" is golden rule 3, yet `infra/firebase/firebase-applet-config.json` holds an
  `AIza...` key. It is a Firebase web key and public by design, so not a leak, but it needs HTTP-referrer
  and API restrictions in Google Cloud.
- The allowlist is an admin UI over a Firestore collection, so whoever controls that collection controls
  spend. Confirm clients cannot write to the credit ledger.

**8. Cost exposure.**

- Video generation is the most expensive operation, and the main defence is a rate-limit guard plus
  credit math.
- No hard budget kill-switch is recorded. Add a GCP budget alert and a daily cap before real users arrive.

## What is actually good

- Server layering (domain, application, infrastructure, interface) is clean, with `ruff` and `mypy` green.
- The async job pattern for long renders is the right call, since Cloud Functions timeouts will bite.
- Firestore and Storage rules have real adversarial tests (14 and 10 cases).
- The Cloud Run ffmpeg split is sane and documented (ADR-0002).
- Lazy-loading video controllers is a detail most people miss.

## What to do this week

- [ ] Run one real end-to-end generation on the dev project with a real key and see where it breaks.
- [ ] Split `project_detail_page.dart` by step.
- [ ] Cut `PROGRESS.md` to a one-screen status plus an archived changelog, and fix the stale branch name.
- [ ] Delete `.claude/worktrees` and `build/` if unneeded; commit or revert the icon changes.
- [ ] Add a GCP budget alert and restrict the Firebase API key.
- [ ] Add one integration test that hits the real Gemini, gated behind an env var.
