import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

Uint8List png(int w, int h, {int pad = 0}) {
  final b = BytesBuilder()
    ..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    ..add([0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52])
    ..add([w >> 24, w >> 16 & 255, w >> 8 & 255, w & 255])
    ..add([h >> 24, h >> 16 & 255, h >> 8 & 255, h & 255])
    ..add(List.filled(pad, 0));
  return b.toBytes();
}

Uint8List jpeg(int w, int h) => Uint8List.fromList([
  0xFF, 0xD8, // SOI
  0xFF, 0xE0, 0, 4, 0, 0, // APP0 (len 4)
  0xFF, 0xC0, 0, 11, 8, h >> 8, h & 255, w >> 8, w & 255, 1, 0, 0, // SOF0
]);

Uint8List webpX(int w, int h) {
  final b = Uint8List(30);
  b.setAll(0, 'RIFF'.codeUnits);
  b.setAll(8, 'WEBPVP8X'.codeUnits);
  final cw = w - 1, ch = h - 1;
  b.setAll(24, [cw & 255, cw >> 8 & 255, cw >> 16 & 255]);
  b.setAll(27, [ch & 255, ch >> 8 & 255, ch >> 16 & 255]);
  return b;
}

class _FakeProcessor implements CharacterImageProcessor {
  _FakeProcessor(this.out);
  final Uint8List out;
  int calls = 0;
  double? lastPad;
  @override
  Future<Result<Uint8List>> fit(
    Uint8List bytes,
    CharacterImageInfo info, {
    double? padToRatio,
  }) async {
    calls++;
    lastPad = padToRatio;
    return Result.ok(out);
  }
}

void main() {
  group('inspect', () {
    test('reads png/jpeg/webp size from the bytes', () {
      final p = CharacterImagePolicy.inspect(png(1024, 1024)).info!;
      expect(
        (p.format, p.width, p.height),
        (CharacterImageFormat.png, 1024, 1024),
      );
      final j = CharacterImagePolicy.inspect(jpeg(900, 1200)).info!;
      expect(
        (j.format, j.width, j.height),
        (CharacterImageFormat.jpeg, 900, 1200),
      );
      final w = CharacterImagePolicy.inspect(webpX(800, 1000)).info!;
      expect(
        (w.format, w.width, w.height),
        (CharacterImageFormat.webp, 800, 1000),
      );
    });

    test('names unsupported formats exactly', () {
      String err(List<int> b) =>
          CharacterImagePolicy.inspect(Uint8List.fromList(b)).error!;
      expect(err('GIF89a....'.codeUnits), contains('a GIF'));
      expect(
        err([0, 0, 0, 24, ...'ftypheic'.codeUnits]),
        contains('HEIC/HEIF'),
      );
      expect(err('<svg xmlns="x"/>'.codeUnits), contains('an SVG'));
      expect(err([1, 2, 3]), contains('not a recognised image'));
      expect(
        CharacterImagePolicy.inspect(Uint8List(0)).error,
        'The file is empty.',
      );
    });

    test('reports a damaged file', () {
      final e = CharacterImagePolicy.inspect(png(0, 0)).error!;
      expect(e, contains('looks damaged'));
    });
  });

  group('dimensionViolations', () {
    CharacterImageInfo info(int w, int h) =>
        CharacterImagePolicy.inspect(png(w, h)).info!;

    test('too small cites actual and required size', () {
      final v = CharacterImagePolicy.dimensionViolations(
        info(400, 600),
        CharacterImageView.back,
      );
      expect(v.single, contains('400×600'));
      expect(v.single, contains('at least 512 px'));
    });

    test('main ratio is fixed by padding, not reported as a violation', () {
      final wide = info(1920, 1080);
      expect(
        CharacterImagePolicy.dimensionViolations(wide, CharacterImageView.main),
        isEmpty,
      );
      expect(
        CharacterImagePolicy.needsRatioPad(wide, CharacterImageView.main),
        isTrue,
      );
      expect(CharacterImagePolicy.padTargetRatio(wide), 1.0);
      expect(
        CharacterImagePolicy.needsRatioPad(wide, CharacterImageView.back),
        isFalse,
      );
      expect(
        CharacterImagePolicy.needsRatioPad(
          info(768, 1024),
          CharacterImageView.main,
        ),
        isFalse,
      );
      expect(CharacterImagePolicy.padTargetRatio(info(600, 1200)), 0.75);
    });

    test('reports the too-small reason', () {
      final v = CharacterImagePolicy.dimensionViolations(
        info(300, 100),
        CharacterImageView.main,
      );
      expect(v, hasLength(1));
    });
  });

  group('CharacterImagePreparer', () {
    test('passes a compliant image through untouched', () async {
      final proc = _FakeProcessor(Uint8List(0));
      final bytes = png(1024, 1024);
      final r = await CharacterImagePreparer(
        proc,
      ).prepare(bytes, CharacterImageView.main);
      final ok = (r as Ok<PreparedCharacterImage>).value;
      expect(ok.contentType, 'image/png');
      expect(identical(ok.bytes, bytes), isTrue);
      expect(proc.calls, 0);
    });

    test('shrinks an oversized image via the processor', () async {
      final proc = _FakeProcessor(jpeg(2048, 2048));
      final r = await CharacterImagePreparer(
        proc,
      ).prepare(png(4000, 4000), CharacterImageView.main);
      final ok = (r as Ok<PreparedCharacterImage>).value;
      expect(proc.calls, 1);
      expect(
        ok.contentType,
        'image/jpeg',
      ); // content type follows the output bytes
    });

    test('asks the processor to pad a too-wide main image to square', () async {
      final proc = _FakeProcessor(png(1080, 1080));
      final r = await CharacterImagePreparer(
        proc,
      ).prepare(png(1920, 1080), CharacterImageView.main);
      expect(r, isA<Ok<PreparedCharacterImage>>());
      expect(proc.calls, 1);
      expect(proc.lastPad, 1.0);
    });

    test('rejects too-small images without calling the processor', () async {
      final proc = _FakeProcessor(Uint8List(0));
      final r = await CharacterImagePreparer(
        proc,
      ).prepare(png(300, 300), CharacterImageView.main);
      expect(
        (r as Err<PreparedCharacterImage>).failure.message,
        contains('too small'),
      );
      expect(proc.calls, 0);
    });

    test('fails clearly if still too big after processing', () async {
      final proc = _FakeProcessor(
        png(1024, 1024, pad: CharacterImagePolicy.maxBytes),
      );
      final r = await CharacterImagePreparer(
        proc,
      ).prepare(png(3000, 3000), CharacterImageView.main);
      expect(
        (r as Err<PreparedCharacterImage>).failure.message,
        contains('Could not shrink'),
      );
    });

    test('rejects inputs over the hard input cap', () async {
      final r = await CharacterImagePreparer(_FakeProcessor(Uint8List(0)))
          .prepare(
            Uint8List(CharacterImagePolicy.maxInputBytes + 1),
            CharacterImageView.main,
          );
      expect(
        (r as Err<PreparedCharacterImage>).failure.message,
        contains('not accepted'),
      );
    });
  });
}
