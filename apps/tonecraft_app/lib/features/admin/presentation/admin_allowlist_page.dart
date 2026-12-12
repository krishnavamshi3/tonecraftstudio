import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import 'admin_providers.dart';

/// Admin-only screen to manage the invite-only allowlist: invite, pause/resume,
/// change role, and revoke accounts. Every action is enforced server-side by the
/// admin-gated `admin_allowlist` Function.
class AdminAllowlistPage extends ConsumerWidget {
  const AdminAllowlistPage({super.key});

  static const routePath = '/admin';
  static const routeName = 'admin';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listAsync = ref.watch(allowlistProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Access Management'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => ref.invalidate(allowlistProvider),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openInviteSheet(context, ref),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Invite'),
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(allowlistProvider),
        child: listAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => _ErrorState(
            message: e is Failure ? e.message : 'Could not load the allowlist.',
            onRetry: () => ref.invalidate(allowlistProvider),
          ),
          data: (users) {
            if (users.isEmpty) return const _EmptyAllowlist();
            final sorted = [...users]
              ..sort((a, b) => a.email.compareTo(b.email));
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              itemCount: sorted.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) => Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: _AllowedUserCard(user: sorted[i]),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _openInviteSheet(BuildContext context, WidgetRef ref) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => const _InviteSheet(),
    );
  }
}

class _AllowedUserCard extends ConsumerWidget {
  const _AllowedUserCard({required this.user});

  final AllowedUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final controller = ref.read(adminAllowlistControllerProvider.notifier);
    final busy = ref.watch(adminAllowlistControllerProvider).isLoading;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: user.active
                  ? theme.colorScheme.primaryContainer
                  : theme.colorScheme.surfaceContainerHighest,
              child: Icon(
                user.active ? Icons.person : Icons.pause,
                color: user.active
                    ? theme.colorScheme.onPrimaryContainer
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.email,
                    style: theme.textTheme.titleSmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _Tag(label: _roleLabel(user.role)),
                      _Tag(
                        label: user.active ? 'Active' : 'Paused',
                        tone: user.active ? _Tone.ok : _Tone.muted,
                      ),
                      if (user.note != null && user.note!.isNotEmpty)
                        Text(
                          user.note!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              enabled: !busy,
              tooltip: 'Manage',
              onSelected: (action) =>
                  _onAction(context, controller, action, user),
              itemBuilder: (context) => [
                if (user.active)
                  const PopupMenuItem(
                    value: 'pause',
                    child: ListTile(
                      leading: Icon(Icons.pause_circle_outline),
                      title: Text('Pause access'),
                    ),
                  )
                else
                  const PopupMenuItem(
                    value: 'resume',
                    child: ListTile(
                      leading: Icon(Icons.play_circle_outline),
                      title: Text('Resume access'),
                    ),
                  ),
                PopupMenuItem(
                  value: 'role',
                  child: ListTile(
                    leading: const Icon(Icons.swap_horiz),
                    title: Text(
                      user.role == UserRole.creator
                          ? 'Make viewer'
                          : 'Make creator',
                    ),
                  ),
                ),
                const PopupMenuItem(
                  value: 'revoke',
                  child: ListTile(
                    leading: Icon(Icons.person_remove_alt_1, color: Colors.red),
                    title: Text('Revoke', style: TextStyle(color: Colors.red)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onAction(
    BuildContext context,
    AdminAllowlistController controller,
    String action,
    AllowedUser user,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    Result<Object?> result;
    switch (action) {
      case 'pause':
        result = await controller.pause(user);
      case 'resume':
        result = await controller.resume(user);
      case 'role':
        final next = user.role == UserRole.creator
            ? UserRole.viewer
            : UserRole.creator;
        result = await controller.changeRole(user, next);
      case 'revoke':
        final confirmed = await _confirmRevoke(context, user.email);
        if (!confirmed) return;
        result = await controller.revoke(user.email);
      default:
        return;
    }
    result.fold(
      (f) => messenger.showSnackBar(SnackBar(content: Text(f.message))),
      (_) => messenger.showSnackBar(
        SnackBar(content: Text(_successMessage(action, user.email))),
      ),
    );
  }

  Future<bool> _confirmRevoke(BuildContext context, String email) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revoke access?'),
        content: Text(
          '$email will lose access to the studio. You can invite them again '
          'later. This cannot be undone directly.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Revoke'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  static String _successMessage(String action, String email) {
    return switch (action) {
      'pause' => 'Paused $email.',
      'resume' => 'Resumed $email.',
      'role' => 'Updated role for $email.',
      'revoke' => 'Revoked $email.',
      _ => 'Done.',
    };
  }
}

class _InviteSheet extends ConsumerStatefulWidget {
  const _InviteSheet();

  @override
  ConsumerState<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends ConsumerState<_InviteSheet> {
  final _email = TextEditingController();
  final _note = TextEditingController();
  UserRole _role = UserRole.creator;
  bool _submitting = false;

  @override
  void dispose() {
    _email.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.of(context).viewInsets;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + insets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Invite to the studio',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _email,
            autofocus: true,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email',
              hintText: 'person@example.com',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          SegmentedButton<UserRole>(
            segments: const [
              ButtonSegment(
                value: UserRole.creator,
                label: Text('Creator'),
                icon: Icon(Icons.edit),
              ),
              ButtonSegment(
                value: UserRole.viewer,
                label: Text('Viewer'),
                icon: Icon(Icons.visibility),
              ),
            ],
            selected: {_role},
            onSelectionChanged: (s) => setState(() => _role = s.first),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            decoration: const InputDecoration(
              labelText: 'Note (optional)',
              hintText: 'e.g. Beta tester',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _submitting ? null : _submit,
              icon: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send),
              label: Text(_submitting ? 'Inviting…' : 'Send invite'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final result = await ref
        .read(adminAllowlistControllerProvider.notifier)
        .invite(
          email: _email.text,
          role: _role,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        );
    if (!mounted) return;
    setState(() => _submitting = false);
    result.fold(
      (f) => messenger.showSnackBar(SnackBar(content: Text(f.message))),
      (user) {
        navigator.pop();
        messenger.showSnackBar(
          SnackBar(content: Text('Invited ${user.email}.')),
        );
      },
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, this.tone = _Tone.neutral});

  final String label;
  final _Tone tone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg) = switch (tone) {
      _Tone.ok => (scheme.primaryContainer, scheme.onPrimaryContainer),
      _Tone.muted => (scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
      _Tone.neutral => (scheme.secondaryContainer, scheme.onSecondaryContainer),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: fg,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

enum _Tone { ok, muted, neutral }

class _EmptyAllowlist extends StatelessWidget {
  const _EmptyAllowlist();

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        const SizedBox(height: 120),
        Icon(
          Icons.group_outlined,
          size: 56,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(height: 16),
        const Center(child: Text('No one invited yet.')),
        const SizedBox(height: 4),
        const Center(child: Text('Use “Invite” to add the first creator.')),
      ],
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        const SizedBox(height: 120),
        const Center(child: Icon(Icons.error_outline, size: 48)),
        const SizedBox(height: 12),
        Center(child: Text(message, textAlign: TextAlign.center)),
        const SizedBox(height: 12),
        Center(
          child: OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
        ),
      ],
    );
  }
}

String _roleLabel(UserRole role) =>
    role == UserRole.creator ? 'Creator' : 'Viewer';
