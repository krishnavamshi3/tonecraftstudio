import 'dart:typed_data';

import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/character.dart';
import '../entities/character_image_policy.dart';

/// Port: shrink/re-encode an image so it fits [CharacterImagePolicy] (long side
/// ≤ maxLongSide, ≤ maxBytes). Implemented in the app with an image codec.
abstract interface class CharacterImageProcessor {
  Future<Result<Uint8List>> fit(
    Uint8List bytes,
    CharacterImageInfo info, {
    double? padToRatio,
  });
}

/// An image that passed every rule and is ready to upload.
class PreparedCharacterImage {
  const PreparedCharacterImage({
    required this.bytes,
    required this.contentType,
    required this.info,
  });

  final Uint8List bytes;
  final String contentType;
  final CharacterImageInfo info;
}

/// Validates a picked image against [CharacterImagePolicy] (format from magic
/// bytes, dimensions, size), shrinking it and padding a main image's ratio
/// when that is all that is wrong.
/// On failure returns a [ValidationFailure] whose message lists every reason.
class CharacterImagePreparer {
  const CharacterImagePreparer(this._processor);

  final CharacterImageProcessor _processor;

  Future<Result<PreparedCharacterImage>> prepare(
    Uint8List bytes,
    CharacterImageView view,
  ) async {
    if (bytes.length > CharacterImagePolicy.maxInputBytes) {
      return Result.err(
        ValidationFailure(
          'The file is ${CharacterImagePolicy.formatBytes(bytes.length)}. '
          'Files over ${CharacterImagePolicy.formatBytes(CharacterImagePolicy.maxInputBytes)} '
          'are not accepted.',
        ),
      );
    }
    final read = CharacterImagePolicy.inspect(bytes);
    final info = read.info;
    if (info == null) return Result.err(ValidationFailure(read.error!));

    final pad = CharacterImagePolicy.needsRatioPad(info, view);
    final problems = CharacterImagePolicy.dimensionViolations(info, view);
    if (problems.isNotEmpty) {
      return Result.err(ValidationFailure(problems.join('\n')));
    }

    if (!pad && !CharacterImagePolicy.needsShrink(info, bytes.length)) {
      return Result.ok(
        PreparedCharacterImage(
          bytes: bytes,
          contentType: info.format.mimeType,
          info: info,
        ),
      );
    }

    final fitted = await _processor.fit(
      bytes,
      info,
      padToRatio: pad ? CharacterImagePolicy.padTargetRatio(info) : null,
    );
    if (fitted case Err<Uint8List>(:final failure)) return Result.err(failure);
    final out = (fitted as Ok<Uint8List>).value;

    final outRead = CharacterImagePolicy.inspect(out);
    final outInfo = outRead.info;
    if (outInfo == null) return Result.err(ValidationFailure(outRead.error!));
    if (out.length > CharacterImagePolicy.maxBytes ||
        outInfo.longSide > CharacterImagePolicy.maxLongSide) {
      return Result.err(
        ValidationFailure(
          'Could not shrink the image enough: it is still '
          '${CharacterImagePolicy.formatBytes(out.length)} at '
          '${outInfo.width}×${outInfo.height} px (limit '
          '${CharacterImagePolicy.formatBytes(CharacterImagePolicy.maxBytes)}, '
          '${CharacterImagePolicy.maxLongSide} px). Try a simpler image.',
        ),
      );
    }
    return Result.ok(
      PreparedCharacterImage(
        bytes: out,
        contentType: outInfo.format.mimeType,
        info: outInfo,
      ),
    );
  }
}
