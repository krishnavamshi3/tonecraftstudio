import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/design_system/confirm_dialog.dart';

void main() {
  Future<bool?> open(WidgetTester tester, String tapLabel) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await confirmAction(
                  context,
                  title: 'Log out?',
                  message: 'Are you sure?',
                  confirmLabel: 'Log out',
                );
              },
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Log out?'), findsOneWidget);
    await tester.tap(find.text(tapLabel));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('confirm resolves true', (tester) async {
    expect(await open(tester, 'Log out'), isTrue);
  });

  testWidgets('cancel resolves false', (tester) async {
    expect(await open(tester, 'Cancel'), isFalse);
  });

  testWidgets('dismissing by tapping the barrier resolves false', (
    tester,
  ) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await confirmAction(
              context,
              title: 'Delete?',
              message: 'm',
              confirmLabel: 'Delete',
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });
}
