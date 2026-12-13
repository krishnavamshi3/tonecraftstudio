import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/confirm_dialog.dart';
import 'auth_providers.dart';

/// Shown when a signed-in Google account is not on the allowlist (or is paused).
class AccessDeniedPage extends ConsumerWidget {
  const AccessDeniedPage({super.key});

  static const routePath = '/access-denied';
  static const routeName = 'accessDenied';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).valueOrNull;
    final theme = Theme.of(context);

    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 56,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(height: 16),
                Text('Access pending', style: theme.textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text(
                  user == null
                      ? 'This account is not approved for the studio.'
                      : '${user.email} is not on the studio allowlist yet.',
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: () async {
                    final ok = await confirmAction(
                      context,
                      title: 'Sign out?',
                      message: 'You will need to sign in with Google again.',
                      confirmLabel: 'Sign out',
                    );
                    if (ok) {
                      await ref
                          .read(signInControllerProvider.notifier)
                          .signOut();
                    }
                  },
                  icon: const Icon(Icons.logout),
                  label: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
