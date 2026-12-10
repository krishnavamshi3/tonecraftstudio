import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/status/presentation/pages/status_page.dart';

/// Central router. An auth-guard redirect is added in Phase 1 once Firebase
/// Auth + the allowlist gate land.
final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: StatusPage.routePath,
    routes: [
      GoRoute(
        path: StatusPage.routePath,
        name: StatusPage.routeName,
        builder: (context, state) => const StatusPage(),
      ),
    ],
  );
});
