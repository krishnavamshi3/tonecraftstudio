import 'dart:convert';
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';
import 'package:tonecraft_core/tonecraft_core.dart';

/// Port for handing a small text file to the user (e.g. the script format
/// template): downloaded on web, the OS share / "Save to Files" sheet elsewhere.
abstract interface class TextFileSaver {
  Future<Result<void>> save({required String filename, required String text});
}

class ShareTextFileSaver implements TextFileSaver {
  const ShareTextFileSaver();

  @override
  Future<Result<void>> save({
    required String filename,
    required String text,
  }) async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              Uint8List.fromList(utf8.encode(text)),
              name: filename,
              mimeType: 'text/plain',
            ),
          ],
          fileNameOverrides: [filename],
        ),
      );
      return const Result.ok(null);
    } catch (_) {
      return const Result.err(ServerFailure('Could not save the file.'));
    }
  }
}
