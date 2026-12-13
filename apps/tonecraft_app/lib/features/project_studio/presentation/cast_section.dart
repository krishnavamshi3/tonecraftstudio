import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../design_system/confirm_dialog.dart';
import '../../character_vault/presentation/character_providers.dart';
import '../../character_vault/presentation/character_vault_page.dart'
    show CreateCharacterSheet;
import 'project_providers.dart';

/// Project cast: pick characters from the vault and give each a role that
/// applies to **this project only** (stored in `Project.castRoles`).
class CastSection extends ConsumerWidget {
  const CastSection({super.key, required this.project, this.onChanged});

  final Project project;

  /// Called after a successful save so the page can refresh the project.
  final VoidCallback? onChanged;

  Future<void> _save(
    BuildContext context,
    WidgetRef ref, {
    required List<String> ids,
    required Map<String, CastRole> roles,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    // Drop roles of characters no longer in the cast.
    final cleaned = {
      for (final e in roles.entries)
        if (ids.contains(e.key)) e.key: e.value,
    };
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .save(project.copyWith(castCharacterIds: ids, castRoles: cleaned));
    if (!context.mounted) return;
    switch (result) {
      case Ok<Project>():
        onChanged?.call();
      case Err<Project>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _add(
    BuildContext context,
    WidgetRef ref,
    List<Character> available,
  ) async {
    final picked = await showModalBottomSheet<Character>(
      context: context,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          for (final c in available)
            ListTile(
              leading: _Avatar(character: c),
              title: Text(c.name),
              onTap: () => Navigator.of(ctx).pop(c),
            ),
        ],
      ),
    );
    if (picked == null || !context.mounted) return;
    await _save(
      context,
      ref,
      ids: [...project.castCharacterIds, picked.id],
      roles: project.castRoles,
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, Character c) async {
    final ok = await confirmAction(
      context,
      title: c.isGlobal ? 'Remove from cast?' : 'Delete character?',
      message: c.isGlobal
          ? '"${c.name}" will be removed from this project\'s cast. '
                'The character stays in your Global Characters.'
          : '"${c.name}" only exists in this project, so removing it deletes '
                'it. Use "Save to global" first to keep it for other projects.',
      confirmLabel: c.isGlobal ? 'Remove' : 'Delete',
    );
    if (!ok || !context.mounted) return;
    if (!c.isGlobal) {
      await ref.read(characterVaultControllerProvider.notifier).delete(c.id);
      if (!context.mounted) return;
    }
    await _save(
      context,
      ref,
      ids: project.castCharacterIds.where((id) => id != c.id).toList(),
      roles: project.castRoles,
    );
  }

  /// Create a character that belongs to this project only, and cast it.
  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final created = await showModalBottomSheet<Character>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => CreateCharacterSheet(projectId: project.id),
    );
    if (created == null || !context.mounted) return;
    await _save(
      context,
      ref,
      ids: [...project.castCharacterIds, created.id],
      roles: project.castRoles,
    );
  }

  Future<void> _promote(
    BuildContext context,
    WidgetRef ref,
    Character c,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref
        .read(characterVaultControllerProvider.notifier)
        .makeGlobal(c);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          result.fold(
            (f) => f.message,
            (_) => '"${c.name}" is now in your Global Characters.',
          ),
        ),
      ),
    );
  }

  Future<void> _showAddMenu(
    BuildContext context,
    WidgetRef ref,
    List<Character> available,
  ) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.person_add_alt_1_outlined),
            title: const Text('New character for this project'),
            subtitle: const Text('Only used here — save to global later'),
            onTap: () => Navigator.of(ctx).pop('new'),
          ),
          ListTile(
            enabled: available.isNotEmpty,
            leading: const Icon(Icons.public_outlined),
            title: const Text('Add from Global Characters'),
            subtitle: Text(
              available.isEmpty
                  ? 'No unused global characters'
                  : '${available.length} available',
            ),
            onTap: available.isEmpty
                ? null
                : () => Navigator.of(ctx).pop('global'),
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    if (choice == 'new') await _create(context, ref);
    if (choice == 'global') await _add(context, ref, available);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final all = ref.watch(charactersStreamProvider).valueOrNull ?? const [];
    final byId = {for (final c in all) c.id: c};
    final cast = [
      for (final id in project.castCharacterIds)
        if (byId[id] != null) byId[id]!,
    ];
    final available = all
        .where((c) => c.isGlobal && !project.castCharacterIds.contains(c.id))
        .toList();
    final atCap = project.castCharacterIds.length >= 20;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('Cast', style: theme.textTheme.titleMedium)),
            OutlinedButton.icon(
              onPressed: atCap
                  ? null
                  : () => _showAddMenu(context, ref, available),
              icon: const Icon(Icons.person_add_alt_1_outlined),
              label: const Text('Add character'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (cast.isEmpty)
          Text(
            'No cast yet — create characters for this project, or add ones '
            'from your Global Characters, and give each a role.',
            style: theme.textTheme.bodySmall,
          )
        else
          for (final c in cast)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    _Avatar(character: c),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            c.isGlobal ? 'Global' : 'This project only',
                            style: theme.textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<CastRole?>(
                      value: project.castRoles[c.id],
                      hint: const Text('No role'),
                      onChanged: (r) => _save(
                        context,
                        ref,
                        ids: project.castCharacterIds,
                        roles: {...project.castRoles, if (r != null) c.id: r}
                          ..removeWhere((k, _) => r == null && k == c.id),
                      ),
                      items: [
                        const DropdownMenuItem<CastRole?>(
                          value: null,
                          child: Text('No role'),
                        ),
                        for (final r in CastRole.values)
                          DropdownMenuItem<CastRole?>(
                            value: r,
                            child: Text(r.wire),
                          ),
                      ],
                    ),
                    if (!c.isGlobal)
                      IconButton(
                        tooltip: 'Save to global',
                        onPressed: () => _promote(context, ref, c),
                        icon: const Icon(Icons.public_outlined),
                      ),
                    IconButton(
                      tooltip: c.isGlobal
                          ? 'Remove from cast'
                          : 'Delete character',
                      onPressed: () => _remove(context, ref, c),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.character});

  final Character character;

  @override
  Widget build(BuildContext context) {
    final url = character.mainImage?.url;
    return CircleAvatar(
      radius: 20,
      backgroundImage: url == null ? null : NetworkImage(url),
      child: url != null
          ? null
          : Text(
              character.name.isEmpty ? '?' : character.name[0].toUpperCase(),
            ),
    );
  }
}
