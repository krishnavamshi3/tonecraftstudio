import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import 'project_providers.dart';

/// Project detail: concept + generated script, with AI script/lyrics generation
/// (Phase 2). Audio upload, transcription and song/voiceover wiring build here.
class ProjectDetailPage extends ConsumerWidget {
  const ProjectDetailPage({required this.projectId, super.key});

  final String projectId;

  static const routePath = '/projects/:id';
  static const routeName = 'project-detail';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projectAsync = ref.watch(projectProvider(projectId));
    final busy = ref.watch(projectStudioControllerProvider).isLoading;

    return Scaffold(
      appBar: AppBar(title: const Text('Project')),
      body: projectAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Text(e is Failure ? e.message : 'Could not load project.'),
        ),
        data: (project) => _Body(project: project, busy: busy),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.project, required this.busy});

  final Project project;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isLyric = project.productionFlow != ProductionFlow.storyVoiceover;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(project.title, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(
          project.concept.isEmpty ? 'No concept yet.' : project.concept,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: busy ? null : () => _generate(context, ref, 'lyric'),
                icon: const Icon(Icons.music_note_outlined),
                label: const Text('Song lyrics'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: busy
                    ? null
                    : () => _generate(context, ref, 'storyscript'),
                icon: const Icon(Icons.description_outlined),
                label: const Text('Story script'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(isLyric ? 'Lyrics' : 'Script', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: busy
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                )
              : SelectableText(
                  project.scriptText?.trim().isNotEmpty == true
                      ? project.scriptText!.trim()
                      : 'No script yet — tap a button above to generate one.',
                  style: theme.textTheme.bodyMedium,
                ),
        ),
      ],
    );
  }

  Future<void> _generate(
    BuildContext context,
    WidgetRef ref,
    String docType,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .generateScript(project: project, docType: docType);
    if (!context.mounted) return;
    switch (result) {
      case Ok<Project>():
        ref.invalidate(projectProvider(project.id));
        messenger.showSnackBar(
          const SnackBar(content: Text('Script generated.')),
        );
      case Err<Project>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }
}
