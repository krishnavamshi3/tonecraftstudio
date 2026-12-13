import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tonecraft_app/design_system/app_shell.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/auth/presentation/google_sign_in_button.dart';

Widget _app(Widget home, {List<RouteBase> extra = const []}) {
  final router = GoRouter(
    initialLocation: '/start',
    routes: [
      GoRoute(path: '/start', builder: (_, __) => home),
      GoRoute(path: dashboardPath, builder: (_, __) => const Text('DASH')),
      ...extra,
    ],
  );
  return ProviderScope(
    overrides: [authStateProvider.overrideWith((_) => const Stream.empty())],
    child: MaterialApp.router(routerConfig: router),
  );
}

void main() {
  testWidgets('Google button shows branded label and fires onPressed', (
    t,
  ) async {
    var taps = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GoogleSignInButton(onPressed: () => taps++)),
      ),
    );
    expect(find.text('Sign in with Google'), findsOneWidget);
    await t.tap(find.byType(OutlinedButton));
    expect(taps, 1);
  });

  testWidgets('compact shell opens a drawer with the three destinations', (
    t,
  ) async {
    t.view.physicalSize = const Size(500, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      _app(
        const AppShell(
          title: 'X',
          currentPath: dashboardPath,
          body: SizedBox(),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Open navigation menu'));
    await t.pumpAndSettle();
    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Global Characters'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('Log out'), findsNothing); // logout lives in Profile
  });

  testWidgets('expanded shell shows a permanent drawer', (t) async {
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      _app(
        const AppShell(
          title: 'X',
          currentPath: dashboardPath,
          body: SizedBox(),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Global Characters'), findsOneWidget);
    expect(find.byTooltip('Open navigation menu'), findsNothing);
  });

  testWidgets('back button falls back to dashboard when nothing to pop', (
    t,
  ) async {
    await t.pumpWidget(
      _app(Scaffold(appBar: AppBar(leading: const BackOrDashboardButton()))),
    );
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('DASH'), findsOneWidget);
  });
}
