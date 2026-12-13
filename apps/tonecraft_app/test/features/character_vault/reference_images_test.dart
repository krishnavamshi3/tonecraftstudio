import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/design_system/asset_editor/asset_editor_view.dart';
import 'package:tonecraft_app/design_system/asset_editor/image_model_choice.dart';

Future<void> _pump(
  WidgetTester tester, {
  List<String> refs = const [],
  VoidCallback? onAdd,
  ValueChanged<String>? onRemove,
  bool withFeature = true,
}) async {
  tester.view.physicalSize = const Size(1400, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final name = TextEditingController(text: 'Mimi');
  final info = TextEditingController(text: 'A mouse');
  final change = TextEditingController();
  addTearDown(() {
    name.dispose();
    info.dispose();
    change.dispose();
  });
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
          onGenerate: () {},
          onUpload: () {},
          onSelectVersion: (_) {},
          projectId: null,
          projects: const [],
          onScopeChanged: (_) {},
          scopeLocked: false,
          busy: false,
          referenceUrls: refs,
          onAddReference: withFeature ? (onAdd ?? () {}) : null,
          onRemoveReference: onRemove,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('has both Upload (final image) and Add reference image', (
    tester,
  ) async {
    var added = 0;
    await _pump(tester, onAdd: () => added++);
    expect(
      find.byTooltip('Upload an image (use it as the character image)'),
      findsOneWidget,
    );
    expect(find.text('Add reference image (0/3)'), findsOneWidget);
    await tester.tap(find.text('Add reference image (0/3)'));
    expect(added, 1);
  });

  testWidgets('references show as removable thumbnails with a count', (
    tester,
  ) async {
    final removed = <String>[];
    await _pump(
      tester,
      refs: const ['https://img/a.png', 'https://img/b.png'],
      onRemove: removed.add,
    );
    expect(find.text('Add reference image (2/3)'), findsOneWidget);
    expect(find.textContaining('the AI will resemble'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('remove-ref-https://img/a.png')),
    );
    expect(removed, ['https://img/a.png']);
  });

  testWidgets('the add button is disabled at the 3-image limit', (
    tester,
  ) async {
    var added = 0;
    await _pump(
      tester,
      refs: const ['https://i/1', 'https://i/2', 'https://i/3'],
      onAdd: () => added++,
    );
    await tester.tap(find.text('Add reference image (3/3)'));
    expect(added, 0);
  });

  testWidgets('without the callback the feature is hidden', (tester) async {
    await _pump(tester, withFeature: false);
    expect(find.textContaining('Add reference image'), findsNothing);
  });
}
