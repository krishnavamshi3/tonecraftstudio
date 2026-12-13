import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/cast_section.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../support/fakes.dart';

Character _char(String id, String name, {String? projectId}) => Character(
  id: id,
  ownerId: 'uid-1',
  projectId: projectId,
  name: name,
  source: CharacterSource.uploaded,
  styleDna: 'x',
  lipSyncStyle: '',
  accentColor: '#2563EB',
  images: const [],
  usedInProjects: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Project _project({
  List<String> cast = const [],
  Map<String, CastRole> roles = const {},
}) => Project(
  id: 'proj_1',
  ownerId: 'uid-1',
  title: 'T',
  concept: '',
  visualStyle: 's',
  targetAge: '',
  castCharacterIds: cast,
  castRoles: roles,
  deliverables: const Deliverables(),
  approvedForGeneration: false,
  sceneCount: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

final _chars = FakeCharacterRepository();

Future<FakeProjectRepository> _pump(
  WidgetTester tester,
  Project project, {
  List<Character>? characters,
}) async {
  final repo = FakeProjectRepository();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        projectRepositoryProvider.overrideWithValue(repo),
        characterRepositoryProvider.overrideWithValue(_chars),
        charactersStreamProvider.overrideWith(
          (ref) => Stream.value(
            characters ?? [_char('a', 'Luna'), _char('b', 'Milo')],
          ),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: CastSection(project: project)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('adds a vault character to the cast', (tester) async {
    final repo = await _pump(tester, _project());
    await tester.tap(find.text('Add character'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add from Global Characters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Luna'));
    await tester.pumpAndSettle();
    expect(repo.updated.single.castCharacterIds, ['a']);
  });

  testWidgets('assigns a per-project role', (tester) async {
    final repo = await _pump(tester, _project(cast: const ['a']));
    await tester.tap(find.text('No role').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lead Singer').last);
    await tester.pumpAndSettle();
    expect(repo.updated.single.castRoles, {'a': CastRole.leadSinger});
  });

  testWidgets('removing asks for confirmation and drops the role', (
    tester,
  ) async {
    final repo = await _pump(
      tester,
      _project(cast: const ['a'], roles: const {'a': CastRole.leadSinger}),
    );
    await tester.tap(find.byTooltip('Remove from cast'));
    await tester.pumpAndSettle();
    // Cancel: nothing saved.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repo.updated, isEmpty);

    await tester.tap(find.byTooltip('Remove from cast'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    final saved = repo.updated.single;
    expect(saved.castCharacterIds, isEmpty);
    expect(saved.castRoles, isEmpty);
  });

  testWidgets('the global picker hides other projects\' characters', (
    tester,
  ) async {
    await _pump(
      tester,
      _project(),
      characters: [
        _char('a', 'Luna'),
        _char('p', 'Only Here', projectId: 'other_proj'),
      ],
    );
    await tester.tap(find.text('Add character'));
    await tester.pumpAndSettle();
    expect(find.text('New character for this project'), findsOneWidget);
    expect(find.text('1 available'), findsOneWidget);
    await tester.tap(find.text('Add from Global Characters'));
    await tester.pumpAndSettle();
    expect(find.text('Luna'), findsOneWidget);
    expect(find.text('Only Here'), findsNothing);
  });

  testWidgets('"Save to global" promotes a project-only character', (
    tester,
  ) async {
    _chars.updated.clear();
    await _pump(
      tester,
      _project(cast: const ['p']),
      characters: [_char('p', 'Mina', projectId: 'proj_1')],
    );
    expect(find.text('This project only'), findsOneWidget);
    await tester.tap(find.byTooltip('Save to global'));
    await tester.pumpAndSettle();
    expect(_chars.updated.single.id, 'p');
    expect(_chars.updated.single.projectId, isNull);
  });

  testWidgets('removing a project-only character deletes it', (tester) async {
    _chars.deleted.clear();
    final repo = await _pump(
      tester,
      _project(cast: const ['p']),
      characters: [_char('p', 'Mina', projectId: 'proj_1')],
    );
    await tester.tap(find.byTooltip('Delete character'));
    await tester.pumpAndSettle();
    expect(find.textContaining('only exists in this project'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(_chars.deleted, ['p']);
    expect(repo.updated.single.castCharacterIds, isEmpty);
  });
}
