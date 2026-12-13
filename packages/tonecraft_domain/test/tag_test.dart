import 'package:test/test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

void main() {
  test('make derives CamelCase handles', () {
    expect(Tag.make('Mimi'), '@Mimi');
    expect(Tag.make('living room'), '@LivingRoom');
    expect(Tag.make('  '), '');
    expect(Tag.make('123'), '');
  });

  test('extract + unresolved are case-insensitive and skip emails', () {
    expect(Tag.extract('hi @Mimi and @mimi, a@b.com @Teddy'), [
      '@Mimi',
      '@Teddy',
    ]);
    expect(Tag.unresolved('@Mimi @Bob', {'mimi'}), ['@Bob']);
    expect(Tag.isValid('@Mimi'), isTrue);
    expect(Tag.isValid('Mimi'), isFalse);
  });

  test('Character.handle falls back to the name', () {
    final now = DateTime(2026);
    Character c(String tag) => Character(
      id: 'c',
      ownerId: 'u',
      name: 'Mimi',
      tag: tag,
      source: CharacterSource.uploaded,
      styleDna: '',
      lipSyncStyle: '',
      accentColor: '#000',
      images: const [],
      usedInProjects: 0,
      createdAt: now,
      updatedAt: now,
    );
    expect(c('').handle, '@Mimi');
    expect(c('@MiMi2').handle, '@MiMi2');
  });
}
