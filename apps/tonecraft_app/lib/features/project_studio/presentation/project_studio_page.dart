import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../admin/presentation/admin_allowlist_page.dart';
import '../../admin/presentation/admin_providers.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../character_vault/presentation/character_vault_page.dart';
import 'project_providers.dart';

/// Project Studio home: the creator's nursery-rhyme projects. Phase 2 covers
/// create / list / delete; audio, transcription and scripts build on this.
class ProjectStudioPage extends ConsumerWidget {
  const ProjectStudioPage({super.key});

  static const routePath = '/projects';
  static const routeName = 'projects';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projectsAsync = ref.watch(projectsStreamProvider);
    final isAdmin = ref.watch(isAdminProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Project Studio'),
        actions: [
          if (isAdmin)
            IconButton(
              tooltip: 'Access Management',
              onPressed: () => context.go(AdminAllowlistPage.routePath),
              icon: const Icon(Icons.admin_panel_settings_outlined),
            ),
          IconButton(
            tooltip: 'Character Vault',
            onPressed: () => context.go(CharacterVaultPage.routePath),
            icon: const Icon(Icons.groups_2_outlined),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: () =>
                ref.read(signInControllerProvider.notifier).signOut(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openCreateSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('New project'),
      ),
      body: projectsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Text(e is Failure ? e.message : 'Could not load projects.'),
        ),
        data: (projects) {
          if (projects.isEmpty) return const _EmptyStudio();
          // Flow columns by available width so cards keep a readable size from
          // phone (1 col) through tablet to a wide desktop/web window (4+).
          return GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 380,
              mainAxisExtent: 128,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemCount: projects.length,
            itemBuilder: (context, i) => _ProjectCard(project: projects[i]),
          );
        },
      ),
    );
  }

  Future<void> _openCreateSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      // Center + cap the sheet on tablet/web instead of a full-width strip.
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => const _CreateProjectSheet(),
    );
  }
}

class _ProjectCard extends ConsumerWidget {
  const _ProjectCard({required this.project});

  final Project project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go('/projects/${project.id}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      project.title,
                      style: theme.textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _confirmDelete(context, ref),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                project.concept.isEmpty
                    ? 'No concept yet — tap to add audio, script or ideas.'
                    : project.concept,
                style: theme.textTheme.bodySmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const Spacer(),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  _Chip(
                    label: project.visualStyle,
                    icon: Icons.palette_outlined,
                  ),
                  if (project.hasAudio)
                    const _Chip(
                      label: 'Audio',
                      icon: Icons.music_note_outlined,
                    ),
                  _Chip(
                    label: '${project.sceneCount} scenes',
                    icon: Icons.movie_outlined,
                  ),
                  if (project.approvedForGeneration)
                    const _Chip(
                      label: 'Approved',
                      icon: Icons.verified_outlined,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete project?'),
        content: Text('“${project.title}” will be permanently removed.'),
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
    if (ok != true) return;
    await ref.read(projectStudioControllerProvider.notifier).delete(project.id);
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13),
          const SizedBox(width: 4),
          Text(label, style: theme.textTheme.labelSmall),
        ],
      ),
    );
  }
}

class _EmptyStudio extends StatelessWidget {
  const _EmptyStudio();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.auto_awesome_motion_outlined, size: 48),
            const SizedBox(height: 12),
            Text('No projects yet', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Create a project to turn a nursery rhyme into a video.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateProjectSheet extends ConsumerStatefulWidget {
  const _CreateProjectSheet();

  @override
  ConsumerState<_CreateProjectSheet> createState() =>
      _CreateProjectSheetState();
}

class _CreateProjectSheetState extends ConsumerState<_CreateProjectSheet> {
  final _title = TextEditingController();
  final _concept = TextEditingController();
  EntryMethod _entry = EntryMethod.fromSong;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _concept.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .create(
          title: _title.text,
          concept: _concept.text,
          entryMethod: _entry,
          productionFlow: _entry == EntryMethod.fromSong
              ? ProductionFlow.songLyrics
              : ProductionFlow.storyVoiceover,
        );
    if (!mounted) return;
    switch (result) {
      case Ok<Project>():
        Navigator.pop(context);
      case Err<Project>(:final failure):
        setState(() {
          _saving = false;
          _error = failure.message;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + insets),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('New project', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Title',
              hintText: 'e.g. Twinkle Twinkle Little Star',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _concept,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Concept (optional)',
              hintText: 'A cozy bedtime scene with a sleepy owl…',
            ),
          ),
          const SizedBox(height: 16),
          SegmentedButton<EntryMethod>(
            segments: const [
              ButtonSegment(
                value: EntryMethod.fromSong,
                label: Text('From song'),
                icon: Icon(Icons.music_note_outlined),
              ),
              ButtonSegment(
                value: EntryMethod.fromScript,
                label: Text('From script'),
                icon: Icon(Icons.description_outlined),
              ),
            ],
            selected: {_entry},
            onSelectionChanged: (s) => setState(() => _entry = s.first),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _saving ? null : _submit,
            child: _saving
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Create project'),
          ),
        ],
      ),
    );
  }
}
