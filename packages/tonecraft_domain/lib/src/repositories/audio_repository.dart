import 'dart:typed_data';

import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/project.dart';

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
  Future<Result<AudioMetadata>> probe({required String url, String? mimeType});
}

/// A generated-and-stored audio asset (song or voiceover) from a Function.
class GeneratedAudioAsset {
  const GeneratedAudioAsset({
    required this.url,
    required this.mimeType,
    required this.durationSec,
    required this.modelUsed,
    required this.creditsUsed,
  });

  final String url;
  final String mimeType;
  final double durationSec;
  final String modelUsed;
  final int creditsUsed;
}

/// Server-side AI audio generation (Lyria song + TTS voiceover). Keys live in
/// the Function; the client sends lyrics/script and gets back a stored URL.
abstract interface class AudioGenerationRepository {
  Future<Result<GeneratedAudioAsset>> generateSong({
    required String lyrics,
    String songLength = 'clip', // 'clip' | 'full_track'
    String style = '',
    String? projectId,
    String? title,
    ProjectType? projectType,
  });

  Future<Result<GeneratedAudioAsset>> generateVoiceover({
    required String scriptText,
    String voiceName = 'Kore',
    bool multiSpeaker = false,
    String? projectId,
    String? title,
  });
}
