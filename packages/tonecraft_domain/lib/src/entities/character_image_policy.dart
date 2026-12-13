import 'dart:typed_data';

import 'character.dart';

/// Image formats accepted for character references — exactly the formats the
/// image/video models take, so a stored reference can always be sent as-is.
enum CharacterImageFormat {
  png('image/png', 'PNG'),
  jpeg('image/jpeg', 'JPEG'),
  webp('image/webp', 'WebP');

  const CharacterImageFormat(this.mimeType, this.label);

  final String mimeType;
  final String label;
}

/// What was read from an image's bytes (never from its file name).
class CharacterImageInfo {
  const CharacterImageInfo({
    required this.format,
    required this.width,
    required this.height,
  });

  final CharacterImageFormat format;
  final int width;
  final int height;

  int get shortSide => width < height ? width : height;
  int get longSide => width > height ? width : height;
  double get ratio => width / height;
}

/// Character reference-image rules. Kept identical to
/// `infra/firebase/storage.rules` and `functions/.../domain/character_images.py`.
///
/// Every failure is a human-readable sentence stating the rule AND the actual
/// value, so the user knows exactly what to fix.
abstract final class CharacterImagePolicy {
  /// Upload cap after processing (matches storage.rules).
  static const int maxBytes = 5 * 1024 * 1024;

  /// Largest file we will even try to shrink.
  static const int maxInputBytes = 25 * 1024 * 1024;

  static const int minShortSide = 512;
  static const int maxLongSide = 2048;

  /// Main image width ÷ height: square (1.0) down to 3:4 portrait (0.75), with
  /// a little slack. Other views have no ratio rule.
  static const double mainMinRatio = 0.70;
  static const double mainMaxRatio = 1.10;

  static const String formatsLabel = 'PNG, JPEG or WebP';
  static const List<String> allowedExtensions = ['png', 'jpg', 'jpeg', 'webp'];

  /// Detects the format from magic bytes and reads the pixel size from the
  /// header. Returns the reason string instead when that is not possible.
  static ({CharacterImageInfo? info, String? error}) inspect(Uint8List b) {
    if (b.isEmpty) return (info: null, error: 'The file is empty.');
    final format = _sniff(b);
    if (format == null) {
      return (
        info: null,
        error:
            'This file is ${_describeUnsupported(b)}, which is not supported. '
            'Use a $formatsLabel image.',
      );
    }
    final size = switch (format) {
      CharacterImageFormat.png => _pngSize(b),
      CharacterImageFormat.jpeg => _jpegSize(b),
      CharacterImageFormat.webp => _webpSize(b),
    };
    if (size == null || size.$1 <= 0 || size.$2 <= 0) {
      return (
        info: null,
        error:
            'The ${format.label} file looks damaged: its dimensions could not '
            'be read. Try exporting it again.',
      );
    }
    return (
      info: CharacterImageInfo(format: format, width: size.$1, height: size.$2),
      error: null,
    );
  }

  /// True when a main image's ratio is outside the allowed band. The app fixes
  /// this itself by padding the canvas (never cropping), see [padTargetRatio].
  static bool needsRatioPad(CharacterImageInfo info, CharacterImageView view) =>
      view == CharacterImageView.main &&
      (info.ratio < mainMinRatio || info.ratio > mainMaxRatio);

  /// Ratio to pad to: too wide → square (1.0); too narrow → 3:4 portrait.
  static double padTargetRatio(CharacterImageInfo info) =>
      info.ratio > mainMaxRatio ? 1.0 : 0.75;

  /// Rules that cannot be fixed by resizing or padding. Empty list = OK.
  static List<String> dimensionViolations(
    CharacterImageInfo info,
    CharacterImageView view,
  ) {
    final out = <String>[];
    if (info.shortSide < minShortSide) {
      out.add(
        'Image is too small: ${info.width}×${info.height} px. The shorter '
        'side must be at least $minShortSide px.',
      );
    }
    return out;
  }

  /// True when the image has to be shrunk (dimensions or bytes) before upload.
  static bool needsShrink(CharacterImageInfo info, int byteLength) =>
      info.longSide > maxLongSide || byteLength > maxBytes;

  static String formatBytes(int n) {
    final mb = n / (1024 * 1024);
    return mb >= 1 ? '${mb.toStringAsFixed(1)} MB' : '${(n / 1024).round()} KB';
  }

  // --- format detection -----------------------------------------------------

  static CharacterImageFormat? _sniff(Uint8List b) {
    if (b.length >= 8 &&
        b[0] == 0x89 &&
        b[1] == 0x50 &&
        b[2] == 0x4E &&
        b[3] == 0x47 &&
        b[4] == 0x0D &&
        b[5] == 0x0A &&
        b[6] == 0x1A &&
        b[7] == 0x0A) {
      return CharacterImageFormat.png;
    }
    if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
      return CharacterImageFormat.jpeg;
    }
    if (b.length >= 12 && _ascii(b, 0, 'RIFF') && _ascii(b, 8, 'WEBP')) {
      return CharacterImageFormat.webp;
    }
    return null;
  }

  static String _describeUnsupported(Uint8List b) {
    if (_ascii(b, 0, 'GIF8')) return 'a GIF';
    if (_ascii(b, 0, 'BM')) return 'a BMP';
    if (_ascii(b, 0, '%PDF')) return 'a PDF';
    if (_ascii(b, 0, 'II*') || _ascii(b, 0, 'MM')) return 'a TIFF';
    if (b.length >= 12 && _ascii(b, 4, 'ftyp')) {
      final brand = String.fromCharCodes(b.sublist(8, 12));
      if (brand.startsWith('avi')) return 'an AVIF';
      if (brand.startsWith('hei') ||
          brand.startsWith('hev') ||
          brand.startsWith('mif')) {
        return 'a HEIC/HEIF (iPhone) photo';
      }
      return 'a video or unsupported media file';
    }
    final head = String.fromCharCodes(
      b.sublist(0, b.length < 256 ? b.length : 256),
    ).toLowerCase();
    if (head.contains('<svg') || head.startsWith('<?xml')) return 'an SVG';
    return 'not a recognised image';
  }

  static bool _ascii(Uint8List b, int offset, String s) {
    if (b.length < offset + s.length) return false;
    for (var i = 0; i < s.length; i++) {
      if (b[offset + i] != s.codeUnitAt(i)) return false;
    }
    return true;
  }

  // --- header size readers ---------------------------------------------------

  static int _be32(Uint8List b, int o) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
  static int _be16(Uint8List b, int o) => (b[o] << 8) | b[o + 1];
  static int _le24(Uint8List b, int o) =>
      b[o] | (b[o + 1] << 8) | (b[o + 2] << 16);

  static (int, int)? _pngSize(Uint8List b) =>
      b.length < 24 ? null : (_be32(b, 16), _be32(b, 20));

  static (int, int)? _jpegSize(Uint8List b) {
    var i = 2;
    while (i + 9 < b.length) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      final marker = b[i + 1];
      if (marker == 0xFF) {
        i++;
        continue;
      }
      // Standalone markers carry no length.
      if (marker == 0xD8 ||
          marker == 0x01 ||
          (marker >= 0xD0 && marker <= 0xD7)) {
        i += 2;
        continue;
      }
      final isSof =
          marker >= 0xC0 &&
          marker <= 0xCF &&
          marker != 0xC4 &&
          marker != 0xC8 &&
          marker != 0xCC;
      if (isSof) return (_be16(b, i + 7), _be16(b, i + 5));
      i += 2 + _be16(b, i + 2);
    }
    return null;
  }

  static (int, int)? _webpSize(Uint8List b) {
    if (b.length < 30) return null;
    if (_ascii(b, 12, 'VP8X')) {
      return (_le24(b, 24) + 1, _le24(b, 27) + 1);
    }
    if (_ascii(b, 12, 'VP8L')) {
      if (b[20] != 0x2F) return null;
      final bits = b[21] | (b[22] << 8) | (b[23] << 16) | (b[24] << 24);
      return ((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1);
    }
    if (_ascii(b, 12, 'VP8 ')) {
      if (b[23] != 0x9D || b[24] != 0x01 || b[25] != 0x2A) return null;
      return ((b[26] | (b[27] << 8)) & 0x3FFF, (b[28] | (b[29] << 8)) & 0x3FFF);
    }
    return null;
  }
}
