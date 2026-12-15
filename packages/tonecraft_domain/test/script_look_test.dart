import 'package:test/test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

void main() {
  const script =
      'Type: storyscript\nVersion: 1\nTitle: T\n'
      'Look: pastel room, amber lamp, blue moonlight\nCast: @Mimi\n\n'
      '[Scene 1: A]\nDuration: 6\nSetting: Look: not this one\n';

  test('reads the header Look line only', () {
    expect(scriptLook(script), 'pastel room, amber lamp, blue moonlight');
  });

  test('blank when the script has no Look', () {
    expect(
      scriptLook('Type: storyscript\nVersion: 1\n[Scene 1: A]\nLook: x'),
      '',
    );
  });

  test('withLook replaces the bible and keeps the rest', () {
    const old = ProjectMemory(
      worldBible: 'old',
      characterContinuity: 'cc',
      storyArcSummary: 'arc',
    );
    final m = ProjectMemory.withLook(old, 'new look')!;
    expect(m.worldBible, 'new look');
    expect(m.characterContinuity, 'cc');
    expect(ProjectMemory.withLook(old, ' '), old);
    expect(ProjectMemory.withLook(null, 'x')!.worldBible, 'x');
  });
}
