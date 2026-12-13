import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';
import 'package:tonecraft_app/features/project_studio/data/api_cast_suggestion_repository.dart';
import 'package:tonecraft_app/features/project_studio/presentation/cast_section.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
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
  String concept = '',
  List<String> cast = const [],
  Map<String, CastRole> roles = const {},
}) => Project(
  id: 'proj_1',
  ownerId: 'uid-1',
  title: 'T',
  concept: concept,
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
  FakeCastSuggestionRepository? suggester,
}) async {
  final repo = FakeProjectRepository();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        projectRepositoryProvider.overrideWithValue(repo),
        if (suggester != null)
          castSuggestionRepositoryProvider.overrideWithValue(suggester),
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

  testWidgets('project-only characters have no per-project promote action', (
    tester,
  ) async {
    await _pump(
      tester,
      _project(cast: const ['p']),
      characters: [_char('p', 'Mina', projectId: 'proj_1')],
    );
    expect(find.text('This project only'), findsOneWidget);
    // Promotion lives on Global Characters → Move from project.
    expect(find.byTooltip('Save to global'), findsNothing);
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

  group('cast suggestions', () {
    const concept = 'Luna the owl and Milo the fox find the moon';

    testWidgets('needs a concept before it can suggest', (tester) async {
      await _pump(tester, _project());
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Find characters'),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('offers only unused global characters to the matcher', (
      tester,
    ) async {
      final suggester = FakeCastSuggestionRepository();
      await _pump(
        tester,
        _project(concept: concept, cast: const ['a']),
        characters: [
          _char('a', 'Luna'), // already in the cast
          _char('b', 'Milo'),
          _char('p', 'Only Here', projectId: 'other_proj'),
        ],
        suggester: suggester,
      );
      await tester.tap(find.text('Find characters'));
      await tester.pumpAndSettle();
      expect(suggester.lastConcept, concept);
      expect(suggester.lastCandidates.map((c) => c.id), ['b']);
      expect(find.textContaining('No clear characters'), findsOneWidget);
    });

    testWidgets(
      'shows fits + missing characters; Add puts a match in the cast',
      (tester) async {
        final suggester = FakeCastSuggestionRepository(
          result: const Result.ok(
            CastSuggestion(
              matches: [
                CastMatchSuggestion(
                  characterId: 'a',
                  role: CastRole.leadCharacter,
                  reason: 'An owl hero',
                ),
                // The model must not conjure characters the creator doesn't own.
                CastMatchSuggestion(
                  characterId: 'ghost',
                  role: null,
                  reason: '',
                ),
              ],
              newCharacters: [
                NewCharacterSuggestion(
                  name: 'Pip',
                  role: CastRole.sidekick,
                  description: 'A tiny firefly',
                ),
              ],
            ),
          ),
        );
        final repo = await _pump(
          tester,
          _project(concept: concept),
          suggester: suggester,
        );
        await tester.tap(find.text('Find characters'));
        await tester.pumpAndSettle();

        expect(find.text('Fits from your Global Characters'), findsOneWidget);
        expect(find.textContaining('An owl hero'), findsOneWidget);
        expect(find.text('Pip'), findsOneWidget);
        expect(find.text('Create'), findsOneWidget);
        expect(find.text('Add all'), findsNothing); // only one fit

        await tester.tap(find.widgetWithText(OutlinedButton, 'Add'));
        await tester.pumpAndSettle();
        final saved = repo.updated.single;
        expect(saved.castCharacterIds, ['a']);
        expect(saved.castRoles, {'a': CastRole.leadCharacter});
      },
    );

    testWidgets('Add all adds every fit with its role in one save', (
      tester,
    ) async {
      final suggester = FakeCastSuggestionRepository(
        result: const Result.ok(
          CastSuggestion(
            matches: [
              CastMatchSuggestion(
                characterId: 'a',
                role: CastRole.leadCharacter,
                reason: '',
              ),
              CastMatchSuggestion(
                characterId: 'b',
                role: CastRole.sidekick,
                reason: '',
              ),
            ],
            newCharacters: [],
          ),
        ),
      );
      final repo = await _pump(
        tester,
        _project(concept: concept),
        suggester: suggester,
      );
      await tester.tap(find.text('Find characters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add all'));
      await tester.pumpAndSettle();
      final saved = repo.updated.single;
      expect(saved.castCharacterIds, ['a', 'b']);
      expect(saved.castRoles, {
        'a': CastRole.leadCharacter,
        'b': CastRole.sidekick,
      });
    });

    testWidgets('a server error is shown and nothing is added', (tester) async {
      final suggester = FakeCastSuggestionRepository(
        result: const Result.err(ServerFailure('Cast suggestion failed.')),
      );
      final repo = await _pump(
        tester,
        _project(concept: concept),
        suggester: suggester,
      );
      await tester.tap(find.text('Find characters'));
      await tester.pumpAndSettle();
      expect(find.text('Cast suggestion failed.'), findsOneWidget);
      expect(repo.updated, isEmpty);
    });
  });

  test(
    'parseCastSuggestion decodes matches, new characters and unknown roles',
    () {
      final s = parseCastSuggestion({
        'matches': [
          {'characterId': 'a', 'role': 'Lead Character', 'reason': 'fits'},
          {'characterId': '', 'role': 'Sidekick'}, // dropped: no id
        ],
        'newCharacters': [
          {'name': ' Pip ', 'role': 'Mystery', 'description': 'firefly'},
          {'name': '  '}, // dropped: no name
        ],
        'creditsUsed': 1,
      });
      expect(s.matches.single.characterId, 'a');
      expect(s.matches.single.role, CastRole.leadCharacter);
      expect(s.newCharacters.single.name, 'Pip');
      expect(s.newCharacters.single.role, isNull); // unknown role -> none
      expect(s.creditsUsed, 1);
      expect(parseCastSuggestion(const {}).isEmpty, isTrue);
    },
  );

  testWidgets('long-pressing a cast character offers a new outfit version', (
    tester,
  ) async {
    await _pump(tester, _project(cast: const ['a']));
    await tester.longPress(find.text('Luna'));
    await tester.pumpAndSettle();
    expect(find.text('Develop new character from this'), findsOneWidget);
    expect(find.textContaining('new outfit or look'), findsOneWidget);
  });
}
