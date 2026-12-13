import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

void main() {
  test('1–2 plain characters: fast image model', () {
    final a = adviseSceneModels(const SceneInputs(characters: 2));
    expect(a.imageModelId, 'gemini-3.1-flash-lite-image');
    expect(a.warnings, isEmpty);
  });

  test('3–4 characters: Pro; final frame with 3+: Nano Banana 3', () {
    expect(
      adviseSceneModels(const SceneInputs(characters: 3)).imageModelId,
      'gemini-3-pro-image',
    );
    expect(
      adviseSceneModels(
        const SceneInputs(characters: 3, tier: 'final'),
      ).imageModelId,
      'gemini-nano-banana-3',
    );
  });

  test('a group image upgrades past Flash Lite even with 2 refs', () {
    final a = adviseSceneModels(const SceneInputs(characters: 2, groups: 1));
    expect(a.imageModelId, 'gemini-3-pro-image');
  });

  test('warns when more characters than the models can hold', () {
    final a = adviseSceneModels(const SceneInputs(characters: 5));
    expect(a.warnings.length, 2); // frame cap (4) and Omni cap (2)
    expect(a.warnings.join(' '), contains('group character'));
  });

  test('warns when extending a scene longer than 10 s', () {
    final a = adviseSceneModels(
      const SceneInputs(characters: 1, extendsPrevious: true, durationSec: 12),
    );
    expect(a.warnings.single, contains('10 s'));
  });

  test('video advice is the stable Omni model', () {
    expect(
      adviseSceneModels(const SceneInputs(characters: 1)).videoModelId,
      'gemini-omni-1.2-flash',
    );
  });
}
