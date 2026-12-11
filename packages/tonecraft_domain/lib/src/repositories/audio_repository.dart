import 'dart:typed_data';

import 'package:tonecraft_core/tonecraft_core.dart';

/// Probed metadata for an audio file (mirrors the `audio_probe` function).
class AudioMetadata {
  const AudioMetadata({
    required this.durationSec,
    required this.mimeType,
    this.sampleRate,
    this.channels,
  });

  final double durationSec;
  final String mimeType;
  final int? sampleRate;
  final int? channels;
}

/// Uploads raw audio bytes to object storage and returns a fetchable URL.
/// The client never sends an AI key; only the file bytes.
abstract interface class AudioUploader {
  Future<Result<String>> upload({
    required Uint8List bytes,
    required String ownerId,
    required String projectId,
    required String filename,
    required String contentType,
  });
}

/// Server-side probe of an uploaded audio URL (ffprobe metadata). Runs in a
/// Function; the client just passes the URL.
abstract interface class AudioProbeRepository {
  Future<Result<AudioMetadata>> probe({
    required String url,
    String? mimeType,
  });
}
