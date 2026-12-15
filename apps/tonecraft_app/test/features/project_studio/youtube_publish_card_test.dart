import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/youtube_publish_card.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../support/fakes.dart';

const _short = ProjectOutput(
  url: 'https://storage.googleapis.com/b/outputs/p1_short.mp4',
  filename: 'p1_short.mp4',
  durationSec: 40,
  mode: '9:16 Short',
  renderedAt: '2026-12-14T10:00:00Z',
);

Future<void> _pump(
  WidgetTester tester,
  FakeYoutubePublish repo, {
  String title = 'The Sleepy Moon',
}) async {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [youtubePublishRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: YoutubePublishCard(
              projectId: 'p1',
              outputs: const ProjectOutputs(short9x16: _short),
              title: () => title,
              description: () => 'A bedtime song.',
              tags: () => const ['kids', 'lullaby'],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

FilledButton _publishButton(WidgetTester tester) => tester.widget<FilledButton>(
  find.byKey(const ValueKey('youtube-publish-button')),
);

void main() {
  testWidgets('says so when the server has no YouTube credentials', (
    tester,
  ) async {
    await _pump(
      tester,
      FakeYoutubePublish(
        link: const YoutubeLinkStatus(configured: false, connected: false),
      ),
    );
    expect(
      find.byKey(const ValueKey('youtube-not-configured')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('youtube-connect')), findsNothing);
  });

  testWidgets('offers to connect first, and can re-check', (tester) async {
    final repo = FakeYoutubePublish(
      link: const YoutubeLinkStatus(configured: true, connected: false),
    );
    await _pump(tester, repo);
    expect(find.byKey(const ValueKey('youtube-connect')), findsOneWidget);
    expect(find.byKey(const ValueKey('youtube-publish-button')), findsNothing);
    repo.link = const YoutubeLinkStatus(configured: true, connected: true);
    await tester.tap(find.byKey(const ValueKey('youtube-refresh')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('youtube-publish-button')),
      findsOneWidget,
    );
  });

  testWidgets('the kids answer is required and never assumed', (tester) async {
    final repo = FakeYoutubePublish();
    await _pump(tester, repo);
    expect(_publishButton(tester).onPressed, isNull);
    expect(
      find.text('Say whether this video is made for kids.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('kids-yes')));
    await tester.pump();
    expect(_publishButton(tester).onPressed, isNotNull);
    expect(repo.published, isEmpty);
  });

  testWidgets('needs a title before it can upload', (tester) async {
    await _pump(tester, FakeYoutubePublish(), title: '  ');
    await tester.tap(find.byKey(const ValueKey('kids-no')));
    await tester.pump();
    expect(_publishButton(tester).onPressed, isNull);
    expect(
      find.text('Write the title and description above first.'),
      findsOneWidget,
    );
  });

  testWidgets('uploads as private by default after a confirmation', (
    tester,
  ) async {
    final repo = FakeYoutubePublish();
    await _pump(tester, repo);
    await tester.tap(find.byKey(const ValueKey('kids-yes')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('youtube-publish-button')));
    await tester.pumpAndSettle();
    expect(find.text('Upload to YouTube?'), findsOneWidget);
    expect(repo.published, isEmpty); // nothing sent until confirmed
    await tester.tap(find.byKey(const ValueKey('confirm-publish')));
    await tester.pumpAndSettle();
    final req = repo.published.single;
    expect(req.privacy, YoutubePrivacy.private);
    expect(req.madeForKids, isTrue);
    expect(req.publishAt, isNull);
    expect(req.videoUrl, _short.url);
    expect(req.tags, ['kids', 'lullaby']);
    expect(find.byKey(const ValueKey('youtube-result')), findsOneWidget);
    expect(find.text('Uploaded as private.'), findsOneWidget);
  });

  testWidgets('cancelling the confirmation uploads nothing', (tester) async {
    final repo = FakeYoutubePublish();
    await _pump(tester, repo);
    await tester.tap(find.byKey(const ValueKey('kids-no')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('youtube-publish-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repo.published, isEmpty);
  });

  testWidgets('public-now gets its own warning', (tester) async {
    final repo = FakeYoutubePublish();
    await _pump(tester, repo);
    await tester.tap(find.byKey(const ValueKey('kids-yes')));
    await tester.tap(find.text('Public'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('youtube-publish-button')));
    await tester.pumpAndSettle();
    expect(find.text('Publish publicly now?'), findsOneWidget);
  });

  testWidgets('tells the creator when YouTube kept it private', (tester) async {
    final repo = FakeYoutubePublish()
      ..result = const Result.ok(
        PublishedVideo(
          videoId: 'vid1',
          url: 'https://youtu.be/vid1',
          privacyStatus: 'private',
        ),
      );
    await _pump(tester, repo);
    await tester.tap(find.byKey(const ValueKey('kids-yes')));
    await tester.tap(find.text('Public'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('youtube-publish-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-publish')));
    await tester.pumpAndSettle();
    expect(repo.published.single.privacy, YoutubePrivacy.public);
    expect(
      find.byKey(const ValueKey('youtube-locked-private')),
      findsOneWidget,
    );
    expect(find.text('Uploaded as private.'), findsOneWidget);
  });

  testWidgets('a failure shows its message and uploads nothing more', (
    tester,
  ) async {
    final repo = FakeYoutubePublish()
      ..result = const Result.err(
        ServerFailure(
          'Today’s YouTube upload allowance is used up.',
          code: 'youtube_quota',
        ),
      );
    await _pump(tester, repo);
    await tester.tap(find.byKey(const ValueKey('kids-no')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('youtube-publish-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-publish')));
    await tester.pumpAndSettle();
    expect(find.textContaining('allowance is used up'), findsOneWidget);
    expect(find.byKey(const ValueKey('youtube-result')), findsNothing);
  });

  testWidgets('disconnect unlinks and returns to the connect prompt', (
    tester,
  ) async {
    final repo = FakeYoutubePublish();
    await _pump(tester, repo);
    await tester.tap(find.byKey(const ValueKey('youtube-disconnect')));
    await tester.pumpAndSettle();
    expect(repo.disconnects, 1);
    expect(find.byKey(const ValueKey('youtube-connect')), findsOneWidget);
  });
}
