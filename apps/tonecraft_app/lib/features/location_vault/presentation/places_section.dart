import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'location_editor_page.dart';
import 'location_providers.dart';
import 'location_vault_page.dart';

/// Locations for one project: every Global location is usable automatically
/// (as its @Tag); this lists the ones local to [projectId] and lets the user
/// add more. Promote a local one from Global Characters → Move from project.
class PlacesSection extends ConsumerWidget {
  const PlacesSection({super.key, required this.projectId});

  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(locationsStreamProvider).valueOrNull ?? const [];
    final local = all.where((l) => l.projectId == projectId).toList();
    final globals = all.where((l) => l.isGlobal).toList();
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(child: Text('Places', style: t.textTheme.titleLarge)),
            OutlinedButton.icon(
              onPressed: () => context.push(
                LocationEditorPage.pathFor(
                  LocationEditorPage.newId,
                  projectId: projectId,
                ),
              ),
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('New place'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          globals.isEmpty
              ? 'Add places (Home, Living Room, Lawn…) and use them in the '
                    'script as @LivingRoom for a consistent look.'
              : 'Global places (${globals.map((l) => l.tag).join(', ')}) are '
                    'available here automatically.',
          style: t.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        if (local.isEmpty)
          const Text('No project-only places yet.')
        else
          for (final l in local)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SizedBox(height: 104, child: LocationCard(location: l)),
            ),
      ],
    );
  }
}
