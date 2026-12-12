---
name: new-flutter-feature
description: Scaffold a new Flutter feature slice with clean-architecture layers (data/domain/presentation), a Riverpod notifier, a repository port + implementation, routing, and test stubs. Use when starting a client feature for ToneCraft.
---

# Scaffold a Flutter feature (clean architecture)

Given a feature name `<f>` (snake_case), create under `apps/tonecraft_app/lib/features/<f>/`:

```
domain/
  entities/<f>.dart                 # freezed immutable entity (pure)
  repositories/<f>_repository.dart  # abstract PORT (interface)
  usecases/<verb>_<f>.dart          # one class, call()/execute(), depends on the port
data/
  dtos/<f>_dto.dart                 # json_serializable; toDomain()/fromDomain()
  repositories/<f>_repository_impl.dart  # implements the port via the dio ApiClient
presentation/
  providers/<f>_providers.dart      # @riverpod notifier exposing AsyncValue<...>
  pages/<f>_page.dart               # responsive (compact/medium/expanded) via design_system
  widgets/                          # feature widgets
```

Then:
1. Bind the repository impl to the port in a Riverpod provider (composition root). Use cases get the port.
2. Add a `go_router` route (with auth guard if the feature is gated).
3. Add tests under `apps/tonecraft_app/test/features/<f>/`: use‑case unit tests with a fake repository, and
   a widget test for the page.

## Rules
- Domain is pure (no flutter/dio/firebase imports). Presentation never imports `data/` directly.
- Riverpod only; freezed models; `Either<Failure, T>` across layers.
- Responsive; design‑system tokens; no hard‑coded phone pixels.
- Run `dart run build_runner build`, `melos run analyze`, `melos run test`.
Reference the matching legacy UI in `legacy/web-ts/src/components/` for behavior only — do not copy code.
