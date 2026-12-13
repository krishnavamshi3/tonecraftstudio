import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';
import 'package:tonecraft_app/features/location_vault/presentation/location_providers.dart';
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
  FakeCharacterGenerationRepository? gen,
  List<Location> places = const [],
  FakeLocationRepository? locations,
}) async {
  final repo = FakeProjectRepository();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        projectRepositoryProvider.overrideWithValue(repo),
        if (suggester != null)
          castSuggestionRepositoryProvider.overrideWithValue(suggester),
        if (gen != null)
          characterGenerationRepositoryProvider.overrideWithValue(gen),
        authStateProvider.overrideWith((ref) => Stream.value(tUser)),
        locationRepositoryProvider.overrideWithValue(
          locations ?? FakeLocationRepository(),
        ),
        locationsStreamProvider.overrideWith((ref) => Stream.value(places)),
        characterRepositoryProvider.overrideWithValue(_chars),
        charactersStreamProvider.overrideWith(
          (ref) => Stream.value(
            characters ?? [_char('a', 'Luna'), _char('b', 'Milo')],
          ),
        ),
      ],
      // The app's router watches auth; mirror that so the user id resolves.
      child: Consumer(
        builder: (context, ref, _) {
          ref.watch(authStateProvider);
          return MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: CastSection(project: project)),
            ),
          );
        },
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
              find.widgetWithText(FilledButton, 'Find characters & props'),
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
      await tester.tap(find.text('Find characters & props'));
      await tester.pumpAndSettle();
      expect(suggester.lastConcept, concept);
      expect(suggester.lastCandidates.map((c) => c.id), ['b']);
      expect(
        find.textContaining('No characters, props or places found'),
        findsOneWidget,
      );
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
        await tester.tap(find.text('Find characters & props'));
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
      await tester.tap(find.text('Find characters & props'));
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
      await tester.tap(find.text('Find characters & props'));
      await tester.pumpAndSettle();
      expect(find.text('Cast suggestion failed.'), findsOneWidget);
      expect(repo.updated, isEmpty);
    });
  });

  group('props and consistency', () {
    const concept = 'Luna carries a red toy in a basket';

    CastSuggestion withProp() => const CastSuggestion(
      matches: [],
      newCharacters: [
        NewCharacterSuggestion(
          name: 'Red toy',
          role: null,
          description: 'A small red wooden car',
          kind: SuggestionKind.prop,
        ),
        NewCharacterSuggestion(
          name: 'Pip',
          role: CastRole.sidekick,
          description: 'A tiny firefly',
        ),
      ],
    );

    testWidgets('lists props and characters, each with Create + Generate', (
      tester,
    ) async {
      final suggester = FakeCastSuggestionRepository(
        result: Result.ok(withProp()),
      );
      await _pump(
        tester,
        _project(concept: concept, cast: const ['a']),
        suggester: suggester,
      );
      await tester.tap(find.text('Find characters & props'));
      await tester.pumpAndSettle();
      expect(find.text('Prop'), findsOneWidget);
      expect(find.text('Character'), findsOneWidget);
      expect(find.text('Create'), findsNWidgets(2));
      expect(find.text('Generate'), findsNWidgets(2));
      // The AI is told who is already cast so it never repeats them.
      expect(suggester.lastExistingCast, ['Luna']);
    });

    testWidgets('Generate paints a prop with the prop kind and casts it', (
      tester,
    ) async {
      final gen = FakeCharacterGenerationRepository();
      final suggester = FakeCastSuggestionRepository(
        result: Result.ok(withProp()),
      );
      final repo = await _pump(
        tester,
        _project(concept: concept),
        suggester: suggester,
        gen: gen,
      );
      await tester.tap(find.text('Find characters & props'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Generate').first);
      await tester.pumpAndSettle();

      expect(gen.calls.single.kind, 'prop');
      expect(gen.calls.single.name, 'Red toy');
      expect(gen.calls.single.prompt, 'A small red wooden car');
      final created = _chars.created.last;
      expect(created.name, 'Red toy');
      expect(created.projectId, 'proj_1'); // scoped to this project
      // Added to the cast with no role (props have none).
      expect(repo.updated.last.castCharacterIds, contains(created.id));
      expect(repo.updated.last.castRoles, isEmpty);
    });

    testWidgets('a saved script alone is enough to ask, and is sent along', (
      tester,
    ) async {
      final suggester = FakeCastSuggestionRepository();
      final p = _project().copyWith(
        scriptText: 'Type: lyric\nLuna hugs a basket',
      );
      await _pump(tester, p, suggester: suggester);
      await tester.tap(find.text('Find characters & props'));
      await tester.pumpAndSettle();
      expect(suggester.calls, 1);
      expect(suggester.lastScriptText, contains('basket'));
    });
  });

  group('places', () {
    Location place(String id, String name, {String? projectId}) => Location(
      id: id,
      ownerId: 'uid-1',
      projectId: projectId,
      name: name,
      tag: Tag.make(name),
      description: 'd',
      referenceImages: const [],
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    CastSuggestion withPlaces() => const CastSuggestion(
      matches: [],
      newCharacters: [],
      newPlaces: [
        PlaceSuggestion(name: 'Kitchen', description: 'Yellow walls, big oven'),
        PlaceSuggestion(name: 'Garden', description: 'Green lawn'),
      ],
    );

    testWidgets('sends the place library and hides places already in it', (
      tester,
    ) async {
      final suggester = FakeCastSuggestionRepository(
        result: Result.ok(withPlaces()),
      );
      await _pump(
        tester,
        _project(concept: 'Mimi bakes'),
        suggester: suggester,
        places: [
          place('l1', 'Kitchen'), // global
          place('l2', 'Other project room', projectId: 'other'),
        ],
      );
      await tester.tap(find.text('Find characters & props'));
      await tester.pumpAndSettle();
      // Only global + this project's places are sent to the AI.
      expect(suggester.lastPlaces.map((l) => l.name), ['Kitchen']);
      // Kitchen is already in the library, so only Garden is offered.
      expect(find.text('Garden'), findsOneWidget);
      expect(find.text('Kitchen'), findsNothing);
    });

    testWidgets('Create saves a project place with its tag', (tester) async {
      final locations = FakeLocationRepository();
      final suggester = FakeCastSuggestionRepository(
        result: Result.ok(withPlaces()),
      );
      await _pump(
        tester,
        _project(concept: 'Mimi bakes'),
        suggester: suggester,
        locations: locations,
      );
      await tester.tap(find.text('Find characters & props'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Create').first);
      await tester.pumpAndSettle();

      final saved = locations.created.single;
      expect(saved.name, 'Kitchen');
      expect(saved.tag, '@Kitchen');
      expect(saved.projectId, 'proj_1');
      expect(saved.referenceImages, isEmpty);
    });

    testWidgets('Generate paints the place with the location kind', (
      tester,
    ) async {
      final locations = FakeLocationRepository();
      final gen = FakeCharacterGenerationRepository();
      final suggester = FakeCastSuggestionRepository(
        result: Result.ok(withPlaces()),
      );
      await _pump(
        tester,
        _project(concept: 'Mimi bakes'),
        suggester: suggester,
        locations: locations,
        gen: gen,
      );
      await tester.tap(find.text('Find characters & props'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Generate').first);
      await tester.pumpAndSettle();

      expect(gen.calls.single.kind, 'location');
      expect(gen.calls.single.name, 'Kitchen');
      expect(locations.created.single.referenceImages, [
        'https://img/kitchen.png',
      ]);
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
      expect(s.newCharacters.single.kind, SuggestionKind.character);
      expect(
        parseCastSuggestion({
          'newPlaces': [
            {'name': 'Garden', 'description': 'Green'},
            {'name': ' '},
          ],
        }).newPlaces.map((p) => p.name),
        ['Garden'],
      );
      expect(
        parseCastSuggestion({
          'newCharacters': [
            {'name': 'Basket', 'kind': 'prop', 'role': ''},
          ],
        }).newCharacters.single.isProp,
        isTrue,
      );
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
