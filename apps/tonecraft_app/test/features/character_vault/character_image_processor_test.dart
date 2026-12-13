import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/character_vault/data/image_package_character_image_processor.dart';

void main() {
  const preparer = CharacterImagePreparer(
    ImagePackageCharacterImageProcessor(),
  );

  test('downscales an oversized image to ≤ 2048 px as a valid JPEG', () async {
    final big = img.Image(width: 3000, height: 3000);
    for (final p in big) {
      p.setRgb(p.x % 256, p.y % 256, (p.x + p.y) % 256);
    }
    final bytes = Uint8List.fromList(img.encodeJpg(big, quality: 95));

    final r = await preparer.prepare(bytes, CharacterImageView.main);

    final ok = (r as Ok<PreparedCharacterImage>).value;
    expect(ok.contentType, 'image/jpeg');
    expect(ok.info.longSide, CharacterImagePolicy.maxLongSide);
    expect(ok.bytes.length, lessThanOrEqualTo(CharacterImagePolicy.maxBytes));
  });

  test('keeps a compliant image as-is', () async {
    final small = img.Image(width: 600, height: 600);
    final bytes = Uint8List.fromList(img.encodePng(small));
    final r = await preparer.prepare(bytes, CharacterImageView.main);
    expect(
      identical((r as Ok<PreparedCharacterImage>).value.bytes, bytes),
      isTrue,
    );
  });

  test('pads a too-wide main image to square without cropping', () async {
    final wide = img.Image(width: 1536, height: 1024)
      ..clear(img.ColorRgb8(200, 0, 0));
    final bytes = Uint8List.fromList(img.encodeJpg(wide));
    final r = await preparer.prepare(bytes, CharacterImageView.main);
    final ok = (r as Ok<PreparedCharacterImage>).value;
    expect(ok.info.width, 1536);
    expect(ok.info.height, 1536);
    final out = img.decodeImage(ok.bytes)!;
    expect(out.getPixel(768, 768).r, greaterThan(150)); // picture kept
    expect(out.getPixel(768, 5).r, greaterThan(240)); // white bar
    expect(out.getPixel(768, 5).g, greaterThan(240));
  });

  test('pads a too-narrow main image to 3:4', () async {
    final tall = img.Image(width: 600, height: 1200)
      ..clear(img.ColorRgb8(0, 0, 200));
    final bytes = Uint8List.fromList(img.encodeJpg(tall));
    final r = await preparer.prepare(bytes, CharacterImageView.main);
    final ok = (r as Ok<PreparedCharacterImage>).value;
    expect(ok.info.width, 900);
    expect(ok.info.height, 1200);
  });

  test('does not pad non-main views', () async {
    final wide = img.Image(width: 1536, height: 1024);
    final bytes = Uint8List.fromList(img.encodePng(wide));
    final r = await preparer.prepare(bytes, CharacterImageView.back);
    expect(
      identical((r as Ok<PreparedCharacterImage>).value.bytes, bytes),
      isTrue,
    );
  });
}
