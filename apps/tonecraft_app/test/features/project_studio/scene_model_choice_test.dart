import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a chosen model is saved and restored by a new instance', () async {
    final a = SceneModelChoice('scene_image_model/p1/scene_1');
    await a.ready;
    expect(a.state, isNull);
    await a.choose('gemini-3-pro-image');

    final b = SceneModelChoice('scene_image_model/p1/scene_1');
    await b.ready;
    expect(b.state, 'gemini-3-pro-image');
  });

  test(
    'choices are per project: same scene id in another project differs',
    () async {
      await SceneModelChoice(
        'scene_image_model/p1/scene_1',
      ).choose('gemini-3-pro-image');
      final other = SceneModelChoice('scene_image_model/p2/scene_1');
      await other.ready;
      expect(other.state, isNull);
    },
  );

  test('choosing null clears the saved value', () async {
    final a = SceneModelChoice('k');
    await a.choose('gemini-nano-banana-3');
    await a.choose(null);
    final b = SceneModelChoice('k');
    await b.ready;
    expect(b.state, isNull);
  });

  test('knownModel ignores ids we no longer offer (e.g. the old preview)', () {
    expect(knownModel('gemini-omni-flash-preview', kVideoModelOptions), isNull);
    expect(
      knownModel('gemini-omni-1.2-flash', kVideoModelOptions),
      'gemini-omni-1.2-flash',
    );
  });
}
