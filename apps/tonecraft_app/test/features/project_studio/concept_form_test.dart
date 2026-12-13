import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';
import 'package:tonecraft_app/features/location_vault/presentation/location_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/concept_form.dart';
import 'package:tonecraft_app/features/project_studio/presentation/concept_template.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

Character _char(String id, String name, {String? projectId}) => Character(
  id: id,
  ownerId: 'u',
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

Location _place(String id, String name, {String? projectId}) => Location(
  id: id,
  ownerId: 'u',
  projectId: projectId,
  name: name,
  tag: Tag.make(name),
  description: 'd',
  referenceImages: const [],
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  group('concept template', () {
    test('every project type asks something and shares no empty keys', () {
      for (final t in ProjectType.values) {
        final specs = conceptSpecsFor(t);
        expect(specs, isNotEmpty, reason: t.wire);
        for (final s in specs) {
          expect(kConceptLabels, contains(s.key));
        }
      }
      expect(
        conceptSpecsFor(ProjectType.shortStory).map((s) => s.key),
        containsAll(['premise', 'setting', 'moral']),
      );
      expect(
        conceptSpecsFor(ProjectType.rhymeShort).map((s) => s.key),
        contains('hook'),
      );
    });

    test('compose drops blanks and sections the type does not ask', () {
      const d = ConceptData(
        fields: {'idea': ' Counting stars ', 'premise': 'ignored', 'mood': ''},
        tags: ['@Mimi', '@Milo'],
        newCharacters: ' @Pip , Bella ,, ',
      );
      expect(
        d.compose(ProjectType.rhyme),
        'Characters: @Mimi, @Milo\n'
        'New characters: Pip, Bella\n'
        'Idea: Counting stars',
      );
    });

    test('parse round-trips composed text, incl. multi-line answers', () {
      const d = ConceptData(
        fields: {'premise': 'Line one\nLine two', 'moral': 'Be brave'},
        tags: ['@Luna'],
        newCharacters: 'Pip',
      );
      final text = d.compose(ProjectType.shortStory);
      final back = ConceptData.parse(text);
      expect(back.tags, ['@Luna']);
      expect(back.newCharacters, 'Pip');
      expect(back.fields['premise'], 'Line one\nLine two');
      expect(back.fields['moral'], 'Be brave');
      expect(back.unlabeled, isEmpty);
    });

    test('places compose as tags + plain names and round-trip', () {
      const d = ConceptData(
        fields: {'premise': 'Bake a cake'},
        placeTags: ['@Kitchen'],
        newPlaces: ' Moonlit garden , Treehouse ,, ',
      );
      final text = d.compose(ProjectType.shortStory);
      expect(text, contains('Places: @Kitchen'));
      expect(text, contains('New places: Moonlit garden, Treehouse'));
      final back = ConceptData.parse(text);
      expect(back.placeTags, ['@Kitchen']);
      expect(back.newPlaces, 'Moonlit garden, Treehouse');
      expect(back.fields['premise'], 'Bake a cake');
      expect(back.unlabeled, isEmpty);
    });

    test('an old free-form concept is preserved, not lost', () {
      final back = ConceptData.parse('A shy owl finds a friend.\nSecond line');
      expect(back.unlabeled, 'A shy owl finds a friend.\nSecond line');
      final ctl = ConceptFormController('A shy owl finds a friend.');
      // Lands in the first question of whatever type the project is.
      expect(
        ctl.compose(ProjectType.shortStory),
        'Overview: A shy owl finds a friend.',
      );
      ctl.dispose();
    });
  });

  group('ConceptForm', () {
    Future<ConceptFormController> pump(
      WidgetTester tester, {
      ProjectType type = ProjectType.shortStory,
      String initial = '',
    }) async {
      tester.view.physicalSize = const Size(1000, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ctl = ConceptFormController(initial);
      addTearDown(ctl.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            locationsStreamProvider.overrideWith(
              (ref) => Stream.value([
                _place('l1', 'Kitchen'),
                _place('l2', 'Garden'),
                _place('l3', 'Secret room', projectId: 'proj'),
              ]),
            ),
            charactersStreamProvider.overrideWith(
              (ref) => Stream.value([
                _char('a', 'Mimi'),
                _char('b', 'Milo'),
                _char('p', 'Hidden', projectId: 'proj'),
              ]),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ConceptForm(controller: ctl, type: type),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return ctl;
    }

    testWidgets('every type asks for a ~200-word overview first', (
      tester,
    ) async {
      for (final t in ProjectType.values) {
        final first = conceptSpecsFor(t).first;
        expect(first.key, 'overview', reason: t.wire);
        expect(first.targetWords, 200);
      }
      await pump(tester);
      expect(find.text('Story overview (about 200 words)'), findsOneWidget);
      expect(find.text('Aim for about 200 words'), findsOneWidget);
    });

    testWidgets('song types say song, with a live word counter', (
      tester,
    ) async {
      final ctl = await pump(tester, type: ProjectType.song);
      expect(find.text('Song overview (about 200 words)'), findsOneWidget);
      ctl.field('overview').text = List.filled(120, 'word').join(' ');
      await tester.pump();
      expect(find.text('120 / about 200 words'), findsOneWidget);
      ctl.field('overview').text = List.filled(320, 'word').join(' ');
      await tester.pump();
      expect(find.textContaining('a bit long'), findsOneWidget);
      // A nudge only: the text is still saved as the Overview line.
      expect(ctl.compose(ProjectType.song), startsWith('Overview: word'));
    });

    testWidgets('shows the questions for the project type', (tester) async {
      await pump(tester);
      expect(find.text('Premise — what happens?'), findsOneWidget);
      expect(find.text('Setting'), findsOneWidget);
      expect(find.text('Mood & music style'), findsNothing);
    });

    testWidgets('typing @ opens the character picker; picks become tags', (
      tester,
    ) async {
      final ctl = await pump(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'New characters (comma separated)'),
        '@',
      );
      await tester.pumpAndSettle();
      expect(find.text('Choose characters'), findsOneWidget);
      // Only global characters are offered.
      expect(find.text('Mimi'), findsOneWidget);
      expect(find.text('Hidden'), findsNothing);
      // The raw '@' never stays in the text.
      expect(ctl.newCharacters.text, '');

      await tester.tap(find.text('Mimi'));
      await tester.tap(find.text('Milo'));
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(ctl.tags, ['@Mimi', '@Milo']);
      expect(ctl.pickedIds, ['a', 'b']);
      expect(find.widgetWithText(InputChip, '@Mimi'), findsOneWidget);

      // New characters typed as plain comma-separated names.
      await tester.enterText(
        find.widgetWithText(TextField, 'New characters (comma separated)'),
        'Pip, Bella',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Premise — what happens?'),
        'They bake a cake',
      );
      expect(
        ctl.compose(ProjectType.shortStory),
        'Characters: @Mimi, @Milo\nNew characters: Pip, Bella\n'
        'Premise: They bake a cake',
      );

      // A chip can be removed again.
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(InputChip, '@Mimi'),
          matching: find.byTooltip('Delete'),
        ),
      );
      await tester.pump();
      expect(ctl.tags, ['@Milo']);
    });

    testWidgets('Add place opens a global-places picker; picks become tags', (
      tester,
    ) async {
      final ctl = await pump(tester);
      await tester.tap(find.widgetWithText(ActionChip, 'Add place'));
      await tester.pumpAndSettle();
      expect(find.text('Choose places'), findsOneWidget);
      // Only global places are offered.
      expect(find.text('Secret room'), findsNothing);
      await tester.tap(find.text('Kitchen'));
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(ctl.placeTags, ['@Kitchen']);
      expect(find.widgetWithText(InputChip, '@Kitchen'), findsOneWidget);
      expect(ctl.compose(ProjectType.shortStory), contains('Places: @Kitchen'));
    });

    testWidgets('typing @ in New places opens the place picker', (
      tester,
    ) async {
      final ctl = await pump(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'New places (comma separated)'),
        '@',
      );
      await tester.pumpAndSettle();
      expect(find.text('Choose places'), findsOneWidget);
      await tester.tap(find.text('Garden'));
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(ctl.placeTags, ['@Garden']);
      expect(ctl.newPlaces.text, isEmpty); // the typed @ is removed
    });

    testWidgets('editing an existing structured concept refills the boxes', (
      tester,
    ) async {
      final ctl = await pump(
        tester,
        initial:
            'Characters: @Mimi\nPlaces: @Kitchen\nPremise: Bake a cake\nMoral: Share',
      );
      expect(ctl.tags, ['@Mimi']);
      expect(ctl.placeTags, ['@Kitchen']);
      expect(find.widgetWithText(InputChip, '@Mimi'), findsOneWidget);
      expect(find.text('Bake a cake'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
    });
  });
}
