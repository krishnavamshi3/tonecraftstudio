import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/network/api_client.dart';

/// Calls the server-side `audio_probe` Function (ffprobe metadata) for an
/// uploaded audio URL.
class ApiAudioProbeRepository implements AudioProbeRepository {
  ApiAudioProbeRepository(this._api);

  final ApiClient _api;

  @override
  Future<Result<AudioMetadata>> probe({
    required String url,
    String? mimeType,
  }) async {
    final res = await _api.postJson(
      'audio_probe',
      body: {'url': url, if (mimeType != null) 'mimeType': mimeType},
    );

    return res.map(
      (json) => AudioMetadata(
        durationSec: (json['durationSec'] as num?)?.toDouble() ?? 0,
        mimeType: json['mimeType'] as String? ?? mimeType ?? 'audio/mpeg',
        sampleRate: (json['sampleRate'] as num?)?.toInt(),
        channels: (json['channels'] as num?)?.toInt(),
      ),
    );
  }
}
