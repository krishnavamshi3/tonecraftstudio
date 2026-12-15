import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_options.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

void main() {
  test('FrameTarget maps to and from deliverables', () {
    for (final t in FrameTarget.values) {
      final d = t.applyTo(const Deliverables());
      expect(FrameTarget.fromDeliverables(d), t);
    }
    final audio = FrameTarget.audioOnly.applyTo(const Deliverables());
    expect(audio.generate16x9, isFalse);
    expect(audio.generate9x16, isFalse);
  });

  test('ProjectType wire round-trip and flow', () {
    for (final t in ProjectType.values) {
      expect(ProjectType.fromWire(t.wire), t);
    }
    expect(ProjectType.rhyme.flow, ProductionFlow.songLyrics);
    expect(ProjectType.longStory.flow, ProductionFlow.storyVoiceover);
  });

  test('Shorts project types are 9:16-only with a 20–120 s window', () {
    expect(ProjectType.fromWire('rhyme_short'), ProjectType.rhymeShort);
    expect(ProjectType.fromWire('story_short'), ProjectType.storyShort);
    expect(ProjectType.rhymeShort.flow, ProductionFlow.songLyrics);
    expect(ProjectType.storyShort.flow, ProductionFlow.storyVoiceover);
    expect(ProjectType.values.where((t) => t.isShort), [
      ProjectType.rhymeShort,
      ProjectType.storyShort,
    ]);
    expect(ProjectType.shortMinDurationSec, 20);
    expect(ProjectType.shortMaxDurationSec, 120);
  });

  test('countWords', () {
    expect(countWords('  '), 0);
    expect(countWords('one two\nthree'), 3);
  });

  testWidgets('ConceptField shows word count and copy icon', (tester) async {
    final c = TextEditingController(text: 'twinkle twinkle star');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ConceptField(controller: c)),
      ),
    );
    expect(find.text('3 / $kConceptMaxWords words'), findsOneWidget);
    expect(find.byIcon(Icons.copy_rounded), findsOneWidget);
  });
}
