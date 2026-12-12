# Agentic Development Workflow

> *"Studio should use agentic AI development."* This describes how Claude Code agents, skills, and rules
> drive the ToneCraft migration. The operational rules live in [`../CLAUDE.md`](../CLAUDE.md); the agents
> and skills live in [`../.claude/`](../.claude/).

## Principles
- **Plan → contract → slice → test.** No capability is "done" without a contract entry and tests
  (see MIGRATION_PLAN Definition of Done).
- **Architecture is enforced, not suggested.** The `architecture-guardian` agent reviews every change
  against the Dependency Rule; domain layers stay pure.
- **One capability per vertical slice.** Agents port a capability through all layers, not a layer at a time.
- **Tests are written by the same slice**, not bolted on later.

## Agents (`.claude/agents/`)
| Agent | Role |
|---|---|
| `flutter-feature-builder` | Builds a Flutter feature slice (data/domain/presentation) with Riverpod + tests. |
| `functions-backend-builder` | Builds a Python Cloud Function capability (domain → use case → adapter → handler) + tests. |
| `ai-adapter-engineer` | Implements/maintains AI provider adapters behind the ports; keeps `models.py` catalog current. |
| `architecture-guardian` | Reviews diffs for Clean Architecture / Dependency‑Rule violations and port leaks. |
| `security-rules-auditor` | Maintains `firestore.rules` and the Dirty‑Dozen rules tests. |
| `migration-porter` | Reads a legacy TS endpoint and produces the contract + port + slice plan for it. |

## Skills (`.claude/skills/`)
| Skill | What it scaffolds |
|---|---|
| `new-flutter-feature` | A feature folder with clean layers, a Riverpod notifier, a repo port + impl, and test stubs. |
| `new-ai-adapter` | A provider adapter implementing a port, catalog entry, and a contract test. |
| `port-legacy-endpoint` | Turns a `legacy/web-ts` endpoint into a contract + Function handler + Flutter call. |

## Loop
1. Pick the next capability from `MIGRATION_PLAN.md`.
2. `migration-porter` → contract in `API_CONTRACT.md`.
3. `functions-backend-builder` + `ai-adapter-engineer` → server slice + adapter + tests.
4. `flutter-feature-builder` → client slice + tests.
5. `architecture-guardian` + `security-rules-auditor` → review; fix; emulator/integration test.
6. Mark the capability done; legacy endpoint superseded.
