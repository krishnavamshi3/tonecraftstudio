import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';

import 'auth_providers.dart';

/// Private studio sign-in. Google is the only identity provider (invite-only).
class SignInPage extends ConsumerWidget {
  const SignInPage({super.key});

  static const routePath = '/sign-in';
  static const routeName = 'signIn';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(signInControllerProvider);
    final theme = Theme.of(context);

    ref.listen(signInControllerProvider, (_, next) {
      if (next is AsyncError) {
        final f = next.error;
        final msg = f is Failure ? f.message : 'Sign-in failed.';
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(msg)));
      }
    });

    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.movie_filter_outlined,
                  size: 56,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text('ToneCraft', style: theme.textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text(
                  'Private AI nursery-rhyme video studio',
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),
                FilledButton.icon(
                  onPressed: state.isLoading
                      ? null
                      : () => ref
                            .read(signInControllerProvider.notifier)
                            .signInWithGoogle(),
                  icon: state.isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login),
                  label: const Text('Continue with Google'),
                ),
                const SizedBox(height: 12),
                Text(
                  'Access is invite-only. Ask the studio admin to add your Google account.',
                  style: theme.textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
