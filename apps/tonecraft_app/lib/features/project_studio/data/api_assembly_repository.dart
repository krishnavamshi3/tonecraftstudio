import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/network/api_client.dart';

/// Calls the server-side `assemble_video` Function (ffmpeg on Cloud Run). Stitches
/// the approved scene clips + master audio into one finished MP4; the caller
/// persists the returned output onto the project's `outputs` slot.
class ApiAssemblyRepository implements AssemblyRepository {
  ApiAssemblyRepository(this._api);

  final ApiClient _api;

  @override
  Future<Result<AssembledVideo>> assemble({
    required String projectId,
    required String projectTitle,
    required String audioUrl,
    required String aspectRatio,
    required List<Scene> scenes,
    List<Character> characters = const [],
    bool burnSubtitles = false,
    bool upscale1080p = false,
    bool allowAnimaticFallback = false,
    String shortsMode = 'reframe_highlights',
    bool useClipAudio = false,
    List<AssemblyVoiceover> voiceovers = const [],
    String musicUrl = '',
  }) async {
    final res = await _api.postJson(
      'assemble_video',
      body: {
        'format': aspectRatio,
        if (audioUrl.isNotEmpty) 'audio': {'url': audioUrl},
        'scenes': [for (final s in scenes) _sceneBody(s)],
        'characters': [for (final c in characters) _characterBody(c)],
        'burnSubtitles': burnSubtitles,
        'upscale1080p': upscale1080p,
        'allowAnimaticFallback': allowAnimaticFallback,
        'shortsMode': shortsMode,
        if (useClipAudio) 'useClipAudio': true,
        if (voiceovers.isNotEmpty)
          'voiceovers': [
            for (final v in voiceovers)
              {
                'sceneId': v.sceneId,
                'url': v.url,
                'durationSec': v.durationSec,
              },
          ],
        if (musicUrl.isNotEmpty) 'music': {'url': musicUrl},
        'projectId': projectId,
        'projectTitle': projectTitle,
      },
    );

    return res.flatMap((json) {
      final output = json['output'];
      if (output is! Map<String, dynamic>) {
        return const Result.err(
          ServerFailure('Assembly returned no output.', code: 'no_output'),
        );
      }
      final url = output['url'] as String?;
      if (url == null || url.isEmpty) {
        return const Result.err(
          ServerFailure(
            'Assembly returned no rendered file.',
            code: 'no_output',
          ),
        );
      }
      return Result.ok(
        AssembledVideo(
          format: output['format'] as String? ?? aspectRatio,
          mode: output['mode'] as String? ?? '',
          url: url,
          filename: output['filename'] as String? ?? url.split('/').last,
          durationSec: (output['durationSec'] as num?)?.toInt() ?? 0,
          sceneCount: (output['sceneCount'] as num?)?.toInt() ?? 0,
          renderedAt: output['renderedAt'] as String? ?? '',
          isAnimaticPreview: output['isAnimaticPreview'] as bool? ?? false,
        ),
      );
    });
  }

  Map<String, dynamic> _sceneBody(Scene s) => {
    'id': s.id,
    'index': s.index,
    'title': s.title,
    'startSec': s.startSec,
    'endSec': s.endSec,
    'durationSec': s.durationSec,
    'lyrics': s.lyrics,
    'includeInShort': s.includeInShort,
    'extendPreviousScene': s.extendPreviousScene,
    'reuseSourceSceneId': s.reuseSourceSceneId,
    'clip16x9Url': s.clip16x9Url,
    'clip9x16Url': s.clip9x16Url,
    'finalFrameUrl': s.finalFrameUrl,
    'draftFrameUrl': s.draftFrameUrl,
    'singingCharacterId': s.singingCharacterId,
    'characterIds': s.characterIds,
  };

  Map<String, dynamic> _characterBody(Character c) => {
    'id': c.id,
    'referenceImages': c.referenceImages,
  };
}
