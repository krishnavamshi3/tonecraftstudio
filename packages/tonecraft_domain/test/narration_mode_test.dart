import 'package:test/test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

void main() {
  test('wire strings round-trip and unknown/null decode to null', () {
    for (final m in NarrationMode.values) {
      expect(NarrationMode.fromWire(m.wire), m);
    }
    expect(NarrationMode.fromWire('epic'), isNull);
    expect(NarrationMode.fromWire(null), isNull);
  });

  test('flags per mode', () {
    expect(NarrationMode.musicOnly.hasSpeech, isFalse);
    expect(NarrationMode.narratorOnly.hasNarrator, isTrue);
    expect(NarrationMode.charactersSpeak.hasNarrator, isFalse);
    expect(NarrationMode.mixed.charactersSpeakOnCamera, isTrue);
    expect(NarrationMode.narratorOnly.charactersSpeakOnCamera, isFalse);
    expect(NarrationMode.musicOnly.charactersSpeakOnCamera, isFalse);
  });

  test('a project without a stored mode behaves as mixed', () {
    final p = Project(
      id: 'p',
      ownerId: 'u',
      title: 't',
      concept: '',
      visualStyle: 's',
      targetAge: '3',
      castCharacterIds: const [],
      deliverables: const Deliverables(),
      approvedForGeneration: false,
      sceneCount: 0,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    expect(p.narrationMode, isNull);
    expect(p.effectiveNarrationMode, NarrationMode.mixed);
    expect(
      p.copyWith(narrationMode: NarrationMode.musicOnly).effectiveNarrationMode,
      NarrationMode.musicOnly,
    );
  });
}
