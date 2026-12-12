import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';

import '../../support/fakes.dart';

Project _project({String concept = ''}) => Project(
  id: 'proj_abc123',
  ownerId: 'uid-1',
  title: 'Twinkle',
  concept: concept,
  visualStyle: '3D Stop-Motion Felt Storybook',
  targetAge: 'Toddlers 2–5 yrs',
  castCharacterIds: const [],
  deliverables: const Deliverables(),
  approvedForGeneration: false,
  sceneCount: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  test('newProjectId matches the firestore.rules id pattern', () {
    final id = newProjectId();
    expect(id, startsWith('proj_'));
    expect(RegExp(r'^[a-zA-Z0-9_\-]+$').hasMatch(id), isTrue);
  });

  test(
    'create persists a project with studio defaults for the owner',
    () async {
      final repo = FakeProjectRepository();
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(tUser)),
          projectRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);

      final result = await container
          .read(projectStudioControllerProvider.notifier)
          .create(title: 'Twinkle Twinkle', entryMethod: EntryMethod.fromSong);

      expect(result.isOk, isTrue);
      expect(repo.created, hasLength(1));
      final p = repo.created.single;
      expect(p.ownerId, 'uid-1');
      expect(p.title, 'Twinkle Twinkle');
      expect(p.visualStyle, '3D Stop-Motion Felt Storybook');
      expect(p.approvedForGeneration, isFalse);
      expect(p.sceneCount, 0);
      expect(p.id, startsWith('proj_'));
      expect(p.entryMethod, EntryMethod.fromSong);
    },
  );

  test('blank title falls back to a default title', () async {
    final repo = FakeProjectRepository();
    final container = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(tUser)),
        projectRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    await container
        .read(projectStudioControllerProvider.notifier)
        .create(title: '   ');

    expect(repo.created.single.title, 'Untitled Nursery Rhyme');
  });

  test('create without a signed-in user fails and writes nothing', () async {
    final repo = FakeProjectRepository();
    final container = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(null)),
        projectRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .create(title: 'X');

    expect(result.isErr, isTrue);
    expect(repo.created, isEmpty);
  });

  test(
    'generateScript persists the draft onto the project scriptText',
    () async {
      final repo = FakeProjectRepository();
      final scriptGen = FakeScriptGenerationRepository();
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(tUser)),
          projectRepositoryProvider.overrideWithValue(repo),
          scriptGenerationRepositoryProvider.overrideWithValue(scriptGen),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);

      final project = _project(concept: 'A sleepy star');

      final result = await container
          .read(projectStudioControllerProvider.notifier)
          .generateScript(project: project, docType: 'lyric');

      expect(result.isOk, isTrue);
      expect(scriptGen.docTypes, ['lyric']);
      expect(scriptGen.lastProjectId, 'proj_abc123');
      expect(repo.updated.single.scriptText, contains('Twinkle'));
    },
  );

  test(
    'generateScript surfaces a generator failure and writes nothing',
    () async {
      final repo = FakeProjectRepository();
      final scriptGen = FakeScriptGenerationRepository(
        result: const Result.err(ServerFailure('boom')),
      );
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(tUser)),
          projectRepositoryProvider.overrideWithValue(repo),
          scriptGenerationRepositoryProvider.overrideWithValue(scriptGen),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);

      final project = _project();

      final result = await container
          .read(projectStudioControllerProvider.notifier)
          .generateScript(project: project, docType: 'storyscript');

      expect(result.isErr, isTrue);
      expect(repo.updated, isEmpty);
    },
  );

  test(
    'save persists edited project fields (title, concept, budget)',
    () async {
      final repo = FakeProjectRepository();
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(tUser)),
          projectRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);

      final edited = _project().copyWith(
        title: 'Twinkle, Revised',
        concept: 'A sleepier star',
        creditBudget: 150,
      );
      final result = await container
          .read(projectStudioControllerProvider.notifier)
          .save(edited);

      expect(result.isOk, isTrue);
      final saved = repo.updated.single;
      expect(saved.id, 'proj_abc123'); // id preserved
      expect(saved.title, 'Twinkle, Revised');
      expect(saved.concept, 'A sleepier star');
      expect(saved.creditBudget, 150);
    },
  );
}
