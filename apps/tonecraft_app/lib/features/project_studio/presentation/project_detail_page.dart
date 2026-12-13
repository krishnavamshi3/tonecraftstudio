import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../design_system/app_shell.dart';
import '../../../design_system/confirm_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../design_system/media/media_viewer.dart';
import '../../../design_system/video/inline_video_player.dart';
import '../../character_vault/presentation/character_providers.dart';
import '../data/clip_downloader.dart';
import '../../location_vault/presentation/places_section.dart';
import '../../location_vault/presentation/location_providers.dart';
import 'cast_section.dart';
import 'export_clips.dart';
import '../../character_vault/presentation/character_mention.dart';
import 'concept_form.dart';
import 'project_options.dart';
import 'project_overview.dart';
import 'project_providers.dart';
import 'project_steps.dart';
import 'scene_models.dart';
import 'scene_references.dart';
import 'song_steps.dart';
import 'story_steps.dart';
import 'voiceover_section.dart';

/// Project overview: a modern hero + step list. Every step opens its own page
/// ([ProjectStepPage]) because scripts, casts and scenes are too big to share
/// one screen.
class ProjectDetailPage extends ConsumerWidget {
  const ProjectDetailPage({required this.projectId, super.key});

  final String projectId;

  static const routePath = '/projects/:id';
  static const routeName = 'project-detail';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projectAsync = ref.watch(projectProvider(projectId));

    return Scaffold(
      appBar: AppBar(
        leading: const BackOrDashboardButton(),
        title: const Text('Project'),
        actions: const [DashboardAction()],
      ),
      body: projectAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Text(e is Failure ? e.message : 'Could not load project.'),
        ),
        data: (project) => ProjectOverview(project: project),
      ),
    );
  }
}

/// One full-screen page per production step (script, cast, scenes, export) plus
/// the details form and credits ledger. [slug] is the route's last segment.
class ProjectStepPage extends ConsumerWidget {
  const ProjectStepPage({
    required this.projectId,
    required this.slug,
    super.key,
  });

  final String projectId;
  final String slug;

  static const routeSuffix = ':step';
  static const detailsSlug = 'details';
  static const creditsSlug = 'credits';

  static String titleFor(String slug) {
    if (slug == detailsSlug) return 'Project details';
    if (slug == creditsSlug) return 'Credits & usage';
    return ProjectStep.fromPath(slug)?.title ?? 'Project';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projectAsync = ref.watch(projectProvider(projectId));
    final busy = ref.watch(projectStudioControllerProvider).isLoading;

    return Scaffold(
      appBar: AppBar(
        leading: const BackOrDashboardButton(),
        title: Text(
          slug == 'script' && projectAsync.valueOrNull != null
              ? ProjectProgress(projectAsync.value!).title(ProjectStep.script)
              : titleFor(slug),
        ),
        actions: const [DashboardAction()],
      ),
      body: projectAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Text(e is Failure ? e.message : 'Could not load project.'),
        ),
        data: (project) {
          if (slug == detailsSlug) {
            return _EditProjectSheet(project: project);
          }
          if (slug != creditsSlug && ProjectStep.fromPath(slug) == null) {
            return const Center(child: Text('Page not found.'));
          }
          return _Body(project: project, busy: busy, slug: slug);
        },
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.project, required this.busy, required this.slug});

  final Project project;
  final bool busy;
  final String slug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isLyric = project.productionFlow != ProductionFlow.storyVoiceover;
    // Keep text measures comfortable on tablet/web: cap the content column and
    // center it instead of letting cards stretch edge-to-edge on wide viewports.
    final width = MediaQuery.sizeOf(context).width;
    final horizontal = width > 860 ? (width - 820) / 2 : 20.0;

    final List<Widget> children;
    switch (slug) {
      case 'cast':
        children = [
          CastSection(
            project: project,
            onChanged: () => ref.invalidate(projectProvider(project.id)),
          ),
          PlacesSection(projectId: project.id),
        ];
      case 'scenes':
        children = [
          _ScenesSection(
            project: project,
            busy: busy,
            onRecommend: () => _recommendScenes(context, ref),
            onBeatGrid: () => _buildLocalTimeline(context, ref),
            onDirect: () => _directAllScenes(context, ref),
            onBuildFromScript: () => _buildScenesFromScript(context, ref),
          ),
        ];
      case 'transcript':
        children = [
          SongTranscriptStep(
            project: project,
            busy: busy,
            onTranscribe: () => _transcribe(context, ref),
          ),
        ];
      case 'export':
        children = [_ExportSection(project: project, busy: busy)];
      case 'credits':
        children = [_CreditsSection(project: project)];
      default:
        children = isStoryFlow(project)
            ? [StoryScriptStep(project: project, busy: busy)]
            : isSongFlow(project)
            ? [
                SongLyricsAudioStep(
                  project: project,
                  busy: busy,
                  onUploadAudio: () => _upload(context, ref),
                  onGenerateSong: () => _generateSong(context, ref),
                ),
              ]
            : _scriptChildren(context, ref, theme, isLyric);
    }

    return ListView(
      padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: 20),
      children: children,
    );
  }

  List<Widget> _scriptChildren(
    BuildContext context,
    WidgetRef ref,
    ThemeData theme,
    bool isLyric,
  ) {
    return [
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
                onPressed: busy ? null : () => _generateVoiceover(context, ref),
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
    ];
  }

  Future<void> _recommendScenes(BuildContext context, WidgetRef ref) async {
    final existing =
        ref.read(scenesStreamProvider(project.id)).valueOrNull ?? const [];
    if (!await confirmReplaceTimeline(
      context,
      existing,
      action: 'Re-plan scenes',
      voiceovers: generatedVoiceoverCount(ref, project.id),
    )) {
      return;
    }
    if (!context.mounted) return;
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

  Future<void> _buildScenesFromScript(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final existing =
        ref.read(scenesStreamProvider(project.id)).valueOrNull ?? const [];
    if (!await confirmReplaceTimeline(
      context,
      existing,
      action: 'Rebuild from script',
      voiceovers: generatedVoiceoverCount(ref, project.id),
    )) {
      return;
    }
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final all = ref.read(charactersStreamProvider).valueOrNull ?? const [];
    final cast = [
      for (final c in all)
        if (project.castCharacterIds.contains(c.id)) c,
    ];
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .buildScenesFromScript(project: project, cast: cast);
    if (!context.mounted) return;
    switch (result) {
      case Ok<List<Scene>>(:final value):
        ref.invalidate(projectProvider(project.id));
        messenger.showSnackBar(
          SnackBar(
            content: Text('${value.length} scenes built from the script.'),
          ),
        );
      case Err<List<Scene>>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _buildLocalTimeline(BuildContext context, WidgetRef ref) async {
    final existing =
        ref.read(scenesStreamProvider(project.id)).valueOrNull ?? const [];
    if (!await confirmReplaceTimeline(
      context,
      existing,
      action: 'Rebuild free timeline',
      voiceovers: generatedVoiceoverCount(ref, project.id),
    )) {
      return;
    }
    if (!context.mounted) return;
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
      title: 'Refine prompts for ${scenes.length} scenes',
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

/// How much generated work a timeline rebuild would delete.
({int frames, int clips, int voiceovers}) generatedWorkIn(
  List<Scene> scenes, {
  int voiceovers = 0,
}) {
  var frames = 0;
  var clips = 0;
  for (final s in scenes) {
    if (s.hasDraftFrame) frames++;
    if (s.hasFinalFrame) frames++;
    if (s.hasClip16x9) clips++;
    if (s.hasClip9x16) clips++;
  }
  return (frames: frames, clips: clips, voiceovers: voiceovers);
}

/// Voice-overs that already have audio (generated work a rebuild would delete).
int generatedVoiceoverCount(WidgetRef ref, String projectId) =>
    ref
        .read(voiceoversStreamProvider(projectId))
        .valueOrNull
        ?.values
        .where((v) => v.hasAudio)
        .length ??
    0;

/// Rebuilding / re-planning replaces the whole timeline, which deletes every
/// scene's generated frames and clips (they cost credits to regenerate). Asks
/// first, with the counts; returns true straight away when there is nothing to
/// lose.
Future<bool> confirmReplaceTimeline(
  BuildContext context,
  List<Scene> scenes, {
  required String action,
  int voiceovers = 0,
}) async {
  final work = generatedWorkIn(scenes, voiceovers: voiceovers);
  if (work.frames == 0 && work.clips == 0 && work.voiceovers == 0) return true;
  final parts = [
    if (work.frames > 0) '${work.frames} frame(s)',
    if (work.clips > 0) '${work.clips} video clip(s)',
    if (work.voiceovers > 0) '${work.voiceovers} voice-over(s)',
  ];
  return confirmAction(
    context,
    title: '$action?',
    message:
        'This replaces the whole scene timeline and permanently deletes the '
        '${parts.join(', ')} already generated for this project. '
        'Regenerating them uses credits.',
    confirmLabel: action,
  );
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
      content: CharacterMention(
        controller: controller,
        child: TextField(
          controller: controller,
          autofocus: true,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Custom instruction (optional)',
            hintText: 'e.g. make it cosier, add more owls, slower pacing…',
          ),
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
  Future<void> _draftAll(
    BuildContext context,
    WidgetRef ref,
    List<Scene> scenes,
  ) async {
    final redo = scenes.isNotEmpty && scenes.every((s) => s.hasDraftFrame);
    final count = redo
        ? scenes.length
        : scenes.where((s) => !s.hasDraftFrame).length;
    if (count == 0) return;
    final ok = await confirmAction(
      context,
      title: redo ? 'Redraft all frames?' : 'Draft $count frame(s)?',
      message:
          'This generates $count draft starting frame(s), one after another, '
          'using each character\'s images for consistency. Each frame uses '
          'credits.',
      confirmLabel: 'Generate',
    );
    if (!ok || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final chars = ref.read(charactersStreamProvider).valueOrNull ?? const [];
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .generateDraftFrames(
          project: project,
          scenes: scenes,
          allCharacters: chars,
          redo: redo,
        );
    switch (res) {
      case Ok<BatchFrameOutcome>(:final value):
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 8),
            content: Text(
              [
                '${value.done} of ${value.total} draft frame(s) ready.',
                if (value.failed > 0)
                  '${value.failed} failed — see the scenes.',
                if (value.stoppedReason != null)
                  'Stopped: ${value.stoppedReason}',
              ].join(' '),
            ),
          ),
        );
      case Err<BatchFrameOutcome>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _directAllVideos(
    BuildContext context,
    WidgetRef ref,
    List<Scene> scenes,
  ) async {
    final ratios = directAllRatios(project);
    final resolution = project.deliverables.resolution.wire;
    var count = 0;
    var credits = 0;
    for (final s in scenes) {
      for (final r in ratios) {
        if (r == '9:16' ? s.hasClip9x16 : s.hasClip16x9) continue;
        count++;
        credits += clipCredits(s, resolution);
      }
    }
    if (count == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Every scene already has its clip(s).')),
      );
      return;
    }
    final ok = await confirmAction(
      context,
      title: 'Direct all — generate $count clip(s)?',
      message:
          'Creates the video for each scene, one after another, from its '
          'approved starting frame (plus the previous scene\'s ending frame '
          'when it extends), the animation prompt and director notes. '
          'Scenes that already have a clip are skipped.\n\n'
          'Estimated cost: $credits credits (~\$${usdForCredits(credits).toStringAsFixed(2)}) '
          'for ${ratios.join(' + ')} at $resolution.',
      confirmLabel: 'Generate videos',
      destructive: false,
    );
    if (!ok || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final chars = ref.read(charactersStreamProvider).valueOrNull ?? const [];
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .generateAllClips(
          project: project,
          scenes: scenes,
          allCharacters: chars,
        );
    switch (res) {
      case Ok<BatchFrameOutcome>(:final value):
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 8),
            content: Text(
              [
                '${value.done} of ${value.total} clip(s) ready.',
                if (value.failed > 0)
                  '${value.failed} failed — see the scenes.',
                if (value.stoppedReason != null)
                  'Stopped: ${value.stoppedReason}',
              ].join(' '),
            ),
          ),
        );
      case Err<BatchFrameOutcome>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _finalAll(
    BuildContext context,
    WidgetRef ref,
    List<Scene> scenes,
  ) async {
    final redo = scenes.isNotEmpty && scenes.every((s) => s.hasFinalFrame);
    final count = redo
        ? scenes.length
        : scenes.where((s) => !s.hasFinalFrame).length;
    if (count == 0) return;
    final d = project.deliverables;
    final credits = count * imageCredits(d.imageModel, d.imageSize);
    final ok = await confirmAction(
      context,
      title: redo
          ? 'Regenerate all final frames?'
          : 'Generate $count final frame(s)?',
      message:
          'Creates the final starting frame for $count scene(s), one after '
          'another, using each character\'s images for consistency. Estimated '
          'cost: $credits credits (~\$${usdForCredits(credits).toStringAsFixed(2)}). '
          'Keep the app open until it finishes.',
      confirmLabel: 'Generate',
      destructive: redo,
    );
    if (!ok || !context.mounted) return;
    final chars = ref.read(charactersStreamProvider).valueOrNull ?? const [];
    await ref
        .read(projectStudioControllerProvider.notifier)
        .generateFinalFrames(
          project: project,
          scenes: scenes,
          allCharacters: chars,
          redo: redo,
        );
  }

  Future<void> _deleteAll(
    BuildContext context,
    WidgetRef ref,
    List<Scene> scenes,
  ) async {
    final ok = await confirmAction(
      context,
      title: 'Delete all generated content?',
      message:
          'Removes every scene\'s draft/final frames, video clips and '
          'voice-overs. Your scene plan, characters and locations are kept. '
          'Regenerating uses credits.',
      confirmLabel: 'Delete all',
    );
    if (!ok || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .clearAllGeneratedContent(scenes);
    if (res is Ok<int>) {
      await ref
          .read(projectStudioControllerProvider.notifier)
          .deleteAllVoiceovers(project);
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(switch (res) {
          Ok<int>(:final value) =>
            'Cleared generated content from $value scene(s).',
          Err<int>(:final failure) => failure.message,
        }),
      ),
    );
  }

  Future<void> _fixScenes(
    BuildContext context,
    WidgetRef ref,
    List<Scene> scenes,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final chars = ref.read(charactersStreamProvider).valueOrNull ?? const [];
    final plan = planSceneFixes(scenes, project, chars);
    if (plan.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Every scene already uses the right characters.'),
        ),
      );
      return;
    }
    final groups = plan.newGroups;
    final ok = await confirmAction(
      context,
      title: 'Fix ${plan.fixes.length} scene(s)?',
      message:
          'Makes each scene use exactly the characters its prompt names, and '
          'folds any scene with more than $kOmniMaxCharacterRefs characters '
          'into a group character so they all stay consistent. Blank camera '
          'moves and animation prompts are written for you.\n\n'
          '${groups == 0 ? 'No new images needed.' : '$groups new group image(s) will be drawn — about 5 credits each.'}\n\n'
          'Then: Draft all frames → Final frames → Approve → Direct all.',
      confirmLabel: 'Fix scenes',
      destructive: false,
    );
    if (!ok || !context.mounted) return;
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 20),
        content: Text(
          groups == 0
              ? 'Fixing scenes…'
              : 'Fixing scenes — drawing $groups group image(s)…',
        ),
      ),
    );
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .fixScenes(project: project, scenes: scenes);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(switch (res) {
          Ok<SceneFixOutcome>(:final value) =>
            'Fixed ${value.scenesChanged} scene(s)'
                '${value.groupsCreated > 0 ? ', created ${value.groupsCreated} group(s)' : ''}'
                '. Next: draft the frames.',
          Err<SceneFixOutcome>(:final failure) => failure.message,
        }),
      ),
    );
  }

  Future<void> _approveAll(
    BuildContext context,
    WidgetRef ref,
    List<Scene> scenes,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .approveAllFrames(scenes);
    switch (res) {
      case Ok<int>(:final value):
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              value == 0
                  ? 'Nothing to approve — generate frames first, or all are '
                        'already approved.'
                  : 'Approved $value scene(s).',
            ),
          ),
        );
      case Err<int>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  const _ScenesSection({
    required this.project,
    required this.busy,
    required this.onRecommend,
    required this.onBeatGrid,
    required this.onDirect,
    required this.onBuildFromScript,
  });

  final Project project;
  final bool busy;
  final VoidCallback onBuildFromScript;
  final VoidCallback onRecommend;
  final VoidCallback onBeatGrid;
  final VoidCallback onDirect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scenesAsync = ref.watch(scenesStreamProvider(project.id));
    final hasScenes = scenesAsync.valueOrNull?.isNotEmpty == true;
    final story = isStoryFlow(project);
    final canPlan = !busy && project.audio != null;
    final canBuildFromScript = !busy && isTcsText(project.scriptText ?? '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Scene timeline', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (story)
              Tooltip(
                message:
                    'Free, no AI — one scene per script scene, with its '
                    'characters, spoken lines, audio and camera',
                child: FilledButton.icon(
                  onPressed: canBuildFromScript ? onBuildFromScript : null,
                  icon: const Icon(Icons.account_tree_outlined),
                  label: Text(
                    hasScenes
                        ? 'Rebuild from script'
                        : 'Build scenes from script',
                  ),
                ),
              ),
            if (!story)
              Tooltip(
                message: 'Instant beat-grid from the track — 0 credits, no AI',
                child: OutlinedButton.icon(
                  onPressed: canPlan ? onBeatGrid : null,
                  icon: const Icon(Icons.grid_view_outlined),
                  label: Text(
                    hasScenes ? 'Rebuild free grid' : 'Free timeline',
                  ),
                ),
              ),
            if (!story)
              FilledButton.icon(
                onPressed: canPlan ? onRecommend : null,
                icon: const Icon(Icons.auto_awesome_outlined),
                label: Text(hasScenes ? 'Re-plan (AI)' : 'Recommend scenes'),
              ),
            if (hasScenes)
              Tooltip(
                message:
                    'Generate a low-res draft starting frame for every scene '
                    'that has none, in order',
                child: FilledButton.tonalIcon(
                  onPressed: busy
                      ? null
                      : () => _draftAll(
                          context,
                          ref,
                          scenesAsync.valueOrNull ?? const [],
                        ),
                  icon: const Icon(Icons.image_outlined),
                  label: Text(
                    (scenesAsync.valueOrNull ?? const []).every(
                          (s) => s.hasDraftFrame,
                        )
                        ? 'Redraft all frames'
                        : 'Draft all frames',
                  ),
                ),
              ),
            if (hasScenes)
              Tooltip(
                message:
                    'Generate the final starting frame for every scene that '
                    'has none, in order',
                child: FilledButton.tonalIcon(
                  key: const ValueKey('final-all'),
                  onPressed: busy
                      ? null
                      : () => _finalAll(
                          context,
                          ref,
                          scenesAsync.valueOrNull ?? const [],
                        ),
                  icon: const Icon(Icons.high_quality_outlined),
                  label: Text(
                    (scenesAsync.valueOrNull ?? const []).every(
                          (s) => s.hasFinalFrame,
                        )
                        ? 'Regenerate all final frames'
                        : 'Generate all final frames',
                  ),
                ),
              ),
            if (hasScenes)
              Tooltip(
                message: 'Approve every scene that has a frame',
                child: FilledButton.tonalIcon(
                  onPressed: busy
                      ? null
                      : () => _approveAll(
                          context,
                          ref,
                          scenesAsync.valueOrNull ?? const [],
                        ),
                  icon: const Icon(Icons.done_all_rounded),
                  label: const Text('Approve all'),
                ),
              ),
            if (hasScenes &&
                (scenesAsync.valueOrNull ?? const []).any(
                  (s) =>
                      s.hasDraftFrame ||
                      s.hasFinalFrame ||
                      s.hasClip16x9 ||
                      s.hasClip9x16,
                ))
              Tooltip(
                message: 'Delete every generated frame and clip',
                child: OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => _deleteAll(
                          context,
                          ref,
                          scenesAsync.valueOrNull ?? const [],
                        ),
                  icon: const Icon(Icons.delete_sweep_outlined),
                  label: const Text('Delete all generated'),
                ),
              ),
            if (hasScenes)
              Tooltip(
                message: 'Director Agent refines every scene + project memory',
                child: OutlinedButton.icon(
                  onPressed: busy ? null : onDirect,
                  icon: const Icon(Icons.edit_note_outlined),
                  label: const Text('Refine prompts (AI)'),
                ),
              ),
            if (hasScenes)
              Builder(
                builder: (context) {
                  final all = scenesAsync.valueOrNull ?? const <Scene>[];
                  final ratios = directAllRatios(project);
                  final notReady = all
                      .where((s) => !(s.hasFinalFrame && s.sceneApproved))
                      .length;
                  var have = 0;
                  var left = 0;
                  for (final sc in all) {
                    for (final r in ratios) {
                      (r == '9:16' ? sc.hasClip9x16 : sc.hasClip16x9)
                          ? have++
                          : left++;
                    }
                  }
                  final allDone = left == 0 && have > 0;
                  return Tooltip(
                    message: allDone
                        ? 'Every scene already has its clip. Use Re-render on a '
                              'scene to replace one.'
                        : notReady > 0
                        ? '$notReady scene(s) still need an approved final '
                              'starting frame'
                        : 'Generate the video for every scene that has none yet, '
                              'in order, from its starting frame + the previous '
                              'ending frame',
                    child: FilledButton.icon(
                      key: const ValueKey('direct-all'),
                      onPressed: busy || notReady > 0 || allDone
                          ? null
                          : () => _directAllVideos(context, ref, all),
                      icon: Icon(
                        allDone
                            ? Icons.check_circle_outline
                            : Icons.movie_creation_outlined,
                      ),
                      label: Text(
                        allDone
                            ? 'All clips generated'
                            : have > 0
                            ? 'Generate $left remaining clip(s)'
                            : 'Direct all',
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
        const _BatchRunBanner(),
        if (hasScenes)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Tooltip(
                  message:
                      'One click: scenes use exactly the characters their '
                      'prompts name; crowds become group characters',
                  child: FilledButton.icon(
                    key: const ValueKey('fix-scenes'),
                    onPressed: busy
                        ? null
                        : () => _fixScenes(
                            context,
                            ref,
                            scenesAsync.valueOrNull ?? const [],
                          ),
                    icon: const Icon(Icons.auto_fix_high_outlined),
                    label: const Text('Fix scenes for me'),
                  ),
                ),
                Text(
                  'Then draft frames → final frames → approve → Direct all.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        if (!story && project.audio == null)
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
                story
                    ? 'No scenes yet — build them from your script.'
                    : 'No scenes yet — recommend a timeline to get started.',
                style: theme.textTheme.bodyMedium,
              );
            }
            final characters =
                ref.watch(charactersStreamProvider).valueOrNull ?? const [];
            return Column(
              children: [
                if (voiceoverEnabled(project)) ...[
                  MusicCard(project: project, scenes: scenes, busy: busy),
                  VoiceoverBatchBar(
                    project: project,
                    scenes: scenes,
                    busy: busy,
                  ),
                ],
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

/// Progress / success / failure of this scene's frame generation.
class _FrameRunBanner extends ConsumerWidget {
  const _FrameRunBanner({
    required this.sceneId,
    required this.onRetry,
    this.clips = false,
  });

  final String sceneId;
  final void Function(String tier)? onRetry;

  /// Show the video-clip run (tier = aspect ratio) instead of the frame run.
  final bool clips;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runs = clips ? clipRunsProvider : frameRunsProvider;
    final run = ref.watch(runs.select((m) => m[sceneId]));
    if (run == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final what = clips
        ? '${run.tier} clip'
        : (run.tier == 'final' ? 'final frame' : 'draft frame');

    final (IconData? icon, Color color, String text) = switch (run.status) {
      FrameRunStatus.queued => (
        Icons.schedule,
        scheme.onSurfaceVariant,
        'Queued — $what',
      ),
      FrameRunStatus.running => (
        null,
        scheme.primary,
        clips
            ? 'Generating $what… this can take a couple of minutes'
            : 'Generating $what…',
      ),
      FrameRunStatus.done => (
        Icons.check_circle,
        Colors.green.shade700,
        'The $what is ready',
      ),
      FrameRunStatus.failed => (
        Icons.error_outline,
        scheme.error,
        'Failed: ${run.message ?? 'could not generate the $what'}',
      ),
    };

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (icon != null)
                  Icon(icon, size: 18, color: color)
                else
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: color,
                    ),
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    text,
                    style: theme.textTheme.bodySmall?.copyWith(color: color),
                  ),
                ),
                if (run.status == FrameRunStatus.failed && onRetry != null)
                  TextButton(
                    onPressed: () => onRetry!(run.tier),
                    child: const Text('Retry'),
                  ),
                if (run.status == FrameRunStatus.done ||
                    run.status == FrameRunStatus.failed)
                  IconButton(
                    tooltip: 'Dismiss',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: () {
                      final next = {...ref.read(runs)}..remove(sceneId);
                      ref.read(runs.notifier).state = next;
                    },
                  ),
              ],
            ),
            if (run.status == FrameRunStatus.running) ...[
              const SizedBox(height: 6),
              const LinearProgressIndicator(minHeight: 3),
            ],
          ],
        ),
      ),
    );
  }
}

/// Shown when the scene's stored status says a render is in flight (e.g. it was
/// started before the app was closed and reopened).
class _ServerProgressNote extends ConsumerWidget {
  const _ServerProgressNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

/// Progress of the batch action in flight (draft/final frames, Direct all):
/// a bar with done / failed counts, and a summary + dismiss once it finishes.
class _BatchRunBanner extends ConsumerWidget {
  const _BatchRunBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final run = ref.watch(batchRunProvider);
    if (run == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final failedAny = run.failed > 0 || run.stoppedReason != null;
    final color = !run.finished
        ? scheme.primary
        : (failedAny ? scheme.error : Colors.green.shade700);
    final processed = run.done + run.failed;
    final text = run.finished
        ? '${run.done} of ${run.total} ${run.label} ready'
              '${run.failed > 0 ? ' · ${run.failed} failed (see the scenes)' : ''}'
              '${run.stoppedReason != null ? ' · stopped: ${run.stoppedReason}' : ''}'
        : 'Generating ${run.label}: $processed of ${run.total} done'
              '${run.failed > 0 ? ' · ${run.failed} failed' : ''}'
              ' — keep the app open';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  run.finished
                      ? (failedAny ? Icons.error_outline : Icons.check_circle)
                      : Icons.autorenew,
                  size: 18,
                  color: color,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    text,
                    style: theme.textTheme.bodySmall?.copyWith(color: color),
                  ),
                ),
                if (run.finished)
                  IconButton(
                    tooltip: 'Dismiss',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: () =>
                        ref.read(batchRunProvider.notifier).state = null,
                  ),
              ],
            ),
            if (!run.finished) ...[
              const SizedBox(height: 6),
              LinearProgressIndicator(
                minHeight: 3,
                value: run.total == 0 ? null : processed / run.total,
              ),
            ],
          ],
        ),
      ),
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

  /// Save this scene's generated clip(s) — available as soon as a clip exists.
  Future<void> _downloadClips(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref
        .read(clipDownloaderProvider)
        .save(readyClipFiles([scene], project.title));
    if (result case Err<void>(:final failure)) {
      messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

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
                    '${scene.index}',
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
                if (scene.hasClip16x9 || scene.hasClip9x16)
                  IconButton(
                    tooltip: 'Download scene ${scene.index} clip',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.download_rounded, size: 20),
                    onPressed: () => _downloadClips(context, ref),
                  ),
                if (scene.hasDraftFrame ||
                    scene.hasFinalFrame ||
                    scene.hasClip16x9 ||
                    scene.hasClip9x16)
                  PopupMenuButton<String>(
                    tooltip: 'Delete generated content',
                    icon: const Icon(Icons.delete_outline, size: 20),
                    enabled: !busy,
                    onSelected: (v) => _delete(context, ref, v),
                    itemBuilder: (_) => [
                      if (scene.hasDraftFrame || scene.hasFinalFrame)
                        const PopupMenuItem(
                          value: 'frames',
                          child: Text('Delete frames'),
                        ),
                      if (scene.hasClip16x9 || scene.hasClip9x16)
                        const PopupMenuItem(
                          value: 'clips',
                          child: Text('Delete clips'),
                        ),
                      const PopupMenuItem(
                        value: 'all',
                        child: Text('Delete frames and clips'),
                      ),
                    ],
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
            const SizedBox(height: 6),
            _SceneLocationPicker(project: project, scene: scene),
            SceneReferences(scene: scene, project: project),
            SceneModelPicker(
              scene: scene,
              project: project,
              previousScene: previousScene,
            ),
            _FrameRunBanner(
              sceneId: scene.id,
              onRetry: busy ? null : (tier) => _frame(context, ref, tier),
            ),
            for (final t in const ['draft', 'final'])
              if (scene.isFrameGenerating(t))
                _ServerProgressNote(
                  text:
                      'A $t frame is being generated on the server — it '
                      'will appear here when it finishes.',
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
            _MotionLines(scene: scene),
            if (hasFrame) ...[
              const SizedBox(height: 10),
              MediaTile(
                imageUrl: frameUrl,
                aspectRatio: 16 / 9,
                label: scene.finalFrameUrl?.isNotEmpty == true
                    ? 'Final'
                    : 'Draft',
                onOpen: () => showImageViewer(
                  context,
                  url: frameUrl,
                  title:
                      'Scene ${scene.index} · ${scene.title.isEmpty ? 'Untitled' : scene.title}',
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
                  onPressed: busy ? null : () => _editScene(context, ref),
                  icon: const Icon(Icons.tune, size: 18),
                  label: const Text('Edit'),
                ),
                TextButton.icon(
                  onPressed: busy ? null : () => _directScene(context, ref),
                  icon: const Icon(Icons.edit_note_outlined, size: 18),
                  label: const Text('Refine'),
                ),
                Tooltip(
                  message: scene.hasFinalFrame
                      ? 'Generate this scene\'s video from its final starting frame'
                      : 'Generate the final starting frame first',
                  child: TextButton.icon(
                    key: ValueKey('direct-scene-${scene.id}'),
                    onPressed: busy || !scene.hasFinalFrame
                        ? null
                        : () => _directSceneVideo(context, ref),
                    icon: const Icon(Icons.movie_creation_outlined, size: 18),
                    label: const Text('Direct'),
                  ),
                ),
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
            if (voiceoverEnabled(project))
              SceneVoiceoverBox(scene: scene, project: project, busy: busy),
          ],
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, String what) async {
    final frames = what != 'clips';
    final clips = what != 'frames';
    final ok = await confirmAction(
      context,
      title: 'Delete generated content?',
      message:
          'Removes scene ${scene.index}\'s '
          '${frames && clips
              ? 'frames and clips'
              : frames
              ? 'frames'
              : 'clips'}'
          '. The scene plan is kept; regenerating uses credits.',
      confirmLabel: 'Delete',
    );
    if (!ok || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .clearSceneContent(scene, frames: frames, clips: clips);
    messenger.showSnackBar(
      SnackBar(
        content: Text(switch (res) {
          Ok<Scene>() => 'Deleted.',
          Err<Scene>(:final failure) => failure.message,
        }),
      ),
    );
  }

  List<Character> _sceneCharacters() =>
      sceneCastFor(scene, project, allCharacters);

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

  Future<void> _editScene(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final edited = await showDialog<_SceneEdit>(
      context: context,
      builder: (_) => _SceneEditDialog(scene: scene, projectId: project.id),
    );
    if (edited == null) return;
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .editScene(
          scene,
          title: edited.title,
          lyrics: edited.lyrics,
          visualPrompt: edited.visualPrompt,
          cameraMotion: edited.cameraMotion,
          animationPrompt: edited.animationPrompt,
        );
    messenger.showSnackBar(
      SnackBar(
        content: Text(switch (res) {
          Ok<Scene>() => 'Scene ${scene.index} updated.',
          Err<Scene>(:final failure) => failure.message,
        }),
      ),
    );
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

  /// Per-scene "Direct": render this scene's clip(s) — the same ratios as
  /// "Direct all" (16:9; Shorts 9:16) — from its final starting frame.
  Future<void> _directSceneVideo(BuildContext context, WidgetRef ref) async {
    for (final r in directAllRatios(project)) {
      if (!context.mounted) return;
      await _clip(context, ref, r);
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
    // A scene that already has this clip is only re-rendered on purpose: it
    // replaces the clip and costs credits again.
    final has = aspectRatio == '9:16' ? scene.hasClip9x16 : scene.hasClip16x9;
    if (has) {
      final credits = clipCredits(scene, project.deliverables.resolution.wire);
      final ok = await confirmAction(
        context,
        title: 'Re-render the $aspectRatio clip?',
        message:
            'Replaces scene ${scene.index}\'s current clip with a new one. '
            'Estimated cost: $credits credits '
            '(~\$${usdForCredits(credits).toStringAsFixed(2)}).',
        confirmLabel: 'Re-render',
        destructive: false,
      );
      if (!ok || !context.mounted) return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .generateScene(
          scene: scene,
          project: project,
          aspectRatio: aspectRatio,
          previousScene: previousScene,
          characters: _sceneCharacters(),
          force: has,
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
/// What the video model will be told to move: the animation beats and the
/// camera move (a default is shown, marked, when the scene has none).
class _MotionLines extends StatelessWidget {
  const _MotionLines({required this.scene});

  final Scene scene;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasCamera = scene.cameraMotion.trim().isNotEmpty;
    final anim = scene.animationPrompt.trim();
    Widget line(
      IconData icon,
      String label,
      String text, {
      bool muted = false,
    }) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 16),
            const SizedBox(width: 6),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$label  ',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    TextSpan(text: text),
                  ],
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontStyle: muted ? FontStyle.italic : null,
                ),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        line(
          Icons.animation_outlined,
          'Animation',
          anim.isEmpty
              ? 'Not written yet — Edit → auto-write, or “Fix scenes for me”.'
              : anim.replaceAll('\n', ' · '),
          muted: anim.isEmpty,
        ),
        line(
          Icons.videocam_outlined,
          'Camera',
          hasCamera
              ? scene.cameraMotion
              : '$kDefaultCamera (default — none set)',
          muted: !hasCamera,
        ),
      ],
    );
  }
}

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
    final ready = scene.hasFinalFrame; // video animates from the final frame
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
        if (!ready)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Generate the final starting frame first — the clip animates from it.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        _FrameRunBanner(
          sceneId: scene.id,
          clips: true,
          onRetry: busy ? null : onGenerate,
        ),
        for (final r in const ['16:9', '9:16'])
          if (scene.isClipGenerating(r))
            _ServerProgressNote(
              text:
                  'A $r clip is being generated on the server — it will '
                  'appear here when it finishes.',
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
                enabled: !busy && ready,
                onPressed: () => onGenerate('16:9'),
              ),
            if (wants9x16)
              _ClipButton(
                label: scene.hasClip9x16 ? 'Re-render 9:16' : '9:16 clip',
                icon: Icons.crop_portrait_outlined,
                status: scene.status9x16,
                hasClip: scene.hasClip9x16,
                enabled: !busy && ready,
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

/// A rendered scene clip as a small tile (poster = the keyframe); tap to play
/// it full screen.
class _ClipPreview extends StatelessWidget {
  const _ClipPreview({
    required this.clipUrl,
    required this.keyframeUrl,
    required this.aspectRatio,
    required this.label,
  });

  final String? clipUrl;
  final String? keyframeUrl;
  final double aspectRatio;
  final String label;

  @override
  Widget build(BuildContext context) {
    final playable = isPlayableVideoUrl(clipUrl);
    return MediaTile(
      imageUrl: keyframeUrl,
      aspectRatio: aspectRatio,
      isVideo: true,
      label: playable ? label : '$label · not playable yet',
      onOpen: () {
        if (!playable) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('This clip has no playable URL yet.')),
          );
          return;
        }
        showVideoViewer(
          context,
          url: clipUrl!,
          aspectRatio: aspectRatio,
          title: label,
        );
      },
    );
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

class _SceneEdit {
  const _SceneEdit(
    this.title,
    this.lyrics,
    this.visualPrompt,
    this.cameraMotion,
    this.animationPrompt,
  );
  final String title;
  final String lyrics;
  final String visualPrompt;
  final String cameraMotion;
  final String animationPrompt;
}

/// Edit a generated scene in place. Type `@` in the prompt or the spoken line
/// to pick a character or place; unknown tags are rejected on save.
class _SceneEditDialog extends ConsumerStatefulWidget {
  const _SceneEditDialog({required this.scene, required this.projectId});

  final Scene scene;
  final String projectId;

  @override
  ConsumerState<_SceneEditDialog> createState() => _SceneEditDialogState();
}

class _SceneEditDialogState extends ConsumerState<_SceneEditDialog> {
  late final _title = TextEditingController(text: widget.scene.title);
  late final _lyrics = TextEditingController(text: widget.scene.lyrics);
  late final _prompt = TextEditingController(text: widget.scene.visualPrompt);
  late final _camera = TextEditingController(text: widget.scene.cameraMotion);
  late final _anim = TextEditingController(
    text: widget.scene.animationPrompt.isEmpty
        ? animationPromptForScene(widget.scene)
        : widget.scene.animationPrompt,
  );

  /// Rebuild the animation prompt from what is currently typed in the dialog.
  void _autoWriteAnimation() {
    final draft = widget.scene.copyWith(
      lyrics: _lyrics.text,
      visualPrompt: _prompt.text,
      cameraMotion: _camera.text,
    );
    setState(() => _anim.text = animationPromptForScene(draft));
  }

  @override
  void dispose() {
    _title.dispose();
    _lyrics.dispose();
    _prompt.dispose();
    _camera.dispose();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Edit scene ${widget.scene.index}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _title,
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              const SizedBox(height: 12),
              CharacterMention(
                controller: _prompt,
                projectId: widget.projectId,
                child: TextField(
                  controller: _prompt,
                  minLines: 4,
                  maxLines: 10,
                  maxLength: 2000,
                  decoration: const InputDecoration(
                    labelText: 'Visual prompt',
                    helperText: 'Type @ to attach a character or place',
                    alignLabelWithHint: true,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              CharacterMention(
                controller: _anim,
                projectId: widget.projectId,
                child: TextField(
                  key: const ValueKey('scene-animation'),
                  controller: _anim,
                  minLines: 3,
                  maxLines: 8,
                  maxLength: 1500,
                  decoration: InputDecoration(
                    labelText: 'Animation prompt (what moves, beat by beat)',
                    helperText:
                        'Sent to the video model with the camera move below',
                    helperMaxLines: 2,
                    alignLabelWithHint: true,
                    suffixIcon: IconButton(
                      key: const ValueKey('auto-animation'),
                      tooltip: 'Auto-write from the prompt, lines and camera',
                      icon: const Icon(Icons.auto_fix_high_outlined),
                      onPressed: _autoWriteAnimation,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              CharacterMention(
                controller: _lyrics,
                projectId: widget.projectId,
                child: TextField(
                  controller: _lyrics,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: 2000,
                  decoration: const InputDecoration(
                    labelText: 'Lyrics / spoken line',
                    alignLabelWithHint: true,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const ValueKey('camera-preset'),
                initialValue: null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Camera move (pick a preset)',
                ),
                items: [
                  for (final m in kCameraMoves)
                    DropdownMenuItem(value: m.text, child: Text(m.label)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _camera.text = v);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _camera,
                maxLength: 400,
                decoration: const InputDecoration(
                  labelText: 'Camera motion',
                  helperText:
                      'Blank uses a gentle push-in on the main character',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            _SceneEdit(
              _title.text,
              _lyrics.text,
              _prompt.text,
              _camera.text,
              _anim.text,
            ),
          ),
          child: const Text('Save'),
        ),
      ],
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
      content: CharacterMention(
        controller: _controller,
        child: TextField(
          controller: _controller,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'e.g. warmer light, add a smiling moon',
          ),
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
/// What the export will mix in: the voice-overs and music that exist right now.
class _MixNote extends ConsumerWidget {
  const _MixNote({required this.project});

  final Project project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scenes =
        ref.watch(scenesStreamProvider(project.id)).valueOrNull ??
        const <Scene>[];
    final vos =
        ref.watch(voiceoversStreamProvider(project.id)).valueOrNull ??
        const <String, SceneVoiceover>{};
    final music = ref.watch(musicStreamProvider(project.id)).valueOrNull;
    final n = voiceoverMixInputs(scenes, vos).length;
    final hasMusic = music?.hasAudio ?? false;
    final parts = [
      if (n > 0) '$n voice-over${n == 1 ? '' : 's'}',
      if (hasMusic) 'the background music',
    ];
    return Padding(
      key: const ValueKey('export-mix-note'),
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        parts.isEmpty
            ? 'No voice-over or music yet — the export keeps each clip’s own '
                  'sound.'
            : 'The export mixes in ${parts.join(' and ')}; the clips’ own '
                  'sound dips while someone speaks.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}

class _ExportSection extends ConsumerStatefulWidget {
  const _ExportSection({required this.project, required this.busy});

  final Project project;
  final bool busy;

  @override
  ConsumerState<_ExportSection> createState() => _ExportSectionState();
}

class _ExportSectionState extends ConsumerState<_ExportSection> {
  bool _allowAnimatic = false;
  bool _downloading = false;
  bool _stitchFailed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final project = widget.project;
    final busy = widget.busy;
    final scenesAsync = ref.watch(scenesStreamProvider(project.id));
    final scenes = scenesAsync.valueOrNull ?? const <Scene>[];
    final deliverables = project.deliverables;

    final hasScenes = scenes.isNotEmpty;
    // Story clips carry their own generated speech, so no master track is needed.
    final hasAudio = project.audio != null || isStoryFlow(project);
    final canExport = !busy && hasScenes && hasAudio;
    final outputs = project.outputs;
    final clips = readyClipFiles(scenes, project.title);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Always available: the raw generated clips, independent of the render
        // server, so work is never stuck behind a failed or unavailable export.
        Text('Download clips', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          clips.isEmpty
              ? 'No generated clips yet. Generate a scene’s video and it '
                    'appears here to download.'
              : 'Take the generated clips into any video editor — each scene '
                    'is its own file, named in timeline order.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        if (clips.isNotEmpty) ...[
          FilledButton.icon(
            onPressed: _downloading ? null : () => _download(context, clips),
            icon: const Icon(Icons.download_rounded, size: 18),
            label: Text('Download all (${clips.length})'),
          ),
          const SizedBox(height: 4),
          for (final c in clips)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.movie_outlined),
              title: Text(c.label),
              subtitle: Text(c.filename),
              trailing: IconButton(
                tooltip: 'Download ${c.label}',
                icon: const Icon(Icons.download_rounded),
                onPressed: _downloading ? null : () => _download(context, [c]),
              ),
            ),
        ],
        const SizedBox(height: 24),
        Text(
          'Stitch final video (optional)',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        if (_stitchFailed)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'The final video could not be stitched. Your clips are safe — '
              'download them above and finish the edit in your video editor.',
              style: TextStyle(color: theme.colorScheme.onErrorContainer),
            ),
          ),
        Text(
          isStoryFlow(project)
              ? 'Stitch the scene clips — with their generated speech — into '
                    'a finished video. FFmpeg assembly runs on the render server.'
              : 'Stitch the scene clips and the song into a finished video. '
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
        if (voiceoverEnabled(project)) _MixNote(project: project),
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

  /// The voice-overs and music bed an export of a Shorts project mixes in. Other
  /// projects export exactly as before.
  ({List<AssemblyVoiceover> voiceovers, String musicUrl}) get _mix {
    if (!voiceoverEnabled(widget.project)) {
      return (voiceovers: const <AssemblyVoiceover>[], musicUrl: '');
    }
    final scenes =
        ref.read(scenesStreamProvider(widget.project.id)).valueOrNull ??
        const <Scene>[];
    final vos =
        ref.read(voiceoversStreamProvider(widget.project.id)).valueOrNull ??
        const <String, SceneVoiceover>{};
    final music = ref.read(musicStreamProvider(widget.project.id)).valueOrNull;
    return (
      voiceovers: voiceoverMixInputs(scenes, vos),
      musicUrl: (music?.hasAudio ?? false) ? music!.url! : '',
    );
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
          voiceovers: _mix.voiceovers,
          musicUrl: _mix.musicUrl,
        );
    if (!context.mounted) return;
    switch (result) {
      case Ok<Project>():
        setState(() => _stitchFailed = false);
        ref.invalidate(projectProvider(widget.project.id));
        messenger.showSnackBar(
          SnackBar(content: Text('$aspectRatio video ready.')),
        );
      case Err<Project>(:final failure):
        setState(() => _stitchFailed = true);
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _download(BuildContext context, List<ClipFile> files) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _downloading = true);
    final result = await ref.read(clipDownloaderProvider).save(files);
    if (!mounted) return;
    setState(() => _downloading = false);
    if (result case Err<void>(:final failure)) {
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
  late final ConceptFormController _concept;
  late String _visualStyle;
  late String _targetAge;
  late ProjectType _type;
  late FrameTarget _frames;
  late String _imageModel;
  late String _videoModel;
  late final TextEditingController _budget;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final p = widget.project;
    _title = TextEditingController(text: p.title);
    _concept = ConceptFormController(p.concept);
    _visualStyle = p.visualStyle;
    _targetAge = p.targetAge;
    _type = p.projectType ?? ProjectType.rhyme;
    _frames = FrameTarget.fromDeliverables(p.deliverables);
    _imageModel = p.deliverables.imageModel;
    _videoModel = p.deliverables.videoModel;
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
    _budget.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Title is required.');
      return;
    }
    if (_concept.words(_type) > kConceptMaxWords) {
      setState(() => _error = 'Concept is over $kConceptMaxWords words.');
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
      concept: _concept.compose(_type),
      visualStyle: _visualStyle,
      targetAge: _targetAge,
      projectType: _type,
      deliverables: _frames
          .applyTo(widget.project.deliverables)
          .copyWith(imageModel: _imageModel, videoModel: _videoModel),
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

  Widget _projectModelDropdown({
    required Key key,
    required String label,
    required String value,
    required List<ModelOption> options,
    required ValueChanged<String> onChanged,
  }) {
    // A stored id we no longer offer is shown as-is, never silently rewritten.
    final known = options.any((o) => o.id == value);
    return DropdownButtonFormField<String>(
      key: key,
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        if (!known) DropdownMenuItem(value: value, child: Text(value)),
        for (final o in options)
          DropdownMenuItem(
            value: o.id,
            child: Text(
              '${o.label} · ${o.note}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + insets),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _title,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              const SizedBox(height: 12),
              ProjectTypeDropdown(
                value: _type,
                onChanged: (v) => setState(() {
                  _type = v;
                  if (v.isShort) _frames = FrameTarget.short;
                }),
              ),
              const SizedBox(height: 12),
              OptionDropdown(
                label: 'Audience (target age)',
                value: _targetAge,
                options: kTargetAges,
                onChanged: (v) => setState(() => _targetAge = v),
              ),
              const SizedBox(height: 16),
              ConceptForm(controller: _concept, type: _type),
              const SizedBox(height: 12),
              OptionDropdown(
                label: 'Visual style',
                value: _visualStyle,
                options: kVisualStyles,
                onChanged: (v) => setState(() => _visualStyle = v),
              ),
              const SizedBox(height: 12),
              FrameTargetDropdown(
                locked: _type.isShort,
                value: _frames,
                onChanged: (v) => setState(() => _frames = v),
              ),
              const SizedBox(height: 12),
              Text(
                'Models for the whole project — each scene can still override '
                'them.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              _projectModelDropdown(
                key: const ValueKey('project-image-model'),
                label: 'Image model (all scenes)',
                value: _imageModel,
                options: kImageModelOptions,
                onChanged: (v) => setState(() => _imageModel = v),
              ),
              const SizedBox(height: 12),
              _projectModelDropdown(
                key: const ValueKey('project-video-model'),
                label: 'Video model (all scenes)',
                value: _videoModel,
                options: kVideoModelOptions,
                onChanged: (v) => setState(() => _videoModel = v),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _budget,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Credit budget (optional)',
                  hintText:
                      'Cap total credits for this project — blank for none',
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
      ),
    );
  }
}

/// "Where is this scene set?" — picks a library location (this project's own
/// places + Global ones) so frames and clips keep the place consistent. The
/// choice is stored as the location's `@Tag` on the scene.
class _SceneLocationPicker extends ConsumerWidget {
  const _SceneLocationPicker({required this.project, required this.scene});

  final Project project;
  final Scene scene;

  static const _none = '__none__';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final all = ref.watch(locationsStreamProvider).valueOrNull ?? const [];
    final options = [
      for (final l in all)
        if (l.isGlobal || l.projectId == project.id) l,
    ];
    final tag = scene.locationTag;
    final current = tag == null
        ? null
        : options.where((l) => Tag.key(l.tag) == Tag.key(tag)).firstOrNull;
    // A tag that no longer resolves (location deleted) is flagged, not hidden.
    final missing = tag != null && current == null && all.isNotEmpty;

    return PopupMenuButton<String>(
      tooltip: 'Set where scene ${scene.index} takes place',
      onSelected: (value) async {
        final messenger = ScaffoldMessenger.of(context);
        final res = await ref
            .read(projectStudioControllerProvider.notifier)
            .setSceneLocation(scene, value == _none ? null : value);
        if (res case Err<Scene>(:final failure)) {
          messenger.showSnackBar(SnackBar(content: Text(failure.message)));
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: _none, child: Text('No location')),
        if (options.isEmpty)
          const PopupMenuItem(
            enabled: false,
            child: Text('Add places in Cast → Places'),
          ),
        for (final l in options)
          PopupMenuItem(
            value: l.tag,
            child: Text(
              '${l.name}  ${l.tag}${l.isGlobal ? '' : '  · this project'}',
            ),
          ),
      ],
      child: Chip(
        avatar: Icon(
          missing ? Icons.warning_amber_rounded : Icons.place_outlined,
          size: 16,
          color: missing ? theme.colorScheme.error : null,
        ),
        label: Text(
          tag == null
              ? 'Set location'
              : missing
              ? '$tag (missing)'
              : current?.name ?? tag,
          style: missing ? TextStyle(color: theme.colorScheme.error) : null,
        ),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}
