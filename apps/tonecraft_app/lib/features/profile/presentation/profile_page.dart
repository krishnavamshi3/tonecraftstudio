import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design_system/app_shell.dart';
import '../../../design_system/confirm_dialog.dart';
import '../../admin/presentation/admin_allowlist_page.dart';
import '../../admin/presentation/admin_providers.dart';
import '../../auth/presentation/auth_providers.dart';

/// Account page: who is signed in, access management (admin only) and logout.
class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  static const routePath = profilePath;
  static const routeName = 'profile';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).valueOrNull;
    final isAdmin = ref.watch(isAdminProvider);
    final theme = Theme.of(context);

    return AppShell(
      title: 'Profile',
      currentPath: routePath,
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 32,
                            backgroundImage: user?.photoUrl != null
                                ? NetworkImage(user!.photoUrl!)
                                : null,
                            child: user?.photoUrl == null
                                ? const Icon(Icons.person, size: 32)
                                : null,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  user?.displayName?.isNotEmpty == true
                                      ? user!.displayName!
                                      : 'Signed in',
                                  style: theme.textTheme.titleLarge,
                                ),
                                Text(
                                  user?.email ?? '',
                                  style: theme.textTheme.bodyMedium,
                                ),
                                if (isAdmin) ...[
                                  const SizedBox(height: 8),
                                  const Chip(
                                    avatar: Icon(
                                      Icons.admin_panel_settings_outlined,
                                      size: 16,
                                    ),
                                    label: Text('Admin'),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Column(
                      children: [
                        if (isAdmin)
                          ListTile(
                            leading: const Icon(
                              Icons.admin_panel_settings_outlined,
                            ),
                            title: const Text('Access Management'),
                            subtitle: const Text(
                              'Invite, pause or remove studio users',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            // push (not go) so Back returns to Profile.
                            onTap: () =>
                                context.push(AdminAllowlistPage.routePath),
                          ),
                        if (isAdmin) const Divider(height: 1),
                        ListTile(
                          leading: Icon(
                            Icons.logout,
                            color: theme.colorScheme.error,
                          ),
                          title: Text(
                            'Log out',
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                          onTap: () => _confirmLogout(context, ref),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final ok = await confirmAction(
      context,
      title: 'Log out?',
      message: 'You will need to sign in with Google again.',
      confirmLabel: 'Log out',
    );
    if (ok) {
      await ref.read(signInControllerProvider.notifier).signOut();
    }
  }
}
