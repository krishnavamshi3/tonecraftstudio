import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

Scene _scene({
  String id = 'scene_1',
  int index = 0,
  int durationSec = 8,
  bool includeInShort = false,
  bool extendPreviousScene = false,
  String? finalFrameUrl,
  String? reuseSourceSceneId,
}) => Scene(
  id: id,
  projectId: 'proj_abc123',
  ownerId: 'uid-1',
  index: index,
  title: 'Scene ${index + 1}',
  startSec: index * durationSec,
  endSec: index * durationSec + durationSec,
  durationSec: durationSec,
  lyrics: 'la',
  sectionType: 'Verse',
  characterIds: const [],
  lipSyncIntensity: 'full_singing',
  visualPrompt: 'A cozy scene.',
  cameraMotion: 'push in',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: includeInShort,
  extendPreviousScene: extendPreviousScene,
  finalFrameUrl: finalFrameUrl,
  reuseSourceSceneId: reuseSourceSceneId,
);

int _credits(CreditEstimate e, String category) => e.lines
    .where((l) => l.category == category)
    .fold(0, (s, l) => s + l.credits);

void main() {
  group('estimateProjectCost', () {
    test('usdForCredits rounds to cents at \$0.015/credit', () {
      expect(usdForCredits(100), 1.5);
      expect(usdForCredits(200), 3.0);
    });

    test('rates mirror the backend models', () {
      expect(videoCreditsPerSec('720p'), 4);
      expect(videoCreditsPerSec('1080p'), 7);
      expect(imageCredits('gemini-3.1-flash-lite-image', '1K'), 3);
      expect(imageCredits('gemini-3-pro-image', '2K'), 7);
      expect(agentBatchCredits('gemini-3.5-flash-lite'), 1);
    });

    test('16:9 video bills duration x per-sec, 9:16 reframe is free', () {
      final est = estimateProjectCost(
        scenes: [
          _scene(id: 'scene_1', index: 0, durationSec: 8),
          _scene(
            id: 'scene_2',
            index: 1,
            durationSec: 10,
            includeInShort: true,
          ),
        ],
        deliverables: const Deliverables(
          resolution: VideoResolution.p720,
        ), // reframe_highlights
      );
      // 18s * 4 cr/s = 72.
      expect(_credits(est, 'video_16x9'), 72);
      expect(_credits(est, 'video_9x16'), 0); // smart reframe = free
    });

    test('director + unrendered final frames are billed', () {
      final est = estimateProjectCost(
        scenes: [
          _scene(id: 'scene_1', index: 0), // needs a frame
          _scene(id: 'scene_2', index: 1, finalFrameUrl: 'f.png'), // ready
        ],
        deliverables: const Deliverables(),
      );
      expect(_credits(est, 'analysis'), 1); // director pass
      expect(_credits(est, 'frames'), 3); // 1 scene * 3 cr (lite 1K)
    });

    test('extended scenes do not need their own frame', () {
      final est = estimateProjectCost(
        scenes: [
          _scene(id: 'scene_1', index: 0, finalFrameUrl: 'f.png'),
          _scene(id: 'scene_2', index: 1, extendPreviousScene: true),
        ],
        deliverables: const Deliverables(),
      );
      expect(_credits(est, 'frames'), 0);
    });

    test('chorus reuse removes reused scenes from the video total', () {
      final scenes = [
        _scene(id: 'scene_1', index: 0, durationSec: 8),
        _scene(
          id: 'scene_2',
          index: 1,
          durationSec: 8,
          reuseSourceSceneId: 'scene_1',
        ),
      ];
      final reused = estimateProjectCost(
        scenes: scenes,
        deliverables: const Deliverables(
          resolution: VideoResolution.p720,
        ), // enableChorusReuse default true
      );
      final noReuse = estimateProjectCost(
        scenes: scenes,
        deliverables: const Deliverables(
          resolution: VideoResolution.p720,
          enableChorusReuse: false,
        ),
      );
      expect(_credits(reused, 'video_16x9'), 32); // only scene_1 (8s*4)
      expect(_credits(noReuse, 'video_16x9'), 64); // both scenes
    });

    test('native full Shorts bills every scene vertically', () {
      final est = estimateProjectCost(
        scenes: [
          _scene(id: 'scene_1', index: 0, durationSec: 8),
          _scene(id: 'scene_2', index: 1, durationSec: 8),
        ],
        deliverables: const Deliverables(
          generate16x9: false,
          resolution: VideoResolution.p720,
          shortsMode: ShortsMode.nativeFull,
        ),
      );
      expect(_credits(est, 'video_9x16'), 64); // 16s * 4
      expect(_credits(est, 'video_16x9'), 0);
    });

    test('native highlights bills only highlight seconds', () {
      final est = estimateProjectCost(
        scenes: [
          _scene(id: 'scene_1', index: 0, durationSec: 8, includeInShort: true),
          _scene(
            id: 'scene_2',
            index: 1,
            durationSec: 8,
            includeInShort: false,
          ),
        ],
        deliverables: const Deliverables(
          generate16x9: false,
          resolution: VideoResolution.p720,
          shortsMode: ShortsMode.nativeHighlights,
        ),
      );
      expect(_credits(est, 'video_9x16'), 32); // only the 8s highlight
    });

    test('assembly is always free and total sums the lines', () {
      final est = estimateProjectCost(
        scenes: [_scene(durationSec: 8, finalFrameUrl: 'f.png')],
        deliverables: const Deliverables(),
      );
      expect(_credits(est, 'assembly'), 0);
      final sum = est.lines.fold<int>(0, (s, l) => s + l.credits);
      expect(est.totalCredits, sum);
    });
  });

  group('CreditSummary', () {
    CreditLedgerEntry entry(int credits) => CreditLedgerEntry(
      id: 'led_${credits}x',
      ownerId: 'uid-1',
      projectId: 'proj_abc123',
      projectTitle: 'Twinkle',
      action: 'Scene 1 (16:9 · 8s · 720p)',
      model: 'gemini-omni-1.2-flash',
      credits: credits,
      estimatedUsd: usdForCredits(credits),
      createdAt: DateTime(2026, 12, 11),
    );

    test('sums credits + usd across entries', () {
      final s = CreditSummary.of([entry(32), entry(3), entry(1)]);
      expect(s.totalCredits, 36);
      expect(s.entryCount, 3);
      expect(s.totalUsd, usdForCredits(36));
    });

    test('empty ledger is zero', () {
      final s = CreditSummary.of(const []);
      expect(s.totalCredits, 0);
      expect(s.entryCount, 0);
    });
  });
}
