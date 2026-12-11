import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';

import '../../support/fakes.dart';

void main() {
  test('newProjectId matches the firestore.rules id pattern', () {
    final id = newProjectId();
    expect(id, startsWith('proj_'));
    expect(RegExp(r'^[a-zA-Z0-9_\-]+$').hasMatch(id), isTrue);
  });

  test('create persists a project with studio defaults for the owner', () async {
    final repo = FakeProjectRepository();
    final container = ProviderContainer(overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(tUser)),
      projectRepositoryProvider.overrideWithValue(repo),
    ]);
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
  });

  test('blank title falls back to a default title', () async {
    final repo = FakeProjectRepository();
    final container = ProviderContainer(overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(tUser)),
      projectRepositoryProvider.overrideWithValue(repo),
    ]);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    await container
        .read(projectStudioControllerProvider.notifier)
        .create(title: '   ');

    expect(repo.created.single.title, 'Untitled Nursery Rhyme');
  });

  test('create without a signed-in user fails and writes nothing', () async {
    final repo = FakeProjectRepository();
    final container = ProviderContainer(overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(null)),
      projectRepositoryProvider.overrideWithValue(repo),
    ]);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .create(title: 'X');

    expect(result.isErr, isTrue);
    expect(repo.created, isEmpty);
  });
}
