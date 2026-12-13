import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../design_system/app_shell.dart';
import '../../../design_system/confirm_dialog.dart';
import 'character_editor_page.dart';
import 'character_actions.dart';
import 'character_providers.dart';
import 'move_to_global_page.dart';

/// The Character Vault: reusable cast with consistent style DNA. Phase 1 covers
/// list / create-from-description / delete; AI generation + editing build on this.
class CharacterVaultPage extends ConsumerWidget {
  const CharacterVaultPage({super.key});

  static const routePath = '/vault';
  static const routeName = 'vault';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final charactersAsync = ref.watch(charactersStreamProvider);

    return AppShell(
      title: 'Global Characters',
      currentPath: routePath,
      actions: [
        TextButton.icon(
          onPressed: () => context.push(MoveToGlobalPage.routePath),
          icon: const Icon(Icons.drive_file_move_outline),
          label: const Text('Move from project'),
        ),
      ],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(
          CharacterEditorPage.pathFor(CharacterEditorPage.newId),
        ),
        icon: const Icon(Icons.add),
        label: const Text('New character'),
      ),
      body: charactersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Text(e is Failure ? e.message : 'Could not load characters.'),
        ),
        data: (all) {
          // Project-specific characters live in their project's cast, not here.
          final characters = all.where((c) => c.isGlobal).toList();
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
}

class _CharacterCard extends ConsumerWidget {
  const _CharacterCard({required this.character});

  final Character character;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mainUrl = character.mainImage?.url;
    final color = _parseColor(character.accentColor);
    final parentName = character.parentCharacterId == null
        ? null
        : ref
              .watch(charactersStreamProvider)
              .valueOrNull
              ?.where((c) => c.id == character.parentCharacterId)
              .map((c) => c.name)
              .firstOrNull;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onLongPress: () => showCharacterActions(
          context,
          character,
          onEdit: () => context.push(CharacterEditorPage.pathFor(character.id)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: color.withValues(alpha: 0.18),
                foregroundColor: color,
                backgroundImage: mainUrl == null ? null : NetworkImage(mainUrl),
                child: mainUrl != null
                    ? null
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
                      '${character.images.length} '
                      '${character.images.length == 1 ? 'image' : 'images'}'
                      '${character.isGlobal ? ' · Global' : ''}'
                      '${character.isVariant ? ' · Version of ${parentName ?? 'another character'}' : ''}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'New version (outfit / look)',
                onPressed: () => developCharacterVariant(context, character),
                icon: const Icon(Icons.checkroom_outlined),
              ),
              IconButton(
                tooltip: 'Edit',
                onPressed: () =>
                    context.push(CharacterEditorPage.pathFor(character.id)),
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
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final ok = await confirmAction(
      context,
      title: 'Delete character?',
      message:
          'Remove "${character.name}" and all its images from your vault? '
          'This cannot be undone.',
      confirmLabel: 'Delete',
    );
    if (ok) {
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

/// Create-character sheet. With a [projectId] the character belongs to that
/// project only (it can be promoted to the Global Vault later); without one it
/// is created straight into the Global Vault.
class CreateCharacterSheet extends ConsumerStatefulWidget {
  const CreateCharacterSheet({super.key, this.projectId});

  final String? projectId;

  @override
  ConsumerState<CreateCharacterSheet> createState() =>
      _CreateCharacterSheetState();
}

class _CreateCharacterSheetState extends ConsumerState<CreateCharacterSheet> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  Uint8List? _mainBytes;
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
          Text(
            widget.projectId == null
                ? 'New global character'
                : 'New project character',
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
          _MainImagePicker(
            bytes: _mainBytes,
            onPick: () async {
              final p = await pickCharacterImage(
                context,
                CharacterImageView.main,
              );
              if (p != null) {
                setState(() {
                  _mainBytes = p.bytes;
                });
              }
            },
            onClear: () => setState(() => _mainBytes = null),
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
                : Text(
                    widget.projectId == null
                        ? 'Add to vault'
                        : 'Add to this project',
                  ),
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
        .createFromDescription(
          name: name,
          description: desc,
          projectId: widget.projectId,
          mainImageBytes: _mainBytes,
        );
    if (!mounted) return;
    setState(() => _submitting = false);
    result.fold(
      (f) => ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(f.message))),
      (c) => Navigator.of(context).pop(c),
    );
  }
}

/// Edit an existing character's name, style DNA and image gallery. Persists via the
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
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.character.name);
    _description = TextEditingController(text: widget.character.styleDna);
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
            _ImageGallery(
              characterId: widget.character.id,
              fallback: widget.character,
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

/// Result of picking an image from disk.
class PickedImage {
  const PickedImage(this.bytes);
  final Uint8List bytes;
}

/// Short rules line shown next to every image picker.
const _imageRulesHint =
    '${CharacterImagePolicy.formatsLabel} · short side ≥ '
    '${CharacterImagePolicy.minShortSide} px · shrunk to '
    '${CharacterImagePolicy.maxLongSide} px / 5 MB if larger';

Future<PickedImage?> pickCharacterImage(
  BuildContext context,
  CharacterImageView view,
) async {
  final messenger = ScaffoldMessenger.of(context);
  // On phones offer both the photo library and the Files app; elsewhere there
  // is a single system file dialog, so open it directly.
  final isMobile =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);
  var fromFiles = !isMobile;
  if (isMobile) {
    final choice = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Photo library'),
              onTap: () => Navigator.of(ctx).pop(false),
            ),
            ListTile(
              leading: const Icon(Icons.folder_open_outlined),
              title: const Text('Files'),
              onTap: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
      ),
    );
    if (choice == null) return null; // dismissed
    fromFiles = choice;
  }
  final picked = await FilePicker.platform.pickFiles(
    type: fromFiles ? FileType.custom : FileType.image,
    allowedExtensions: fromFiles
        ? CharacterImagePolicy.allowedExtensions
        : null,
    withData: true,
  );
  if (picked == null || picked.files.isEmpty) return null; // cancelled
  final file = picked.files.single;
  final bytes = file.bytes;
  if (bytes == null) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not read the selected image.')),
    );
    return null;
  }
  // Validate from the bytes (never the extension) so the user sees the exact
  // reason immediately. The controller re-validates and shrinks before upload.
  final read = CharacterImagePolicy.inspect(bytes);
  final reasons = read.info == null
      ? [read.error!]
      : CharacterImagePolicy.dimensionViolations(read.info!, view);
  if (reasons.isNotEmpty) {
    messenger.showSnackBar(
      SnackBar(
        content: Text('${file.name}\n${reasons.join('\n')}'),
        duration: const Duration(seconds: 8),
      ),
    );
    return null;
  }
  return PickedImage(bytes);
}

/// Optional main-image chooser used by the create sheet.
class _MainImagePicker extends StatelessWidget {
  const _MainImagePicker({
    required this.bytes,
    required this.onPick,
    required this.onClear,
  });

  final Uint8List? bytes;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 64,
            height: 64,
            child: bytes == null
                ? ColoredBox(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    child: const Icon(Icons.image_outlined),
                  )
                : Image.memory(bytes!, fit: BoxFit.cover),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: onPick,
                icon: const Icon(Icons.upload_outlined),
                label: Text(bytes == null ? 'Add main image' : 'Change image'),
              ),
              if (bytes != null)
                TextButton(onPressed: onClear, child: const Text('Remove')),
              Text(
                _imageRulesHint,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A character's image gallery: the main image plus alternate angles (back,
/// sides, front). Each slot uploads / replaces / removes independently and
/// persists immediately; the live character is read from the vault stream.
class _ImageGallery extends ConsumerStatefulWidget {
  const _ImageGallery({required this.characterId, required this.fallback});

  final String characterId;
  final Character fallback;

  @override
  ConsumerState<_ImageGallery> createState() => _ImageGalleryState();
}

class _ImageGalleryState extends ConsumerState<_ImageGallery> {
  CharacterImageView? _busyView;

  Character get _live {
    final list = ref.watch(charactersStreamProvider).valueOrNull;
    if (list == null) return widget.fallback;
    return list.firstWhere(
      (c) => c.id == widget.characterId,
      orElse: () => widget.fallback,
    );
  }

  Future<void> _upload(Character c, CharacterImageView view) async {
    final picked = await pickCharacterImage(context, view);
    if (picked == null || !mounted) return;
    setState(() => _busyView = view);
    final result = await ref
        .read(characterVaultControllerProvider.notifier)
        .setImage(character: c, view: view, bytes: picked.bytes);
    if (!mounted) return;
    setState(() => _busyView = null);
    result.fold(
      (f) => ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(f.message))),
      (_) {},
    );
  }

  Future<void> _remove(Character c, CharacterImageView view) async {
    final ok = await confirmAction(
      context,
      title: 'Remove ${view.label.toLowerCase()} image?',
      message:
          'The ${view.label.toLowerCase()} view of "${c.name}" will be '
          'removed from its gallery.',
      confirmLabel: 'Remove',
    );
    if (!ok || !mounted) return;
    setState(() => _busyView = view);
    final result = await ref
        .read(characterVaultControllerProvider.notifier)
        .removeImage(character: c, view: view);
    if (!mounted) return;
    setState(() => _busyView = null);
    result.fold(
      (f) => ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(f.message))),
      (_) {},
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _live;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Images', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          'Main image plus how the character looks from other angles.\n'
          '$_imageRulesHint',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final view in CharacterImageView.values)
              _ImageSlot(
                view: view,
                url: c.images
                    .where((i) => i.view == view)
                    .map((i) => i.url)
                    .firstOrNull,
                busy: _busyView == view,
                onUpload: () => _upload(c, view),
                onRemove: () => _remove(c, view),
              ),
          ],
        ),
      ],
    );
  }
}

class _ImageSlot extends StatelessWidget {
  const _ImageSlot({
    required this.view,
    required this.url,
    required this.busy,
    required this.onUpload,
    required this.onRemove,
  });

  final CharacterImageView view;
  final String? url;
  final bool busy;
  final VoidCallback onUpload;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 96,
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: busy ? null : onUpload,
            child: Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: theme.colorScheme.surfaceContainerHighest,
                border: view == CharacterImageView.main
                    ? Border.all(color: theme.colorScheme.primary, width: 2)
                    : null,
                image: url == null
                    ? null
                    : DecorationImage(
                        image: NetworkImage(url!),
                        fit: BoxFit.cover,
                      ),
              ),
              child: busy
                  ? const Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : url == null
                  ? const Icon(Icons.add_photo_alternate_outlined)
                  : null,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  view.label,
                  style: theme.textTheme.labelMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (url != null && !busy)
                InkWell(
                  onTap: onRemove,
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.close, size: 16),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
