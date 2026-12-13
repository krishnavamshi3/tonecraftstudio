import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../character_vault/presentation/character_providers.dart';
import '../../location_vault/presentation/location_providers.dart';
import 'project_providers.dart';

/// The library location [scene] is set in: its `@Tag` resolved among the places
/// this project may use, preferring the project's own over a Global one.
Location? sceneLocationFor(Scene scene, Project project, List<Location> all) {
  final tag = scene.locationTag;
  if (tag == null) return null;
  final matches = [
    for (final l in all)
      if ((l.isGlobal || l.projectId == project.id) &&
          Tag.key(l.tag) == Tag.key(tag))
        l,
  ];
  return matches.where((l) => l.projectId == project.id).firstOrNull ??
      matches.firstOrNull;
}

/// Small tiles for every character and the location a scene will send to the
/// model — exactly what [sceneCastFor] / [sceneLocationFor] resolve, so a wrong
/// reference is visible before any credits are spent.
class SceneReferences extends ConsumerWidget {
  const SceneReferences({
    required this.scene,
    required this.project,
    super.key,
  });

  final Scene scene;
  final Project project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chars = ref.watch(charactersStreamProvider).valueOrNull ?? const [];
    final places = ref.watch(locationsStreamProvider).valueOrNull ?? const [];
    final cast = sceneCastFor(scene, project, chars);
    final place = sceneLocationFor(scene, project, places);
    final tag = scene.locationTag;
    if (cast.isEmpty && tag == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final c in cast)
            _RefTile(
              key: ValueKey('ref-char-${c.id}'),
              label: c.name,
              sub: c.handle,
              imageUrl: c.mainImage?.url,
              icon: Icons.person_outline,
              scope: c.isGlobal ? 'Global' : 'This project',
            ),
          if (tag != null)
            _RefTile(
              key: const ValueKey('ref-location'),
              label: place?.name ?? tag,
              sub: place == null ? 'missing' : place.tag,
              imageUrl: place?.referenceImages.firstOrNull,
              icon: place == null
                  ? Icons.warning_amber_rounded
                  : Icons.place_outlined,
              scope: place == null
                  ? 'Not found'
                  : (place.isGlobal ? 'Global' : 'This project'),
              isError: place == null,
            ),
        ],
      ),
    );
  }
}

class _RefTile extends StatelessWidget {
  const _RefTile({
    required this.label,
    required this.sub,
    required this.icon,
    required this.scope,
    this.imageUrl,
    this.isError = false,
    super.key,
  });

  final String label;
  final String sub;
  final String scope;
  final String? imageUrl;
  final IconData icon;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fallback = Icon(
      icon,
      size: 20,
      color: isError ? theme.colorScheme.error : null,
    );
    return Tooltip(
      message: '$label · $sub · $scope',
      child: Container(
        width: 132,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          border: Border.all(
            color: isError
                ? theme.colorScheme.error
                : theme.colorScheme.outlineVariant,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                width: 36,
                height: 36,
                child: imageUrl == null
                    ? Center(child: fallback)
                    : Image.network(
                        imageUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Center(child: fallback),
                      ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium,
                  ),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: isError ? theme.colorScheme.error : null,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
