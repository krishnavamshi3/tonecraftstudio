import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/admin/presentation/admin_allowlist_page.dart';
import '../../features/admin/presentation/admin_providers.dart';
import '../../features/auth/presentation/access_denied_page.dart';
import '../../features/auth/presentation/auth_providers.dart';
import '../../features/auth/presentation/sign_in_page.dart';
import '../../features/character_vault/presentation/character_editor_page.dart';
import '../../features/character_vault/presentation/character_vault_page.dart';
import '../../features/character_vault/presentation/move_to_global_page.dart';
import '../../features/location_vault/presentation/location_editor_page.dart';
import '../../features/location_vault/presentation/location_vault_page.dart';
import '../../features/profile/presentation/profile_page.dart';
import '../../features/project_studio/presentation/project_detail_page.dart';
import '../../features/project_studio/presentation/project_studio_page.dart';
import '../../features/usage/presentation/usage_page.dart';
import '../../features/status/presentation/pages/status_page.dart';

/// Central router with the auth + allowlist guard. The redirect decision is a
/// pure function ([resolveAuthRedirect]) so it is unit-tested without Firebase.
final appRouterProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(authStateProvider, (_, __) => refresh.value++);
  ref.listen(accessDecisionProvider, (_, __) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: ProjectStudioPage.routePath,
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authStateProvider);
      final access = ref.read(accessDecisionProvider);
      final signedIn = auth.valueOrNull != null;
      return resolveAuthRedirect(
        location: state.matchedLocation,
        authResolved: !auth.isLoading,
        signedIn: signedIn,
        accessResolved: signedIn && !access.isLoading,
        accessAllowed: access.valueOrNull?.isAllowed ?? false,
      );
    },
    routes: [
      GoRoute(
        path: SignInPage.routePath,
        name: SignInPage.routeName,
        builder: (context, state) => const SignInPage(),
      ),
      GoRoute(
        path: AccessDeniedPage.routePath,
        name: AccessDeniedPage.routeName,
        builder: (context, state) => const AccessDeniedPage(),
      ),
      GoRoute(
        path: ProjectStudioPage.routePath,
        name: ProjectStudioPage.routeName,
        builder: (context, state) => const ProjectStudioPage(),
      ),
      GoRoute(
        path: ProjectDetailPage.routePath,
        name: ProjectDetailPage.routeName,
        builder: (context, state) =>
            ProjectDetailPage(projectId: state.pathParameters['id'] ?? ''),
        routes: [
          // script | cast | scenes | export | details | credits
          GoRoute(
            path: ':step',
            name: 'project-step',
            builder: (context, state) => ProjectStepPage(
              projectId: state.pathParameters['id'] ?? '',
              slug: state.pathParameters['step'] ?? '',
            ),
          ),
        ],
      ),
      GoRoute(
        path: CharacterVaultPage.routePath,
        name: CharacterVaultPage.routeName,
        builder: (context, state) => const CharacterVaultPage(),
      ),
      // Literal 'move' must precede the ':id' editor route.
      GoRoute(
        path: MoveToGlobalPage.routePath,
        name: MoveToGlobalPage.routeName,
        builder: (context, state) => const MoveToGlobalPage(),
      ),
      GoRoute(
        path: '${CharacterEditorPage.routeBase}/:id',
        name: 'character-editor',
        builder: (context, state) => CharacterEditorPage(
          characterId: state.pathParameters['id'] ?? CharacterEditorPage.newId,
          projectId: state.uri.queryParameters['project'],
          fromCharacterId: state.uri.queryParameters['from'],
        ),
      ),
      GoRoute(
        path: LocationVaultPage.routePath,
        name: LocationVaultPage.routeName,
        builder: (context, state) => const LocationVaultPage(),
      ),
      GoRoute(
        path: '${LocationEditorPage.routeBase}/:id',
        name: 'location-editor',
        builder: (context, state) => LocationEditorPage(
          locationId: state.pathParameters['id'] ?? LocationEditorPage.newId,
          projectId: state.uri.queryParameters['project'],
        ),
      ),
      GoRoute(
        path: AdminAllowlistPage.routePath,
        name: AdminAllowlistPage.routeName,
        // Admin-only: a non-admin who reaches /admin is bounced to the studio.
        redirect: (context, state) =>
            ref.read(isAdminProvider) ? null : ProjectStudioPage.routePath,
        builder: (context, state) => const AdminAllowlistPage(),
      ),
      GoRoute(
        path: ProfilePage.routePath,
        name: ProfilePage.routeName,
        builder: (context, state) => const ProfilePage(),
      ),
      GoRoute(
        path: UsagePage.routePath,
        name: UsagePage.routeName,
        builder: (context, state) => const UsagePage(),
      ),
      GoRoute(
        path: StatusPage.routePath,
        name: StatusPage.routeName,
        builder: (context, state) => const StatusPage(),
      ),
    ],
  );
});
