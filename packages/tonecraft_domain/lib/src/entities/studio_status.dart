import 'package:equatable/equatable.dart';

/// Health + active-model snapshot of the Studio backend.
///
/// Mirrors `GET /api/status` (see docs/API_CONTRACT.md §1). Ported from the
/// legacy `StudioStatus` type.
class StudioStatus extends Equatable {
  const StudioStatus({
    required this.geminiConfigured,
    required this.ffmpegAvailable,
    required this.models,
  });

  /// True when a Gemini API key is configured server-side.
  final bool geminiConfigured;

  /// True when ffmpeg/ffprobe are available to the assembly service.
  final bool ffmpegAvailable;

  /// The model ids currently bound for each AI capability.
  final StudioModels models;

  /// True when the studio can actually produce output.
  bool get isOperational => geminiConfigured;

  @override
  List<Object?> get props => [geminiConfigured, ffmpegAvailable, models];
}

/// Active model ids per capability.
class StudioModels extends Equatable {
  const StudioModels({
    required this.agent,
    required this.transcription,
    required this.planner,
    required this.draftImage,
    required this.image,
    required this.video,
  });

  final String agent;
  final String transcription;
  final String planner;
  final String draftImage;
  final String image;
  final String video;

  @override
  List<Object?> get props => [
    agent,
    transcription,
    planner,
    draftImage,
    image,
    video,
  ];
}
