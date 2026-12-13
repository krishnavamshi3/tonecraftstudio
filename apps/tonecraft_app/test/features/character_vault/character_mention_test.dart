import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_mention.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';
import 'package:tonecraft_app/features/location_vault/presentation/location_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/story_steps.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../support/fakes.dart';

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

final _places = [
  _place('l1', 'Kitchen'),
  _place('l2', 'Shed', projectId: 'proj'),
  _place('l3', 'Elsewhere room', projectId: 'elsewhere'),
];

final _chars = [
  _char('a', 'Mimi'),
  _char('b', 'Milo'),
  _char('p', 'Mine', projectId: 'proj'),
  _char('o', 'Other', projectId: 'elsewhere'),
];

Future<TextEditingController> _pump(WidgetTester tester) async {
  // Tall enough that the picker shows characters and places without scrolling.
  tester.view.physicalSize = const Size(900, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final c = TextEditingController();
  addTearDown(c.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        charactersStreamProvider.overrideWith((ref) => Stream.value(_chars)),
        locationsStreamProvider.overrideWith((ref) => Stream.value(_places)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: CharacterMention(
            controller: c,
            projectId: 'proj',
            child: TextField(controller: c),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return c;
}

void main() {
  testWidgets('@ at the start of a word opens the picker and inserts tags', (
    tester,
  ) async {
    final c = await _pump(tester);
    await tester.enterText(find.byType(TextField), 'Today ');
    await tester.enterText(find.byType(TextField), 'Today @');
    await tester.pumpAndSettle();
    expect(find.text('Mention a character or place'), findsOneWidget);
    // Global + this project's own are offered; other projects' are not.
    expect(find.text('Mimi'), findsOneWidget);
    expect(find.text('Mine'), findsOneWidget);
    expect(find.text('Other'), findsNothing);
    // Places are offered in the same list: global + this project's only.
    expect(find.text('Kitchen'), findsOneWidget);
    expect(find.text('Shed'), findsOneWidget);
    expect(find.text('Elsewhere room'), findsNothing);
    expect(c.text, 'Today '); // the raw '@' is gone

    await tester.tap(find.text('Mimi'));
    await tester.tap(find.text('Milo'));
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(c.text, 'Today @Mimi @Milo ');
    expect(c.selection.baseOffset, c.text.length);
  });

  testWidgets('a place can be mentioned together with a character', (
    tester,
  ) async {
    final c = await _pump(tester);
    await tester.enterText(find.byType(TextField), '@');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mimi'));
    await tester.tap(find.text('Kitchen'));
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(c.text, '@Mimi @Kitchen ');
  });

  testWidgets('cancelling leaves the text without the @', (tester) async {
    final c = await _pump(tester);
    await tester.enterText(find.byType(TextField), '@');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(c.text, '');
  });

  testWidgets('an @ inside a word (e-mail) does not open the picker', (
    tester,
  ) async {
    final c = await _pump(tester);
    await tester.enterText(find.byType(TextField), 'me');
    await tester.enterText(find.byType(TextField), 'me@');
    await tester.pumpAndSettle();
    expect(find.text('Mention a character or place'), findsNothing);
    expect(c.text, 'me@');
  });

  testWidgets('works in the story script step (thoughts box)', (tester) async {
    final project = Project(
      id: 'proj',
      ownerId: 'u',
      title: 'T',
      concept: '',
      visualStyle: 's',
      targetAge: 'a',
      castCharacterIds: const ['a'],
      deliverables: const Deliverables(),
      approvedForGeneration: false,
      sceneCount: 0,
      projectType: ProjectType.shortStory,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          projectRepositoryProvider.overrideWithValue(FakeProjectRepository()),
          charactersStreamProvider.overrideWith((ref) => Stream.value(_chars)),
          locationsStreamProvider.overrideWith((ref) => Stream.value(_places)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StoryScriptStep(project: project, busy: false),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final notes = find.widgetWithText(
      TextField,
      'Your thoughts on the script (optional)',
    );
    await tester.enterText(notes, '@');
    await tester.pumpAndSettle();
    expect(find.text('Mention a character or place'), findsOneWidget);
    await tester.tap(find.text('Milo'));
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(notes).controller!.text, '@Milo ');
  });
}
