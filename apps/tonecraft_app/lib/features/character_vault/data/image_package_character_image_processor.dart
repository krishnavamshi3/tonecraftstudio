import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// Shrinks/re-encodes a character image to satisfy [CharacterImagePolicy]:
/// long side ≤ 2048 px and ≤ 5 MB, and pads a main image to the allowed ratio. Decoding runs off the UI isolate.
///
/// Opaque images become JPEG (lowering quality until they fit); images that
/// use transparency stay PNG and are only downscaled — if that is still too
/// large they are flattened onto white and encoded as JPEG.
class ImagePackageCharacterImageProcessor implements CharacterImageProcessor {
  const ImagePackageCharacterImageProcessor();

  @override
  Future<Result<Uint8List>> fit(
    Uint8List bytes,
    CharacterImageInfo info, {
    double? padToRatio,
  }) async {
    try {
      final out = await Isolate.run(() => _fit(bytes, padToRatio));
      if (out == null) {
        return const Result.err(
          ValidationFailure(
            'The image could not be decoded, so it could not be resized. '
            'Try exporting it again as PNG or JPEG.',
          ),
        );
      }
      return Result.ok(out);
    } catch (e) {
      return Result.err(UnexpectedFailure('Could not resize the image: $e'));
    }
  }
}

Uint8List? _fit(Uint8List bytes, double? padToRatio) {
  var image = img.decodeImage(bytes);
  if (image == null) return null;
  const maxSide = CharacterImagePolicy.maxLongSide;
  if (image.width > maxSide || image.height > maxSide) {
    image = image.width >= image.height
        ? img.copyResize(
            image,
            width: maxSide,
            interpolation: img.Interpolation.average,
          )
        : img.copyResize(
            image,
            height: maxSide,
            interpolation: img.Interpolation.average,
          );
  }
  if (padToRatio != null) image = _padToRatio(image, padToRatio);
  if (image.hasAlpha) {
    final png = Uint8List.fromList(img.encodePng(image));
    if (png.length <= CharacterImagePolicy.maxBytes) return png;
    final flat = img.Image(width: image.width, height: image.height)
      ..clear(img.ColorRgb8(255, 255, 255));
    image = img.compositeImage(flat, image);
  }
  Uint8List? last;
  for (final q in const [90, 82, 74, 66, 58]) {
    last = Uint8List.fromList(img.encodeJpg(image, quality: q));
    if (last.length <= CharacterImagePolicy.maxBytes) return last;
  }
  return last;
}

/// Grows the canvas (never crops) so width ÷ height == [ratio], centring the
/// picture on white — or transparent when the source has an alpha channel.
img.Image _padToRatio(img.Image src, double ratio) {
  var w = src.width;
  var h = src.height;
  if (w / h > ratio) {
    h = (w / ratio).ceil();
  } else {
    w = (h * ratio).ceil();
  }
  final canvas = img.Image(
    width: w,
    height: h,
    numChannels: src.hasAlpha ? 4 : 3,
  );
  canvas.clear(
    src.hasAlpha ? img.ColorRgba8(0, 0, 0, 0) : img.ColorRgb8(255, 255, 255),
  );
  return img.compositeImage(
    canvas,
    src,
    dstX: (w - src.width) ~/ 2,
    dstY: (h - src.height) ~/ 2,
    blend: img.BlendMode.direct,
  );
}
