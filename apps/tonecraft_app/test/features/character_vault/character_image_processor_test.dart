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
}
