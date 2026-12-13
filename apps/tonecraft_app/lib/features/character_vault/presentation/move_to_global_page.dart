import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../location_vault/presentation/location_providers.dart';
import '../../location_vault/presentation/location_vault_page.dart';
import '../../project_studio/presentation/project_providers.dart';
import 'character_providers.dart';

/// Pick a project, see the characters and locations that exist only inside it,
/// and move any of them to the Global library (they keep their id and @Tag, so
/// the project keeps working).
class MoveToGlobalPage extends ConsumerStatefulWidget {
  const MoveToGlobalPage({super.key});

  static const routePath = '/vault/move';
  static const routeName = 'vault-move';

  @override
  ConsumerState<MoveToGlobalPage> createState() => _MoveToGlobalPageState();
}

class _MoveToGlobalPageState extends ConsumerState<MoveToGlobalPage> {
  String? _projectId;

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final projects = ref.watch(projectsStreamProvider).valueOrNull ?? const [];
    final chars = ref.watch(charactersStreamProvider).valueOrNull ?? const [];
    final locs = ref.watch(locationsStreamProvider).valueOrNull ?? const [];
    final id = _projectId ?? (projects.isEmpty ? null : projects.first.id);
    final localChars = chars
        .where((c) => id != null && c.projectId == id)
        .toList();
    final localLocs = locs
        .where((l) => id != null && l.projectId == id)
        .toList();
    final t = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Move to global')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Pick a project to see the characters and locations that only exist '
            'inside it. Moving one makes it available to every project.',
            style: t.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: id,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Project',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final p in projects)
                DropdownMenuItem(
                  value: p.id,
                  child: Text(p.title, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _projectId = v),
          ),
          const SizedBox(height: 20),
          Text('Characters', style: t.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (localChars.isEmpty)
            const Text('No project-only characters in this project.'),
          for (final c in localChars)
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundImage: c.mainImage == null
                      ? null
                      : NetworkImage(c.mainImage!.url),
                  child: c.mainImage == null
                      ? Text(c.name.isEmpty ? '?' : c.name[0])
                      : null,
                ),
                title: Text(c.name),
                subtitle: Text(c.handle),
                trailing: FilledButton.tonalIcon(
                  icon: const Icon(Icons.public),
                  label: const Text('Move to global'),
                  onPressed: () async {
                    final r = await ref
                        .read(characterVaultControllerProvider.notifier)
                        .makeGlobal(c);
                    if (!mounted) return;
                    _toast(
                      r.fold(
                        (f) => f.message,
                        (_) => '${c.name} is now global.',
                      ),
                    );
                  },
                ),
              ),
            ),
          const SizedBox(height: 20),
          Text('Locations', style: t.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (localLocs.isEmpty)
            const Text('No project-only locations in this project.'),
          for (final l in localLocs)
            LocationCard(
              location: l,
              trailing: FilledButton.tonalIcon(
                icon: const Icon(Icons.public),
                label: const Text('Move to global'),
                onPressed: () async {
                  final r = await ref
                      .read(locationControllerProvider.notifier)
                      .makeGlobal(l);
                  if (!mounted) return;
                  _toast(
                    r.fold((f) => f.message, (_) => '${l.name} is now global.'),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
