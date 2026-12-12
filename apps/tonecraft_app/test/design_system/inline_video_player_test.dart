import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/design_system/video/inline_video_player.dart';

void main() {
  group('isPlayableVideoUrl', () {
    test('accepts absolute http(s) URLs with a host', () {
      expect(
        isPlayableVideoUrl('https://store.googleapis.com/clip.mp4'),
        isTrue,
      );
      expect(isPlayableVideoUrl('http://localhost:8080/a.mp4'), isTrue);
    });

    test('rejects null, empty, and non-http sources', () {
      expect(isPlayableVideoUrl(null), isFalse);
      expect(isPlayableVideoUrl(''), isFalse);
      expect(isPlayableVideoUrl('   '), isFalse);
      expect(isPlayableVideoUrl('clip.mp4'), isFalse); // relative, no scheme
      expect(isPlayableVideoUrl('ftp://host/clip.mp4'), isFalse);
      expect(isPlayableVideoUrl('https://'), isFalse); // no host
    });
  });

  testWidgets(
    'renders the poster with a tap-to-play affordance and no controller',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: InlineVideoPlayer(
              url: 'https://store/clip.mp4',
              aspectRatio: 16 / 9,
              // Null poster -> neutral panel, so the test touches no network.
              posterUrl: null,
            ),
          ),
        ),
      );

      // Lazy: the play button is shown; no spinner, no error — nothing is
      // initialized until the user taps (so a page of clips stays cheap).
      expect(find.byTooltip('Play'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byIcon(Icons.error_outline), findsNothing);
    },
  );
}
