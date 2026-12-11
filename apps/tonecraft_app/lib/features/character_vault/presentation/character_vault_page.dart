import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../auth/presentation/auth_providers.dart';
import 'character_providers.dart';

/// The Character Vault: reusable cast with consistent style DNA. Phase 1 covers
/// list / create-from-description / delete; AI generation + editing build on this.
class CharacterVaultPage extends ConsumerWidget {
  const CharacterVaultPage({super.key});

  static const routePath = '/vault';
  static const routeName = 'vault';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final charactersAsync = ref.watch(charactersStreamProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Character Vault'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: () =>
                ref.read(signInControllerProvider.notifier).signOut(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openCreateSheet(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('New character'),
      ),
      body: charactersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Text(e is Failure ? e.message : 'Could not load characters.'),
        ),
        data: (characters) {
          if (characters.isEmpty) return const _EmptyVault();
          // Flow columns by available width (phone 1 col → wide web 4+) so each
          // character card keeps a comfortable size.
          return GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 420,
              mainAxisExtent: 104,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemCount: characters.length,
            itemBuilder: (context, i) =>
                _CharacterCard(character: characters[i]),
          );
        },
      ),
    );
  }

  Future<void> _openCreateSheet(BuildContext context, WidgetRef ref) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      // Center + cap the sheet on tablet/web instead of a full-width strip.
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => const _CreateCharacterSheet(),
    );
  }
}

class _CharacterCard extends ConsumerWidget {
  const _CharacterCard({required this.character});

  final Character character;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasImage = character.referenceImages.isNotEmpty;
    final color = _parseColor(character.accentColor);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 28,
              backgroundColor: color.withValues(alpha: 0.18),
              foregroundColor: color,
              child: hasImage
                  ? const Icon(Icons.image)
                  : Text(
                      character.name.isNotEmpty
                          ? character.name.characters.first.toUpperCase()
                          : '?',
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    character.name,
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${character.role.wire}${character.isGlobal ? ' · Global' : ''}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Edit',
              onPressed: () => _openEditSheet(context),
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              tooltip: 'Delete',
              onPressed: () => _confirmDelete(context, ref),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openEditSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _EditCharacterSheet(character: character),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete character?'),
        content: Text('Remove "${character.name}" from your vault?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref
          .read(characterVaultControllerProvider.notifier)
          .delete(character.id);
    }
  }

  static Color _parseColor(String hex) {
    final cleaned = hex.replaceAll('#', '');
    final value = int.tryParse('FF$cleaned', radix: 16);
    return value == null ? const Color(0xFF2563EB) : Color(value);
  }
}

class _EmptyVault extends StatelessWidget {
  const _EmptyVault();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.groups_outlined, size: 48),
          const SizedBox(height: 12),
          Text(
            'No characters yet',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          const Text('Add a reusable character to start building your cast.'),
        ],
      ),
    );
  }
}

class _CreateCharacterSheet extends ConsumerStatefulWidget {
  const _CreateCharacterSheet();

  @override
  ConsumerState<_CreateCharacterSheet> createState() =>
      _CreateCharacterSheetState();
}

class _CreateCharacterSheetState extends ConsumerState<_CreateCharacterSheet> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  CharacterRole _role = CharacterRole.actionPerformer;
  bool _submitting = false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('New character', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'Name',
              border: OutlineInputBorder(),
            ),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<CharacterRole>(
            initialValue: _role,
            decoration: const InputDecoration(
              labelText: 'Role',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final r in CharacterRole.values)
                DropdownMenuItem(value: r, child: Text(r.wire)),
            ],
            onChanged: (r) => setState(() => _role = r ?? _role),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Style DNA / description',
              hintText: 'Outfit, face, textures to keep consistent…',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Add to vault'),
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    final desc = _description.text.trim();
    if (name.isEmpty || desc.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Name and description are required.')),
      );
      return;
    }
    setState(() => _submitting = true);
    final result = await ref
        .read(characterVaultControllerProvider.notifier)
        .createFromDescription(name: name, description: desc, role: _role);
    if (!mounted) return;
    setState(() => _submitting = false);
    result.fold(
      (f) => ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(f.message))),
      (_) => Navigator.of(context).pop(),
    );
  }
}

/// Edit an existing character's name, role and style DNA. Persists via the
/// controller's `updateDetails` (ownership enforced by firestore.rules).
class _EditCharacterSheet extends ConsumerStatefulWidget {
  const _EditCharacterSheet({required this.character});

  final Character character;

  @override
  ConsumerState<_EditCharacterSheet> createState() =>
      _EditCharacterSheetState();
}

class _EditCharacterSheetState extends ConsumerState<_EditCharacterSheet> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late CharacterRole _role;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.character.name);
    _description = TextEditingController(text: widget.character.styleDna);
    _role = widget.character.role;
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Edit character',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Name',
                border: OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<CharacterRole>(
              initialValue: _role,
              decoration: const InputDecoration(
                labelText: 'Role',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final r in CharacterRole.values)
                  DropdownMenuItem(value: r, child: Text(r.wire)),
              ],
              onChanged: (r) => setState(() => _role = r ?? _role),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _description,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Style DNA / description',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Save changes'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    final result = await ref
        .read(characterVaultControllerProvider.notifier)
        .updateDetails(
          character: widget.character,
          name: _name.text,
          role: _role,
          styleDna: _description.text,
        );
    if (!mounted) return;
    setState(() => _submitting = false);
    result.fold(
      (f) => ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(f.message))),
      (_) => Navigator.of(context).pop(),
    );
  }
}
