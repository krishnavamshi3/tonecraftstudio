import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/project_studio/data/scene_dto.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_detail_page.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../support/fakes.dart';

Scene _scene({
  String id = 'scene_1',
  int index = 0,
  String? draft,
  String? finalFrame,
  String? clip,
}) => Scene(
  id: id,
  projectId: 'proj_abc123',
  ownerId: 'uid-1',
  index: index,
  title: 'Scene ${index + 1}',
  startSec: 0,
  endSec: 8,
  durationSec: 8,
  lyrics: 'la',
  sectionType: 'Verse',
  characterIds: const [],
  lipSyncIntensity: 'action_response',
  visualPrompt: 'A cozy scene.',
  cameraMotion: 'push in',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: false,
  draftFrameUrl: draft,
  finalFrameUrl: finalFrame,
  clip9x16Url: clip,
);

const _mediaKeys = {
  'draftFrameUrl',
  'draftFrameStatus',
  'finalFrameUrl',
  'finalFrameStatus',
  'finalFrameSize',
  'repromptHistoryCount',
  'clip16x9Url',
  'clip9x16Url',
  'videoInteractionId16x9',
  'videoInteractionId9x16',
  'status16x9',
  'status9x16',
};

void main() {
  group('SceneDto.toUpdateMap', () {
    test('never writes generated media by default', () {
      final map = SceneDto.toUpdateMap(
        _scene(finalFrame: 'https://x/f.jpg', clip: 'https://x/c.mp4'),
      );
      expect(map.keys.toSet().intersection(_mediaKeys), isEmpty);
      expect(map.containsKey('title'), isTrue); // edits still go through
    });

    test('writes media only when a deliberate action asks for it', () {
      final map = SceneDto.toUpdateMap(
        _scene(finalFrame: 'https://x/f.jpg'),
        includeMedia: true,
      );
      expect(map.keys.toSet().containsAll(_mediaKeys), isTrue);
      expect(map['finalFrameUrl'], 'https://x/f.jpg');
    });
  });

  group('controller writes', () {
    Future<(ProviderContainer, FakeSceneRepository)> setup() async {
      final scenes = FakeSceneRepository();
      final c = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(tUser)),
          sceneRepositoryProvider.overrideWithValue(scenes),
        ],
      );
      addTearDown(c.dispose);
      await c.read(authStateProvider.future);
      return (c, scenes);
    }

    test('an ordinary edit (approval) does not touch media', () async {
      final (c, scenes) = await setup();
      await c
          .read(projectStudioControllerProvider.notifier)
          .toggleSceneApproval(_scene(finalFrame: 'https://x/f.jpg'));
      expect(scenes.updatedIncludeMedia, [false]);
    });

    test('an explicit user delete does write media (clears it)', () async {
      final (c, scenes) = await setup();
      final res = await c
          .read(projectStudioControllerProvider.notifier)
          .clearSceneContent(
            _scene(finalFrame: 'https://x/f.jpg'),
            frames: true,
          );
      expect(res.isOk, isTrue);
      expect(scenes.updatedIncludeMedia, [true]);
      expect(scenes.updated.single.finalFrameUrl, isNull);
    });
  });

  group('generatedWorkIn', () {
    test('counts frames and clips that a rebuild would delete', () {
      final w = generatedWorkIn([
        _scene(draft: 'd', finalFrame: 'f', clip: 'c'),
        _scene(id: 'scene_2', index: 1, finalFrame: 'f'),
        _scene(id: 'scene_3', index: 2),
      ]);
      expect((w.frames, w.clips), (3, 1));
    });

    test('counts voice-overs too, so the warning names them', () {
      final w = generatedWorkIn([_scene()], voiceovers: 3);
      expect((w.frames, w.clips, w.voiceovers), (0, 0, 3));
    });

    test('is empty for a fresh timeline (no confirmation needed)', () {
      final w = generatedWorkIn([_scene(), _scene(id: 'scene_2', index: 1)]);
      expect((w.frames, w.clips), (0, 0));
    });
  });
}
