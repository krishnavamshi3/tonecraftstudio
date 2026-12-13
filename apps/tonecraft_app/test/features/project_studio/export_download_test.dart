import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';
import 'package:tonecraft_app/features/project_studio/data/clip_downloader.dart';
import 'package:tonecraft_app/features/project_studio/presentation/export_clips.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_detail_page.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_steps.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../support/fakes.dart';

Scene _scene(int i, {String? c16, String? c9}) => Scene(
  id: 'scene_$i',
  projectId: 'p1',
  ownerId: 'u1',
  index: i,
  title: 'S$i',
  startSec: 0,
  endSec: 8,
  durationSec: 8,
  lyrics: '',
  sectionType: 'Verse',
  characterIds: const [],
  lipSyncIntensity: 'speaking',
  visualPrompt: 'v',
  cameraMotion: 'c',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: false,
  clip16x9Url: c16,
  clip9x16Url: c9,
);

Project _project() => Project(
  id: 'p1',
  ownerId: 'u1',
  title: 'The Sleepy Moon!',
  concept: '',
  visualStyle: 's',
  targetAge: 'a',
  castCharacterIds: const [],
  deliverables: const Deliverables(),
  approvedForGeneration: false,
  sceneCount: 3,
  projectType: ProjectType.shortStory,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

class _FakeDownloader implements ClipDownloader {
  final List<List<ClipFile>> calls = [];
  @override
  Future<Result<void>> save(List<ClipFile> files) async {
    calls.add(files);
    return const Result.ok(null);
  }
}

void main() {
  test('readyClipFiles lists only generated clips, in order, safely named', () {
    final files = readyClipFiles([
      _scene(2, c16: 'https://x/2.mp4'),
      _scene(1, c16: 'https://x/1a.mp4', c9: 'https://x/1b.mp4'),
      _scene(3), // nothing generated yet
    ], 'The Sleepy Moon!');
    expect(files.map((f) => f.filename), [
      'the_sleepy_moon_scene01_16x9.mp4',
      'the_sleepy_moon_scene01_9x16.mp4',
      'the_sleepy_moon_scene02_16x9.mp4',
    ]);
    expect(files.first.label, 'Scene 1 · 16:9');
    expect(readyClipFiles(const [], '???').isEmpty, isTrue);
  });

  test('export is never locked, even on a brand-new project', () {
    final prog = ProjectProgress(_project().copyWith(sceneCount: 0));
    expect(prog.current, ProjectStep.cast);
    expect(prog.isEnabled(ProjectStep.export), isTrue);
    expect(prog.isEnabled(ProjectStep.scenes), isFalse);
    // Artifacts and music need scenes to work from.
    expect(prog.isEnabled(ProjectStep.artifacts), isFalse);
    expect(prog.isEnabled(ProjectStep.music), isFalse);
  });

  Future<_FakeDownloader> pump(
    WidgetTester tester,
    List<Scene> scenes, {
    String slug = 'export',
  }) async {
    final dl = _FakeDownloader();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          projectProvider('p1').overrideWith((ref) async => _project()),
          scenesStreamProvider(
            'p1',
          ).overrideWith((ref) => Stream.value(scenes)),
          charactersStreamProvider.overrideWith(
            (ref) => Stream.value(const []),
          ),
          clipDownloaderProvider.overrideWithValue(dl),
          textFileSaverProvider.overrideWithValue(FakeTextFileSaver()),
          voiceoversStreamProvider(
            'p1',
          ).overrideWith((ref) => Stream.value(const {})),
          musicStreamProvider('p1').overrideWith((ref) => Stream.value(null)),
        ],
        child: MaterialApp(
          home: ProjectStepPage(projectId: 'p1', slug: slug),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return dl;
  }

  testWidgets('download all hands every ready clip to the downloader', (
    tester,
  ) async {
    final dl = await pump(tester, [
      _scene(1, c16: 'https://x/1.mp4'),
      _scene(2, c16: 'https://x/2.mp4', c9: 'https://x/2b.mp4'),
    ]);
    await tester.tap(find.text('Download all (3)'));
    await tester.pump();
    expect(dl.calls.single.length, 3);

    await tester.tap(find.byTooltip('Download Scene 2 · 9:16'));
    await tester.pump();
    expect(dl.calls.last.single.filename, 'the_sleepy_moon_scene02_9x16.mp4');
  });

  testWidgets('with no clips: nothing to download, and nothing is stitched', (
    tester,
  ) async {
    await pump(tester, [_scene(1)]);
    expect(find.textContaining('No generated clips yet'), findsOneWidget);
    expect(find.textContaining('Download all'), findsNothing);
    // Joining video and audio is left to the creator's own editor.
    expect(find.textContaining('Stitch'), findsNothing);
    expect(find.textContaining('Export 16:9'), findsNothing);
  });

  testWidgets('an artifact card offers a download only once its clip exists', (
    tester,
  ) async {
    final dl = await pump(tester, [
      _scene(1, c16: 'https://x/1.mp4', c9: 'https://x/1b.mp4'),
      _scene(2), // no clip yet
    ], slug: 'artifacts');
    expect(find.byTooltip('Download scene 1 clip'), findsOneWidget);
    expect(find.byTooltip('Download scene 2 clip'), findsNothing);

    await tester.tap(find.byTooltip('Download scene 1 clip'));
    await tester.pump();
    expect(dl.calls.single.map((f) => f.filename), [
      'the_sleepy_moon_scene01_16x9.mp4',
      'the_sleepy_moon_scene01_9x16.mp4',
    ]);
  });
}
