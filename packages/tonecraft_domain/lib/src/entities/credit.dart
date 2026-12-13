import 'deliverables.dart';
import 'scene.dart';

/// 1 studio credit ≈ this much estimated API spend (mirrors models.py
/// USD_PER_CREDIT / legacy CREDIT_RATES.usdPerCredit).
const double kUsdPerCredit = 0.015;

double usdForCredits(int credits) =>
    double.parse((credits * kUsdPerCredit).toStringAsFixed(2));

// Per-second video credits by resolution (models.py _VIDEO_CREDITS_PER_SEC).
const Map<String, int> _videoPerSec = {
  '360p': 2,
  '720p': 4,
  '1080p': 7,
  '4k': 12,
};

int videoCreditsPerSec(String resolution) => _videoPerSec[resolution] ?? 4;

// Final-frame / character image credits per model+size (models.py _IMAGE_CREDITS).
const Map<String, Map<String, int>> _imageCredits = {
  'gemini-3.1-flash-lite-image': {'1K': 3, '2K': 3, '4K': 3},
  'gemini-3-pro-image': {'1K': 5, '2K': 7, '4K': 10},
  'gemini-nano-banana-3': {'1K': 6, '2K': 9, '4K': 12},
};

int imageCredits(String model, String size) {
  final profile =
      _imageCredits[model] ?? _imageCredits['gemini-3.1-flash-lite-image']!;
  return profile[size] ?? profile['1K']!;
}

// Director/agent credits per batch (models.py _AGENT_MODELS).
const Map<String, int> _agentBatchCredits = {
  'gemini-3.5-flash-lite': 1,
  'gemini-4-hydrogen': 2,
  'gemini-4-neon': 4,
};

int agentBatchCredits(String model) => _agentBatchCredits[model] ?? 1;

/// One line of a project cost estimate.
class CreditLine {
  const CreditLine({
    required this.label,
    required this.detail,
    required this.credits,
    required this.category,
  });

  final String label;
  final String detail;
  final int credits;
  final String category;

  double get estimatedUsd => usdForCredits(credits);
}

/// A projected cost for rendering a project with its current scenes + settings.
class CreditEstimate {
  const CreditEstimate({required this.lines, required this.totalCredits});

  final List<CreditLine> lines;
  final int totalCredits;

  double get totalUsd => usdForCredits(totalCredits);
}

/// Credits for ONE rendered clip of [scene], mirroring the server's
/// `clamp_video_duration` (3..15 s fresh, 3..10 s when it extends the previous
/// scene) × the per-second rate for [resolution].
int clipCredits(Scene scene, String resolution) {
  final rounded = scene.durationSec > 0 ? scene.durationSec.round() : 8;
  final ceiling = scene.extendPreviousScene && scene.index > 0 ? 10 : 15;
  final secs = rounded < 3 ? 3 : (rounded > ceiling ? ceiling : rounded);
  return secs * videoCreditsPerSec(resolution);
}

int _sceneSeconds(Scene s) =>
    s.durationSec > 3 ? s.durationSec.round() : 3; // max(3, round(dur))

/// Estimate the credits a project will spend to render, mirroring the legacy
/// `calculateProjectEstimate`: AI director pass + remaining final frames + new
/// character sheets + 16:9 video + 9:16 Shorts (reframe is free). FFmpeg
/// assembly and chorus-reused scenes cost nothing.
CreditEstimate estimateProjectCost({
  required List<Scene> scenes,
  required Deliverables deliverables,
  int newCharacters = 0,
  String agentModel = 'gemini-3.5-flash-lite',
}) {
  final lines = <CreditLine>[];
  final perSec = videoCreditsPerSec(deliverables.resolution.wire);
  final imageRate = imageCredits(
    deliverables.imageModel,
    deliverables.imageSize,
  );

  // Chorus reuse removes duplicated scenes from the render count.
  final unique = deliverables.enableChorusReuse
      ? scenes.where((s) => (s.reuseSourceSceneId ?? '').isEmpty).toList()
      : scenes;
  final unique16x9Sec = unique.fold<int>(0, (sum, s) => sum + _sceneSeconds(s));

  // 1. AI director pass (the local beat-grid is free).
  final director = agentBatchCredits(agentModel);
  lines.add(
    CreditLine(
      label: 'AI Director pass',
      detail: agentModel,
      credits: director,
      category: 'analysis',
    ),
  );

  // 2. Remaining final starting frames (unique, non-extended, not yet rendered).
  final needFrames = unique
      .where((s) => !s.extendPreviousScene && (s.finalFrameUrl ?? '').isEmpty)
      .length;
  final frameCredits = needFrames * imageRate;
  lines.add(
    CreditLine(
      label: 'Final starting frames',
      detail: needFrames > 0
          ? '$needFrames scene frame(s) at $imageRate cr'
          : 'All frames ready',
      credits: frameCredits,
      category: 'frames',
    ),
  );

  // 3. New character consistency sheets.
  if (newCharacters > 0) {
    lines.add(
      CreditLine(
        label: 'Character sheets',
        detail: '$newCharacters new character(s)',
        credits: newCharacters * imageRate,
        category: 'characters',
      ),
    );
  }

  // 4. 16:9 YouTube long.
  if (deliverables.generate16x9) {
    lines.add(
      CreditLine(
        label: '16:9 YouTube long',
        detail: '${unique.length} scene(s) · ${unique16x9Sec}s',
        credits: unique16x9Sec * perSec,
        category: 'video_16x9',
      ),
    );
  }

  // 5. 9:16 Shorts.
  if (deliverables.generate9x16) {
    switch (deliverables.shortsMode) {
      case ShortsMode.reframeHighlights:
        final highlights = scenes.where((s) => s.includeInShort).length;
        lines.add(
          CreditLine(
            label: '9:16 Shorts (smart reframe)',
            detail: '$highlights highlight(s) reframed free via FFmpeg',
            credits: 0,
            category: 'video_9x16',
          ),
        );
      case ShortsMode.nativeHighlights:
        final uniqueShort = (deliverables.enableChorusReuse
            ? scenes.where(
                (s) => s.includeInShort && (s.reuseSourceSceneId ?? '').isEmpty,
              )
            : scenes.where((s) => s.includeInShort));
        final sec = uniqueShort.fold<int>(
          0,
          (sum, s) => sum + _sceneSeconds(s),
        );
        lines.add(
          CreditLine(
            label: '9:16 Shorts (native highlights)',
            detail: '${uniqueShort.length} highlight(s) · ${sec}s',
            credits: sec * perSec,
            category: 'video_9x16',
          ),
        );
      case ShortsMode.nativeFull:
        lines.add(
          CreditLine(
            label: '9:16 Shorts (full song native)',
            detail: '${unique.length} scene(s) · ${unique16x9Sec}s vertical',
            credits: unique16x9Sec * perSec,
            category: 'video_9x16',
          ),
        );
    }
  }

  // 6. Assembly is free (FFmpeg).
  lines.add(
    const CreditLine(
      label: 'Master stitch & export',
      detail: 'FFmpeg sync + mux (0 credits)',
      credits: 0,
      category: 'assembly',
    ),
  );

  final total = lines.fold<int>(0, (sum, l) => sum + l.credits);
  return CreditEstimate(lines: lines, totalCredits: total);
}
