import 'package:equatable/equatable.dart';

/// An uploaded (or sample) song/voiceover asset attached to a project.
/// Mirrors legacy `AudioAsset` + firestore.rules `isValidAudio`.
class AudioAsset extends Equatable {
  const AudioAsset({
    required this.id,
    required this.filename,
    required this.originalName,
    required this.url,
    required this.durationSec,
    required this.mimeType,
    this.sampleRate,
    this.channels,
    this.isSample,
  });

  final String id;
  final String filename;
  final String originalName;
  final String url;
  final double durationSec;
  final String mimeType;
  final int? sampleRate;
  final int? channels;
  final bool? isSample;

  @override
  List<Object?> get props => [
        id,
        filename,
        originalName,
        url,
        durationSec,
        mimeType,
        sampleRate,
        channels,
        isSample,
      ];
}
