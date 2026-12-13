import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/network/api_client.dart';

/// Calls the server-side AI audio generators (`generate_song` / `generate_
/// voiceover` Functions, which hold the Gemini/Lyria keys). Returns a stored
/// audio asset the caller attaches to the project.
class ApiAudioGenerationRepository implements AudioGenerationRepository {
  ApiAudioGenerationRepository(this._api);

  final ApiClient _api;

  @override
  Future<Result<GeneratedAudioAsset>> generateSong({
    required String lyrics,
    String songLength = 'clip',
    String style = '',
    String? projectId,
    String? title,
    ProjectType? projectType,
  }) {
    return _call('generate_song', {
      'lyrics': lyrics,
      'songLength': songLength,
      if (style.isNotEmpty) 'style': style,
      if (projectId != null) 'projectId': projectId,
      if (title != null) 'title': title,
      if (projectType != null) 'projectType': projectType.wire,
    });
  }

  @override
  Future<Result<GeneratedAudioAsset>> generateVoiceover({
    required String scriptText,
    String voiceName = 'Kore',
    bool multiSpeaker = false,
    String? projectId,
    String? title,
  }) {
    return _call('generate_voiceover', {
      'scriptText': scriptText,
      'voiceName': voiceName,
      'multiSpeaker': multiSpeaker,
      if (projectId != null) 'projectId': projectId,
      if (title != null) 'title': title,
    });
  }

  Future<Result<GeneratedAudioAsset>> _call(
    String path,
    Map<String, dynamic> body,
  ) async {
    final res = await _api.postJson(path, body: body);
    return res.flatMap((json) {
      final audio = json['audio'];
      final url = audio is Map ? audio['url'] as String? : null;
      if (url == null || url.isEmpty) {
        return const Result.err(
          ServerFailure('Generator returned no audio.', code: 'no_audio'),
        );
      }
      final map = audio as Map;
      return Result.ok(
        GeneratedAudioAsset(
          url: url,
          mimeType: map['mimeType'] as String? ?? 'audio/mpeg',
          durationSec: (map['durationSec'] as num?)?.toDouble() ?? 0,
          modelUsed: json['modelUsed'] as String? ?? 'unknown',
          creditsUsed: (json['creditsUsed'] as num?)?.toInt() ?? 0,
        ),
      );
    });
  }
}
