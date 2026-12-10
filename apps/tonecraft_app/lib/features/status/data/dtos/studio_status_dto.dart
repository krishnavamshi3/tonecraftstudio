import 'package:tonecraft_domain/tonecraft_domain.dart';

/// Wire DTO for `GET /api/status`. Lives in the data layer; maps JSON ⇄ domain.
/// (Hand-written for the Phase-0 reference slice; features use json_serializable
/// codegen going forward.)
class StudioStatusDto {
  const StudioStatusDto({
    required this.geminiConfigured,
    required this.ffmpegAvailable,
    required this.models,
  });

  final bool geminiConfigured;
  final bool ffmpegAvailable;
  final StudioModelsDto models;

  factory StudioStatusDto.fromJson(Map<String, dynamic> json) {
    return StudioStatusDto(
      geminiConfigured: json['geminiConfigured'] as bool? ?? false,
      ffmpegAvailable: json['ffmpegAvailable'] as bool? ?? false,
      models: StudioModelsDto.fromJson(
        (json['models'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
    );
  }

  StudioStatus toDomain() => StudioStatus(
        geminiConfigured: geminiConfigured,
        ffmpegAvailable: ffmpegAvailable,
        models: models.toDomain(),
      );
}

class StudioModelsDto {
  const StudioModelsDto({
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

  factory StudioModelsDto.fromJson(Map<String, dynamic> json) {
    String s(String k) => json[k] as String? ?? 'unknown';
    return StudioModelsDto(
      agent: s('agent'),
      transcription: s('transcription'),
      planner: s('planner'),
      draftImage: s('draftImage'),
      image: s('image'),
      video: s('video'),
    );
  }

  StudioModels toDomain() => StudioModels(
        agent: agent,
        transcription: transcription,
        planner: planner,
        draftImage: draftImage,
        image: image,
        video: video,
      );
}
