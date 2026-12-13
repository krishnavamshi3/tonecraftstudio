import 'package:test/test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

void main() {
  const meta = YoutubeMetadata(
    title: 'Sleepy Moon Lullaby',
    description: 'A moon that cannot sleep.',
    tags: ['lullaby', 'sleepy moon'],
    hashtags: ['#lullaby', '#toddlers'],
    thumbnailText: 'Moon cannot sleep',
  );

  test('tags are one comma-separated line, as YouTube takes them', () {
    expect(meta.tagsLine, 'lullaby, sleepy moon');
  });

  test('the description is pasted with its hashtags underneath', () {
    expect(
      meta.descriptionWithHashtags,
      'A moon that cannot sleep.\n\n#lullaby #toddlers',
    );
    expect(
      meta.copyWith(hashtags: const []).descriptionWithHashtags,
      'A moon that cannot sleep.',
    );
  });

  test(
    'the upload sheet has every part, and skips an empty thumbnail hook',
    () {
      final sheet = meta.toUploadSheet();
      for (final part in [
        'TITLE\nSleepy Moon Lullaby',
        'DESCRIPTION\nA moon that cannot sleep.\n\n#lullaby #toddlers',
        'TAGS\nlullaby, sleepy moon',
        'THUMBNAIL TEXT\nMoon cannot sleep',
      ]) {
        expect(sheet, contains(part));
      }
      expect(
        meta.copyWith(thumbnailText: '').toUploadSheet(),
        isNot(contains('THUMBNAIL')),
      );
    },
  );
}
