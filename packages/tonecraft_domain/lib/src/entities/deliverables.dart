import 'package:equatable/equatable.dart';

/// How the vertical short is produced (mirrors firestore.rules `shortsMode`).
enum ShortsMode {
  reframeHighlights('reframe_highlights'),
  nativeHighlights('native_highlights'),
  nativeFull('native_full');

  const ShortsMode(this.wire);
  final String wire;

  static ShortsMode fromWire(String? value) => ShortsMode.values.firstWhere(
    (m) => m.wire == value,
    orElse: () => ShortsMode.reframeHighlights,
  );
}

/// Target render resolution (mirrors firestore.rules `resolution`).
enum VideoResolution {
  p360('360p'),
  p720('720p'),
  p1080('1080p'),
  k4('4k');

  const VideoResolution(this.wire);
  final String wire;

  /// Decodes a stored value. Clips are generated at 720p at most: native 1080p
  /// costs ~75% more (7 vs 4 credits/s) and FFmpeg upscales to 1080p on export
  /// for free, so a stored 1080p/4k (older projects) is treated as 720p.
  static VideoResolution fromWire(String? value) {
    final parsed = VideoResolution.values.firstWhere(
      (r) => r.wire == value,
      orElse: () => VideoResolution.p720,
    );
    return parsed == VideoResolution.p1080 || parsed == VideoResolution.k4
        ? VideoResolution.p720
        : parsed;
  }
}

/// Output/deliverable settings for a project. Mirrors legacy `deliverables` and
/// the `isValidDeliverables` rule. The seven core flags are always present; the
/// model overrides are optional (fall back to studio defaults server-side).
class Deliverables extends Equatable {
  const Deliverables({
    this.generate16x9 = true,
    this.generate9x16 = true,
    this.shortsMode = ShortsMode.reframeHighlights,
    this.resolution = VideoResolution.p720,
    this.upscaleTo1080pWithFfmpeg = true,
    this.burnSubtitles = false,
    this.enableChorusReuse = true,
    this.imageModel = 'gemini-3.1-flash-lite-image',
    this.imageSize = '1K',
    this.videoModel = 'gemini-omni-1.2-flash',
  });

  final bool generate16x9;
  final bool generate9x16;
  final ShortsMode shortsMode;
  final VideoResolution resolution;
  final bool upscaleTo1080pWithFfmpeg;
  final bool burnSubtitles;
  final bool enableChorusReuse;
  final String imageModel;
  final String imageSize;
  final String videoModel;

  Deliverables copyWith({
    bool? generate16x9,
    bool? generate9x16,
    ShortsMode? shortsMode,
    VideoResolution? resolution,
    bool? upscaleTo1080pWithFfmpeg,
    bool? burnSubtitles,
    bool? enableChorusReuse,
    String? imageModel,
    String? imageSize,
    String? videoModel,
  }) {
    return Deliverables(
      generate16x9: generate16x9 ?? this.generate16x9,
      generate9x16: generate9x16 ?? this.generate9x16,
      shortsMode: shortsMode ?? this.shortsMode,
      resolution: resolution ?? this.resolution,
      upscaleTo1080pWithFfmpeg:
          upscaleTo1080pWithFfmpeg ?? this.upscaleTo1080pWithFfmpeg,
      burnSubtitles: burnSubtitles ?? this.burnSubtitles,
      enableChorusReuse: enableChorusReuse ?? this.enableChorusReuse,
      imageModel: imageModel ?? this.imageModel,
      imageSize: imageSize ?? this.imageSize,
      videoModel: videoModel ?? this.videoModel,
    );
  }

  @override
  List<Object?> get props => [
    generate16x9,
    generate9x16,
    shortsMode,
    resolution,
    upscaleTo1080pWithFfmpeg,
    burnSubtitles,
    enableChorusReuse,
    imageModel,
    imageSize,
    videoModel,
  ];
}
