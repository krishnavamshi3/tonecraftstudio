import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/design_system/asset_editor/asset_editor_view.dart';
import 'package:tonecraft_app/design_system/asset_editor/image_model_choice.dart';
import 'package:tonecraft_app/features/location_vault/presentation/location_providers.dart';

final _now = DateTime(2026);

Character _char(String id, String name) => Character(
  id: id,
  ownerId: 'u',
  name: name,
  source: CharacterSource.uploaded,
  styleDna: '',
  lipSyncStyle: '',
  accentColor: '#000',
  images: const [],
  usedInProjects: 0,
  createdAt: _now,
  updatedAt: _now,
);

Location _loc(String id, String name, {String? projectId}) => Location(
  id: id,
  ownerId: 'u',
  name: name,
  tag: Tag.make(name),
  description: '',
  referenceImages: const [],
  createdAt: _now,
  updatedAt: _now,
  projectId: projectId,
);

void main() {
  group('tagConflict', () {
    final chars = [_char('c1', 'Mimi')];
    final locs = [_loc('l1', 'Living Room')];

    test('rejects malformed tags', () {
      expect(
        tagConflict(tag: 'Mimi', characters: chars, locations: locs),
        isNotNull,
      );
    });

    test('is unique across characters AND locations, case-insensitively', () {
      expect(
        tagConflict(tag: '@mimi', characters: chars, locations: locs),
        contains('already used'),
      );
      expect(
        tagConflict(tag: '@LIVINGROOM', characters: chars, locations: locs),
        contains('already used'),
      );
    });

    test('allows a free tag and the entity\'s own tag', () {
      expect(
        tagConflict(tag: '@Lawn', characters: chars, locations: locs),
        isNull,
      );
      expect(
        tagConflict(
          tag: '@Mimi',
          characters: chars,
          locations: locs,
          exceptId: 'c1',
        ),
        isNull,
      );
    });
  });

  group('unresolvedTagFailure', () {
    final chars = AsyncValue.data([_char('c1', 'Mimi')]);
    final locs = AsyncValue.data([_loc('l1', 'Lawn', projectId: 'p')]);

    test('names every unknown tag', () {
      final f = unresolvedTagFailure(
        ['@Mimi runs on @Lawn past @Teddy and @Bob'],
        characters: chars,
        locations: locs,
      );
      expect(f?.code, 'unknown_tag');
      expect(f?.message, contains('@Teddy'));
      expect(f?.message, contains('@Bob'));
      expect(f?.message, isNot(contains('@Mimi')));
    });

    test('passes when everything resolves, and while libraries load', () {
      expect(
        unresolvedTagFailure(
          ['@mimi on @lawn'],
          characters: chars,
          locations: locs,
        ),
        isNull,
      );
      expect(
        unresolvedTagFailure(
          ['@Ghost'],
          characters: const AsyncValue.loading(),
          locations: locs,
        ),
        isNull,
      );
    });
  });

  testWidgets('AssetEditorView shows the tag, scope and Apply change', (
    tester,
  ) async {
    final name = TextEditingController(text: 'Mimi');
    final info = TextEditingController(text: 'toddler');
    final change = TextEditingController();
    var generated = 0;
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AssetEditorView(
            kindLabel: 'Character',
            name: name,
            info: info,
            changePrompt: change,
            tag: '@Mimi',
            tagError: null,
            imageUrl: null,
            history: const [],
            model: ImageModelChoice.flashLite,
            onModelChanged: (_) {},
            onGenerate: () => generated++,
            onUpload: () {},
            onSelectVersion: (_) {},
            projectId: null,
            projects: const [ScopeProject('p1', 'Twinkle')],
            onScopeChanged: (_) {},
            scopeLocked: false,
            busy: false,
          ),
        ),
      ),
    );
    expect(find.text('Use @Mimi in scripts and prompts'), findsOneWidget);
    expect(find.text('Global — every project'), findsOneWidget);
    expect(find.text('Generate'), findsOneWidget);
    await tester.tap(find.text('Generate'));
    expect(generated, 1);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  });
}
