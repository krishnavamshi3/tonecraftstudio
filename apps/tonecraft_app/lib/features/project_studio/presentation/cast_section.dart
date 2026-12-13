import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../design_system/confirm_dialog.dart';
import '../../character_vault/presentation/character_actions.dart';
import '../../character_vault/presentation/character_providers.dart';
import '../../character_vault/presentation/character_editor_page.dart';
import 'project_providers.dart';

/// Project cast: pick characters from the vault and give each a role that
/// applies to **this project only** (stored in `Project.castRoles`).
class CastSection extends ConsumerWidget {
  const CastSection({super.key, required this.project, this.onChanged});

  final Project project;

  /// Called after a successful save so the page can refresh the project.
  final VoidCallback? onChanged;

  Future<bool> _save(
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
    if (!context.mounted) return false;
    switch (result) {
      case Ok<Project>():
        onChanged?.call();
        return true;
      case Err<Project>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
        return false;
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
                'it. To keep it for other projects, cancel and use Global Characters → '
                'Move from project.',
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
    // The editor pops with the new character's id once the user taps Done.
    final createdId = await context.push<String>(
      CharacterEditorPage.pathFor(
        CharacterEditorPage.newId,
        projectId: project.id,
      ),
    );
    if (createdId == null || !context.mounted) return;
    await _save(
      context,
      ref,
      ids: [...project.castCharacterIds, createdId],
      roles: project.castRoles,
    );
  }

  /// Long-press a cast card → develop a new version of that character
  /// (new outfit/look) and add it to this cast.
  Future<void> _longPress(
    BuildContext context,
    WidgetRef ref,
    Character c,
  ) async {
    final createdId = await showCharacterActions(
      context,
      c,
      projectId: project.id,
    );
    if (createdId == null || !context.mounted) return;
    await _save(
      context,
      ref,
      ids: [...project.castCharacterIds, createdId],
      roles: project.castRoles,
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
            subtitle: const Text(
              'Only used here — move to global later from Global Characters',
            ),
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
    if (choice == 'new') {
      await _create(context, ref);
    } else if (choice == 'global') {
      await _add(context, ref, available);
    }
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
        CastSuggestionPanel(
          project: project,
          candidates: available,
          onAdd: (ids, roles) => _save(
            context,
            ref,
            ids: [
              ...project.castCharacterIds,
              ...ids.where((id) => !project.castCharacterIds.contains(id)),
            ],
            roles: {...project.castRoles, ...roles},
          ),
        ),
        const SizedBox(height: 8),
        if (cast.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              'Tip: long-press a character to develop a new version in a '
              'different outfit.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        if (cast.isEmpty)
          Text(
            'No cast yet — create characters for this project, or add ones '
            'from your Global Characters, and give each a role.',
            style: theme.textTheme.bodySmall,
          )
        else
          for (final c in cast)
            Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onLongPress: () => _longPress(context, ref, c),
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
            ),
      ],
    );
  }
}

/// "Find my cast": the AI reads the project concept, matches it to the
/// creator's Global Characters and proposes new ones for the gaps. Nothing is
/// added until the creator taps — and everything stays editable afterwards.
class CastSuggestionPanel extends ConsumerStatefulWidget {
  const CastSuggestionPanel({
    required this.project,
    required this.candidates,
    required this.onAdd,
    super.key,
  });

  final Project project;

  /// Global characters not yet in the cast.
  final List<Character> candidates;

  /// Adds characters (with roles) to the cast; true when it was saved.
  final Future<bool> Function(List<String> ids, Map<String, CastRole> roles)
  onAdd;

  @override
  ConsumerState<CastSuggestionPanel> createState() =>
      _CastSuggestionPanelState();
}

class _CastSuggestionPanelState extends ConsumerState<CastSuggestionPanel> {
  CastSuggestion? _suggestion;
  bool _working = false;

  /// New-character ideas already created, so they are not offered twice.
  final _created = <String>{};

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _find() async {
    setState(() => _working = true);
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .suggestCast(project: widget.project, candidates: widget.candidates);
    if (!mounted) return;
    switch (res) {
      case Ok<CastSuggestion>(:final value):
        setState(() {
          _working = false;
          _suggestion = value;
          _created.clear();
        });
      case Err<CastSuggestion>(:final failure):
        setState(() => _working = false);
        _snack(failure.message);
    }
  }

  /// Save, then wait for the refreshed project so the next add builds on it.
  Future<void> _apply(List<String> ids, Map<String, CastRole> roles) async {
    setState(() => _working = true);
    final ok = await widget.onAdd(ids, roles);
    if (ok && mounted) {
      try {
        final id = widget.project.id;
        ref.invalidate(projectProvider(id));
        await ref.read(projectProvider(id).future);
      } catch (_) {}
    }
    if (mounted) setState(() => _working = false);
  }

  Future<void> _createAndAdd(NewCharacterSuggestion idea) async {
    setState(() => _working = true);
    final res = await ref
        .read(characterVaultControllerProvider.notifier)
        .createFromDescription(
          name: idea.name,
          description: idea.description.isEmpty ? idea.name : idea.description,
          projectId: widget.project.id,
        );
    if (!mounted) return;
    switch (res) {
      case Ok<Character>(:final value):
        _created.add(idea.name);
        await _apply([value.id], {if (idea.role != null) value.id: idea.role!});
        if (mounted) {
          _snack('"${idea.name}" created — open it from the cast to add art.');
        }
      case Err<Character>(:final failure):
        setState(() => _working = false);
        _snack(failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inCast = widget.project.castCharacterIds.toSet();
    final byId = {for (final c in widget.candidates) c.id: c};
    final s = _suggestion;
    final matches = [
      if (s != null)
        for (final m in s.matches)
          if (byId.containsKey(m.characterId) &&
              !inCast.contains(m.characterId))
            m,
    ];
    final ideas = [
      if (s != null)
        for (final n in s.newCharacters)
          if (!_created.contains(n.name)) n,
    ];
    final hasConcept = widget.project.concept.trim().isNotEmpty;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.auto_awesome_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Suggested cast',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: _working || !hasConcept ? null : _find,
                  icon: const Icon(Icons.search_rounded),
                  label: Text(s == null ? 'Find characters' : 'Find again'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              hasConcept
                  ? 'AI reads your concept, picks fitting characters from your '
                        'Global Characters and proposes any that are missing. '
                        'You stay in control — add, edit or remove anyone after.'
                  : 'Add a concept to the project to get cast suggestions.',
              style: theme.textTheme.bodySmall,
            ),
            if (_working) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            if (s != null && matches.isEmpty && ideas.isEmpty && !_working)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  s.isEmpty
                      ? 'No clear characters found in the concept — add them '
                            'manually below.'
                      : 'Everything suggested is already in your cast.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            if (matches.isNotEmpty) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Fits from your Global Characters',
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                  if (matches.length > 1)
                    TextButton(
                      onPressed: _working
                          ? null
                          : () => _apply(
                              [for (final m in matches) m.characterId],
                              {
                                for (final m in matches)
                                  if (m.role != null) m.characterId: m.role!,
                              },
                            ),
                      child: const Text('Add all'),
                    ),
                ],
              ),
              for (final m in matches)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: _Avatar(character: byId[m.characterId]!),
                  title: Text(byId[m.characterId]!.name),
                  subtitle: Text(
                    [
                      if (m.role != null) m.role!.wire,
                      if (m.reason.isNotEmpty) m.reason,
                    ].join(' · '),
                  ),
                  trailing: OutlinedButton(
                    onPressed: _working
                        ? null
                        : () => _apply(
                            [m.characterId],
                            {if (m.role != null) m.characterId: m.role!},
                          ),
                    child: const Text('Add'),
                  ),
                ),
            ],
            if (ideas.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Your story also needs (not in your characters yet)',
                style: theme.textTheme.labelLarge,
              ),
              for (final n in ideas)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    child: Icon(Icons.person_add_alt_1_outlined, size: 18),
                  ),
                  title: Text(n.name),
                  subtitle: Text(
                    [
                      if (n.role != null) n.role!.wire,
                      if (n.description.isNotEmpty) n.description,
                    ].join(' · '),
                  ),
                  trailing: OutlinedButton(
                    onPressed: _working ? null : () => _createAndAdd(n),
                    child: const Text('Create'),
                  ),
                ),
            ],
          ],
        ),
      ),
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
