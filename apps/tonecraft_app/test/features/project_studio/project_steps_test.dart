import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_steps.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

Project _project({
  String? script,
  List<String> cast = const [],
  int scenes = 0,
}) => Project(
  id: 'p1',
  ownerId: 'u1',
  title: 'T',
  concept: '',
  visualStyle: 's',
  targetAge: '2-5',
  castCharacterIds: cast,
  deliverables: const Deliverables(),
  approvedForGeneration: false,
  sceneCount: scenes,
  scriptText: script,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  test('a fresh project only enables the first step', () {
    final p = ProjectProgress(_project());
    expect(p.current, ProjectStep.script);
    expect(p.isEnabled(ProjectStep.script), isTrue);
    expect(p.isEnabled(ProjectStep.cast), isFalse);
    expect(p.isEnabled(ProjectStep.scenes), isFalse);
    // Export is optional and never locked: clips can always be downloaded.
    expect(p.isEnabled(ProjectStep.export), isTrue);
    expect(p.current, ProjectStep.script);
    expect(p.doneCount, 0);
  });

  test(
    'completing a step unlocks the next and keeps earlier ones editable',
    () {
      final p = ProjectProgress(_project(script: 'Twinkle twinkle'));
      expect(p.isDone(ProjectStep.script), isTrue);
      expect(p.current, ProjectStep.cast);
      expect(p.isEnabled(ProjectStep.script), isTrue);
      expect(p.isEnabled(ProjectStep.cast), isTrue);
      expect(p.isEnabled(ProjectStep.scenes), isFalse);
      expect(p.lockedReason(ProjectStep.scenes), contains('Characters'));
    },
  );

  test('step paths round-trip', () {
    for (final s in ProjectStep.values) {
      expect(ProjectStep.fromPath(s.path), s);
    }
    expect(ProjectStep.fromPath('nope'), isNull);
  });
}
