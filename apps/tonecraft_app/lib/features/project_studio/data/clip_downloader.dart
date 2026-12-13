import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:share_plus/share_plus.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:url_launcher/url_launcher.dart';

/// One downloadable generated file: a video clip, a voice-over or the music.
class ClipFile {
  const ClipFile({
    required this.url,
    required this.filename,
    required this.label,
    this.mimeType = 'video/mp4',
  });

  final String url;
  final String filename;

  /// What the file is, so the share sheet / editor treats it correctly.
  final String mimeType;

  /// Human label, e.g. "Scene 3 · 16:9".
  final String label;
}

/// Port for getting generated clips out of the app (to Files, a video editor,
/// messaging…) — independent of the render service, so it keeps working when
/// the stitched export doesn't.
abstract interface class ClipDownloader {
  Future<Result<void>> save(List<ClipFile> files);
}

/// Mobile/desktop: downloads each clip (no auth header — the URL is the
/// capability) and hands them all to the OS share sheet, where the creator can
/// "Save to Files" or open them in an editor. Web: opens each clip URL so the
/// browser downloads it.
class ShareClipDownloader implements ClipDownloader {
  ShareClipDownloader({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  @override
  Future<Result<void>> save(List<ClipFile> files) async {
    if (files.isEmpty) {
      return const Result.err(
        ValidationFailure('Nothing generated to download yet.'),
      );
    }
    try {
      if (kIsWeb) {
        for (final f in files) {
          await launchUrl(Uri.parse(f.url), webOnlyWindowName: '_blank');
        }
        return const Result.ok(null);
      }
      final shared = <XFile>[];
      for (final f in files) {
        final res = await _dio.get<List<int>>(
          f.url,
          options: Options(responseType: ResponseType.bytes),
        );
        final bytes = res.data;
        if (bytes == null || bytes.isEmpty) {
          return Result.err(
            ServerFailure('${f.label} could not be downloaded.'),
          );
        }
        shared.add(
          XFile.fromData(
            Uint8List.fromList(bytes),
            name: f.filename,
            mimeType: f.mimeType,
          ),
        );
      }
      await SharePlus.instance.share(
        ShareParams(
          files: shared,
          fileNameOverrides: [for (final f in files) f.filename],
        ),
      );
      return const Result.ok(null);
    } on DioException {
      return const Result.err(
        ServerFailure('Download failed — check your connection and retry.'),
      );
    } catch (_) {
      return const Result.err(ServerFailure('Could not save the files.'));
    }
  }
}
