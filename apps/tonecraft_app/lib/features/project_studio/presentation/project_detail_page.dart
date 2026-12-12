import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../design_system/video/inline_video_player.dart';
import '../../character_vault/presentation/character_providers.dart';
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
    // Keep text measures comfortable on tablet/web: cap the content column and
    // center it instead of letting cards stretch edge-to-edge on wide viewports.
    final width = MediaQuery.sizeOf(context).width;
    final horizontal = width > 860 ? (width - 820) / 2 : 20.0;

    return ListView(
      padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: 20),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(project.title, style: theme.textTheme.headlineSmall),
            ),
            IconButton(
              tooltip: 'Edit project',
              onPressed: busy ? null : () => _editProject(context, ref),
              icon: const Icon(Icons.edit_outlined),
            ),
          ],
        ),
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
          onBeatGrid: () => _buildLocalTimeline(context, ref),
          onDirect: () => _directAllScenes(context, ref),
        ),
        const SizedBox(height: 24),
        const Divider(),
        const SizedBox(height: 12),
        _ExportSection(project: project, busy: busy),
        const SizedBox(height: 24),
        const Divider(),
        const SizedBox(height: 12),
        _CreditsSection(project: project),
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

  Future<void> _editProject(BuildContext context, WidgetRef ref) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _EditProjectSheet(project: project),
    );
  }

  Future<void> _buildLocalTimeline(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final characters =
        ref.read(charactersStreamProvider).valueOrNull ?? const [];
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .buildLocalTimeline(project: project, characters: characters);
    if (!context.mounted) return;
    switch (result) {
      case Ok<List<Scene>>(:final value):
        ref.invalidate(projectProvider(project.id));
        messenger.showSnackBar(
          SnackBar(
            content: Text('Built a ${value.length}-scene free timeline.'),
          ),
        );
      case Err<List<Scene>>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _directAllScenes(BuildContext context, WidgetRef ref) async {
    final scenes =
        ref.read(scenesStreamProvider(project.id)).valueOrNull ?? const [];
    if (scenes.isEmpty) return;
    final instruction = await _askDirectorInstruction(
      context,
      title: 'Direct all ${scenes.length} scenes',
    );
    if (instruction == null || !context.mounted) return; // cancelled
    final characters =
        ref.read(charactersStreamProvider).valueOrNull ?? const [];
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .directScenes(
          project: project,
          scenes: scenes,
          characters: characters,
          scope: 'all',
          customInstruction: instruction,
        );
    if (!context.mounted) return;
    switch (result) {
      case Ok<SceneDirection>(:final value):
        ref.invalidate(projectProvider(project.id));
        messenger.showSnackBar(SnackBar(content: Text(value.agentNotes)));
      case Err<SceneDirection>(:final failure):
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

/// Optional-instruction dialog shared by the all/single Director Agent actions.
/// Returns the (possibly empty) instruction, or null when cancelled.
Future<String?> _askDirectorInstruction(
  BuildContext context, {
  required String title,
}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        minLines: 2,
        maxLines: 4,
        decoration: const InputDecoration(
          labelText: 'Custom instruction (optional)',
          hintText: 'e.g. make it cosier, add more owls, slower pacing…',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, controller.text.trim()),
          child: const Text('Run director'),
        ),
      ],
    ),
  );
}

/// Scene timeline: the AI director's plan, surfaced live from Firestore with a
/// per-scene review gate (approval + frame status build in the next slice).
class _ScenesSection extends ConsumerWidget {
  const _ScenesSection({
    required this.project,
    required this.busy,
    required this.onRecommend,
    required this.onBeatGrid,
    required this.onDirect,
  });

  final Project project;
  final bool busy;
  final VoidCallback onRecommend;
  final VoidCallback onBeatGrid;
  final VoidCallback onDirect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scenesAsync = ref.watch(scenesStreamProvider(project.id));
    final hasScenes = scenesAsync.valueOrNull?.isNotEmpty == true;
    final canPlan = !busy && project.audio != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Scene timeline', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Tooltip(
              message: 'Instant beat-grid from the track — 0 credits, no AI',
              child: OutlinedButton.icon(
                onPressed: canPlan ? onBeatGrid : null,
                icon: const Icon(Icons.grid_view_outlined),
                label: Text(hasScenes ? 'Rebuild free grid' : 'Free timeline'),
              ),
            ),
            FilledButton.icon(
              onPressed: canPlan ? onRecommend : null,
              icon: const Icon(Icons.auto_awesome_outlined),
              label: Text(hasScenes ? 'Re-plan (AI)' : 'Recommend scenes'),
            ),
            if (hasScenes)
              Tooltip(
                message: 'Director Agent refines every scene + project memory',
                child: FilledButton.tonalIcon(
                  onPressed: busy ? null : onDirect,
                  icon: const Icon(Icons.movie_filter_outlined),
                  label: const Text('Direct all (AI)'),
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
            final characters =
                ref.watch(charactersStreamProvider).valueOrNull ?? const [];
            return Column(
              children: [
                for (var i = 0; i < scenes.length; i++)
                  _SceneTile(
                    scene: scenes[i],
                    project: project,
                    previousScene: i > 0 ? scenes[i - 1] : null,
                    allCharacters: characters,
                    busy: busy,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _SceneTile extends ConsumerWidget {
  const _SceneTile({
    required this.scene,
    required this.project,
    required this.previousScene,
    required this.allCharacters,
    required this.busy,
  });

  final Scene scene;
  final Project project;
  final Scene? previousScene;
  final List<Character> allCharacters;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final frameUrl = scene.finalFrameUrl?.isNotEmpty == true
        ? scene.finalFrameUrl
        : (scene.draftFrameUrl?.isNotEmpty == true
              ? scene.draftFrameUrl
              : null);
    final hasFrame = frameUrl != null;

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
                if (scene.finalFrameUrl?.isNotEmpty == true)
                  const _Chip(label: 'Final')
                else if (scene.draftFrameUrl?.isNotEmpty == true)
                  const _Chip(label: 'Draft'),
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
            if (hasFrame) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Image.network(
                    frameUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      color: theme.colorScheme.surfaceContainerHighest,
                      alignment: Alignment.center,
                      child: const Icon(Icons.broken_image_outlined),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: busy ? null : () => _frame(context, ref, 'draft'),
                  icon: const Icon(Icons.image_outlined, size: 18),
                  label: Text(scene.hasDraftFrame ? 'Redraft' : 'Draft frame'),
                ),
                FilledButton.tonalIcon(
                  onPressed: busy ? null : () => _frame(context, ref, 'final'),
                  icon: const Icon(Icons.high_quality_outlined, size: 18),
                  label: const Text('Final frame'),
                ),
                if (scene.hasDraftFrame)
                  TextButton.icon(
                    onPressed: busy ? null : () => _reprompt(context, ref),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Reprompt'),
                  ),
                TextButton.icon(
                  onPressed: busy ? null : () => _directScene(context, ref),
                  icon: const Icon(Icons.movie_filter_outlined, size: 18),
                  label: const Text('Direct'),
                ),
                const Spacer(),
                _ApproveButton(
                  approved: scene.sceneApproved,
                  enabled: !busy && hasFrame,
                  onPressed: () => _approve(context, ref),
                ),
              ],
            ),
            _ClipControls(
              scene: scene,
              project: project,
              busy: busy,
              hasFrame: hasFrame,
              onGenerate: (ratio) => _clip(context, ref, ratio),
            ),
          ],
        ),
      ),
    );
  }

  List<Character> _sceneCharacters() {
    final ids = scene.characterIds.toSet();
    return allCharacters.where((c) => ids.contains(c.id)).toList();
  }

  Future<void> _frame(
    BuildContext context,
    WidgetRef ref,
    String tier, {
    String? reprompt,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .generateFrame(
          scene: scene,
          project: project,
          tier: tier,
          previousScene: previousScene,
          characters: _sceneCharacters(),
          repromptInstruction: reprompt,
        );
    if (!context.mounted) return;
    switch (result) {
      case Ok<Scene>():
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              tier == 'final' ? 'Final frame ready.' : 'Draft frame ready.',
            ),
          ),
        );
      case Err<Scene>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _reprompt(BuildContext context, WidgetRef ref) async {
    final instruction = await showDialog<String>(
      context: context,
      builder: (_) => const _RepromptDialog(),
    );
    if (instruction == null || instruction.trim().isEmpty) return;
    if (!context.mounted) return;
    await _frame(context, ref, 'draft', reprompt: instruction.trim());
  }

  Future<void> _directScene(BuildContext context, WidgetRef ref) async {
    final allScenes =
        ref.read(scenesStreamProvider(project.id)).valueOrNull ?? const [];
    if (allScenes.isEmpty) return;
    final instruction = await _askDirectorInstruction(
      context,
      title: 'Direct scene ${scene.index + 1}',
    );
    if (instruction == null || !context.mounted) return; // cancelled
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .directScenes(
          project: project,
          scenes: allScenes,
          characters: allCharacters,
          scope: 'single',
          targetSceneId: scene.id,
          customInstruction: instruction,
        );
    if (!context.mounted) return;
    switch (result) {
      case Ok<SceneDirection>(:final value):
        messenger.showSnackBar(SnackBar(content: Text(value.agentNotes)));
      case Err<SceneDirection>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _approve(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .toggleSceneApproval(scene);
    if (!context.mounted) return;
    if (result case Err<Scene>(:final failure)) {
      messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _clip(
    BuildContext context,
    WidgetRef ref,
    String aspectRatio,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .generateScene(
          scene: scene,
          project: project,
          aspectRatio: aspectRatio,
          previousScene: previousScene,
          characters: _sceneCharacters(),
        );
    if (!context.mounted) return;
    switch (result) {
      case Ok<Scene>():
        messenger.showSnackBar(
          SnackBar(content: Text('$aspectRatio clip ready.')),
        );
      case Err<Scene>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }
}

/// Per-scene video rendering: a 16:9 / 9:16 generate control for each enabled
/// deliverable, plus a status line and a clip-ready preview — a tap-to-play
/// inline video player (keyframe poster) once the clip has a servable URL.
class _ClipControls extends StatelessWidget {
  const _ClipControls({
    required this.scene,
    required this.project,
    required this.busy,
    required this.hasFrame,
    required this.onGenerate,
  });

  final Scene scene;
  final Project project;
  final bool busy;
  final bool hasFrame;
  final void Function(String aspectRatio) onGenerate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wants16x9 = project.deliverables.generate16x9;
    final wants9x16 = project.deliverables.generate9x16;
    if (!wants16x9 && !wants9x16) return const SizedBox.shrink();

    final keyframe = scene.finalFrameUrl?.isNotEmpty == true
        ? scene.finalFrameUrl
        : (scene.draftFrameUrl?.isNotEmpty == true
              ? scene.draftFrameUrl
              : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        const Divider(height: 1),
        const SizedBox(height: 10),
        Row(
          children: [
            Icon(
              Icons.movie_creation_outlined,
              size: 16,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text('Video clips', style: theme.textTheme.labelLarge),
          ],
        ),
        if (!hasFrame)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Generate a starting frame first — the clip animates from it.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (wants16x9)
              _ClipButton(
                label: scene.hasClip16x9 ? 'Re-render 16:9' : '16:9 clip',
                icon: Icons.crop_16_9_outlined,
                status: scene.status16x9,
                hasClip: scene.hasClip16x9,
                enabled: !busy && hasFrame,
                onPressed: () => onGenerate('16:9'),
              ),
            if (wants9x16)
              _ClipButton(
                label: scene.hasClip9x16 ? 'Re-render 9:16' : '9:16 clip',
                icon: Icons.crop_portrait_outlined,
                status: scene.status9x16,
                hasClip: scene.hasClip9x16,
                enabled: !busy && hasFrame,
                onPressed: () => onGenerate('9:16'),
              ),
          ],
        ),
        if (scene.hasClip16x9) ...[
          const SizedBox(height: 10),
          _ClipPreview(
            clipUrl: scene.clip16x9Url,
            keyframeUrl: keyframe,
            aspectRatio: 16 / 9,
            label: '16:9 clip ready',
          ),
        ],
        if (scene.hasClip9x16) ...[
          const SizedBox(height: 10),
          _ClipPreview(
            clipUrl: scene.clip9x16Url,
            keyframeUrl: keyframe,
            aspectRatio: 9 / 16,
            label: '9:16 clip ready',
            compact: true,
          ),
        ],
      ],
    );
  }
}

class _ClipButton extends StatelessWidget {
  const _ClipButton({
    required this.label,
    required this.icon,
    required this.status,
    required this.hasClip,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final String status;
  final bool hasClip;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final button = hasClip
        ? OutlinedButton.icon(
            onPressed: enabled ? onPressed : null,
            icon: Icon(icon, size: 18),
            label: Text(label),
          )
        : FilledButton.tonalIcon(
            onPressed: enabled ? onPressed : null,
            icon: Icon(icon, size: 18),
            label: Text(label),
          );
    if (!hasClip) return button;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button,
        const SizedBox(width: 6),
        Icon(Icons.check_circle, size: 16, color: theme.colorScheme.primary),
      ],
    );
  }
}

/// A rendered scene clip: an inline [InlineVideoPlayer] when the clip URL is
/// playable (poster = the approved keyframe), else a static keyframe still with
/// a ready badge (the clip exists but has no servable URL yet).
class _ClipPreview extends StatelessWidget {
  const _ClipPreview({
    required this.clipUrl,
    required this.keyframeUrl,
    required this.aspectRatio,
    required this.label,
    this.compact = false,
  });

  final String? clipUrl;
  final String? keyframeUrl;
  final double aspectRatio;
  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Widget preview;
    if (isPlayableVideoUrl(clipUrl)) {
      preview = InlineVideoPlayer(
        url: clipUrl!,
        aspectRatio: aspectRatio,
        posterUrl: keyframeUrl,
      );
    } else {
      preview = ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: AspectRatio(
          aspectRatio: aspectRatio,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (keyframeUrl != null)
                Image.network(
                  keyframeUrl!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    color: theme.colorScheme.surfaceContainerHighest,
                  ),
                )
              else
                Container(color: theme.colorScheme.surfaceContainerHighest),
              Container(color: Colors.black26),
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    label,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    // Keep a 9:16 preview from dominating the card width.
    return compact
        ? Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(width: 160, child: preview),
          )
        : preview;
  }
}

class _ApproveButton extends StatelessWidget {
  const _ApproveButton({
    required this.approved,
    required this.enabled,
    required this.onPressed,
  });

  final bool approved;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final icon = approved ? Icons.check_circle : Icons.check_circle_outline;
    final label = approved ? 'Approved' : 'Approve';
    if (approved) {
      return FilledButton.icon(
        onPressed: enabled ? onPressed : null,
        icon: Icon(icon, size: 18),
        label: Text(label),
      );
    }
    return OutlinedButton.icon(
      onPressed: enabled ? onPressed : null,
      icon: Icon(icon, size: 18),
      label: Text(label),
    );
  }
}

class _RepromptDialog extends StatefulWidget {
  const _RepromptDialog();

  @override
  State<_RepromptDialog> createState() => _RepromptDialogState();
}

class _RepromptDialogState extends State<_RepromptDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Refine the draft'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 3,
        decoration: const InputDecoration(
          hintText: 'e.g. warmer light, add a smiling moon',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Regenerate'),
        ),
      ],
    );
  }
}

/// Final export: assemble the approved scene clips + master audio into one MP4
/// per aspect ratio, with an optional 0-credit animatic fallback for scenes that
/// have no clip yet. Produced files are listed from `project.outputs`.
class _ExportSection extends ConsumerStatefulWidget {
  const _ExportSection({required this.project, required this.busy});

  final Project project;
  final bool busy;

  @override
  ConsumerState<_ExportSection> createState() => _ExportSectionState();
}

class _ExportSectionState extends ConsumerState<_ExportSection> {
  bool _allowAnimatic = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final project = widget.project;
    final busy = widget.busy;
    final scenesAsync = ref.watch(scenesStreamProvider(project.id));
    final scenes = scenesAsync.valueOrNull ?? const <Scene>[];
    final deliverables = project.deliverables;

    final hasScenes = scenes.isNotEmpty;
    final hasAudio = project.audio != null;
    final canExport = !busy && hasScenes && hasAudio;
    final outputs = project.outputs;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Export', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'Stitch the scene clips and the song into a finished video. '
          'FFmpeg assembly runs on the render server.',
          style: theme.textTheme.bodySmall,
        ),
        if (!hasAudio || !hasScenes)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              !hasAudio
                  ? 'Add audio before exporting.'
                  : 'Plan a scene timeline before exporting.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _allowAnimatic,
          onChanged: busy ? null : (v) => setState(() => _allowAnimatic = v),
          title: const Text('Allow synced animatic preview'),
          subtitle: const Text(
            'Scenes without a clip render as a storyboard still (0 credits).',
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (deliverables.generate16x9)
              FilledButton.icon(
                onPressed: canExport ? () => _assemble(context, '16:9') : null,
                icon: const Icon(Icons.movie_outlined, size: 18),
                label: Text(
                  outputs.long16x9 == null ? 'Export 16:9' : 'Re-export 16:9',
                ),
              ),
            if (deliverables.generate9x16)
              FilledButton.tonalIcon(
                onPressed: canExport ? () => _assemble(context, '9:16') : null,
                icon: const Icon(Icons.smartphone_outlined, size: 18),
                label: Text(
                  outputs.short9x16 == null
                      ? 'Export 9:16 Short'
                      : 'Re-export 9:16',
                ),
              ),
          ],
        ),
        if (!outputs.isEmpty) ...[
          const SizedBox(height: 12),
          if (outputs.long16x9 != null)
            _OutputCard(output: outputs.long16x9!, label: '16:9 YouTube'),
          if (outputs.short9x16 != null)
            _OutputCard(output: outputs.short9x16!, label: '9:16 Short'),
        ],
      ],
    );
  }

  List<Character> _sceneCharacters(List<Scene> scenes) {
    final all = ref.read(charactersStreamProvider).valueOrNull ?? const [];
    final ids = {for (final s in scenes) ...s.characterIds};
    return all.where((c) => ids.contains(c.id)).toList();
  }

  Future<void> _assemble(BuildContext context, String aspectRatio) async {
    final messenger = ScaffoldMessenger.of(context);
    final scenes =
        ref.read(scenesStreamProvider(widget.project.id)).valueOrNull ??
        const <Scene>[];
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .assembleVideo(
          project: widget.project,
          scenes: scenes,
          aspectRatio: aspectRatio,
          characters: _sceneCharacters(scenes),
          allowAnimaticFallback: _allowAnimatic,
        );
    if (!context.mounted) return;
    switch (result) {
      case Ok<Project>():
        ref.invalidate(projectProvider(widget.project.id));
        messenger.showSnackBar(
          SnackBar(content: Text('$aspectRatio video ready.')),
        );
      case Err<Project>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }
}

class _OutputCard extends StatelessWidget {
  const _OutputCard({required this.output, required this.label});

  final ProjectOutput output;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isPlayableVideoUrl(output.url))
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: InlineVideoPlayer(
                url: output.url,
                aspectRatio: label.contains('9:16') ? 9 / 16 : 16 / 9,
              ),
            ),
          ListTile(
            leading: Icon(
              output.isAnimaticPreview
                  ? Icons.auto_stories_outlined
                  : Icons.ondemand_video_outlined,
            ),
            title: Text(label, style: theme.textTheme.titleSmall),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(output.mode, style: theme.textTheme.bodySmall),
                Text(
                  '${output.durationSec}s · ${output.filename}',
                  style: theme.textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
            isThreeLine: true,
            trailing: IconButton(
              tooltip: 'Copy link',
              icon: const Icon(Icons.copy_outlined),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: output.url));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Export link copied.')),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Credits: a projected render cost from the current timeline + settings, a
/// budget bar when a `creditBudget` is set, and the live per-project ledger of
/// what has actually been spent (written server-side after each billed action).
class _CreditsSection extends ConsumerWidget {
  const _CreditsSection({required this.project});

  final Project project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scenes =
        ref.watch(scenesStreamProvider(project.id)).valueOrNull ??
        const <Scene>[];
    final ledgerAsync = ref.watch(projectLedgerStreamProvider(project.id));
    final estimate = estimateProjectCost(
      scenes: scenes,
      deliverables: project.deliverables,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Credits', style: theme.textTheme.titleMedium),
        const SizedBox(height: 10),
        _EstimateCard(
          estimate: estimate,
          budget: project.creditBudget,
          spent: ledgerAsync.valueOrNull == null
              ? null
              : CreditSummary.of(ledgerAsync.value!).totalCredits,
        ),
        const SizedBox(height: 12),
        Text('Spent so far', style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        ledgerAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Text(
            e is Failure ? e.message : 'Could not load the ledger.',
            style: theme.textTheme.bodySmall,
          ),
          data: (entries) {
            if (entries.isEmpty) {
              return Text(
                'No charges yet — generating frames, scenes and songs records '
                'credits here.',
                style: theme.textTheme.bodySmall,
              );
            }
            final summary = CreditSummary.of(entries);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${summary.totalCredits} credits spent · '
                  '~\$${summary.totalUsd.toStringAsFixed(2)} '
                  '(${summary.entryCount} charge(s))',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                for (final e in entries.take(12)) _LedgerTile(entry: e),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _EstimateCard extends StatelessWidget {
  const _EstimateCard({
    required this.estimate,
    required this.budget,
    required this.spent,
  });

  final CreditEstimate estimate;
  final double? budget;
  final int? spent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final overBudget =
        budget != null && estimate.totalCredits.toDouble() > budget!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Projected render cost',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                Text(
                  '${estimate.totalCredits} cr · '
                  '~\$${estimate.totalUsd.toStringAsFixed(2)}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final line in estimate.lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(line.label, style: theme.textTheme.bodySmall),
                    ),
                    Text(
                      line.credits == 0 ? 'free' : '${line.credits} cr',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            if (budget != null) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: budget! <= 0
                    ? 0
                    : (estimate.totalCredits / budget!).clamp(0.0, 1.0),
                color: overBudget ? theme.colorScheme.error : null,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
              const SizedBox(height: 4),
              Text(
                overBudget
                    ? 'Over the ${budget!.round()}-credit budget by '
                          '${estimate.totalCredits - budget!.round()} cr'
                    : 'Budget: ${estimate.totalCredits}/${budget!.round()} cr'
                          '${spent != null ? ' · $spent spent' : ''}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: overBudget ? theme.colorScheme.error : null,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LedgerTile extends StatelessWidget {
  const _LedgerTile({required this.entry});

  final CreditLedgerEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.action.isEmpty ? 'Charge' : entry.action,
                  style: theme.textTheme.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  entry.model,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text('${entry.credits} cr', style: theme.textTheme.labelMedium),
        ],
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

/// Edit a project's core details (title, concept, visual style, target age and
/// optional credit budget). Persists via the controller's `save`.
class _EditProjectSheet extends ConsumerStatefulWidget {
  const _EditProjectSheet({required this.project});

  final Project project;

  @override
  ConsumerState<_EditProjectSheet> createState() => _EditProjectSheetState();
}

class _EditProjectSheetState extends ConsumerState<_EditProjectSheet> {
  late final TextEditingController _title;
  late final TextEditingController _concept;
  late final TextEditingController _visualStyle;
  late final TextEditingController _targetAge;
  late final TextEditingController _budget;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final p = widget.project;
    _title = TextEditingController(text: p.title);
    _concept = TextEditingController(text: p.concept);
    _visualStyle = TextEditingController(text: p.visualStyle);
    _targetAge = TextEditingController(text: p.targetAge);
    _budget = TextEditingController(
      text: p.creditBudget != null && p.creditBudget! > 0
          ? p.creditBudget!.toStringAsFixed(0)
          : '',
    );
  }

  @override
  void dispose() {
    _title.dispose();
    _concept.dispose();
    _visualStyle.dispose();
    _targetAge.dispose();
    _budget.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Title is required.');
      return;
    }
    final budgetText = _budget.text.trim();
    final budget = budgetText.isEmpty ? null : double.tryParse(budgetText);
    if (budgetText.isNotEmpty && (budget == null || budget < 0)) {
      setState(() => _error = 'Credit budget must be a positive number.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final updated = widget.project.copyWith(
      title: title,
      concept: _concept.text.trim(),
      visualStyle: _visualStyle.text.trim(),
      targetAge: _targetAge.text.trim(),
      creditBudget: budget ?? 0,
      updatedAt: DateTime.now(),
    );
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .save(updated);
    if (!mounted) return;
    switch (result) {
      case Ok<Project>():
        ref.invalidate(projectProvider(widget.project.id));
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
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Edit project', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              controller: _title,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _concept,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Concept'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _visualStyle,
              decoration: const InputDecoration(labelText: 'Visual style'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _targetAge,
              decoration: const InputDecoration(labelText: 'Target age'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _budget,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Credit budget (optional)',
                hintText: 'Cap total credits for this project — blank for none',
              ),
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
                  : const Text('Save changes'),
            ),
          ],
        ),
      ),
    );
  }
}
