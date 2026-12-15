import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../design_system/confirm_dialog.dart';
import '../../../design_system/media/media_viewer.dart';
import '../../character_vault/presentation/character_providers.dart';
import '../data/clip_downloader.dart' show ClipFile;
import 'export_clips.dart';
import 'project_providers.dart';

/// A scene's voice-over: who says what (every line names its speaker), a voice
/// per speaker, and the generated audio. The creator edits only the script; the
/// server writes the audio onto the scene's voice-over doc, so it is there when
/// the app is reopened.
class SceneVoiceoverBox extends ConsumerStatefulWidget {
  const SceneVoiceoverBox({
    super.key,
    required this.scene,
    required this.project,
    required this.busy,
    this.promptOnly = false,
  });

  final Scene scene;
  final Project project;
  final bool busy;

  /// Scenes step: only the script (the voice-over *prompt*) is edited. The audio
  /// itself is made in the Artifacts step, so generate/play/delete are hidden.
  final bool promptOnly;

  @override
  ConsumerState<SceneVoiceoverBox> createState() => _SceneVoiceoverBoxState();
}

class _SceneVoiceoverBoxState extends ConsumerState<SceneVoiceoverBox> {
  late final TextEditingController _ctl;

  /// The script last stored/synced; lets us tell a creator edit from a stream
  /// update without clobbering what they are typing.
  String _synced = '';

  @override
  void initState() {
    super.initState();
    final stored = ref
        .read(voiceoversStreamProvider(widget.project.id))
        .valueOrNull?[widget.scene.id]
        ?.script;
    _synced = stored ?? '';
    _ctl = TextEditingController(text: _synced);
    _ctl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  List<Character> get _characters =>
      ref.read(charactersStreamProvider).valueOrNull ?? const [];

  List<String> get _cast =>
      voiceoverCastNames(widget.scene, widget.project, _characters);

  bool get _dirty => _ctl.text != _synced;

  Future<void> _save() async {
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .saveVoiceoverScript(widget.scene, _ctl.text);
    if (!mounted) return;
    switch (res) {
      case Ok<void>():
        setState(() => _synced = _ctl.text);
      case Err<void>(:final failure):
        _toast(failure.message);
    }
  }

  void _draft() {
    final draft = draftVoiceoverScript(widget.scene);
    if (draft.isEmpty) return;
    _ctl.text = draft;
  }

  void _insertSpeaker(String name) {
    final t = _ctl.text;
    final sep = t.isEmpty || t.endsWith('\n') ? '' : '\n';
    final next = '$t$sep$name: ';
    _ctl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  Future<void> _generate({required bool force}) async {
    final project = widget.project;
    if (force) {
      final ok = await confirmAction(
        context,
        title: 'Re-render this voice-over?',
        message:
            'Replaces scene ${widget.scene.index}\'s voice-over with a new '
            'take. It uses credits again.',
        confirmLabel: 'Re-render',
        destructive: false,
      );
      if (!ok || !mounted) return;
    }
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .generateSceneVoiceover(
          project: project,
          scene: widget.scene,
          script: _ctl.text,
          characters: _characters,
          force: force,
        );
    if (!mounted) return;
    switch (res) {
      case Ok<GeneratedSceneVoiceover>(:final value):
        setState(() => _synced = _ctl.text);
        _toast(
          value.alreadyReady
              ? 'This script already has a voice-over — nothing was charged.'
              : 'Voice-over ready (${value.creditsUsed} credits).',
        );
      case Err<GeneratedSceneVoiceover>():
        break; // shown on the card via voiceoverRunsProvider
    }
  }

  Future<void> _delete() async {
    final ok = await confirmAction(
      context,
      title: 'Delete this voice-over?',
      message:
          'Removes scene ${widget.scene.index}\'s script and audio. '
          'Generating it again uses credits.',
      confirmLabel: 'Delete',
    );
    if (!ok || !mounted) return;
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .deleteVoiceover(widget.scene);
    if (!mounted) return;
    if (res case Ok<void>()) {
      _ctl.clear();
      setState(() => _synced = '');
    } else if (res case Err<void>(:final failure)) {
      _toast(failure.message);
    }
  }

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final project = widget.project;
    final scene = widget.scene;

    // Follow the server/other devices, but never overwrite what is being typed.
    ref.listen(voiceoversStreamProvider(project.id), (_, next) {
      final stored = next.valueOrNull?[scene.id]?.script ?? '';
      if (stored != _synced) {
        final untouched = _ctl.text == _synced;
        _synced = stored;
        if (untouched) _ctl.text = stored;
      }
    });

    // Watch (not read) so the speaker list appears when the characters load.
    ref.watch(charactersStreamProvider);
    final vo = ref
        .watch(voiceoversStreamProvider(project.id))
        .valueOrNull?[scene.id];
    final run = ref.watch(voiceoverRunsProvider)[scene.id];
    final cast = _cast;
    final parsed = _ctl.text.trim().isEmpty
        ? null
        : parseVoiceover(_ctl.text, cast);
    final hasDraft = draftVoiceoverScript(scene).isNotEmpty;
    final generating =
        run?.status == FrameRunStatus.running ||
        run?.status == FrameRunStatus.queued ||
        (vo?.isGenerating() ?? false);
    final canGenerate =
        !widget.busy && !generating && (parsed?.isValid ?? false);
    final outdated = vo?.isOutdated(cast) ?? false;
    final hasAudio = vo?.hasAudio ?? false;
    final voices = parsed != null && parsed.isValid
        ? voicesForScene(project, scene, _characters, parsed.speakers)
        : const <String, String>{};
    final overrun =
        hasAudio && (vo!.durationSec ?? 0) > scene.durationSec + 0.5;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        const Divider(height: 1),
        const SizedBox(height: 10),
        Row(
          children: [
            Icon(
              Icons.record_voice_over_outlined,
              size: 16,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              widget.promptOnly ? 'Voice-over prompt' : 'Voice-over',
              style: theme.textTheme.labelLarge,
            ),
            const Spacer(),
            if (hasDraft && _ctl.text.trim().isEmpty)
              TextButton.icon(
                key: ValueKey('voiceover-draft-${scene.id}'),
                onPressed: _draft,
                icon: const Icon(Icons.auto_awesome_outlined, size: 16),
                label: const Text('Draft from scene'),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'One line per speaker — "Name: what they say". Use Narrator for the '
          'off-screen voice; add [style] for delivery, e.g. Mimi [excited]: Yay!',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final name in [kNarrator, ...cast])
              ActionChip(
                key: ValueKey('voiceover-speaker-${scene.id}-$name'),
                avatar: const Icon(Icons.add, size: 14),
                label: Text(name),
                onPressed: () => _insertSpeaker(name),
              ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          key: ValueKey('voiceover-script-${scene.id}'),
          controller: _ctl,
          minLines: 2,
          maxLines: 8,
          maxLength: kMaxVoiceoverChars,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            hintText: 'Narrator: …\nMimi: …',
            isDense: true,
            errorText: parsed?.error,
            errorMaxLines: 3,
          ),
        ),
        if (!widget.promptOnly && voices.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final e in voices.entries)
                _VoicePicker(
                  key: ValueKey('voiceover-voice-${scene.id}-${e.key}'),
                  speaker: e.key,
                  voice: e.value,
                  onChanged: (v) => ref
                      .read(projectStudioControllerProvider.notifier)
                      .setSpeakerVoice(project, e.key, v),
                ),
            ],
          ),
        ],
        if (!widget.promptOnly && run?.status == FrameRunStatus.failed)
          _Banner(
            text: 'Failed: ${run!.message ?? 'Voice-over failed.'}',
            error: true,
            onRetry: canGenerate ? () => _generate(force: false) : null,
          )
        else if (!widget.promptOnly && generating)
          const _Banner(text: 'Generating the voice-over…', busy: true),
        if (!widget.promptOnly && outdated && !generating)
          const _Banner(
            text:
                'The script changed since this was voiced — generate again to '
                'update the audio.',
          ),
        if (!widget.promptOnly && overrun)
          _Banner(
            text:
                'The voice-over is ${vo.durationSec!.toStringAsFixed(1)}s but the clip is '
                '${scene.durationSec}s — shorten the lines or it will be sped up '
                'to fit.',
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (_dirty)
              TextButton(
                key: ValueKey('voiceover-save-${scene.id}'),
                onPressed: widget.busy ? null : _save,
                child: const Text('Save script'),
              ),
            if (!widget.promptOnly)
              FilledButton.tonalIcon(
                key: ValueKey('voiceover-generate-${scene.id}'),
                onPressed: canGenerate
                    ? () => _generate(force: hasAudio && !outdated)
                    : null,
                icon: Icon(
                  hasAudio && !outdated
                      ? Icons.refresh
                      : Icons.record_voice_over_outlined,
                  size: 18,
                ),
                label: Text(
                  hasAudio && !outdated
                      ? 'Re-render voice-over'
                      : 'Generate voice-over',
                ),
              ),
            if (!widget.promptOnly && parsed != null && parsed.isValid)
              Text(
                '≈ ${voiceoverCredits(parsed.speakers.length)} credits',
                style: theme.textTheme.bodySmall,
              ),
            if (!widget.promptOnly && hasAudio) ...[
              TextButton.icon(
                key: ValueKey('voiceover-play-${scene.id}'),
                onPressed: () => showVideoViewer(
                  context,
                  url: vo.url!,
                  aspectRatio: 16 / 9,
                  title: 'Scene ${scene.index} voice-over',
                ),
                icon: const Icon(Icons.play_circle_outline, size: 18),
                label: Text(
                  'Play · ${(vo!.durationSec ?? 0).toStringAsFixed(1)}s',
                ),
              ),
              IconButton(
                key: ValueKey('voiceover-download-${scene.id}'),
                tooltip: 'Download voice-over',
                onPressed: () => _downloadAudio(
                  context,
                  ref,
                  readyAudioFiles(
                    scenes: [scene],
                    voiceovers: {scene.id: vo},
                    music: null,
                    projectTitle: project.title,
                  ).single,
                ),
                icon: const Icon(Icons.download_rounded, size: 20),
              ),
            ],
            if (!widget.promptOnly &&
                vo != null &&
                (hasAudio || vo.script.isNotEmpty))
              IconButton(
                key: ValueKey('voiceover-delete-${scene.id}'),
                tooltip: 'Delete voice-over',
                onPressed: widget.busy || generating ? null : _delete,
                icon: const Icon(Icons.delete_outline, size: 20),
              ),
          ],
        ),
      ],
    );
  }
}

class _VoicePicker extends StatelessWidget {
  const _VoicePicker({
    super.key,
    required this.speaker,
    required this.voice,
    required this.onChanged,
  });

  final String speaker;
  final String voice;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$speaker  ', style: Theme.of(context).textTheme.bodySmall),
        DropdownButton<String>(
          value: voice,
          isDense: true,
          underline: const SizedBox.shrink(),
          items: [
            for (final v in kVoices) DropdownMenuItem(value: v, child: Text(v)),
          ],
          onChanged: (v) {
            if (v != null && v != voice) onChanged(v);
          },
        ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.text,
    this.error = false,
    this.busy = false,
    this.onRetry,
  });

  final String text;
  final bool error;
  final bool busy;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: error ? scheme.errorContainer : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          if (busy)
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Icon(
              error ? Icons.error_outline : Icons.info_outline,
              size: 16,
              color: error ? scheme.error : scheme.onSurfaceVariant,
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: error ? scheme.onErrorContainer : null,
              ),
            ),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

/// Header actions for the whole timeline: draft every scene's script from its
/// narrator lines, and voice whatever is still missing — one scene after
/// another, skipping scenes that already have audio for their current script.
class VoiceoverBatchBar extends ConsumerWidget {
  const VoiceoverBatchBar({
    super.key,
    required this.project,
    required this.scenes,
    required this.busy,
    this.promptsOnly = false,
  });

  final Project project;
  final List<Scene> scenes;
  final bool busy;

  /// Scenes step: only drafting the scripts. Generating the audio is Artifacts.
  final bool promptsOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final voiceovers =
        ref.watch(voiceoversStreamProvider(project.id)).valueOrNull ??
        const <String, SceneVoiceover>{};
    final characters =
        ref.watch(charactersStreamProvider).valueOrNull ?? const [];
    final remaining = remainingVoiceoverScenes(
      project: project,
      scenes: scenes,
      voiceovers: voiceovers,
      allCharacters: characters,
    );
    final draftable = [
      for (final s in scenes)
        if ((voiceovers[s.id]?.script ?? '').trim().isEmpty &&
            draftVoiceoverScript(s).isNotEmpty)
          s,
    ];
    final credits = [
      for (final s in remaining)
        voiceoverCredits(
          parseVoiceover(
            voiceovers[s.id]!.script,
            voiceoverCastNames(s, project, characters),
          ).speakers.length,
        ),
    ].fold<int>(0, (a, b) => a + b);

    final fits = planSceneFits(scenes, voiceovers);
    final fixable = fits.where((f) => f.fixable).toList();
    final lockedOverruns = fits.where((f) => f.overruns && f.locked).length;
    final tooLong = fits.where((f) => f.tooLongForOneClip).length;

    Future<void> fitScenes() async {
      final ok = await confirmAction(
        context,
        title: 'Lengthen ${fixable.length} scene(s) to fit the narration?',
        message:
            'The narration in ${fixable.length} scene(s) is longer than the '
            'scene, so its clip would cut the voice or squeeze it. This makes '
            'those scenes just long enough (clips cost more per extra second) '
            'and moves the later scenes along. Scenes that already have a '
            'clip are not changed.',
        confirmLabel: 'Lengthen',
        destructive: false,
      );
      if (!ok || !context.mounted) return;
      final res = await ref
          .read(projectStudioControllerProvider.notifier)
          .fitScenesToVoiceovers(scenes: scenes, voiceovers: voiceovers);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(switch (res) {
            Ok<int>(:final value) => 'Lengthened $value scene(s).',
            Err<int>(:final failure) => failure.message,
          }),
        ),
      );
    }

    Future<void> draftAll() async {
      final res = await ref
          .read(projectStudioControllerProvider.notifier)
          .draftAllVoiceoverScripts(scenes: scenes, voiceovers: voiceovers);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(switch (res) {
            Ok<int>(:final value) =>
              'Drafted $value voice-over script(s) — review them below.',
            Err<int>(:final failure) => failure.message,
          }),
        ),
      );
    }

    Future<void> generateRemaining() async {
      final ok = await confirmAction(
        context,
        title: 'Generate ${remaining.length} voice-over(s)?',
        message:
            'Voices the ${remaining.length} scene(s) that still need one, in '
            'order — about $credits credits. Scenes that already have audio '
            'for their script are skipped.',
        confirmLabel: 'Generate',
        destructive: false,
      );
      if (!ok || !context.mounted) return;
      final res = await ref
          .read(projectStudioControllerProvider.notifier)
          .generateRemainingVoiceovers(
            project: project,
            scenes: scenes,
            voiceovers: voiceovers,
            allCharacters: characters,
          );
      if (!context.mounted) return;
      if (res case Ok<BatchFrameOutcome>(:final value)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              value.stoppedReason != null
                  ? 'Stopped: ${value.stoppedReason}'
                  : value.failed > 0
                  ? '${value.done} voice-over(s) done, ${value.failed} failed — '
                        'see the scenes marked failed.'
                  : '${value.done} voice-over(s) done.',
            ),
          ),
        );
      }
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(
            Icons.record_voice_over_outlined,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          Text(
            promptsOnly ? 'Voice-over prompts' : 'Voice-overs',
            style: theme.textTheme.labelLarge,
          ),
          OutlinedButton(
            key: const ValueKey('voiceover-draft-all'),
            onPressed: busy || draftable.isEmpty ? null : draftAll,
            child: Text(
              draftable.isEmpty
                  ? 'Scripts drafted'
                  : 'Draft ${draftable.length} script(s)',
            ),
          ),
          if (!promptsOnly && fixable.isNotEmpty)
            FilledButton.tonal(
              key: const ValueKey('voiceover-fit-scenes'),
              onPressed: busy ? null : fitScenes,
              child: Text('Fit ${fixable.length} scene(s) to narration'),
            ),
          if (!promptsOnly && (lockedOverruns > 0 || tooLong > 0))
            Text(
              [
                if (lockedOverruns > 0)
                  '$lockedOverruns scene(s) already have a clip shorter than '
                      'their narration — delete the clip to refit it.',
                if (tooLong > 0)
                  '$tooLong scene(s) have more narration than one clip holds (15 s, '
                      'or 10 s when it continues the previous scene) — split '
                      'the scene or shorten the lines.',
              ].join(' '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          if (!promptsOnly)
            FilledButton.tonal(
              key: const ValueKey('voiceover-generate-all'),
              onPressed: busy || remaining.isEmpty ? null : generateRemaining,
              child: Text(
                remaining.isEmpty
                    ? 'No voice-overs to generate'
                    : 'Generate ${remaining.length} remaining voice-over(s)',
              ),
            ),
        ],
      ),
    );
  }
}

/// The project's background music: one engaging, instrumental bed for the whole
/// video. The creator edits a short prompt (drafted from the concept and scenes);
/// the server makes the track and writes it onto the project's music doc, so it
/// is still there if the app is closed mid-run.
class MusicCard extends ConsumerStatefulWidget {
  const MusicCard({
    super.key,
    required this.project,
    required this.scenes,
    required this.busy,
  });

  final Project project;
  final List<Scene> scenes;
  final bool busy;

  @override
  ConsumerState<MusicCard> createState() => _MusicCardState();
}

class _MusicCardState extends ConsumerState<MusicCard> {
  late final TextEditingController _ctl;

  /// The prompt last stored/synced, so a creator edit isn't mistaken for a stream
  /// update (and a stream update never clobbers what they're typing).
  String _synced = '';
  bool _seeded = false;

  /// The card drafts a prompt for the creator once, when it opens empty, so they
  /// only have to review and edit it.
  bool _autoDrafted = false;

  /// Shown when the AI draft failed and a basic one was used instead.
  String? _note;

  @override
  void initState() {
    super.initState();
    _ctl = TextEditingController();
    _ctl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  bool get _dirty => _ctl.text != _synced;

  /// The stored prompt as of the last stream event we acted on.
  String? _lastStored;

  /// Fill the field from the stored prompt the first time it arrives, then follow
  /// the stream only when the stored value actually CHANGES (and the creator has no
  /// unsaved edit). Comparing against the last stream value — not against what we
  /// just saved — matters: right after a save the stream still holds the old value
  /// for a moment, and treating that as news would blank the field.
  void _follow(ProjectMusic? music) {
    final stored = music?.prompt ?? '';
    if (!_seeded) {
      _seeded = true;
      _lastStored = stored;
      _synced = stored;
      _ctl.text = stored;
    } else if (stored != _lastStored) {
      _lastStored = stored;
      if (!_dirty) {
        _synced = stored;
        _ctl.text = stored;
      }
    }
  }

  Map<String, SceneVoiceover> get _voiceovers =>
      ref.read(voiceoversStreamProvider(widget.project.id)).valueOrNull ??
      const {};

  /// Have the AI write the prompt from every scene and the voice-overs.
  ///
  /// [auto] is the first-open draft: it never replaces anything the creator has
  /// typed, saves what it writes (so reopening doesn't draft — and bill — again),
  /// and falls back to the free rule-based draft if the AI is unavailable. A
  /// deliberate rewrite asks before replacing text and just reports a failure.
  Future<void> _writeWithAi({required bool auto}) async {
    if (!auto && _ctl.text.trim().isNotEmpty) {
      final ok = await confirmAction(
        context,
        title: 'Rewrite the prompt with AI?',
        message:
            'Replaces the current prompt with a new one written from your '
            'scenes and voice-overs. It uses $kMusicDraftCredits credit.',
        confirmLabel: 'Rewrite',
        destructive: false,
      );
      if (!ok || !mounted) return;
    }
    final ctl = ref.read(projectStudioControllerProvider.notifier);
    final res = await ctl.writeMusicPrompt(
      project: widget.project,
      scenes: widget.scenes,
      voiceovers: _voiceovers,
    );
    if (!mounted) return;
    switch (res) {
      case Ok<WrittenMusicPrompt>(:final value):
        if (auto && _ctl.text.trim().isNotEmpty) return; // they typed meanwhile
        _ctl.text = value.prompt;
        final saved = await ctl.saveMusicPrompt(widget.project, value.prompt);
        if (!mounted) return;
        setState(() {
          _note = null;
          if (saved is Ok<void>) _synced = value.prompt;
        });
      case Err<WrittenMusicPrompt>(:final failure):
        if (auto) {
          if (_ctl.text.trim().isEmpty) _draft();
          setState(
            () => _note =
                'The AI draft was unavailable (${failure.message}) — here is a '
                'basic one from your scenes. You can try "Write with AI" again.',
          );
        } else {
          _toast(failure.message);
        }
    }
  }

  /// The free, rule-based draft from every scene's mood, the video's length and the
  /// voice-overs. The fallback when the AI is unavailable.
  void _draft() {
    final p = widget.project;
    _ctl.text = draftMusicPrompt(
      title: p.title,
      concept: p.concept,
      visualStyle: p.visualStyle,
      targetAge: p.targetAge,
      scenes: widget.scenes,
      voiceovers: _voiceovers,
    );
  }

  Future<void> _save() async {
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .saveMusicPrompt(widget.project, _ctl.text);
    if (!mounted) return;
    switch (res) {
      case Ok<void>():
        setState(() => _synced = _ctl.text);
      case Err<void>(:final failure):
        _toast(failure.message);
    }
  }

  Future<void> _generate({required bool force}) async {
    if (force) {
      final ok = await confirmAction(
        context,
        title: 'Make new music?',
        message:
            'Replaces the current background music with a new track. It uses '
            '$kMusicCredits credits again.',
        confirmLabel: 'Make new music',
        destructive: false,
      );
      if (!ok || !mounted) return;
    }
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .generateBackgroundMusic(
          project: widget.project,
          prompt: _ctl.text,
          force: force,
        );
    if (!mounted) return;
    if (res case Ok<GeneratedBackgroundMusic>(:final value)) {
      setState(() => _synced = _ctl.text);
      _toast(
        value.alreadyReady
            ? 'This prompt already has music — nothing was charged.'
            : 'Music ready (${value.creditsUsed} credits).',
      );
    } // a failure is shown on the card via musicRunsProvider
  }

  Future<void> _delete() async {
    final ok = await confirmAction(
      context,
      title: 'Delete the background music?',
      message:
          'Removes the prompt and the track. Making it again uses '
          '$kMusicCredits credits.',
      confirmLabel: 'Delete',
    );
    if (!ok || !mounted) return;
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .deleteMusic(widget.project);
    if (!mounted) return;
    if (res case Ok<void>()) {
      _ctl.clear();
      setState(() => _synced = '');
    } else if (res case Err<void>(:final failure)) {
      _toast(failure.message);
    }
  }

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final musicAsync = ref.watch(musicStreamProvider(widget.project.id));
    final music = musicAsync.valueOrNull;
    final voiceoversAsync = ref.watch(
      voiceoversStreamProvider(widget.project.id),
    );
    _follow(music);
    // Once the stored music and the voice-overs have loaded, an empty prompt is
    // drafted automatically. (A stored prompt, or one being typed, is never touched.)
    if (!_autoDrafted && musicAsync.hasValue && voiceoversAsync.hasValue) {
      _autoDrafted = true;
      if (_ctl.text.trim().isEmpty && widget.scenes.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _ctl.text.trim().isEmpty) _writeWithAi(auto: true);
        });
      }
    }
    final basis = musicDraftBasis(
      widget.scenes,
      voiceoversAsync.valueOrNull ?? const {},
    );
    final run = ref.watch(musicRunsProvider)[widget.project.id];
    final drafting = ref
        .watch(musicDraftingProvider)
        .contains(widget.project.id);
    final generating =
        run?.status == FrameRunStatus.running ||
        (music?.isGenerating() ?? false);
    final hasAudio = music?.hasAudio ?? false;
    final musicUrl = music?.url ?? '';
    final outdated = (music?.isOutdated ?? false) && !_dirty;
    final text = canonicalMusicPrompt(_ctl.text);
    final tooLong = text.length > kMaxMusicPromptChars;
    final canGenerate =
        !widget.busy && !generating && !drafting && text.isNotEmpty && !tooLong;
    final remake = hasAudio && !outdated && !_dirty;

    return Container(
      key: const ValueKey('music-card'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.library_music_outlined, size: 18),
              const SizedBox(width: 8),
              Text('Background music', style: theme.textTheme.titleSmall),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'One instrumental track for the whole video — it sits under the '
            'voice-over and dips while someone speaks.',
            style: theme.textTheme.bodySmall,
          ),
          if (basis.scenes > 0)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                key: const ValueKey('music-basis'),
                'Drafted from your ${basis.scenes} scene'
                '${basis.scenes == 1 ? '' : 's'}'
                '${basis.voiceovers > 0 ? ' and ${basis.voiceovers} voice-over${basis.voiceovers == 1 ? '' : 's'}' : ''}'
                ' (${basis.totalSec}s) — edit it freely.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('music-prompt'),
            controller: _ctl,
            enabled: !widget.busy && !generating && !drafting,
            minLines: 2,
            maxLines: 6,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              isDense: true,
              hintText:
                  'Describe the mood, instruments and energy — e.g. upbeat '
                  'ukulele with a catchy hook',
              errorText: tooLong
                  ? 'Keep it under $kMaxMusicPromptChars characters.'
                  : null,
              helperText: '${text.length}/$kMaxMusicPromptChars',
            ),
          ),
          if (drafting)
            const _Banner(
              text:
                  'Writing the music prompt from your scenes and voice-overs…',
              busy: true,
            )
          else if (_note != null)
            _Banner(text: _note!),
          if (run?.status == FrameRunStatus.failed)
            _Banner(
              text: 'Failed: ${run!.message ?? 'Music generation failed.'}',
              error: true,
              onRetry: canGenerate ? () => _generate(force: false) : null,
            )
          else if (generating)
            const _Banner(text: 'Making the music…', busy: true),
          if (outdated && !generating)
            const _Banner(
              text:
                  'The prompt changed since this track was made — generate '
                  'again to update it.',
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                key: const ValueKey('music-draft'),
                onPressed: widget.busy || generating || drafting
                    ? null
                    : () => _writeWithAi(auto: false),
                icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                label: Text(
                  '${text.isEmpty ? 'Write with AI' : 'Rewrite with AI'} · '
                  '≈$kMusicDraftCredits credit',
                ),
              ),
              if (_dirty)
                TextButton(
                  key: const ValueKey('music-save'),
                  onPressed: widget.busy || generating || drafting
                      ? null
                      : _save,
                  child: const Text('Save prompt'),
                ),
              FilledButton.tonalIcon(
                key: const ValueKey('music-generate'),
                onPressed: canGenerate ? () => _generate(force: remake) : null,
                icon: Icon(
                  remake ? Icons.refresh : Icons.music_note_outlined,
                  size: 18,
                ),
                label: Text(remake ? 'Make new music' : 'Generate music'),
              ),
              Text(
                '≈ $kMusicCredits credits',
                style: theme.textTheme.bodySmall,
              ),
              if (hasAudio)
                TextButton.icon(
                  key: const ValueKey('music-play'),
                  onPressed: () => showVideoViewer(
                    context,
                    url: musicUrl,
                    aspectRatio: 16 / 9,
                    title: 'Background music',
                  ),
                  icon: const Icon(Icons.play_circle_outline, size: 18),
                  label: Text(
                    'Play · ${(music?.durationSec ?? 0).toStringAsFixed(0)}s',
                  ),
                ),
              if (hasAudio)
                IconButton(
                  key: const ValueKey('music-download'),
                  tooltip: 'Download music',
                  onPressed: () => _downloadAudio(
                    context,
                    ref,
                    readyAudioFiles(
                      scenes: const [],
                      voiceovers: const {},
                      music: music,
                      projectTitle: widget.project.title,
                    ).single,
                  ),
                  icon: const Icon(Icons.download_rounded, size: 20),
                ),
              if (music != null && (hasAudio || music.prompt.isNotEmpty))
                IconButton(
                  key: const ValueKey('music-delete'),
                  tooltip: 'Delete music',
                  onPressed: widget.busy || generating ? null : _delete,
                  icon: const Icon(Icons.delete_outline, size: 20),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Save one generated audio file (a voice-over or the music) through the same
/// downloader the clips use; a failure is reported in a snackbar.
Future<void> _downloadAudio(
  BuildContext context,
  WidgetRef ref,
  ClipFile file,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final res = await ref.read(clipDownloaderProvider).save([file]);
  if (res case Err<void>(:final failure)) {
    messenger.showSnackBar(SnackBar(content: Text(failure.message)));
  }
}
