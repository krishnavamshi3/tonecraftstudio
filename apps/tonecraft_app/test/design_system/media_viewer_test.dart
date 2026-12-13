import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/design_system/media/media_viewer.dart';

void main() {
  testWidgets(
    'tile is small; only the expand button opens the full-screen viewer',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => MediaTile(
                imageUrl: null,
                label: 'Draft',
                onOpen: () => showImageViewer(
                  context,
                  url: 'https://example.invalid/a.png',
                  title: 'Scene 1',
                ),
              ),
            ),
          ),
        ),
      );

      // Landscape tile never exceeds 260 px wide.
      expect(
        tester
            .getSize(
              find.descendant(
                of: find.byType(MediaTile),
                matching: find.byType(AspectRatio),
              ),
            )
            .width,
        lessThanOrEqualTo(260),
      );
      // Tapping the thumbnail itself does nothing...
      await tester.tap(find.text('Draft'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(InteractiveViewer), findsNothing);

      // ...only the expand button in the corner opens the viewer.
      await tester.tap(find.byTooltip('View full screen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('Scene 1'), findsOneWidget);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
    },
  );

  testWidgets('portrait tile is narrower than landscape', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaTile(imageUrl: null, aspectRatio: 9 / 16, onOpen: () {}),
        ),
      ),
    );
    expect(
      tester
          .getSize(
            find.descendant(
              of: find.byType(MediaTile),
              matching: find.byType(AspectRatio),
            ),
          )
          .width,
      lessThanOrEqualTo(150),
    );
  });
}
