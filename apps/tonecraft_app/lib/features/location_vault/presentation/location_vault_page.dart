import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../design_system/app_shell.dart';
import '../../../design_system/confirm_dialog.dart';
import 'location_editor_page.dart';
import 'location_providers.dart';

/// Global locations (Home, Living Room, Lawn…). Project-local locations live
/// in their project's Cast & Places step and are listed here only via Move.
class LocationVaultPage extends ConsumerWidget {
  const LocationVaultPage({super.key});

  static const routePath = '/locations';
  static const routeName = 'locations';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(locationsStreamProvider);
    return AppShell(
      title: 'Global Locations',
      currentPath: routePath,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () =>
            context.push(LocationEditorPage.pathFor(LocationEditorPage.newId)),
        icon: const Icon(Icons.add_location_alt_outlined),
        label: const Text('New location'),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Text(e is Failure ? e.message : 'Could not load locations.'),
        ),
        data: (all) {
          final locations = all.where((l) => l.isGlobal).toList();
          if (locations.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No global locations yet.\nAdd Home, Living Room, Lawn… and reuse them '
                  'in any script as @LivingRoom.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 420,
              mainAxisExtent: 104,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemCount: locations.length,
            itemBuilder: (_, i) => LocationCard(location: locations[i]),
          );
        },
      ),
    );
  }
}

class LocationCard extends ConsumerWidget {
  const LocationCard({super.key, required this.location, this.trailing});

  final Location location;
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = location.referenceImages.isEmpty
        ? null
        : location.referenceImages.first;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push(LocationEditorPage.pathFor(location.id)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 80,
                  height: 56,
                  child: url == null
                      ? const ColoredBox(
                          color: Colors.black12,
                          child: Icon(Icons.landscape_outlined),
                        )
                      : Image.network(url, fit: BoxFit.cover),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      location.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      location.tag,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
              if (trailing == null)
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final ok = await confirmAction(
                      context,
                      title: 'Delete ${location.name}?',
                      message:
                          'Scripts that use ${location.tag} will need a replacement.',
                      confirmLabel: 'Delete',
                    );
                    if (ok) {
                      await ref
                          .read(locationControllerProvider.notifier)
                          .delete(location.id);
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
