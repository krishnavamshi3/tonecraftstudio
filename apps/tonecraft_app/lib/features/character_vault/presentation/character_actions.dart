import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import 'character_editor_page.dart';

/// Open the editor to develop a **new version** of [source] — the same
/// character in another outfit/look (e.g. Mimi in her kitchen apron). The
/// creator saves it to a project or the Global Vault. Returns the new
/// character's id once saved, or null when cancelled.
Future<String?> developCharacterVariant(
  BuildContext context,
  Character source, {
  String? projectId,
}) {
  return context.push<String>(
    CharacterEditorPage.pathFor(
      CharacterEditorPage.newId,
      projectId: projectId,
      fromId: source.id,
    ),
  );
}

/// Long-press menu for a character card. [projectId] is set when opened from a
/// project's cast so the new version defaults to that project.
///
/// Returns the id of a newly created version (so a cast can add it), or null.
Future<String?> showCharacterActions(
  BuildContext context,
  Character character, {
  String? projectId,
  VoidCallback? onEdit,
}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(
              character.name,
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.checkroom_outlined),
            title: const Text('Develop new character from this'),
            subtitle: const Text(
              'Same character, new outfit or look — save it to this project '
              'or your Global Characters',
            ),
            onTap: () => Navigator.of(ctx).pop('variant'),
          ),
          if (onEdit != null)
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit'),
              onTap: () => Navigator.of(ctx).pop('edit'),
            ),
        ],
      ),
    ),
  );
  if (!context.mounted) return null;
  switch (choice) {
    case 'variant':
      return developCharacterVariant(context, character, projectId: projectId);
    case 'edit':
      onEdit?.call();
  }
  return null;
}
