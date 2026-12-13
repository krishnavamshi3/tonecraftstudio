import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_steps.dart';
import 'package:tonecraft_app/features/project_studio/presentation/song_steps.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../support/fakes.dart';

const _tct = '''Type: transcript
Version: 1
Duration: 20

[00:00.0-00:06.0] instrumental | Opening Music
[00:06.0-00:14.0] lullaby | Verse 1 | Twinkle twinkle little star
[00:14.0-00:20.0] humming | Hook
''';

const _audio = AudioAsset(
  id: 'a1',
  filename: 'a.mp3',
  originalName: 'a.mp3',
  url: 'https://x/a.mp3',
  durationSec: 20,
  mimeType: 'audio/mpeg',
);

Project _p({
  ProjectType? type = ProjectType.rhyme,
  String? script,
  String? transcript,
  AudioAsset? audio,
}) => Project(
  id: 'p1',
  ownerId: 'uid-1',
  title: 'T',
  concept: '',
  visualStyle: 's',
  targetAge: 'a',
  castCharacterIds: const [],
  deliverables: const Deliverables(),
  approvedForGeneration: false,
  sceneCount: 0,
  projectType: type,
  scriptText: script,
  transcriptText: transcript,
  audio: audio,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  group('song flow steps', () {
    test('rhyme/song get a transcript step; stories and legacy do not', () {
      expect(ProjectProgress(_p()).steps, contains(ProjectStep.transcript));
      expect(
        ProjectProgress(_p(type: ProjectType.song)).steps,
        contains(ProjectStep.transcript),
      );
      expect(
        ProjectProgress(_p(type: ProjectType.shortStory)).steps,
        isNot(contains(ProjectStep.transcript)),
      );
      expect(
        ProjectProgress(_p(type: null)).steps,
        isNot(contains(ProjectStep.transcript)),
      );
    });

    test('lyrics & audio needs BOTH; transcript needs the timed format', () {
      expect(
        ProjectProgress(_p(script: 'la la')).isDone(ProjectStep.script),
        isFalse,
      );
      expect(
        ProjectProgress(_p(audio: _audio)).isDone(ProjectStep.script),
        isFalse,
      );
      final both = ProjectProgress(_p(script: 'la', audio: _audio));
      expect(both.isDone(ProjectStep.script), isTrue);
      expect(both.current, ProjectStep.transcript);
      expect(both.isEnabled(ProjectStep.cast), isFalse);
      expect(both.title(ProjectStep.script), 'Lyrics & audio');

      final legacy = _p(script: 'la', audio: _audio, transcript: 'old text');
      expect(ProjectProgress(legacy).isDone(ProjectStep.transcript), isFalse);
      final timed = _p(script: 'la', audio: _audio, transcript: _tct);
      expect(ProjectProgress(timed).isDone(ProjectStep.transcript), isTrue);
      expect(ProjectProgress(timed).current, ProjectStep.cast);
    });

    test('a legacy/story project keeps the original combined behaviour', () {
      final legacy = ProjectProgress(_p(type: null, script: 'x'));
      expect(legacy.isDone(ProjectStep.script), isTrue);
      expect(legacy.title(ProjectStep.script), 'Audio & script');
    });
  });

  test('parseTranscriptForDisplay reads kinds, times and text', () {
    final segs = parseTranscriptForDisplay(_tct);
    expect(segs.map((s) => s.kind), [
      TranscriptKind.instrumental,
      TranscriptKind.lullaby,
      TranscriptKind.humming,
    ]);
    expect(segs[1].durationSec, 8);
    expect(segs[1].text, 'Twinkle twinkle little star');
    expect(isTctText(_tct), isTrue);
    expect(isTctText('[00:00 - 00:06] old'), isFalse);
  });

  group('controller', () {
    ProviderContainer container(
      FakeProjectRepository repo,
      FakeFormatValidationRepository fmt,
    ) {
      final c = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(tUser)),
          projectRepositoryProvider.overrideWithValue(repo),
          formatValidationRepositoryProvider.overrideWithValue(fmt),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('saveTranscript saves only when the server says valid', () async {
      final repo = FakeProjectRepository();
      final fmt = FakeFormatValidationRepository();
      final c = container(repo, fmt);
      await c.read(authStateProvider.future);
      final ctl = c.read(projectStudioControllerProvider.notifier);

      await ctl.saveTranscript(_p(audio: _audio), _tct);
      expect(repo.updated.single.transcriptText, _tct);

      repo.updated.clear();
      fmt.report = const FormatReport(
        valid: false,
        issues: [FormatIssue(line: 6, message: 'Gap before segment')],
      );
      final r = await ctl.saveTranscript(_p(audio: _audio), 'bad');
      expect(r.isOk, isTrue); // the call worked; the report says invalid
      expect(repo.updated, isEmpty);
    });

    test('saveLyrics trims and persists', () async {
      final repo = FakeProjectRepository();
      final c = container(repo, FakeFormatValidationRepository());
      await c.read(authStateProvider.future);
      await c
          .read(projectStudioControllerProvider.notifier)
          .saveLyrics(_p(), '  Twinkle  \n');
      expect(repo.updated.single.scriptText, 'Twinkle');
    });
  });

  group('widgets', () {
    Widget host(Widget child, ProviderContainer c) => UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );

    testWidgets(
      'lyrics: Ideate is default; Done saves; audio needs saved lyrics',
      (tester) async {
        final c = ProviderContainer(
          overrides: [
            projectRepositoryProvider.overrideWithValue(
              FakeProjectRepository(),
            ),
          ],
        );
        addTearDown(c.dispose);
        await tester.pumpWidget(
          host(
            SongLyricsAudioStep(
              project: _p(),
              busy: false,
              onUploadAudio: () {},
              onGenerateSong: () {},
            ),
            c,
          ),
        );
        OutlinedButton gen() => tester.widget(
          find.widgetWithText(OutlinedButton, 'Generate audio from lyrics'),
        );
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Ideate'))
              .selected,
          isTrue,
        );
        expect(find.text('Generate lyrics'), findsOneWidget);
        expect(find.text('Done'), findsNothing); // no draft yet
        expect(gen().onPressed, isNull);
        expect(find.text('Upload lyrics file'), findsNothing); // Manual only
      },
    );

    testWidgets('lyrics: Generate sends notes, shows the draft; Done is gated', (
      tester,
    ) async {
      final gen = FakeScriptGenerationRepository();
      final c = ProviderContainer(
        overrides: [
          projectRepositoryProvider.overrideWithValue(FakeProjectRepository()),
          scriptGenerationRepositoryProvider.overrideWithValue(gen),
        ],
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        host(
          SongLyricsAudioStep(
            project: _p(),
            busy: false,
            onUploadAudio: () {},
            onGenerateSong: () {},
          ),
          c,
        ),
      );
      await tester.enterText(
        find.widgetWithText(
          TextField,
          'Your thoughts on the lyrics (optional)',
        ),
        'gentle lullaby',
      );
      await tester.tap(find.text('Generate lyrics'));
      await tester.pumpAndSettle();
      expect(gen.docTypes, ['lyric']);
      expect(gen.lastUserNotes, 'gentle lullaby');
      expect(gen.lastCurrentScript, isNull);
      expect(find.text('Review & edit the lyrics'), findsOneWidget);
      // First-draft inputs give way to the revise box.
      expect(find.text('Generate lyrics'), findsNothing);
      expect(find.text('Generate a new draft'), findsNothing);
      // The draft differs from what is saved, so Done is enabled; audio is not.
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Done'))
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Generate audio from lyrics'),
            )
            .onPressed,
        isNull,
      );

      // Revising sends the current draft + the requested changes.
      await tester.enterText(
        find.widgetWithText(TextField, 'Ask AI to change the lyrics'),
        'shorter chorus',
      );
      await tester.pump();
      await tester.ensureVisible(find.text('Revise with AI'));
      await tester.tap(find.text('Revise with AI'));
      await tester.pumpAndSettle();
      expect(gen.lastUserNotes, 'shorter chorus');
      expect(gen.lastCurrentScript, contains('Twinkle'));
    });

    testWidgets('lyrics: Manual offers template download + upload', (
      tester,
    ) async {
      final saver = FakeTextFileSaver();
      final c = ProviderContainer(
        overrides: [
          projectRepositoryProvider.overrideWithValue(FakeProjectRepository()),
          textFileSaverProvider.overrideWithValue(saver),
        ],
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        host(
          SongLyricsAudioStep(
            project: _p(),
            busy: false,
            onUploadAudio: () {},
            onGenerateSong: () {},
          ),
          c,
        ),
      );
      await tester.tap(find.widgetWithText(ChoiceChip, 'Manual'));
      await tester.pump();
      expect(find.text('Generate lyrics'), findsNothing);
      expect(find.text('Upload lyrics file'), findsOneWidget);
      await tester.tap(find.text('Download template (.txt)'));
      await tester.pumpAndSettle();
      final file = saver.saved['tonecraft-lyrics-template.txt'];
      expect(file, startsWith('Type: lyric'));
      expect(file, contains('[Chorus]'));
    });

    testWidgets('transcript step lists timed, typed segments', (tester) async {
      final c = ProviderContainer(
        overrides: [
          projectRepositoryProvider.overrideWithValue(FakeProjectRepository()),
        ],
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        host(
          SongTranscriptStep(
            project: _p(script: 'la', audio: _audio, transcript: _tct),
            busy: false,
            onTranscribe: () {},
          ),
          c,
        ),
      );
      expect(find.text('Twinkle twinkle little star'), findsOneWidget);
      expect(find.textContaining('Humming'), findsOneWidget);
      expect(find.textContaining('(8.0s)'), findsOneWidget);
      expect(find.textContaining('3 timed segments'), findsOneWidget);
    });

    testWidgets('transcript step asks for audio first', (tester) async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        host(
          SongTranscriptStep(project: _p(), busy: false, onTranscribe: () {}),
          c,
        ),
      );
      expect(
        find.textContaining('Add the lyrics and audio first'),
        findsOneWidget,
      );
    });
  });
}
