import 'package:file_picker/file_picker.dart';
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
        _AudioCard(
          project: project,
          busy: busy,
          onUpload: () => _upload(context, ref),
        ),
        if (project.audio != null) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: busy ? null : () => _transcribe(context, ref),
              icon: const Icon(Icons.subtitles_outlined),
              label: const Text('Transcribe audio'),
            ),
          ),
        ],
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
        if (project.scriptText?.trim().isNotEmpty == true) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy ? null : () => _generateSong(context, ref),
                  icon: const Icon(Icons.library_music_outlined),
                  label: const Text('Generate song'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => _generateVoiceover(context, ref),
                  icon: const Icon(Icons.record_voice_over_outlined),
                  label: const Text('Voice-over'),
                ),
              ),
            ],
          ),
        ],
        if (project.transcriptText?.trim().isNotEmpty == true) ...[
          const SizedBox(height: 24),
          Text('Transcript', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          SelectableText(
            project.transcriptText!.trim(),
            style: theme.textTheme.bodyMedium,
          ),
        ],
        const SizedBox(height: 24),
        const Divider(),
        const SizedBox(height: 12),
        _ScenesSection(
          project: project,
          busy: busy,
          onRecommend: () => _recommendScenes(context, ref),
        ),
      ],
    );
  }

  Future<void> _recommendScenes(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .recommendScenes(project);
    if (!context.mounted) return;
    switch (result) {
      case Ok<List<Scene>>(:final value):
        ref.invalidate(projectProvider(project.id));
        messenger.showSnackBar(
          SnackBar(content: Text('Planned ${value.length} scenes.')),
        );
      case Err<List<Scene>>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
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

  Future<void> _upload(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.audio,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return; // cancelled
    final file = picked.files.single;
    final bytes = file.bytes;
    if (bytes == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not read the selected file.')),
      );
      return;
    }

    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .uploadAudio(
          project: project,
          bytes: bytes,
          originalName: file.name,
          mimeType: _mimeForExtension(file.extension),
        );
    if (!context.mounted) return;
    switch (result) {
      case Ok<Project>():
        ref.invalidate(projectProvider(project.id));
        messenger.showSnackBar(
          const SnackBar(content: Text('Audio uploaded.')),
        );
      case Err<Project>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _transcribe(BuildContext context, WidgetRef ref) {
    return _handle(
      context,
      ref,
      ref.read(projectStudioControllerProvider.notifier).transcribe(project),
      'Transcribed.',
    );
  }

  Future<void> _generateSong(BuildContext context, WidgetRef ref) {
    return _handle(
      context,
      ref,
      ref.read(projectStudioControllerProvider.notifier).generateSong(project),
      'Song generated.',
    );
  }

  Future<void> _generateVoiceover(BuildContext context, WidgetRef ref) {
    return _handle(
      context,
      ref,
      ref
          .read(projectStudioControllerProvider.notifier)
          .generateVoiceover(project),
      'Voice-over generated.',
    );
  }

  Future<void> _handle(
    BuildContext context,
    WidgetRef ref,
    Future<Result<Project>> action,
    String successMessage,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await action;
    if (!context.mounted) return;
    switch (result) {
      case Ok<Project>():
        ref.invalidate(projectProvider(project.id));
        messenger.showSnackBar(SnackBar(content: Text(successMessage)));
      case Err<Project>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }
}

String _mimeForExtension(String? ext) {
  switch (ext?.toLowerCase()) {
    case 'wav':
      return 'audio/wav';
    case 'ogg':
      return 'audio/ogg';
    case 'm4a':
    case 'mp4':
      return 'audio/mp4';
    default:
      return 'audio/mpeg';
  }
}

/// Scene timeline: the AI director's plan, surfaced live from Firestore with a
/// per-scene review gate (approval + frame status build in the next slice).
class _ScenesSection extends ConsumerWidget {
  const _ScenesSection({
    required this.project,
    required this.busy,
    required this.onRecommend,
  });

  final Project project;
  final bool busy;
  final VoidCallback onRecommend;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scenesAsync = ref.watch(scenesStreamProvider(project.id));
    final canRecommend = !busy && project.audio != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Scene timeline', style: theme.textTheme.titleMedium),
            ),
            FilledButton.icon(
              onPressed: canRecommend ? onRecommend : null,
              icon: const Icon(Icons.auto_awesome_outlined),
              label: Text(
                scenesAsync.valueOrNull?.isNotEmpty == true
                    ? 'Re-plan'
                    : 'Recommend scenes',
              ),
            ),
          ],
        ),
        if (project.audio == null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Add audio first — the director plans scenes against the track.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 12),
        scenesAsync.when(
          loading: () => const Center(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: CircularProgressIndicator(),
            ),
          ),
          error: (e, _) => Text(
            e is Failure ? e.message : 'Could not load scenes.',
            style: theme.textTheme.bodySmall,
          ),
          data: (scenes) {
            if (scenes.isEmpty) {
              return Text(
                'No scenes yet — recommend a timeline to get started.',
                style: theme.textTheme.bodyMedium,
              );
            }
            return Column(
              children: [for (final scene in scenes) _SceneTile(scene: scene)],
            );
          },
        ),
      ],
    );
  }
}

class _SceneTile extends StatelessWidget {
  const _SceneTile({required this.scene});

  final Scene scene;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  child: Text(
                    '${scene.index + 1}',
                    style: theme.textTheme.labelMedium,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    scene.title.isEmpty ? 'Untitled scene' : scene.title,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (scene.sceneApproved)
                  Icon(
                    Icons.check_circle,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                _Chip(label: scene.sectionType),
                _Chip(
                  label:
                      '${scene.startSec}–${scene.endSec}s'
                      ' (${scene.durationSec}s)',
                ),
                if (scene.isRecommendedShort) const _Chip(label: 'Short'),
              ],
            ),
            if (scene.visualPrompt.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                scene.visualPrompt,
                style: theme.textTheme.bodySmall,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(label, style: theme.textTheme.labelSmall),
    );
  }
}

class _AudioCard extends StatelessWidget {
  const _AudioCard({
    required this.project,
    required this.busy,
    required this.onUpload,
  });

  final Project project;
  final bool busy;
  final VoidCallback onUpload;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final audio = project.audio;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.audiotrack_outlined),
        title: Text(audio?.originalName ?? 'No audio uploaded'),
        subtitle: audio == null
            ? const Text('Upload a song or voice-over to get started.')
            : Text(
                audio.durationSec > 0
                    ? '${audio.durationSec.round()}s · ${audio.mimeType}'
                    : audio.mimeType,
                style: theme.textTheme.bodySmall,
              ),
        trailing: FilledButton.tonalIcon(
          onPressed: busy ? null : onUpload,
          icon: const Icon(Icons.upload_file_outlined),
          label: Text(audio == null ? 'Upload' : 'Replace'),
        ),
      ),
    );
  }
}
